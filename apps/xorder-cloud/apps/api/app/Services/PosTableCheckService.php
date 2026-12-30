<?php

namespace App\Services;

use App\Enums\OrderStatus;
use App\Enums\TableVisitStatus;
use App\Enums\TenantCapability;
use App\Enums\UserStatus;
use App\Exceptions\PosApiException;
use App\Exceptions\WaiterWireException;
use App\Models\Branch;
use App\Models\DiningTable;
use App\Models\Order;
use App\Models\OrderPayment;
use App\Models\PosShift;
use App\Models\PosTerminal;
use App\Models\TableCheckDraft;
use App\Models\TableVisit;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;

/**
 * POS-BE-034 — the till's door onto the same table checks the waiter works.
 *
 * One engine: {@see WaiterCheckService} prices, versions and sends rounds; this
 * class adds what is the till's own — the device credential, the branch fence,
 * the open-shift rule, per-op idempotency and settle (payment closes the visit
 * in one transaction). Prices never come from the till.
 */
class PosTableCheckService
{
    public function __construct(
        private readonly WaiterCheckService $checks,
        private readonly TableVisitService $visits,
        private readonly InvoiceSequenceService $invoices,
        private readonly PosBootstrapService $bootstrap,
        private readonly PosFreeBillService $freeBills,
    ) {}

    public function floor(PosTerminal $terminal): array
    {
        $restaurant = $terminal->restaurant;

        // A plan without tables has no floor. An empty one, not a 403 like the
        // other table calls: a till reads this on a timer and treats any answer
        // but 200 or 304 as the floor being down (XORD-200).
        if (! $restaurant->hasFeature('table_management')) {
            return [
                'currency' => ['code' => $restaurant->currency->value, 'exponent' => $restaurant->currency->exponent()],
                'tables' => [],
                'floor_version' => md5(json_encode([])),
            ];
        }

        $floor = $this->checks->floor($restaurant, (int) $terminal->branch_id);

        // XORD-128 (additive): when the table's open visit began, for the
        // till's table timers. Follows `visit_id` (absent when there is none)
        // and is an absolute instant, so the version below only moves when
        // the floor does, never because time passed.
        $seated = TableVisit::query()
            ->whereIn('id', array_values(array_filter(array_column($floor['tables'], 'visit_id'))))
            ->pluck('opened_at', 'id');
        $floor['tables'] = array_map(function (array $t) use ($seated) {
            $at = isset($t['visit_id']) ? $seated->get($t['visit_id']) : null;

            return $at === null ? $t : $t + ['seated_at' => Carbon::parse($at)->toIso8601String()];
        }, $floor['tables']);

        $floor['floor_version'] = md5(json_encode($floor['tables']));

        return $floor;
    }

    public function check(PosTerminal $terminal, int $tableId): array
    {
        return $this->checks->check($terminal->restaurant, $this->table($terminal, $tableId));
    }

    /** POS-BE-038: the named cashier (`pos.operate`) clears a flagged diner round. */
    public function markRoundChecked(PosTerminal $terminal, int $tableId, int $round, int $actingUserId): array
    {
        $table = $this->table($terminal, $tableId);
        // On the clock, as every other change to a table is (XORD-201).
        $this->requireShift($terminal);
        $actor = $this->actor($terminal, $actingUserId);

        return $this->checks->markRoundChecked($terminal->restaurant, $table, $round, $actor, $terminal->id);
    }

