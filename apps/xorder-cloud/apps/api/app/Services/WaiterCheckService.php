<?php

namespace App\Services;

use App\Enums\BillRequestStatus;
use App\Enums\OrderStatus;
use App\Enums\TableVisitStatus;
use App\Enums\TenantCapability;
use App\Exceptions\PosApiException;
use App\Exceptions\WaiterWireException;
use App\Models\BillRequest;
use App\Models\Branch;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\OptionGroup;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\OrderRound;
use App\Models\Restaurant;
use App\Models\TableCheckDraft;
use App\Models\TableVisit;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

/**
 * POS-BE-033 — the waiter's view of a table: the floor, one table's check, and
 * the operations that change it.
 *
 * What a check is here: the table visit's one NEW order (the same order the QR
 * path appends rounds to) as SENT lines, plus the visit's DRAFT (unsent lines
 * every device at the table shares). Nothing is priced by the caller: draft
 * lines hold ids and quantities, and every read prices them again from the
 * menu through PosPricingEngine; sent lines keep the price they were sent at.
 *
 * `table_visits.check_version` is the compare-and-swap counter: every changing
 * batch bumps it, a stale `version` is refused with CHECK_CHANGED and the
 * current check. A batch is all-or-none (one transaction; any refusal rolls it
 * back).
 */
class WaiterCheckService
{
    private const MAX_QTY = 99;

    /** XORD-149: the most one custom-amount unit may cost, in minor units. */
    private const MAX_CUSTOM_MINOR = 99_999_999;

    /** The till-only ops that set or clear a discount (2026-12-14). */
    private const DISCOUNT_OPS = ['line_discount', 'order_discount'];

    public function __construct(
        private readonly PosPricingEngine $pricing,
        private readonly TableVisitService $visits,
        private readonly WaiterShiftService $waiterShifts,
    ) {}

    // ---------------------------------------------------------------- reads

    /**
     * Every active table, or only one branch's when a till asks: its floor is
     * its own branch, and pricing the rest of the restaurant's tables on a
     * route tills poll was work thrown away (XORD-200).
     *
     * @return array<string,mixed>
     */
    public function floor(Restaurant $restaurant, ?int $branchId = null): array
    {
        $tables = DiningTable::query()
            ->where('is_active', true)
            ->when($branchId !== null, fn ($q) => $q->where('branch_id', $branchId))
            ->with('diningArea')
            ->orderBy('dining_area_id')->orderBy('label')->orderBy('id')
            ->get();

        // A request can outlive its table (`table_id` is nullable, nulled when the
        // table is deleted): skip those, `flip()` raises on a null and would fail
        // the whole floor.
        $asked = BillRequest::query()
            ->whereIn('status', array_map(fn (BillRequestStatus $s) => $s->value,
                array_filter(BillRequestStatus::cases(), fn (BillRequestStatus $s) => $s->isOpen())))
            ->whereNotNull('table_id')
            ->pluck('table_id')->flip();

        $out = [];
        foreach ($tables as $table) {
            /** @var DiningTable $table */
            $check = $this->check($restaurant, $table);
            $hasLines = $check['lines'] !== [];

            $out[] = [
                'id' => $table->id,
                'label' => (string) $table->label,
                'area' => $table->diningArea?->name_en ?: $table->diningArea?->name_ar,
                'seats' => $table->seats_count,
                'state' => $asked->has($table->id) ? 'bill_asked' : ($hasLines ? 'open' : 'free'),
                'total_minor' => $check['total_minor'],
                'items' => (int) array_sum(array_column($check['lines'], 'qty')),
                'guests' => $check['guests'] ?? null,
                // POS-BE-034: the till polls on this to see a table change.
                'version' => $check['version'],
                // And on this: closed and seated again between two polls can
                // reach the same version on a new visit (2026-11-29, additive).
                'visit_id' => $check['visit_id'],
                // POS-BE-038 (additive): how many diner rounds on this table
                // still need a staff check. Absent when none (filtered below).
                'rounds_to_check' => isset($check['rounds_to_check']) ? count($check['rounds_to_check']) : null,
            ];
        }

        return [
            'currency' => ['code' => $restaurant->currency->value, 'exponent' => $restaurant->currency->exponent()],
            'tables' => array_map(fn (array $t) => array_filter($t, fn ($v) => $v !== null), $out),
        ];
    }

    /** A table outside [$branchId], when one is given, is simply not there (404). */
    public function findTable(int $tableId, ?int $branchId = null): DiningTable
    {
        $table = DiningTable::query()
            ->where('is_active', true)
            ->when($branchId !== null, fn ($q) => $q->where('branch_id', $branchId))
            ->find($tableId);

        if ($table === null) {
            throw new WaiterWireException('NOT_FOUND', 404);
        }

        return $table;
    }

    /** @return array<string,mixed> the WaiterCheck of one table */
    public function check(Restaurant $restaurant, DiningTable $table): array
    {
        $visit = $this->openVisit($table);

        return $this->build($restaurant, $table, $visit);
    }

    // ----------------------------------------------------------------- ops