    /**
     * @param  list<array<string,mixed>>  $ops  each carries client_op_id
     * @return array{check: array<string,mixed>, results: list<array<string,string>>}
     */
    public function ops(PosTerminal $terminal, int $tableId, ?int $baseVersion, int $actingUserId, array $ops, ?int $visitId = null): array
    {
        $table = $this->table($terminal, $tableId);
        $this->requireShift($terminal);
        $actor = $this->actor($terminal, $actingUserId);

        $ids = array_column($ops, 'client_op_id');
        $seen = $this->opsSeen($terminal, $ids, $table->id);

        $fresh = array_values(array_filter($ops, fn ($o) => ! $seen->has($o['client_op_id'])));
        $results = array_map(fn ($o) => ['client_op_id' => $o['client_op_id'], 'result' => $seen->has($o['client_op_id']) ? 'duplicate' : 'applied'], $ops);

        if ($fresh === []) {
            return ['check' => $this->checks->check($terminal->restaurant, $table), 'results' => $results];
        }

        // The batch and its keys commit together (review 2026-11-29): logged
        // after the batch, a crash in between, or a retry racing the first
        // try, would apply the batch twice, a second round to the kitchen
        // included. A key that lands meanwhile makes this one the replay.
        try {
            $check = DB::transaction(function () use ($terminal, $actor, $table, $baseVersion, $fresh, $visitId) {
                $check = $this->checks->apply(
                    $terminal->restaurant, $actor, $table, $baseVersion,
                    array_map(fn ($o) => collect($o)->except('client_op_id')->all(), $fresh),
                    $visitId,
                    tillDiscounts: true,
                );

                DB::table('pos_table_ops')->insert(array_map(fn ($o) => [
                    'restaurant_id' => $terminal->restaurant_id,
                    'client_op_id' => $o['client_op_id'],
                    'table_id' => $table->id,
                    'applied_at' => now(),
                ], $fresh));

                return $check;
            });
        } catch (UniqueConstraintViolationException $e) {
            // A key of this batch was logged meanwhile. Only when every one of
            // them now is, on this table, was the whole batch a replay; a
            // partial overlap applied nothing here and must not be answered
            // `duplicate` (XORD-081): the till retries.
            if ($this->opsSeen($terminal, $ids, $table->id)->count() !== count($ids)) {
                throw $e;
            }

            return [
                'check' => $this->checks->check($terminal->restaurant, $table),
                'results' => array_map(fn ($o) => ['client_op_id' => $o['client_op_id'], 'result' => 'duplicate'], $ops),
            ];
        }

        $this->auditDiscounts($terminal, $actor, $table, $fresh, $check);

        return ['check' => $check, 'results' => $results];
    }

    /**
     * One audit row per applied discount op (never for a duplicate): who, from
     * which till, on which line or the bill, the rule, and the bill after it.
     *
     * @param  list<array<string,mixed>>  $applied
     * @param  array<string,mixed>  $check
     */
    private function auditDiscounts(PosTerminal $terminal, User $actor, DiningTable $table, array $applied, array $check): void
    {
        foreach ($applied as $op) {
            $kind = $op['op'] ?? null;
            if ($kind !== 'line_discount' && $kind !== 'order_discount') {
                continue;
            }
            $d = is_array($op['discount'] ?? null) ? $op['discount'] : null;

            AuditLogger::record($d === null ? 'pos_table.discount_cleared' : 'pos_table.discount_set', [
                'restaurant_id' => $terminal->restaurant_id,
                'actor' => $actor,
                'auditable' => $table,
                'description' => sprintf('Table %s %s discount %s from POS', $table->label,
                    $kind === 'order_discount' ? 'bill' : 'line', $d === null ? 'cleared' : 'set'),
                'properties' => [
                    'table_id' => $table->id,
                    'visit_id' => $check['visit_id'] ?? null,
                    'scope' => $kind === 'order_discount' ? 'order' : 'line',
                    'line' => $kind === 'line_discount' ? (string) ($op['line'] ?? '') : null,
                    'percent_bp' => isset($d['percent_bp']) ? (int) $d['percent_bp'] : null,
                    'amount_minor' => isset($d['amount_minor']) ? (int) $d['amount_minor'] : null,
                    'max_minor' => isset($d['max_minor']) ? (int) $d['max_minor'] : null,
                    'reason' => $d['reason'] ?? null,
                    'check_discount_minor' => $check['discount_minor'] ?? null,
                    'check_total_minor' => $check['total_minor'] ?? null,
                    'terminal' => $terminal->terminal_id,
                    'client_op_id' => $op['client_op_id'],
                ],
            ]);
        }
    }

    /**
     * Pay the table's sent check in full and close the visit, atomically.
     *
     * @param  array<string,mixed>  $data
     * @return array{order: Order, replay: bool}
     */
    public function settle(PosTerminal $terminal, int $tableId, array $data): array
    {
        $table = $this->table($terminal, $tableId);

        $existing = $this->settled($table, $data['client_transaction_id']);
        if ($existing !== null) {
            return ['order' => $existing, 'replay' => true];
        }

        $shift = $this->requireShift($terminal);
        $actor = $this->actor($terminal, (int) $data['acting_user_id']);
        $data['payments'] ??= [];
        $this->assertTenders($data['payments']);

        // XORD-107: who approved and who received a free bill are checked
        // before the lock; whether the bill is really 0 is checked under it.
        $freeBill = ! empty($data['free_bill']) ? $data['free_bill'] : null;
        $people = $freeBill !== null ? $this->freeBills->resolve($terminal, $freeBill) : null;

        $replay = false;
        $order = DB::transaction(function () use ($terminal, $table, $data, $shift, $actor, $freeBill, $people, &$replay) {
            DiningTable::withoutGlobalScopes()->whereKey($table->id)->lockForUpdate()->firstOrFail();

            // The same settle, sent twice at once: the other request held the
            // table and has paid it. This one is its repeat, not a table
            // "settled elsewhere" (XORD-202).
            $existing = $this->settled($table, $data['client_transaction_id']);
            if ($existing !== null) {
                $replay = true;

                return $existing;
            }

            $visit = TableVisit::where('table_id', $table->id)
                ->where('status', TableVisitStatus::OPEN->value)
                ->latest('id')->lockForUpdate()->first();

            if ($visit === null) {
                throw new WaiterWireException('ALREADY_SETTLED', 409, [
                    'check' => $this->checks->check($terminal->restaurant, $table),
                ]);
            }

            if ((int) $visit->check_version !== (int) $data['check_version']) {
                throw new WaiterWireException('CHECK_CHANGED', 409, [
                    'check' => $this->checks->check($terminal->restaurant, $table),
                ]);
            }

            // XORD-119: a diner's WhatsApp order from this table is waiting for
            // staff to accept it. Settling now would close the visit without
            // it, so the table waits until it is accepted (it joins the bill)
            // or rejected. Additive reason; older tills show a generic refusal.
            $pending = Order::where('table_visit_id', $visit->id)
                ->where('status', OrderStatus::PENDING->value)->count();
            if ($pending > 0) {
                throw new WaiterWireException('REFUSED', 422, ['reason' => 'pending_orders', 'pending_orders' => $pending]);
            }

            $draft = TableCheckDraft::where('table_visit_id', $visit->id)->first();
            if (($draft?->lines ?? []) !== []) {
                throw new WaiterWireException('REFUSED', 422, ['reason' => 'unsent_lines']);
            }

            $open = Order::where('table_visit_id', $visit->id)
                ->where('status', OrderStatus::NEW->value)->orderBy('id')->lockForUpdate()->get();
            if ($open->isEmpty()) {
                throw new WaiterWireException('REFUSED', 422, ['reason' => 'nothing_to_settle']);
            }
            // The check shows, prices and takes payment for one running bill.
            // Closing the visit completes every open order on it, so a second
            // one would be completed unpaid: refused instead (XORD-081).
            if ($open->count() > 1) {
                throw new WaiterWireException('REFUSED', 422, ['reason' => 'multiple_open_orders']);
            }
            $order = $open->first();
            // A till sale linked to the visit before XORD-084 is not the
            // table's bill: settling it would re-price it and overwrite its
            // key and invoice number.
            if ($order->client_transaction_id !== null) {
                throw new WaiterWireException('REFUSED', 422, ['reason' => 'nothing_to_settle']);
            }

            // Priced now, under the lock, from the order's own rounds: a QR
            // round does not update the stored total (XORD-073).
            $total = $this->checks->refreshOrderTotals($terminal->restaurant, $table, $order);
            $freeBillMeta = null;
            if ($freeBill !== null) {
                $this->freeBills->assertTotalIsZero($total);
                // What was given away: the same rounds priced with every
                // table-check discount removed (2026-12-14), charges and
                // exclusive tax included, as a counter sale's free bill is.
                $freeBillMeta = $this->freeBills->meta(
                    $freeBill, $people['approver'], $people['staff'],
                    $this->checks->undiscountedTotal($terminal->restaurant, $table, $order),
                );
                $this->freeBills->applyCustomer($order, $freeBillMeta);
            }
            $paid = array_sum(array_map(fn ($p) => (int) $p['amount_minor'], $data['payments']));
            if ($paid !== $total) {
                throw new WaiterWireException('REFUSED', 422, ['reason' => 'payment_total', 'total_minor' => $total]);
            }

            $branch = Branch::findOrFail($order->branch_id ?? $terminal->branch_id);
            $order->forceFill([
                'channel' => 'pos',
                'client_transaction_id' => $data['client_transaction_id'],
                'invoice_number' => $this->invoices->next($branch, now(), $this->bootstrap->invoiceConfig($terminal->restaurant)),
                'pos_terminal_id' => $terminal->id,
                'pos_shift_id' => $shift->id,
                'acting_user_id' => $actor->id,
                'received_at' => now(),
                'pos_meta' => ['attribution' => 'user', 'via' => 'table_settle',
                    // The discounts the bill was settled with stay on record.
                    ...(array_key_exists('table_discounts', $order->pos_meta ?? []) ? ['table_discounts' => $order->pos_meta['table_discounts']] : []),
                    ...($freeBillMeta !== null ? ['free_bill' => $freeBillMeta] : [])],
            ])->save();

            foreach (array_values($data['payments']) as $i => $p) {
                (new OrderPayment)->forceFill([
                    'restaurant_id' => $order->restaurant_id,
                    'order_id' => $order->id,
                    'pos_shift_id' => $shift->id,
                    'pos_terminal_id' => $terminal->id,
                    'acting_user_id' => $actor->id,
                    'client_transaction_id' => $this->derivedUuid($data['client_transaction_id'], $i),
                    'tender_type_id' => $p['tender_type_id'] ?? null,
                    'amount_minor' => (int) $p['amount_minor'],
                    'currency' => $order->currency,
                    'received_server_at' => now(),
                    'payload_hash' => hash('sha256', json_encode($p)),
                ])->save();
            }

            // The order is paid in full: complete it here, then close the visit
            // (which also closes bill requests and the diner sessions).
            $order->forceFill([
                'status' => OrderStatus::COMPLETED->value,
                'completed_at' => now(),
                'completed_by' => $actor->id,
            ])->save();

            $this->visits->finish($table, $actor, TableVisitStatus::CLOSED);

            return $order;
        });

        if ($replay) {
            return ['order' => $order, 'replay' => true];
        }

        if (PosFreeBillService::isFreeBill($order->pos_meta)) {
            $this->freeBills->audit($order, $terminal, $actor, $order->pos_meta['free_bill']);
        }

        return ['order' => $order, 'replay' => false];
    }