    /**
     * @param  list<array<string,mixed>>  $ops
     * @return array<string,mixed> the priced check after the batch
     */
    public function apply(Restaurant $restaurant, User $user, DiningTable $table, ?int $version, array $ops, ?int $visitId = null, bool $tillDiscounts = false): array
    {
        if (! $user->holdsTenantCapability(TenantCapability::POS_OPERATE)) {
            throw new WaiterWireException('NOT_PERMITTED', 403, ['reason' => 'pos_operate']);
        }

        // Table-check discounts (2026-12-14): the till's ops only. On the
        // waiter wire they stay an unknown op (400), exactly as before; on
        // the till the acting user needs `pos.discount`, as a counter sale's
        // discount does.
        $wantsDiscount = collect($ops)->contains(fn ($o) => is_array($o) && in_array($o['op'] ?? null, self::DISCOUNT_OPS, true));
        if ($wantsDiscount && ! $tillDiscounts) {
            throw new WaiterWireException('BAD_REQUEST', 400);
        }
        if ($wantsDiscount && ! $user->holdsTenantCapability(TenantCapability::POS_DISCOUNT)) {
            throw new PosApiException('POS_CAPABILITY_MISSING', 403, ['capability' => TenantCapability::POS_DISCOUNT->value]);
        }

        // XORD-149: a custom amount (a line with no menu item, priced as the
        // cashier typed it) rides the till's ops only, and the acting user
        // needs `pos.price_override`, as a counter sale's custom line does
        // (PosOrderService). On the waiter wire it stays a bad request.
        $wantsCustom = collect($ops)->contains(fn ($o) => is_array($o) && ($o['op'] ?? null) === 'add' && array_key_exists('custom', $o));
        if ($wantsCustom && ! $tillDiscounts) {
            throw new WaiterWireException('BAD_REQUEST', 400);
        }
        if ($wantsCustom && ! $user->holdsTenantCapability(TenantCapability::POS_PRICE_OVERRIDE)) {
            throw new PosApiException('POS_CAPABILITY_MISSING', 403, ['capability' => TenantCapability::POS_PRICE_OVERRIDE->value]);
        }

        $version ??= 0;
        $sentOrder = null;

        try {
            $visit = DB::transaction(function () use ($restaurant, $user, $table, $version, $ops, $visitId, &$sentOrder) {
                $visit = $this->openVisit($table);

                // POS-BE-034 (2026-11-29): edits queued against one visit never
                // land on the next. A version alone cannot say so: a new
                // visit's count starts again and can reach the same number.
                if ($visitId !== null && $visit?->id !== $visitId) {
                    throw new WaiterWireException('VISIT_CLOSED', 409, [
                        'check' => $this->build($restaurant, $table, $visit),
                    ]);
                }

                if ($visit === null) {
                    if ($version > 0) {
                        throw new WaiterWireException('CHECK_CHANGED', 409, [
                            'check' => $this->build($restaurant, $table, null),
                        ]);
                    }
                    $visit = $this->visits->activeForTable($table);
                }

                $visit = TableVisit::withoutGlobalScopes()->whereKey($visit->id)->lockForUpdate()->firstOrFail();

                // Settled or voided while this request waited for the lock:
                // never write a draft or send a round into a closed visit.
                // Moved to another table meanwhile is the same to this one
                // (XORD-160): it has no open check.
                if ($visit->status !== TableVisitStatus::OPEN || (int) $visit->table_id !== (int) $table->id) {
                    throw new WaiterWireException($visitId !== null ? 'VISIT_CLOSED' : 'CHECK_CHANGED', 409, [
                        'check' => $this->build($restaurant, $table, null),
                    ]);
                }

                if ((int) $visit->check_version !== $version) {
                    throw new WaiterWireException('CHECK_CHANGED', 409, [
                        'check' => $this->build($restaurant, $table, $visit),
                    ]);
                }

                $draft = TableCheckDraft::query()->where('table_visit_id', $visit->id)->first()
                    ?? new TableCheckDraft(['lines' => []]);
                $lines = $draft->lines ?? [];
                $guests = $draft->guests;
                $changed = false;
                $discounted = false;

                foreach ($ops as $op) {
                    $kind = is_array($op) ? ($op['op'] ?? null) : null;

                    switch ($kind) {
                        case 'add':
                            $this->opAdd($lines, $op);
                            break;
                        case 'qty':
                            $this->opQty($lines, $op);
                            break;
                        case 'remove':
                            $this->opRemove($lines, $op);
                            break;
                        case 'note':
                            $this->opNote($lines, $op);
                            break;
                        case 'guests':
                            $guests = max(1, min(self::MAX_QTY, (int) ($op['guests'] ?? 1)));
                            break;
                        case 'send':
                            $sentOrder = $this->sendRound($restaurant, $user, $table, $visit, $lines);
                            $lines = [];
                            break;
                        case 'line_discount':
                            $this->opLineDiscount($lines, $visit, $user, $op);
                            $discounted = true;
                            break;
                        case 'order_discount':
                            $this->opOrderDiscount($visit, $user, $op);
                            $discounted = true;
                            break;
                        default:
                            throw new WaiterWireException('BAD_REQUEST', 400);
                    }
                    $changed = true;
                }

                if ($changed) {
                    $discounted = $this->pruneSpentDiscounts($restaurant, $table, $visit, $lines) || $discounted;
                    $this->persistDraft($draft, $visit, $restaurant, $lines, $guests);
                    $this->priceOrRefuse($restaurant, $table, $visit, $lines);
                    // A discount moves the bill: the stored totals and line
                    // totals follow it now, not only at settle.
                    $order = $discounted ? $this->currentOrder($visit, lock: true) : null;
                    if ($order !== null) {
                        $this->refreshOrderTotals($restaurant, $table, $order);
                    }
                    $visit->forceFill(['check_version' => $visit->check_version + 1])->save();
                }

                return $visit;
            });
        } catch (ValidationException) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => 'invalid_options']);
        }

        if ($sentOrder !== null) {
            $this->notifyKitchen($restaurant, $sentOrder);
        }

        return $this->build($restaurant, $table, $visit->fresh());
    }

    /** @param list<array<string,mixed>> $lines */
    private function opAdd(array &$lines, array $op): void
    {
        if (array_key_exists('custom', $op)) {
            $this->opAddCustom($lines, $op);

            return;
        }

        $productId = (int) ($op['product_id'] ?? 0);
        $qty = (int) ($op['qty'] ?? 1);
        $optionIds = array_values(array_unique(array_map('intval', (array) ($op['modifier_ids'] ?? []))));
        sort($optionIds);
        $note = isset($op['note']) && is_string($op['note']) && trim($op['note']) !== '' ? mb_substr(trim($op['note']), 0, 200) : null;

        if ($qty < 1 || $qty > self::MAX_QTY) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => 'bad_quantity']);
        }

        $item = MenuItem::query()
            ->with(['optionGroups.options', 'sharedOptionGroups.options'])
            ->find($productId);

        if ($item === null || ! $item->is_available) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => $item === null ? 'unknown_product' : 'unavailable']);
        }

        $item->withAutoOptionGroups(OptionGroup::autoApplied()->with(['options', 'categories:id'])->get());
        $this->checkSelection($item, $optionIds);

        foreach ($lines as &$line) {
            if ($line['menu_item_id'] === $productId && $line['option_ids'] === $optionIds && ($line['note'] ?? null) === $note) {
                $line['qty'] = min(self::MAX_QTY, $line['qty'] + $qty);

                return;
            }
        }
        unset($line);

        $lines[] = [
            'key' => 'd'.Str::lower(Str::random(8)),
            'menu_item_id' => $productId,
            'option_ids' => $optionIds,
            'qty' => $qty,
            'note' => $note,
        ];
    }

    /**
     * XORD-149: a line with no menu item behind it (a corkage, a cake brought
     * in), priced at what the cashier typed. Kept on the draft as
     * `custom: {name, unit_price_minor}` with `menu_item_id` null; priced by
     * PosPricingEngine as a counter sale's custom line is (`name_snapshot` +
     * `price_override`), and sent and settled like any other line. Identical
     * custom lines (same name, price and note) merge, as menu lines do.
     *
     * @param  list<array<string,mixed>>  $lines
     */
    private function opAddCustom(array &$lines, array $op): void
    {
        $custom = $op['custom'];
        $qty = (int) ($op['qty'] ?? 1);
        $name = is_array($custom) && is_string($custom['name'] ?? null) ? trim($custom['name']) : '';
        $unit = is_array($custom) ? ($custom['unit_price_minor'] ?? null) : null;
        $note = isset($op['note']) && is_string($op['note']) && trim($op['note']) !== '' ? mb_substr(trim($op['note']), 0, 200) : null;

        if ($qty < 1 || $qty > self::MAX_QTY) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => 'bad_quantity']);
        }
        if ($name === '' || mb_strlen($name) > 120) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => 'bad_custom_name']);
        }
        if (! is_int($unit) || $unit < 0 || $unit > self::MAX_CUSTOM_MINOR) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => 'bad_custom_price']);
        }

        foreach ($lines as &$line) {
            $theirs = $line['custom'] ?? null;
            if (is_array($theirs) && $theirs['name'] === $name && $theirs['unit_price_minor'] === $unit && ($line['note'] ?? null) === $note) {
                $line['qty'] = min(self::MAX_QTY, $line['qty'] + $qty);

                return;
            }
        }
        unset($line);

        $lines[] = [
            'key' => 'd'.Str::lower(Str::random(8)),
            'menu_item_id' => null,
            'custom' => ['name' => $name, 'unit_price_minor' => $unit],
            'option_ids' => [],
            'qty' => $qty,
            'note' => $note,
        ];
    }

    /** Required groups need a choice and no group may exceed its maximum. @param list<int> $optionIds */
    private function checkSelection(MenuItem $item, array $optionIds): void
    {
        foreach ($item->orderedOptionGroups() as $group) {
            $picked = $group->options->whereIn('id', $optionIds);

            if ($group->is_required && $picked->isEmpty()) {
                throw new WaiterWireException('REFUSED', 422, ['reason' => 'required_option']);
            }

            $max = (int) ($group->max_select ?: ($group->is_variant ? 1 : max(1, $group->options->count())));
            if ($picked->count() > $max) {
                throw new WaiterWireException('REFUSED', 422, ['reason' => 'too_many_options']);
            }

            if ($picked->contains(fn ($o) => ! $o->is_available)) {
                throw new WaiterWireException('REFUSED', 422, ['reason' => 'unavailable']);
            }
        }
    }

    /** @param list<array<string,mixed>> $lines */
    private function opQty(array &$lines, array $op): void
    {
        $i = $this->draftIndex($lines, (string) ($op['line'] ?? ''));
        $qty = $lines[$i]['qty'] + (int) ($op['delta'] ?? 0);

        if ($qty > self::MAX_QTY) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => 'bad_quantity']);
        }

        if ($qty <= 0) {
            array_splice($lines, $i, 1);

            return;
        }

        $lines[$i]['qty'] = $qty;
    }

    /** @param list<array<string,mixed>> $lines */
    private function opRemove(array &$lines, array $op): void
    {
        array_splice($lines, $this->draftIndex($lines, (string) ($op['line'] ?? '')), 1);
    }

    /** @param list<array<string,mixed>> $lines */
    private function opNote(array &$lines, array $op): void
    {
        $i = $this->draftIndex($lines, (string) ($op['line'] ?? ''));
        $note = is_string($op['note'] ?? null) ? trim($op['note']) : '';
        $lines[$i]['note'] = $note === '' ? null : mb_substr($note, 0, 200);
    }

    // ------------------------------------------------------------ discounts
    //
    // Table-check discounts (2026-12-14, till only). A discount is kept as a
    // RULE, never as a priced amount: `percent_bp` (with an optional
    // `max_minor` ceiling) or a fixed `amount_minor`, plus who and why. Every
    // pricing turns the rule into `discount.amount_minor` for
    // PosPricingEngine (see priced()), so the percent re-applies to the line
    // or bill as it is now, and a fixed amount is capped at it: the till's
    // TicketEngine._repriced rule. Where it is kept: on a draft line, inside
    // the draft's line JSON (it moves with the line when it is sent); on a
    // sent line and on the bill, in the visit's order `pos_meta.table_discounts`.

    /** @param list<array<string,mixed>> $lines */
    private function opLineDiscount(array &$lines, TableVisit $visit, User $user, array $op): void
    {
        $key = (string) ($op['line'] ?? '');
        $rule = $this->discountRule($op, $user);

        if (str_starts_with($key, 's')) {
            $order = $this->currentOrder($visit, lock: true);
            $itemId = substr($key, 1);
            $onOrder = $order !== null && ctype_digit($itemId)
                && $order->rounds->flatMap->items->contains(fn (OrderItem $i) => (string) $i->id === $itemId);
            if (! $onOrder) {
                throw new WaiterWireException('NOT_FOUND', 404);
            }

            $meta = $this->discountMeta($order);
            if ($rule === null) {
                unset($meta['lines'][$itemId]);
            } else {
                $meta['lines'][$itemId] = $rule;
            }
            $this->saveDiscountMeta($order, $meta);

            return;
        }

        $i = $this->draftIndex($lines, $key);
        if ($rule === null) {
            unset($lines[$i]['discount']);
        } else {
            $lines[$i]['discount'] = $rule;
        }
    }

    private function opOrderDiscount(TableVisit $visit, User $user, array $op): void
    {
        $rule = $this->discountRule($op, $user);
        $order = $this->currentOrder($visit, lock: true);

        // The bill's discount is kept on the visit's order, which exists once
        // a round is sent ([send, order_discount] in one batch works).
        if ($order === null) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => 'nothing_sent']);
        }

        $meta = $this->discountMeta($order);
        $meta['order'] = $rule;
        if ($rule === null) {
            unset($meta['order']);
        }
        $this->saveDiscountMeta($order, $meta);
    }

    /**
     * The op's `discount` as a stored rule, or null to clear. Exactly one of
     * `amount_minor` (≥ 1) or `percent_bp` (1..10000); `max_minor` only with a
     * percent; `reason` ≤ 255.
     *
     * @return array<string,mixed>|null
     */
    private function discountRule(array $op, User $user): ?array
    {
        if (! array_key_exists('discount', $op)) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => 'bad_discount']);
        }
        $d = $op['discount'];
        if ($d === null) {
            return null;
        }
        if (! is_array($d)) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => 'bad_discount']);
        }

        $int = fn ($v) => is_int($v) || (is_string($v) && ctype_digit($v));
        $amount = $d['amount_minor'] ?? null;
        $bp = $d['percent_bp'] ?? null;
        $max = $d['max_minor'] ?? null;
        $reason = $d['reason'] ?? null;
        // Echo-only (never priced): what the till needs to rebuild its
        // AppliedDiscount — the name it showed, its configured discount and
        // reason ids, and the supervisor who approved it.
        $name = $d['name'] ?? null;
        $discountId = $d['discount_id'] ?? null;
        $reasonId = $d['reason_id'] ?? null;
        $approver = $d['approved_by_user_id'] ?? null;

        $ok = (($amount === null) !== ($bp === null))
            && ($amount === null || ($int($amount) && (int) $amount >= 1))
            && ($bp === null || ($int($bp) && (int) $bp >= 1 && (int) $bp <= 10000))
            && ($max === null || ($bp !== null && $int($max) && (int) $max >= 1))
            && ($reason === null || (is_string($reason) && mb_strlen($reason) <= 255))
            && ($name === null || (is_string($name) && mb_strlen($name) <= 150))
            && ($discountId === null || ($int($discountId) && (int) $discountId >= 1))
            && ($reasonId === null || ($int($reasonId) && (int) $reasonId >= 1))
            // An approver is a user of this restaurant, never another tenant's id.
            && ($approver === null || ($int($approver)
                && User::query()->where('restaurant_id', $user->restaurant_id)->whereKey((int) $approver)->exists()));
        if (! $ok) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => 'bad_discount']);
        }

        return [
            'percent_bp' => $bp === null ? null : (int) $bp,
            'amount_minor' => $amount === null ? null : (int) $amount,
            'max_minor' => $max === null ? null : (int) $max,
            'reason' => $reason === null || trim($reason) === '' ? null : trim($reason),
            'name' => $name === null || trim($name) === '' ? null : trim($name),
            'discount_id' => $discountId === null ? null : (int) $discountId,
            'reason_id' => $reasonId === null ? null : (int) $reasonId,
            'approved_by_user_id' => $approver === null ? null : (int) $approver,
            'by_user_id' => $user->id,
        ];
    }

    /**
     * Drop every discount that now comes to 0, as the till's
     * TicketEngine._repriced does after each change: a bill discount on a
     * bill whose lines are all discounted away, or a percent that rounds to
     * nothing. Kept, it would come back when the base rose (a new round) on
     * the platform but not on the till, and the two totals would part.
     * Returns whether the order's stored discounts changed.
     *
     * @param  list<array<string,mixed>>  $lines  the draft, pruned in place
     */
    private function pruneSpentDiscounts(Restaurant $restaurant, DiningTable $table, TableVisit $visit, array &$lines): bool
    {
        $order = $this->currentOrder($visit, lock: true);
        $hasRules = isset($order?->pos_meta['table_discounts'])
            || collect($lines)->contains(fn ($l) => isset($l['discount']));
        if (! $hasRules) {
            return false;
        }

        $priced = $this->priced($restaurant, $table, $order, $lines);
        if (! array_key_exists('rules', $priced)) {
            return false;
        }

        $rows = $this->sentEngineLines($order)['rows'];
        $meta = $order !== null ? $this->discountMeta($order) : null;
        $dirty = false;
        foreach ($priced['rules'] as $i => $rule) {
            if ($rule === null || (int) $priced['lines'][$i]['discount_minor'] > 0) {
                continue;
            }
            if ($i < count($rows)) {
                unset($meta['lines'][(string) $rows[$i]['item']->id]);
                $dirty = true;
            } else {
                unset($lines[$i - count($rows)]['discount']);
            }
        }
        if ($priced['order_rule'] !== null && (int) $priced['order_discount_minor'] === 0) {
            unset($meta['order']);
            $dirty = true;
        }
        if ($dirty && $order !== null) {
            $this->saveDiscountMeta($order, $meta);
        }

        return $dirty;
    }

    /**
     * What a rule comes to on [base]: a percent rounded half-up (as the till's
     * Money.percentBp), held to its ceiling; a fixed amount as is; never more
     * than the base, so no line or bill goes below 0.
     *
     * @param  array<string,mixed>  $rule
     */
    public static function discountOn(array $rule, int $base): int
    {
        if ($base <= 0) {
            return 0;
        }
        if (isset($rule['percent_bp'])) {
            $raw = intdiv($base * (int) $rule['percent_bp'] + 5000, 10000);
            if (isset($rule['max_minor'])) {
                $raw = min($raw, (int) $rule['max_minor']);
            }
        } else {
            $raw = (int) ($rule['amount_minor'] ?? 0);
        }

        return max(0, min($raw, $base));
    }

    /** @return array{lines: array<string,array<string,mixed>>, order?: array<string,mixed>} */
    private function discountMeta(Order $order): array
    {
        $meta = $order->pos_meta['table_discounts'] ?? [];

        return ['lines' => (array) ($meta['lines'] ?? [])] + (isset($meta['order']) ? ['order' => $meta['order']] : []);
    }

    /**
     * Kept even when emptied: its presence is what lets refreshOrderTotals
     * write a cleared discount's line totals back to gross.
     */
    private function saveDiscountMeta(Order $order, array $meta): void
    {
        // JSON objects, not lists: item ids are the keys.
        $meta['lines'] = (object) $meta['lines'];
        $order->forceFill(['pos_meta' => array_merge($order->pos_meta ?? [], ['table_discounts' => $meta])])->save();
        $order->refresh();
    }

    /** @param array<string,mixed>|null $rule @return array<string,mixed>|null the wire shape */
    private function presentDiscount(?array $rule, int $applied): ?array
    {
        if ($rule === null) {
            return null;
        }

        return [
            'percent_bp' => $rule['percent_bp'] ?? null,
            'amount_minor' => $rule['amount_minor'] ?? null,
            'max_minor' => $rule['max_minor'] ?? null,
            'reason' => $rule['reason'] ?? null,
            'name' => $rule['name'] ?? null,
            'discount_id' => $rule['discount_id'] ?? null,
            'reason_id' => $rule['reason_id'] ?? null,
            'approved_by_user_id' => $rule['approved_by_user_id'] ?? null,
            'by_user_id' => $rule['by_user_id'] ?? null,
            'applied_minor' => $applied,
        ];
    }

    /**
     * Only an unsent (draft) line can be edited from the handheld; a sent line
     * is the till's and the kitchen's (voids are not offered here).
     *
     * @param  list<array<string,mixed>>  $lines
     */
    private function draftIndex(array $lines, string $key): int
    {
        foreach ($lines as $i => $line) {
            if ($line['key'] === $key) {
                return $i;
            }
        }

        throw new WaiterWireException(
            str_starts_with($key, 's') ? 'REFUSED' : 'NOT_FOUND',
            str_starts_with($key, 's') ? 422 : 404,
            str_starts_with($key, 's') ? ['reason' => 'line_sent'] : [],
        );
    }

    /** @param list<array<string,mixed>> $lines */
    private function persistDraft(TableCheckDraft $draft, TableVisit $visit, Restaurant $restaurant, array $lines, ?int $guests): void
    {
        $draft->forceFill([
            'restaurant_id' => $restaurant->id,
            'table_visit_id' => $visit->id,
            'lines' => array_values($lines),
            'guests' => $guests,
        ])->save();
    }

    /** Price the draft now, so an option the menu no longer allows refuses the whole batch. @param list<array<string,mixed>> $lines */
    private function priceOrRefuse(Restaurant $restaurant, DiningTable $table, TableVisit $visit, array $lines): void
    {
        $this->priced($restaurant, $table, $this->currentOrder($visit), $lines);
    }

    // ----------------------------------------------------------------- send

    /** @param list<array<string,mixed>> $lines */
    private function sendRound(Restaurant $restaurant, User $user, DiningTable $table, TableVisit $visit, array $lines): Order
    {
        if ($lines === []) {
            throw new WaiterWireException('REFUSED', 422, ['reason' => 'nothing_to_send']);
        }

        $exp = 10 ** $restaurant->currency->exponent();
        $order = $this->currentOrder($visit, lock: true);
        $priced = $this->priced($restaurant, $table, $order, $lines);
        $sentCount = $this->sentEngineLines($order)['count'];

        $newLines = array_slice($priced['lines'], $sentCount);
        $totals = $priced['totals'];

        if ($order === null) {
            $order = new Order([
                'status' => OrderStatus::NEW->value,
                'items' => [],
                'total' => 0,
                'currency' => $restaurant->currency->value,
                'order_type' => 'dine_in',
                'source' => 'waiter',
                'branch_id' => $table->branch_id,
                'dining_area_id' => $table->dining_area_id,
                'table_id' => $table->id,
                'table_visit_id' => $visit->id,
            ]);
            $order->restaurant_id = $restaurant->id;
            // dashboard-pos-orders: who sent the first round, kept apart from
            // acting_user_id, which settlement at the till overwrites. Never
            // written again on later rounds or at settlement.
            $order->forceFill([
                'acting_user_id' => $user->id,
                'waiter_user_id' => $user->id,
                'pos_waiter_shift_id' => $this->waiterShifts->open($restaurant, $user)?->id,
            ]);
        }

        $order->forceFill([
            'items' => array_merge($order->items ?? [], array_map(fn ($l) => [
                'name' => $l['name'],
                'name_ar' => $l['name_ar'],
                'name_en' => $l['name_en'],
                'qty' => $l['quantity'],
                'options' => $l['options'],
                'note' => $l['note'],
                'line_total' => $l['line_total_minor'] / $exp,
            ], $newLines)),
            'total' => min($totals['total_minor'] / $exp, 99999999.99),
            'subtotal_minor' => $totals['subtotal_minor'],
            'discount_minor' => $totals['discount_minor'],
            'tax_minor' => $totals['tax_minor'],
            'charges_minor' => $totals['charges_minor'],
            'total_minor' => $totals['total_minor'],
        ])->save();

        $round = new OrderRound([
            'order_id' => $order->id,
            'sequence' => (int) OrderRound::withoutGlobalScopes()->where('order_id', $order->id)->max('sequence') + 1,
            'total' => array_sum(array_column($newLines, 'line_total_minor')) / $exp,
            'submitted_at' => now(),
        ]);
        $round->restaurant_id = $restaurant->id;
        $round->save();

        $moved = [];
        $sentDraft = array_values($lines);
        foreach (array_values($newLines) as $k => $line) {
            $item = new OrderItem([
                'order_id' => $order->id,
                'order_round_id' => $round->id,
                'name' => $line['name'],
                'name_ar' => $line['name_ar'],
                'name_en' => $line['name_en'],
                'quantity' => $line['quantity'],
                'options' => $line['options'],
                // XORD-131: frozen beside `options`, as name_ar is beside name.
                'options_ar' => $line['options_ar'] ?? null,
                'note' => $line['note'],
                'unit_price' => $line['unit_price_minor'] / $exp,
                'line_total' => $line['line_total_minor'] / $exp,
            ]);
            $item->restaurant_id = $restaurant->id;
            $item->forceFill([
                'menu_item_id' => $line['menu_item_id'],
                'unit_price_minor' => $line['unit_price_minor'],
                'line_total_minor' => $line['line_total_minor'],
                'price_source' => $line['price_source'],
            ])->save();

            // A discounted draft line keeps its discount once sent: the rule
            // moves from the draft to the order, under the line's new key.
            if (isset($sentDraft[$k]['discount'])) {
                $moved[(string) $item->id] = $sentDraft[$k]['discount'];
            }
        }

        if ($moved !== []) {
            $meta = $this->discountMeta($order);
            $meta['lines'] = $meta['lines'] + $moved;
            $this->saveDiscountMeta($order, $meta);
        }

        return $order;
    }

    private function notifyKitchen(Restaurant $restaurant, Order $order): void
    {
        $lang = $restaurant->default_language->value;
        $title = __('xorder.messages.push_new_order_title', [], $lang);
        $body = __('xorder.messages.push_new_order_body', [
            'code' => $order->code(),
            'total' => $order->total,
            'currency' => $order->currency,
        ], $lang);

        // Best-effort and after the response, exactly as the QR order does.
        app()->terminating(function () use ($restaurant, $order, $title, $body) {
            try {
                app(NotificationService::class)->toRestaurant(
                    // `source` (additive) lets the bell open the POS orders page,
                    // where waiter orders are listed (dashboard-pos-orders).
                    $restaurant->id, 'order.created', $title, $body, ['order_id' => (string) $order->id, 'source' => 'waiter'], '/admin/pos-orders',
                );
            } catch (\Throwable $e) {
                report($e);
            }
        });
    }

    // ---------------------------------------------------------- the check

    private function openVisit(DiningTable $table): ?TableVisit
    {
        $visit = TableVisit::query()
            ->where('table_id', $table->id)
            ->where('status', TableVisitStatus::OPEN->value)
            ->latest('id')
            ->first();

        // The same time-to-live TableVisitService applies when a scan or an op
        // arrives: an old visit is as good as closed.
        if ($visit !== null && $this->visits->isStale($visit)) {
            return null;
        }

        return $visit;
    }

    /**
     * Price the open order from its own rounds and store the result; returns
     * the total in minor units. Call inside the settling transaction, with the
     * order locked.
     *
     * XORD-073: a diner's QR round is added to the order without touching its
     * money fields, so the stored `total_minor` can be older than the bill the
     * check shows. Whoever takes money for the table prices it here, the same
     * way the check is priced, instead of trusting what was stored.
     */
    public function refreshOrderTotals(Restaurant $restaurant, DiningTable $table, Order $order): int
    {
        $order->load('rounds.items');
        $priced = $this->priced($restaurant, $table, $order, []);
        $totals = $priced['totals'];
        $exp = 10 ** $restaurant->currency->exponent();

        // Table-check discounts: each sent line stores what it comes to after
        // its discount, as a counter sale's line does (refunds and the sales
        // report read it). Only on an order a discount ever touched, so every
        // other bill's rows stay exactly as they were stored.
        if (array_key_exists('table_discounts', $order->pos_meta ?? [])) {
            $this->storeNetLines($order, $priced['lines'], $exp);
        }

        $order->forceFill([
            'total' => min($totals['total_minor'] / $exp, 99999999.99),
            'subtotal_minor' => $totals['subtotal_minor'],
            'discount_minor' => $totals['discount_minor'],
            'tax_minor' => $totals['tax_minor'],
            'charges_minor' => $totals['charges_minor'],
            'total_minor' => $totals['total_minor'],
        ])->save();

        return (int) $totals['total_minor'];
    }

    /**
     * The open order priced with every table-check discount removed: what a
     * free bill gave away (value_given_minor), as PosOrderService prices a
     * counter sale's. Nothing is written.
     */
    public function undiscountedTotal(Restaurant $restaurant, DiningTable $table, Order $order): int
    {
        $order->load('rounds.items');

        return (int) $this->priced($restaurant, $table, $order, [], withDiscounts: false)['totals']['total_minor'];
    }

    /**
     * Write each sent line's priced total to its order_items row, and to the
     * legacy `items` projection entry at the same position when the two still
     * line up one-to-one by name (they are appended round by round); a
     * projection that does not line up is left alone rather than guessed at.
     *
     * @param  list<array<string,mixed>>  $pricedLines  sent lines first, in sentEngineLines order
     */
    private function storeNetLines(Order $order, array $pricedLines, int $exp): void
    {
        $rows = $this->sentEngineLines($order)['rows'];
        foreach ($rows as $i => $row) {
            $net = (int) $pricedLines[$i]['line_total_minor'];
            if ((int) $row['item']->line_total_minor !== $net) {
                $row['item']->forceFill(['line_total_minor' => $net, 'line_total' => $net / $exp])->save();
            }
        }

        $items = array_values($order->items ?? []);
        if (count($items) !== count($rows)) {
            return;
        }
        foreach ($rows as $i => $row) {
            if (($items[$i]['name'] ?? null) !== $row['item']->name) {
                return;
            }
        }
        foreach ($rows as $i => $row) {
            $items[$i]['line_total'] = (int) $pricedLines[$i]['line_total_minor'] / $exp;
        }
        $order->forceFill(['items' => $items]);
    }

    /**
     * XORD-083: what a diner's QR round adds to this table's bill, priced
     * exactly as the till's check will price it — the branch's tax rules and
     * charges through {@see PosPricingEngine}, with each line frozen at the
     * menu price {@see DinerOrderPricing} gives it (the price the round is
     * stored at). Returned as the difference between the bill with and
     * without the round, so a per-bill fixed charge or a rounding step is
     * counted once, on the round that brings it, and the rounds add up to the
     * bill. Nothing is written.
     *
     * @param  list<array<string,mixed>>  $dinerItems  rows from DinerOrderPricing::price()
     * @return array<string,int> subtotal, discount, service, tax, tax_included and total, minor units
     */
    public function quoteRound(Restaurant $restaurant, DiningTable $table, ?TableVisit $visit, array $dinerItems): array
    {
        $order = $this->currentOrder($visit);
        $sent = [];
        foreach ($this->sentEngineLines($order)['rows'] as $row) {
            $sent[] = $this->frozenLine($row['item']->menu_item_id, (int) $row['item']->quantity,
                $row['item']->unit_price_minor ?? (int) round((float) $row['item']->unit_price * 10 ** $restaurant->currency->exponent()),
                (string) $row['item']->name, $row['item']->note);
        }
        $round = array_map(fn (array $line) => $this->frozenLine(
            $line['menu_item_id'] ?? null, (int) $line['qty'],
            // As PublicOrderController::recordRound stores it: in the currency's own minor units (XORD-199).
            (int) round((float) $line['unit_price'] * 10 ** $restaurant->currency->exponent()), (string) $line['name'], $line['note'] ?? null,
        ), $dinerItems);

        $branch = Branch::query()->findOrFail($table->branch_id);
        $empty = ['subtotal_minor' => 0, 'discount_minor' => 0, 'tax_minor' => 0, 'charges_minor' => 0, 'total_minor' => 0];
        $before = $sent === [] ? $empty : $this->pricing->price($branch, 'dine_in', $sent, 0, $restaurant->currency)['totals'];
        $after = $this->pricing->price($branch, 'dine_in', array_merge($sent, $round), 0, $restaurant->currency)['totals'];

        $d = fn (string $k) => (int) $after[$k] - (int) $before[$k];
        // tax_minor carries inclusive tax too, which is inside the prices and
        // does not add to the total; said apart so the diner is not told it is added.
        $added = $d('total_minor') - ($d('subtotal_minor') - $d('discount_minor')) - $d('charges_minor');

        return [
            'subtotal_minor' => $d('subtotal_minor'),
            'discount_minor' => $d('discount_minor'),
            'service_minor' => $d('charges_minor'),
            'tax_minor' => $d('tax_minor'),
            'tax_included_minor' => $d('tax_minor') - $added,
            'total_minor' => $d('total_minor'),
        ];
    }

    /** @return array<string,mixed> an engine line frozen at a known unit price, as a sent round is */
    private function frozenLine(?int $menuItemId, int $qty, int $unitMinor, string $name, ?string $note): array
    {
        return [
            'menu_item_id' => $menuItemId,
            'quantity' => $qty,
            'unit_price_minor' => $unitMinor,
            'name_snapshot' => $name,
            'price_override' => ['unit_price_minor' => $unitMinor],
            'note' => $note,
        ];
    }

    /**
     * POS-BE-038: the open order's diner rounds that still need a staff check.
     *
     * @return list<array{round: int, reasons: list<string>, placed_at: ?string}>
     */
    private function roundsToCheck(?Order $order): array
    {
        return array_values(($order?->rounds ?? collect())
            ->filter(fn (OrderRound $r) => $r->needsCheck())
            ->sortBy('sequence')
            ->map(fn (OrderRound $r) => [
                'round' => (int) $r->sequence,
                'reasons' => array_values($r->review_reasons),
                'placed_at' => $r->submitted_at?->toIso8601String(),
            ])
            ->all());
    }

    /**
     * POS-BE-038: a staff member confirms a flagged diner round really came from
     * the table. Records who and when; idempotent (an already-cleared or
     * never-flagged round is left as it is). Not a change to the bill, so
     * `check_version` does not move — a till with queued edits is not told
     * CHECK_CHANGED for it. A round that is not on this table's open bill → 404.
     *
     * @return array<string,mixed> the fresh check
     */
    public function markRoundChecked(Restaurant $restaurant, DiningTable $table, int $sequence, User $user, ?int $terminalId = null): array
    {
        // The same gate as an edit: a waiter (or cashier) who may not ring
        // up orders may not vouch for one either.
        if (! $user->holdsTenantCapability(TenantCapability::POS_OPERATE)) {
            throw new WaiterWireException('NOT_PERMITTED', 403, ['reason' => 'pos_operate']);
        }

        $visit = $this->openVisit($table);

        DB::transaction(function () use ($visit, $sequence, $user, $terminalId) {
            $order = $this->currentOrder($visit);
            $round = $order === null ? null : OrderRound::query()
                ->where('order_id', $order->id)
                ->where('sequence', $sequence)
                ->lockForUpdate()
                ->first();

            if ($round === null) {
                throw new WaiterWireException('NOT_FOUND', 404);
            }

            if ($round->needsCheck()) {
                $round->forceFill([
                    'checked_at' => now(),
                    'checked_by_user_id' => $user->id,
                    'checked_by_terminal_id' => $terminalId,
                ])->save();
            }
        });

        return $this->build($restaurant, $table, $visit);
    }

    private function currentOrder(?TableVisit $visit, bool $lock = false): ?Order
    {
        if ($visit === null) {
            return null;
        }

        $q = Order::query()
            ->where('table_visit_id', $visit->id)
            ->where('status', OrderStatus::NEW->value)
            ->with('rounds.items')
            ->orderBy('id');

        return ($lock ? $q->lockForUpdate() : $q)->first();
    }

    /** @return array<string,mixed> */
    private function build(Restaurant $restaurant, DiningTable $table, ?TableVisit $visit): array
    {
        $exp = 10 ** $restaurant->currency->exponent();
        $order = $this->currentOrder($visit);
        $draft = $visit === null ? null : TableCheckDraft::query()->where('table_visit_id', $visit->id)->first();
        $draftLines = $draft?->lines ?? [];

        $out = [];
        $totals = ['subtotal_minor' => 0, 'discount_minor' => 0, 'tax_minor' => 0, 'charges_minor' => 0, 'total_minor' => 0];
        $priced = [];

        if ($order !== null || $draftLines !== []) {
            $priced = $this->priced($restaurant, $table, $order, $draftLines);
            $totals = $priced['totals'];
            $sent = $this->sentEngineLines($order);

            foreach ($sent['rows'] as $i => $row) {
                $out[] = [
                    'key' => 's'.$row['item']->id,
                    'product_id' => $row['item']->menu_item_id === null ? null : (int) $row['item']->menu_item_id,
                    'name' => ['en' => (string) ($row['item']->name_en ?: $row['item']->name), 'ar' => $row['item']->name_ar],
                    'qty' => (int) $row['item']->quantity,
                    'total_minor' => $priced['lines'][$i]['line_total_minor'],
                    // POS-BE-034: what one unit cost with its options, frozen at send.
                    'unit_price_minor' => $priced['lines'][$i]['unit_price_minor'],
                    'modifiers' => $this->modifiers((array) ($row['item']->options ?? []), (array) ($row['item']->options_ar ?? [])),
                    'stage' => 'sent',
                    'round' => $row['round'],
                ] + ($row['item']->note ? ['note' => $row['item']->note] : [])
                  // Additive (2026-12-14): only on a discounted line.
                  + (($priced['rules'][$i] ?? null) !== null
                      ? ['discount' => $this->presentDiscount($priced['rules'][$i], (int) $priced['lines'][$i]['discount_minor'])] : []);
            }

            foreach ($draftLines as $j => $line) {
                $p = $priced['lines'][$sent['count'] + $j];
                $out[] = [
                    'key' => $line['key'],
                    // XORD-149: a custom line has no product, and says what it is.
                    'product_id' => isset($line['custom']) ? null : (int) $line['menu_item_id'],
                    'name' => ['en' => (string) ($p['name_en'] ?: $p['name']), 'ar' => $p['name_ar']],
                    'qty' => $line['qty'],
                    'total_minor' => $p['line_total_minor'],
                    'unit_price_minor' => $p['unit_price_minor'],
                    // Draft lines keep the picked option ids (sent lines store names only).
                    'modifier_ids' => array_values(array_map('intval', $line['option_ids'] ?? [])),
                    'modifiers' => $this->modifiers($p['options'], $p['options_ar'] ?? []),
                    'stage' => 'draft',
                ] + (isset($line['custom']) ? ['custom' => $line['custom']] : [])
                  + ($line['note'] ? ['note' => $line['note']] : [])
                  + (($priced['rules'][$sent['count'] + $j] ?? null) !== null
                      ? ['discount' => $this->presentDiscount($priced['rules'][$sent['count'] + $j], (int) $p['discount_minor'])] : []);
            }
        }

        return [
            'table_id' => $table->id,
            'table_label' => (string) $table->label,
            'currency' => ['code' => $restaurant->currency->value, 'exponent' => $restaurant->currency->exponent()],
            // Additive (2026-11-29): which visit this check is, so a client that
            // queued edits can tell "changed" from "closed and seated again".
            'visit_id' => $visit?->id,
            'version' => (int) ($visit?->check_version ?? 0),
            'lines' => $out,
            'subtotal_minor' => $totals['subtotal_minor'],
            'service_minor' => $totals['charges_minor'],
            'tax_minor' => $totals['tax_minor'],
            'discount_minor' => $totals['discount_minor'],
            'total_minor' => $totals['total_minor'],
            'rounds_sent' => (int) ($order?->rounds->max('sequence') ?? 0),
        ] + ($draft?->guests !== null ? ['guests' => $draft->guests] : [])
          // POS-BE-038 (additive): diner QR rounds flagged "needs a check" and
          // not yet cleared, only when there are any.
          + (($toCheck = $this->roundsToCheck($order)) !== [] ? ['rounds_to_check' => $toCheck] : [])
          // Additive (2026-12-14): the bill's discount, only when one is set.
          + (($priced['order_rule'] ?? null) !== null
              ? ['order_discount' => $this->presentDiscount($priced['order_rule'], (int) $priced['order_discount_minor'])] : []);
    }

    /**
     * XORD-131: each modifier in both languages, as line names are. `ar` is
     * left out where none is known (a line sent before it was frozen), which
     * the handheld reads as "show the English".
     *
     * @param  list<string>  $en
     * @param  list<string>  $ar  the same options in Arabic, index for index
     * @return list<array{en: string, ar?: string}>
     */
    private function modifiers(array $en, array $ar): array
    {
        $out = [];
        foreach (array_values($en) as $i => $name) {
            $arName = $ar[$i] ?? null;
            $out[] = ['en' => (string) $name] + (is_string($arName) && $arName !== '' ? ['ar' => $arName] : []);
        }

        return $out;
    }

    /**
     * Sent lines first (frozen at the price they were sent at), then the draft
     * priced from the menu. A draft line never carries a price of its own.
     *
     * @param  list<array<string,mixed>>  $draftLines
     * @return array{lines: list<array<string,mixed>>, totals: array<string,int>}
     */
    private function priced(Restaurant $restaurant, DiningTable $table, ?Order $order, array $draftLines, bool $withDiscounts = true): array
    {
        $exp = 10 ** $restaurant->currency->exponent();
        $branch = Branch::query()->findOrFail($table->branch_id);
        $meta = $withDiscounts ? ($order?->pos_meta['table_discounts'] ?? []) : [];

        $engine = [];
        $rules = [];
        foreach ($this->sentEngineLines($order)['rows'] as $row) {
            $item = $row['item'];
            $unit = $item->unit_price_minor ?? (int) round((float) $item->unit_price * $exp);
            $engine[] = [
                'menu_item_id' => $item->menu_item_id,
                'quantity' => (int) $item->quantity,
                'unit_price_minor' => $unit,
                'name_snapshot' => $item->name,
                'price_override' => ['unit_price_minor' => $unit],
                'note' => $item->note,
            ];
            $rules[] = $meta['lines'][(string) $item->id] ?? null;
        }

        foreach ($draftLines as $line) {
            if (isset($line['custom'])) {
                // XORD-149: priced as typed, as a counter sale's custom line.
                $engine[] = [
                    'menu_item_id' => null,
                    'quantity' => $line['qty'],
                    'unit_price_minor' => (int) $line['custom']['unit_price_minor'],
                    'name_snapshot' => (string) $line['custom']['name'],
                    'price_override' => ['unit_price_minor' => (int) $line['custom']['unit_price_minor']],
                    'note' => $line['note'] ?? null,
                    'client_line_id' => $line['key'],
                ];
                $rules[] = $withDiscounts ? ($line['discount'] ?? null) : null;

                continue;
            }
            $engine[] = [
                'menu_item_id' => $line['menu_item_id'],
                'quantity' => $line['qty'],
                'option_ids' => $line['option_ids'],
                'note' => $line['note'] ?? null,
                'client_line_id' => $line['key'],
            ];
            $rules[] = $withDiscounts ? ($line['discount'] ?? null) : null;
        }

        if ($engine === []) {
            return ['lines' => [], 'totals' => ['subtotal_minor' => 0, 'discount_minor' => 0, 'tax_minor' => 0, 'charges_minor' => 0, 'total_minor' => 0]];
        }

        $priced = $this->pricing->price($branch, 'dine_in', $engine, 0, $restaurant->currency);

        // Table-check discounts: no rule, one pass, exactly as before. With a
        // rule, its amount is worked out on what the line or bill is now (a
        // draft line's price is known only once the menu priced it) and the
        // same engine prices again with `discount.amount_minor` per line and
        // the bill's amount, as a counter sale's are passed.
        $orderRule = $meta['order'] ?? null;
        if ($orderRule === null && array_filter($rules) === []) {
            return $priced;
        }

        $lineBase = 0;
        foreach ($priced['lines'] as $i => $p) {
            $gross = (int) $p['unit_price_minor'] * (int) $p['quantity'];
            $amount = $rules[$i] !== null ? self::discountOn($rules[$i], $gross) : 0;
            if ($amount > 0) {
                $engine[$i]['discount'] = ['amount_minor' => $amount];
            }
            $lineBase += $gross - $amount;
        }
        $orderAmount = $orderRule !== null ? self::discountOn($orderRule, $lineBase) : 0;

        $priced = $this->pricing->price($branch, 'dine_in', $engine, $orderAmount, $restaurant->currency);
        $priced['rules'] = $rules;
        $priced['order_rule'] = $orderRule;
        $priced['order_discount_minor'] = $orderAmount;

        return $priced;
    }

    /** @return array{count: int, rows: list<array{item: OrderItem, round: int}>} */
    private function sentEngineLines(?Order $order): array
    {
        $rows = [];

        foreach ($order?->rounds->sortBy('sequence') ?? [] as $round) {
            foreach ($round->items->sortBy('id') as $item) {
                $rows[] = ['item' => $item, 'round' => (int) $round->sequence];
            }
        }

        return ['count' => count($rows), 'rows' => $rows];
    }
}