    /**
     * Void the table: cancel its sent rounds with the reason, drop its drafts
     * and close the visit, in one transaction. Nothing is paid; the till
     * records the waste of what the kitchen already made.
     *
     * Idempotent by `client_op_id` (kept in `pos_table_ops`, as ops are): a
     * retry of a void that landed answers the table as it is now, never
     * cancels a later visit. The acting user needs `pos.void`.
     *
     * @param  array<string,mixed>  $data
     * @return array{check: array<string,mixed>, replay: bool}
     */
    public function void(PosTerminal $terminal, int $tableId, array $data): array
    {
        $table = $this->table($terminal, $tableId);

        if ($this->voidSeen($terminal, $data['client_op_id'], $table->id)) {
            return ['check' => $this->checks->check($terminal->restaurant, $table), 'replay' => true];
        }

        $shift = $this->requireShift($terminal);
        $actor = $this->actor($terminal, (int) $data['acting_user_id']);
        if (! $actor->holdsTenantCapability(TenantCapability::POS_VOID)) {
            throw new PosApiException('POS_CAPABILITY_MISSING', 403, ['capability' => TenantCapability::POS_VOID->value]);
        }

        try {
            $cancelled = DB::transaction(function () use ($terminal, $table, $data, $actor) {
                DiningTable::withoutGlobalScopes()->whereKey($table->id)->lockForUpdate()->firstOrFail();

                // Asked again under the lock: a retry that raced the first void
                // waited here and must be answered `duplicate`, not ALREADY_CLOSED.
                if ($this->voidSeen($terminal, $data['client_op_id'], $table->id)) {
                    return null;
                }

                $visit = TableVisit::where('table_id', $table->id)
                    ->where('status', TableVisitStatus::OPEN->value)
                    ->latest('id')->lockForUpdate()->first();

                // Nothing open: settled or voided elsewhere. Said, so the till
                // does not record waste for food somebody else already closed.
                if ($visit === null) {
                    throw new WaiterWireException('ALREADY_CLOSED', 409, [
                        'check' => $this->checks->check($terminal->restaurant, $table),
                    ]);
                }
                // The visit the till meant is gone and the table was seated again:
                // never void the next guests' check because the versions match.
                if (isset($data['visit_id']) && (int) $data['visit_id'] !== (int) $visit->id) {
                    throw new WaiterWireException('VISIT_CLOSED', 409, [
                        'check' => $this->checks->check($terminal->restaurant, $table),
                    ]);
                }
                if ((int) $visit->check_version !== (int) $data['base_version']) {
                    throw new WaiterWireException('CHECK_CHANGED', 409, [
                        'check' => $this->checks->check($terminal->restaurant, $table),
                    ]);
                }

                $orders = Order::where('table_visit_id', $visit->id)
                    ->where('status', OrderStatus::NEW->value)->orderBy('id')->lockForUpdate()->get();
                foreach ($orders as $order) {
                    $order->cancellation_reason = $data['reason'];
                    $order->save();
                }
                TableCheckDraft::where('table_visit_id', $visit->id)->delete();

                // Cancels the visit's NEW orders (with who and when), its bill
                // requests and diner sessions, and closes the visit.
                $this->visits->finish($table, $actor, TableVisitStatus::CANCELLED);

                DB::table('pos_table_ops')->insert([
                    'restaurant_id' => $terminal->restaurant_id,
                    'client_op_id' => $data['client_op_id'],
                    'table_id' => $table->id,
                    'applied_at' => now(),
                ]);

                return $orders;
            });
        } catch (UniqueConstraintViolationException) {
            // The same client_op_id was logged meanwhile: it is a replay.
            $cancelled = null;
        }

        if ($cancelled === null) {
            return ['check' => $this->checks->check($terminal->restaurant, $table), 'replay' => true];
        }

        // One row per void, at the table, even when only drafts were open:
        // who, from which till and shift, why, and which orders it cancelled.
        AuditLogger::record('pos_table.voided', [
            'restaurant_id' => $terminal->restaurant_id,
            'actor' => $actor,
            'auditable' => $table,
            'description' => sprintf('Table %s voided from POS', $table->label),
            'properties' => [
                'table_id' => $table->id,
                'order_ids' => $cancelled->pluck('id')->all(),
                'total_minor' => (int) $cancelled->sum('total_minor'),
                'reason' => $data['reason'],
                'terminal' => $terminal->terminal_id,
                'pos_shift_id' => $shift->id,
                'client_op_id' => $data['client_op_id'],
            ],
        ]);

        return ['check' => $this->checks->check($terminal->restaurant, $table), 'replay' => false];
    }

    /**
     * Seat the table's open check at another table of the same branch, as it
     * is: rounds, drafts, discounts, guests and their phones (XORD-160).
     *
     * Idempotent by `client_op_id`, logged on the table it left. The reply is
     * the check of the new table; a replay answers that table as it is now.
     *
     * @param  array<string,mixed>  $data
     * @return array{check: array<string,mixed>, replay: bool}
     */
    public function move(PosTerminal $terminal, int $tableId, array $data): array
    {
        $from = $this->table($terminal, $tableId);
        $to = $this->table($terminal, (int) $data['to_table_id']);
        // The answer to a repeat of the move that landed. Not to a key reused
        // while the party sits somewhere else than the table named now: the
        // till would be handed the bill of a table the party is not at
        // (XORD-202).
        $replay = function () use ($terminal, $to, $data) {
            $at = TableVisit::whereKey((int) $data['visit_id'])
                ->where('status', TableVisitStatus::OPEN->value)->value('table_id');
            if ($at !== null && (int) $at !== (int) $to->id) {
                throw new PosApiException('VALIDATION_FAILED', 422, ['errors' => ['client_op_id' => ['The party is not at that table.']]]);
            }

            return ['check' => $this->checks->check($terminal->restaurant, $to), 'replay' => true];
        };

        if ($this->voidSeen($terminal, $data['client_op_id'], $from->id)) {
            return $replay();
        }

        $this->requireShift($terminal);
        $actor = $this->actor($terminal, (int) $data['acting_user_id']);

        try {
            $visit = DB::transaction(function () use ($terminal, $from, $to, $data, $actor) {
                // Both tables, always in id order: two tills swapping parties
                // must not each hold the table the other one needs. NO KEY
                // UPDATE still shuts out settle, void, scans and other moves,
                // but not the foreign key check of an order or op being
                // inserted at either table, which already holds the visit this
                // waits for: with FOR UPDATE those two would deadlock.
                DiningTable::whereKey([$from->id, $to->id])->orderBy('id')->lock('for no key update')->get();

                if ($this->voidSeen($terminal, $data['client_op_id'], $from->id)) {
                    return null;
                }

                $visit = TableVisit::where('table_id', $from->id)
                    ->where('status', TableVisitStatus::OPEN->value)
                    ->latest('id')->lockForUpdate()->first();
                $refuse = fn (string $code) => throw new WaiterWireException($code, 409, [
                    'check' => $this->checks->check($terminal->restaurant, $from),
                ]);

                if ($visit === null) {
                    $refuse('ALREADY_CLOSED');
                }
                if ((int) $data['visit_id'] !== (int) $visit->id) {
                    $refuse('VISIT_CLOSED');
                }
                if ((int) $visit->check_version !== (int) $data['base_version']) {
                    $refuse('CHECK_CHANGED');
                }
                if (! $this->visits->moveTo($visit, $to, $actor)) {
                    $refuse('TABLE_TAKEN');
                }

                DB::table('pos_table_ops')->insert([
                    'restaurant_id' => $terminal->restaurant_id,
                    'client_op_id' => $data['client_op_id'],
                    'table_id' => $from->id,
                    'applied_at' => now(),
                ]);

                return $visit;
            });
        } catch (UniqueConstraintViolationException) {
            $visit = null;
        }

        if ($visit === null) {
            return $replay();
        }

        AuditLogger::record('pos_table.moved', [
            'restaurant_id' => $terminal->restaurant_id,
            'actor' => $actor,
            'auditable' => $to,
            'description' => sprintf('Table %s moved to table %s from POS', $from->label, $to->label),
            'properties' => [
                'from_table_id' => $from->id,
                'to_table_id' => $to->id,
                'visit_id' => $visit->id,
                'terminal' => $terminal->terminal_id,
                'client_op_id' => $data['client_op_id'],
            ],
        ]);

        return ['check' => $this->checks->check($terminal->restaurant, $to), 'replay' => false];
    }

    /**
     * The order this settle key already paid, on this table. The key of
     * another table's order, or of a plain till sale, answered as success
     * would tell the till a table is paid while its visit is still open here
     * (XORD-081): refused.
     */
    private function settled(DiningTable $table, string $key): ?Order
    {
        $existing = Order::where('client_transaction_id', $key)->first();
        if ($existing === null) {
            return null;
        }
        if ((int) $existing->table_id !== (int) $table->id || ($existing->pos_meta['via'] ?? null) !== 'table_settle') {
            throw new PosApiException('VALIDATION_FAILED', 422, ['errors' => ['client_transaction_id' => ['Already used for another order.']]]);
        }

        return $existing;
    }

    /**
     * Which of these op keys are already logged, on this table. A key logged
     * for another table is not a replay here: refused, as a void's is, so an
     * op is never answered `duplicate` on a table it was not applied to.
     *
     * @param  list<string>  $ids
     * @return Collection<string,int>
     */
    private function opsSeen(PosTerminal $terminal, array $ids, int $tableId): Collection
    {
        $seen = DB::table('pos_table_ops')
            ->where('restaurant_id', $terminal->restaurant_id)
            ->whereIn('client_op_id', $ids)
            ->pluck('table_id', 'client_op_id');
        if ($seen->contains(fn ($logged) => (int) $logged !== $tableId)) {
            throw new PosApiException('VALIDATION_FAILED', 422, ['errors' => ['ops' => ['A client_op_id was already used for another table.']]]);
        }

        return $seen;
    }

    /**
     * Whether this void's key was already applied, on this table. The same key
     * logged for another table is not a replay of this void: refused, so a till
     * never forgets a table that is still open on the platform.
     */
    private function voidSeen(PosTerminal $terminal, string $clientOpId, int $tableId): bool
    {
        $logged = DB::table('pos_table_ops')
            ->where('restaurant_id', $terminal->restaurant_id)
            ->where('client_op_id', $clientOpId)
            ->value('table_id');
        if ($logged === null) {
            return false;
        }
        if ((int) $logged !== $tableId) {
            throw new PosApiException('VALIDATION_FAILED', 422, ['errors' => ['client_op_id' => ['Already used for another table.']]]);
        }

        return true;
    }

    /** A stable per-payment key derived from the settle key, so a replay never mints a new one. */
    private function derivedUuid(string $key, int $i): string
    {
        $h = substr(sha1($key.'|'.$i), 0, 32);

        return substr($h, 0, 8).'-'.substr($h, 8, 4).'-5'.substr($h, 13, 3).'-a'.substr($h, 17, 3).'-'.substr($h, 20, 12);
    }

    // ------------------------------------------------------------ guards

    /** A table of another branch or tenant is simply not there (404). */
    private function table(PosTerminal $terminal, int $tableId): DiningTable
    {
        if (! $terminal->restaurant->hasFeature('table_management')) {
            throw new PosApiException('FEATURE_NOT_ENABLED', 403);
        }

        $table = $this->checks->findTable($tableId);
        if ((int) $table->branch_id !== (int) $terminal->branch_id) {
            throw new WaiterWireException('NOT_FOUND', 404);
        }

        return $table;
    }

    private function requireShift(PosTerminal $terminal): PosShift
    {
        $shift = PosShift::where('pos_terminal_id', $terminal->id)->where('status', PosShift::STATUS_OPEN)->latest('id')->first();
        if ($shift === null) {
            throw new WaiterWireException('SHIFT_REQUIRED', 403);
        }

        return $shift;
    }

    private function actor(PosTerminal $terminal, int $userId): User
    {
        // Active users only, as on an order (PosOrderService::resolveActor):
        // a suspended manager's id must not still authorise a void (XORD-080).
        $user = User::where('restaurant_id', $terminal->restaurant_id)
            ->where('status', UserStatus::ACTIVE)
            ->find($userId);
        if ($user === null || ! $user->isTenantUser()) {
            throw new PosApiException('VALIDATION_FAILED', 422, ['errors' => ['acting_user_id' => ['Unknown user.']]]);
        }
        if (! $user->holdsTenantCapability(TenantCapability::POS_OPERATE)) {
            throw new PosApiException('POS_CAPABILITY_MISSING', 403, ['capability' => TenantCapability::POS_OPERATE->value]);
        }

        return $user;
    }

    /** @param list<array<string,mixed>> $payments */
    private function assertTenders(array $payments): void
    {
        $ids = collect($payments)->pluck('tender_type_id')->filter()->unique()->values();
        if ($ids->isNotEmpty() && TenderType::whereIn('id', $ids)->count() !== $ids->count()) {
            throw new PosApiException('VALIDATION_FAILED', 422, ['errors' => ['payments' => ['Unknown tender type.']]]);
        }
    }
}
