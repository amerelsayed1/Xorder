<?php

namespace App\Services;

use App\Enums\CurrencyEnum;
use App\Enums\OrderStatus;
use App\Enums\TenantCapability;
use App\Enums\UserStatus;
use App\Exceptions\PosApiException;
use App\Models\Branch;
use App\Models\Customer;
use App\Models\DiningTable;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\OrderPayment;
use App\Models\OrderRound;
use App\Models\PosShift;
use App\Models\PosTerminal;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * POS-BE-006/007 (+ BE-A01 / §006-P): authenticated, server-priced order
 * creation on the EXISTING order graph, idempotent to the letter of the
 * contract — five submissions of one client_transaction_id create exactly one
 * record and all five get the same 2xx body, invoice number included. Replay
 * is never 409; same key with a different money payload is the one genuine
 * client bug (422 IDEMPOTENCY_PAYLOAD_MISMATCH).
 *
 * v1 relaxations (2026-09-02 amendment, recorded in §006): acting_user_id and
 * shift_client_id are nullable — a drained offline order may predate sign-in
 * enforcement or reference a shift the platform never saw. Null actor ⇒
 * terminal-only attribution, per-user capability checks skipped (the device
 * token + feature:pos still gate); unknown shift ⇒ stored null, never a
 * rejection over bookkeeping.
 */
class PosOrderService
{
    public function __construct(
        private readonly PosPricingEngine $pricing,
        private readonly InvoiceSequenceService $invoices,
        private readonly PosBootstrapService $bootstrap,
        private readonly PosFreeBillService $freeBills,
        private readonly PosMoneyRevisions $moneyRevisions,
        private readonly PosApprovalService $approvals,
    ) {}

    /** @return array{order: Order, replay: bool} */
    public function create(PosTerminal $terminal, array $data): array
    {
        $payloadHash = $this->orderPayloadHash($data);

        // Replay first, outside the transaction: the common retry case must
        // not touch the sequence or take locks.
        $existing = Order::where('client_transaction_id', $data['client_transaction_id'])->first();

        if ($existing !== null) {
            // A table settled through POST /pos/tables/{table}/settle (POS-BE-034)
            // has no payload hash: the till reports the same sale afterwards from
            // its outbox, and that report is a replay, not a different order.
            if ($existing->payload_hash !== null && $existing->payload_hash !== $payloadHash) {
                throw new PosApiException('IDEMPOTENCY_PAYLOAD_MISMATCH', 422);
            }

            if ($existing->payload_hash === null) {
                $existing = $this->stampTableLineKeys($existing, $data['lines'] ?? []);
            }

            return ['order' => $existing, 'replay' => true];
        }

        $branch = Branch::find($data['branch_id']);

        if ($branch === null) {
            // 404, not 403 — a foreign branch id is invisible, not forbidden.
            throw new PosApiException('BRANCH_NOT_IN_TENANT', 404);
        }

        // A customer on the ticket must be this restaurant's own. After the
        // replay short-circuit (a stored order is returned as stored, never
        // re-judged) and before anything is written. A walk-in carries none.
        $customer = $this->customerInTenant($terminal, $data['customer_id'] ?? null);

        // Two vocabularies, one meaning. The onboarding wizard and the plan
        // features write `pickup`; the POS sends `takeaway`. They are the same
        // act, and a branch onboarded through the wizard must not have its
        // takeaway orders refused because two screens disagree about a word.
        // Normalised rather than migrated: production branches already hold
        // `pickup`, and rewriting live rows to fix a naming split is a bigger
        // risk than accepting both spellings forever.
        $synonyms = ['pickup' => 'takeaway', 'take_away' => 'takeaway'];
        $normalise = static fn (string $type): string => $synonyms[$type] ?? $type;

        $supported = array_map($normalise, $branch->supported_order_types ?? []);
        $requested = $normalise($data['order_type']);

        if ($supported !== [] && ! in_array($requested, $supported, true)) {
            throw new PosApiException('VALIDATION_FAILED', 422, [
                'errors' => ['order_type' => ['This branch does not support '.$data['order_type'].'.']],
            ]);
        }

        $actor = $this->resolveActor($terminal, $data['acting_user_id'] ?? null, [TenantCapability::POS_OPERATE]);
        // POS-BE-039: each discount and price change is allowed by the cashier
        // or by the supervisor named on it.
        $approvals = $this->authorizeReductions($terminal, $actor, $data);

        $shift = $this->resolveShift($terminal, $data['shift_client_id'] ?? null);
        $this->assertTenders($data['payments'] ?? []);

        $restaurant = $terminal->restaurant;
        $currency = $restaurant->currency;
        $exp = 10 ** $currency->exponent();

        // tax-change-safety: the settings the sale's shift was priced with.
        ['revision' => $moneyRevision, 'rules' => $moneyRules, 'flag' => $moneyFlag]
            = $this->moneyRevision($terminal, $data);

        $priced = $this->pricing->price(
            $branch,
            $data['order_type'],
            $data['lines'],
            (int) ($data['order_discount']['amount_minor'] ?? 0),
            $currency,
            // XORD-076: a till that predates per-item size prices is priced
            // at the library price it charged (only that exact figure).
            honourLibraryPrices: true,
            moneyRules: $moneyRules,
        );

        // **The same bar `addPayment` holds, held at the door too.** Settling a
        // bill later is refused when it exceeds the outstanding balance; an
        // order that arrives settled had no such check, so the one path that
        // could write an impossible ledger state was the one nobody guarded.
        //
        // Found on 27 Sep 2026: `BR8-2026-000007` landed as 380.00 of payment
        // against a 360.00 sale, because the till was writing cash TENDERED
        // where its own contract says a payment row records what was APPLIED
        // (`payment_status.dart`). The till is fixed; this is the half that
        // means a till with that bug cannot put the platform's ledger in a
        // state `settlementStatusFrom` has no word for.
        //
        // Against the SERVER's total, never the asserted one — a client that
        // gets the total wrong does not also get to set the bar it is measured
        // against.
        $tendered = array_sum(array_map(
            static fn ($payment) => (int) ($payment['amount_minor'] ?? 0),
            $data['payments'] ?? [],
        ));

        if ($tendered > $priced['totals']['total_minor']) {
            throw new PosApiException('VALIDATION_FAILED', 422, [
                'errors' => ['payments' => [
                    'Payments total '.$tendered.', which exceeds the order total of '
                        .$priced['totals']['total_minor'].'. A payment records what was '
                        .'applied to the bill, not what was tendered.',
                ]],
            ]);
        }

        // XORD-107: a bill closed at 0.00 names who approved it, why and who
        // received it. Only when the SERVER's total is 0; checked before
        // anything is written. Without `free_bill` a 0.00 sale is stored
        // exactly as before (NEW, UNPAID), so an older till is unchanged.
        $freeBillMeta = null;
        if (! empty($data['free_bill'])) {
            $this->freeBills->assertTotalIsZero($priced['totals']['total_minor']);
            ['approver' => $approver, 'staff' => $staff] = $this->freeBills->resolve($terminal, $data['free_bill']);
            $freeBillMeta = $this->freeBills->meta(
                $data['free_bill'], $approver, $staff,
                $this->valueGivenAway($branch, $data, $currency, $moneyRules),
            );
        }

        $asserted = $data['asserted_totals'] ?? null;
        $mismatch = $asserted !== null && array_diff_assoc(
            array_map('intval', $asserted),
            $priced['totals'],
        ) !== [];

        // Parse then NORMALISE to the app timezone: Eloquent formats a Carbon
        // in its own tz without converting, so a "+02:00" instant stored raw
        // would silently shift by two hours on read-back. The instant is what
        // is preserved; the original utc-offset is not (recorded in §006).
        $clientCreatedAt = Carbon::parse($data['created_at'])->setTimezone(config('app.timezone'));

        $order = DB::transaction(function () use ($terminal, $branch, $data, $priced, $mismatch, $asserted, $actor, $shift, $restaurant, $currency, $exp, $payloadHash, $clientCreatedAt, $customer, $freeBillMeta, $moneyRevision, $moneyFlag, $approvals) {
            $invoiceNumber = $this->invoices->next(
                $branch,
                $clientCreatedAt,
                $this->bootstrap->invoiceConfig($restaurant),
            );

            $table = null;
            if (! empty($data['table_id'])) {
                $table = DiningTable::find($data['table_id']);
                if ($table === null) {
                    throw new PosApiException('VALIDATION_FAILED', 422, [
                        'errors' => ['table_id' => ['Unknown table.']],
                    ]);
                }
            }

            $order = new Order([
                // Provisional. A sale that arrives already settled is moved to
                // COMPLETED once its payments are stored, below — the paid
                // total is not known until then.
                'status' => OrderStatus::NEW->value,
                'currency' => $currency->value,
                'order_type' => $data['order_type'],
                'note' => $data['note'] ?? null,
                'source' => 'pos',
                'branch_id' => $branch->id,
                'customer_id' => $data['customer_id'] ?? null,
                // G2: the dashboard's customer column reads these, as it does
                // for a diner's order — a snapshot of who the sale was for, as
                // the record read when it was rung up. A walk-in has none.
                'customer_name' => $customer?->name,
                'customer_phone' => $customer?->phone,
                // Legacy projection so the dashboard renders POS orders with
                // zero changes: same shape the public path stores.
                'items' => array_map(fn ($l) => [
                    'name' => $l['name'],
                    // R1: both languages carried in the legacy projection so the
                    // dashboard resolves the line name by locale without a join.
                    'name_ar' => $l['name_ar'],
                    'name_en' => $l['name_en'],
                    'qty' => $l['quantity'],
                    'options' => $l['options'],
                    'note' => $l['note'],
                    'line_total' => $l['line_total_minor'] / $exp,
                ], $priced['lines']),
                'total' => min($priced['totals']['total_minor'] / $exp, 99999999.99),
            ]);

            $order->restaurant_id = $terminal->restaurant_id;
            if ($freeBillMeta !== null) {
                $this->freeBills->applyCustomer($order, $freeBillMeta);
            }
            $visit = null;
            if ($table !== null) {
                $order->table_id = $table->id;
                $order->dining_area_id = $table->dining_area_id;

                // Dine-in against a seated table: reuse the existing visit
                // lock discipline so a QR round and a POS ticket cannot race.
                // Linked below, and only once the sale is paid in full.
                $visit = $table->visits()->where('status', 'OPEN')->lockForUpdate()->first();
            }

            $order->forceFill([
                'channel' => 'pos',
                'client_transaction_id' => $data['client_transaction_id'],
                'invoice_number' => $invoiceNumber,
                'subtotal_minor' => $priced['totals']['subtotal_minor'],
                'discount_minor' => $priced['totals']['discount_minor'],
                'tax_minor' => $priced['totals']['tax_minor'],
                'charges_minor' => $priced['totals']['charges_minor'],
                'total_minor' => $priced['totals']['total_minor'],
                'pos_terminal_id' => $terminal->id,
                'pos_shift_id' => $shift?->id,
                'money_revision' => $moneyRevision,
                'acting_user_id' => $actor?->id,
                'received_at' => now(),
                'payload_hash' => $payloadHash,
                'pos_meta' => [
                    'asserted_totals' => $asserted,
                    'totals_mismatch' => $mismatch,
                    'priced_offline' => (bool) ($data['priced_offline'] ?? false),
                    'catalog_synced_at' => $data['catalog_synced_at'] ?? null,
                    // v1 relaxation: who the money is attributed to when no
                    // cashier could be named.
                    'attribution' => $actor === null ? 'terminal' : 'user',
                    // XORD-107 (additive): present only on a free bill.
                    ...($freeBillMeta !== null ? ['free_bill' => $freeBillMeta] : []),
                    // tax-change-safety (additive): present only on a sale priced
                    // with settings superseded more than 48 hours before it arrived.
                    ...($moneyFlag !== null ? ['price_source' => $moneyFlag] : []),
                    // POS-BE-039 (additive): present only when a supervisor
                    // was named on a discount or a price change.
                    ...($approvals !== [] ? ['approvals' => $approvals] : []),
                ],
                // The client's event time, stored as sent (POS-BE-020).
                'created_at' => $clientCreatedAt,
            ])->save();

            $round = new OrderRound([
                'order_id' => $order->id,
                'sequence' => 1,
                'total' => $order->total,
                'note' => $data['note'] ?? null,
                'submitted_at' => $clientCreatedAt,
            ]);
            $round->restaurant_id = $order->restaurant_id;
            $round->save();

            foreach ($priced['lines'] as $line) {
                $item = new OrderItem([
                    'order_id' => $order->id,
                    'order_round_id' => $round->id,
                    'name' => $line['name'],
                    'name_ar' => $line['name_ar'],
                    'name_en' => $line['name_en'],
                    'quantity' => $line['quantity'],
                    'options' => $line['options'],
                    'note' => $line['note'],
                    'unit_price' => $line['unit_price_minor'] / $exp,
                    'line_total' => $line['line_total_minor'] / $exp,
                ]);
                $item->restaurant_id = $order->restaurant_id;
                $item->forceFill([
                    'menu_item_id' => $line['menu_item_id'],
                    'unit_price_minor' => $line['unit_price_minor'],
                    'line_total_minor' => $line['line_total_minor'],
                    'price_source' => $line['price_source'],
                    // POS-BE-010: the till's own key for this line, stored
                    // verbatim so a refund built offline can name it without
                    // ever having seen order_items.id.
                    'client_line_id' => $line['client_line_id'],
                ])->save();
            }

            foreach ($data['payments'] ?? [] as $payment) {
                $this->storePayment($order, $terminal, $shift, $actor, $payment, $currency->value);
            }

            $this->completeIfSettled($order);

            // XORD-084: every table-check path reads the visit's NEW order as
            // its one running bill. A till sale left open (unpaid, or paid
            // below the server's price) is not that bill, so it keeps its
            // table but never joins the visit; staff settle or clear it as a
            // till sale. A sale paid in full is linked, as before.
            if ($visit !== null && $order->status === OrderStatus::COMPLETED) {
                $order->forceFill(['table_visit_id' => $visit->id])->save();
            }

            return $order;
        });

        AuditLogger::record('pos_order.created', [
            'restaurant_id' => $order->restaurant_id,
            'actor' => $actor,
            'actor_role' => $actor === null ? 'TERMINAL' : null,
            'auditable' => $order,
            'description' => sprintf('POS order %s created', $order->invoice_number),
            'properties' => [
                'invoice_number' => $order->invoice_number,
                'total_minor' => $order->total_minor,
                'totals_mismatch' => $mismatch,
                'terminal' => $terminal->terminal_id,
                ...($approvals !== [] ? ['approvals' => $approvals] : []),
            ],
        ]);

        if ($freeBillMeta !== null) {
            $this->freeBills->audit($order, $terminal, $actor, $freeBillMeta);
        }

        return ['order' => $order, 'replay' => false];
    }

    /**
     * §006-P — settle an open bill later, possibly from another terminal. The
     * payment row carries its OWN client_transaction_id (decision a).
     *
     * @return array{payment: OrderPayment, order: Order, replay: bool}
     */
    public function addPayment(PosTerminal $terminal, string $orderRef, array $data): array
    {
        $order = $this->resolveOrder($orderRef);
        $payloadHash = $this->paymentPayloadHash($data);

        $existing = OrderPayment::where('client_transaction_id', $data['client_transaction_id'])->first();

        if ($existing !== null) {
            if ($existing->payload_hash !== $payloadHash) {
                throw new PosApiException('IDEMPOTENCY_PAYLOAD_MISMATCH', 422);
            }

            return ['payment' => $existing, 'order' => $order, 'replay' => true];
        }

        $actor = $this->resolveActor($terminal, $data['acting_user_id'] ?? null, [TenantCapability::POS_OPERATE]);
        $shift = $this->resolveShift($terminal, $data['shift_client_id'] ?? null);
        $this->assertTenders([$data]);

        $outstanding = $order->total_minor - (int) OrderPayment::where('order_id', $order->id)->sum('amount_minor');

        if ((int) $data['amount_minor'] > $outstanding) {
            throw new PosApiException('VALIDATION_FAILED', 422, [
                'errors' => ['amount_minor' => ['Exceeds the outstanding balance of '.$outstanding.'.']],
            ]);
        }

        $payment = DB::transaction(function () use ($order, $terminal, $shift, $actor, $data, $payloadHash) {
            $stored = $this->storePayment(
                $order, $terminal, $shift, $actor, $data, $order->currency, $payloadHash,
            );

            // In the SAME transaction as the payment that settles it: a bill
            // left open at the counter and paid on the way out reaches PAID
            // here rather than at ingest, and it has exactly as little to
            // confirm as one that arrived settled.
            $this->completeIfSettled($order);

            return $stored;
        });

        return ['payment' => $payment, 'order' => $order, 'replay' => false];
    }

    /**
     * XORD-152: give a table-settled order the till's own line keys.
     *
     * A table's lines are written by `WaiterCheckService::sendRound` as each
     * round is sent, before the till has a key to give them, and the till's
     * later §006 report of the sale is a replay. Without this the order's
     * `client_line_id`s stay NULL for ever, and every refund the till builds
     * (it names lines only by `client_line_id`) is "not on that order".
     *
     * All or nothing, and only onto NULLs: the report must name every line,
     * line for line in the order they were sent (same dish, quantity and
     * unit price at each position). Anything else, a QR round the till never
     * saw for instance, stamps nothing rather than risk keying the wrong
     * dish. A second replay finds the keys set and does nothing.
     *
     * @param  list<array<string,mixed>>  $lines
     */
    private function stampTableLineKeys(Order $order, array $lines): Order
    {
        $keys = array_map(static fn ($l) => isset($l['client_line_id']) && $l['client_line_id'] !== '' ? (string) $l['client_line_id'] : null, $lines);

        if ($lines === [] || in_array(null, $keys, true)) {
            return $order;
        }

        $stamped = DB::transaction(function () use ($order, $lines, $keys): bool {
            $items = OrderItem::withoutGlobalScopes()
                ->where('restaurant_id', $order->restaurant_id)
                ->where('order_id', $order->id)
                ->orderBy('id')
                ->lockForUpdate()
                ->get();

            if ($items->count() !== count($lines) || $items->contains(fn ($i) => $i->client_line_id !== null)) {
                return false;
            }

            foreach (array_values($lines) as $k => $line) {
                $item = $items[$k];
                $menuItemId = isset($line['menu_item_id']) ? (int) $line['menu_item_id'] : null;

                if ($menuItemId !== ($item->menu_item_id === null ? null : (int) $item->menu_item_id)
                    || (int) $line['quantity'] !== (int) $item->quantity
                    || (isset($line['unit_price_minor']) && (int) $line['unit_price_minor'] !== (int) $item->unit_price_minor)
                    || ($menuItemId === null && (string) ($line['name_snapshot'] ?? '') !== (string) $item->name)) {
                    return false;
                }
            }

            foreach ($items as $k => $item) {
                $item->forceFill(['client_line_id' => $keys[$k]])->save();
            }

            return true;
        });

        return $stamped ? $order->fresh() : $order;
    }

    /**
     * A settled sale leaves the confirmation queue.
     *
     * **Money already taken is not a request.** The sale happened at the
     * counter, the receipt printed, the customer left; the till is reporting
     * it, not asking permission. Ingested as NEW it sat in the dashboard's
     * "new orders" list behind a "Mark received" button, counted in every
     * new-order badge (`StatsController`, `PulseController`,
     * `OrderController`), and lit the table it was rung up against as having
     * an order waiting — all of it work nobody could act on, and a sales
     * figure that read as pending.
     *
     * **Only a settled one, and only from NEW.** A POS ticket sent to the
     * kitchen against an open table is genuinely still open, so an unpaid one
     * stays NEW — which is what keeps `TableController`'s seated-table marker
     * honest. The NEW guard also means a CANCELLED order that somehow receives
     * a payment is never quietly completed: `canTransitionTo` permits that
     * move, but only a person should make it.
     *
     * Nothing else moves. `settlement_status` stays the derived answer it has
     * always been (A5/A4) — this writes the QR product's own NEW → COMPLETED
     * transition, and the till neither sends nor reads `status`.
     */
    private function completeIfSettled(Order $order): void
    {
        if ($order->status === OrderStatus::NEW && $this->settlementStatus($order) === 'PAID') {
            // Paid in full on the till: completed now, by the cashier who rang
            // it up (null for a terminal-only sale). Stamped outside $fillable.
            $order->forceFill([
                'status' => OrderStatus::COMPLETED->value,
                'completed_at' => now(),
                'completed_by' => $order->acting_user_id,
            ])->save();
        }
    }

    /** A5/A4: settlement is DERIVED, never a stored lifecycle state. */
    public function settlementStatus(Order $order): string
    {
        return self::settlementStatusFrom(
            (int) ($order->total_minor ?? 0),
            (int) OrderPayment::where('order_id', $order->id)->sum('amount_minor'),
            (int) ($order->refunded_minor ?? 0),
            PosFreeBillService::isFreeBill($order->pos_meta),
        );
    }

    /**
     * The derivation, in one place, from figures the caller already has.
     *
     * **A refund outranks everything before it** (POS-BE-010): once money has
     * gone back, "how much went back" is the question being asked, and
     * answering PAID for a sale half of which was returned is the stale answer.
     * Measured against what was TAKEN, not against the total — a part-paid sale
     * whose whole part came back has nothing of the customer's left, which is
     * REFUNDED, not PARTIALLY_REFUNDED. This is the till's own rule, verbatim
     * (xorder-pos `domain/services/payment_status.dart::paymentStatusFromSums`),
     * so the till parses these words with the enum it already ships.
     *
     * PARTIALLY_PAID is deliberately NOT emitted: the shipped §006 contract
     * answers UNPAID for every incompletely settled bill, and changing an
     * existing value is not something a refund wave gets to do. `status`
     * (OrderStatus) is untouched by all of this — NEW | COMPLETED | CANCELLED,
     * exactly as the QR product left it.
     */
    public static function settlementStatusFrom(int $totalMinor, int $paidMinor, int $refundedMinor, bool $freeBill = false): string
    {
        if ($refundedMinor > 0) {
            return $refundedMinor >= $paidMinor ? 'REFUNDED' : 'PARTIALLY_REFUNDED';
        }

        // XORD-107: a free bill (approved, total 0) is settled with nothing
        // taken. A 0.00 bill WITHOUT one stays UNPAID, as it always was.
        if ($freeBill && $totalMinor === 0) {
            return 'PAID';
        }

        return $paidMinor >= $totalMinor && $totalMinor > 0 ? 'PAID' : 'UNPAID';
    }

    /**
     * XORD-107: what a free bill gave away — the same lines priced by the
     * engine with every line and order discount removed (gross, plus the
     * charges and exclusive tax the engine adds on that gross). A price
     * override is kept: it is the line's price, not a discount.
     */
    private function valueGivenAway(Branch $branch, array $data, CurrencyEnum $currency, ?array $moneyRules = null): int
    {
        $lines = array_map(static function (array $line): array {
            unset($line['discount']);

            return $line;
        }, array_values($data['lines']));

        return (int) $this->pricing->price($branch, $data['order_type'], $lines, 0, $currency, honourLibraryPrices: true, moneyRules: $moneyRules)['totals']['total_minor'];
    }

    /** Server id or the order's own client uuid — both are how a till knows an order. */
    public function resolveOrder(string $ref): Order
    {
        $order = preg_match('/^\d+$/', $ref) === 1
            ? Order::where('channel', 'pos')->find((int) $ref)
            : Order::where('channel', 'pos')->where('client_transaction_id', $ref)->first();

        if ($order === null) {
            throw new PosApiException('VALIDATION_FAILED', 422, [
                'errors' => ['order' => ['Unknown POS order.']],
            ]);
        }

        return $order;
    }

    private function storePayment(
        Order $order,
        PosTerminal $terminal,
        ?PosShift $shift,
        ?User $actor,
        array $data,
        string $currency,
        ?string $payloadHash = null,
    ): OrderPayment {
        $payment = (new OrderPayment)->forceFill([
            'restaurant_id' => $order->restaurant_id,
            'order_id' => $order->id,
            'pos_shift_id' => $shift?->id ?? $order->pos_shift_id,
            'pos_terminal_id' => $terminal->id,
            'acting_user_id' => $actor?->id,
            'client_transaction_id' => $data['client_transaction_id'],
            'tender_type_id' => $data['tender_type_id'] ?? null,
            'amount_minor' => (int) $data['amount_minor'],
            'currency' => $currency,
            'received_at' => isset($data['received_at'])
                ? Carbon::parse($data['received_at'])->setTimezone(config('app.timezone'))
                : null,
            'received_server_at' => now(),
            'payload_hash' => $payloadHash ?? $this->paymentPayloadHash($data),
        ]);
        $payment->save();

        return $payment;
    }

    /**
     * POS-BE-039: checks who allowed each discount and price change on a sale,
     * before anything is written, and returns the supervisors it names.
     *
     * Discounts first, then price changes, so a cashier missing both verbs is
     * told about the same one as before approvers existed.
     *
     * @return list<array{act: string, client_line_id: ?string, user_id: int, name: string}>
     */
    private function authorizeReductions(PosTerminal $terminal, ?User $actor, array $data): array
    {
        $approvals = [];
        $check = function (string $act, ?string $lineId, ?int $approverId, TenantCapability $capability, string $field) use ($terminal, $actor, &$approvals): void {
            $approver = $this->approvals->authorize($terminal, $actor, $approverId, $capability, $field);
            if ($approver !== null) {
                $approvals[] = ['act' => $act, 'client_line_id' => $lineId, 'user_id' => $approver->id, 'name' => $approver->name];
            }
        };

        foreach ($data['lines'] as $i => $line) {
            if (isset($line['discount'])) {
                $check('line_discount', $line['client_line_id'] ?? null, $line['discount']['approved_by_user_id'] ?? null,
                    TenantCapability::POS_DISCOUNT, "lines.{$i}.discount.approved_by_user_id");
            }
        }

        if (($data['order_discount']['amount_minor'] ?? 0) > 0) {
            $check('order_discount', null, $data['order_discount']['approved_by_user_id'] ?? null,
                TenantCapability::POS_DISCOUNT, 'order_discount.approved_by_user_id');
        }

        foreach ($data['lines'] as $i => $line) {
            if (isset($line['price_override'])) {
                $check('price_override', $line['client_line_id'] ?? null, $line['price_override']['approved_by_user_id'] ?? null,
                    TenantCapability::POS_PRICE_OVERRIDE, "lines.{$i}.price_override.approved_by_user_id");
            }
        }

        return $approvals;
    }

    /**
     * v1 relaxation: null actor is accepted (terminal-only attribution, no
     * capability checks — the device token + feature gate still stand). A
     * NAMED actor must be real, active, of this tenant, and hold every
     * required verb; the owner bypasses per holdsTenantCapability.
     *
     * @param  list<TenantCapability>  $required
     */
    private function resolveActor(PosTerminal $terminal, ?int $userId, array $required): ?User
    {
        if ($userId === null) {
            return null;
        }

        $user = User::where('restaurant_id', $terminal->restaurant_id)
            ->where('status', UserStatus::ACTIVE)
            ->find($userId);

        if ($user === null || ! $user->isTenantUser()) {
            throw new PosApiException('VALIDATION_FAILED', 422, [
                'errors' => ['acting_user_id' => ['Unknown user.']],
            ]);
        }

        foreach ($required as $capability) {
            if (! $user->holdsTenantCapability($capability)) {
                throw new PosApiException('POS_CAPABILITY_MISSING', 403, [
                    'capability' => $capability->value,
                ]);
            }
        }

        AuditLogger::attachPosActingUser($user);

        return $user;
    }

    /**
     * v1 relaxation: null or unknown ⇒ null, never a rejection — the platform
     * may simply not have seen the till's local shift yet.
     */
    /** Superseded settings older than this are still honoured, but flagged for the owner. */
    private const EARLIER_REVISION_FLAG_HOURS = 48;

    /**
     * How far before the platform heard of a shift it may claim to have
     * opened. `opened_at` is the till's word; this bounds it by the server's
     * own clock (`received_at`), so a till cannot backdate a shift to reach
     * an old revision. A till offline longer than this when it opened a shift
     * prices with settings the platform will not honour (priced live).
     */
    private const SHIFT_OPEN_REACH_HOURS = 24;

    /** The most clock offset a till's own report may widen the bound by. */
    private const MAX_CLOCK_SLACK_SECONDS = 900;

    /**
     * tax-change-safety (BR-2a, abuse bound): which money settings price this
     * sale. A till names the revision its shift opened with; the platform
     * honours it only if it is this restaurant's and either current or still
     * current when the sale's shift opened, so a till cannot pick an older,
     * cheaper revision. Everything the bound uses is held by the server: the
     * shift must be **open on the platform** (a closed one could be named
     * forever), its claimed open time is clamped to at most 24 hours before
     * the platform received it, and the till's reported clock offset widens
     * the bound by at most 15 minutes (plus 5). Never refused for being old:
     * a revision superseded more than 48 hours before the sale arrived is
     * honoured and flagged. No revision (an older till), or a superseded one
     * on a sale whose shift is unknown or closed, is priced with the live
     * settings, as before.
     *
     * @return array{revision: ?int, rules: ?array, flag: ?string}
     */
    private function moneyRevision(PosTerminal $terminal, array $data): array
    {
        $number = isset($data['money_revision']) ? (int) $data['money_revision'] : null;
        if ($number === null) {
            return ['revision' => null, 'rules' => null, 'flag' => null];
        }

        $revision = $this->moneyRevisions->find($terminal->restaurant_id, $number);
        if ($revision === null) {
            throw new PosApiException('VALIDATION_FAILED', 422, [
                'errors' => ['money_revision' => ['Unknown money revision.']],
            ]);
        }

        if ($revision->superseded_at === null) {
            return ['revision' => $revision->revision, 'rules' => $revision->rules, 'flag' => null];
        }

        // Open on the platform only: the outbox drains a shift's sales before
        // its close, and a closed shift could otherwise be named for ever.
        $shift = $this->resolveShift($terminal, $data['shift_client_id'] ?? null);
        if ($shift === null) {
            $current = $this->moneyRevisions->current($terminal->restaurant_id);

            return ['revision' => $current->revision, 'rules' => $current->rules, 'flag' => null];
        }

        $slack = min(abs((int) ($terminal->clock_offset_seconds ?? 0)), self::MAX_CLOCK_SLACK_SECONDS) + 300;
        $openedAt = $shift->opened_at;
        if ($shift->received_at !== null) {
            $openedAt = $openedAt->max($shift->received_at->copy()->subHours(self::SHIFT_OPEN_REACH_HOURS));
        }
        if ($revision->superseded_at->copy()->addSeconds($slack)->lessThanOrEqualTo($openedAt)) {
            throw new PosApiException('VALIDATION_FAILED', 422, [
                'errors' => ['money_revision' => ['This money revision was replaced before the shift opened.']],
            ]);
        }

        $late = now()->greaterThan($revision->superseded_at->copy()->addHours(self::EARLIER_REVISION_FLAG_HOURS));

        return [
            'revision' => $revision->revision,
            'rules' => $revision->rules,
            'flag' => $late ? 'earlier_money_revision' : null,
        ];
    }

    private function resolveShift(PosTerminal $terminal, ?string $shiftClientId): ?PosShift
    {
        if ($shiftClientId === null) {
            return null;
        }

        return PosShift::where('pos_terminal_id', $terminal->id)
            ->where('client_transaction_id', $shiftClientId)
            ->where('status', PosShift::STATUS_OPEN)
            ->first();
    }

    /** @param list<array<string,mixed>> $payments */
    private function assertTenders(array $payments): void
    {
        $ids = collect($payments)->pluck('tender_type_id')->filter()->unique()->values();

        if ($ids->isEmpty()) {
            return;
        }

        $known = TenderType::whereIn('id', $ids)->pluck('id');

        if ($known->count() !== $ids->count()) {
            throw new PosApiException('VALIDATION_FAILED', 422, [
                'errors' => ['payments' => ['Unknown tender type.']],
            ]);
        }
    }

    /**
     * `customer_id` is the platform's own id (the till uploads the customer
     * first). Looked up against the TERMINAL's restaurant explicitly rather
     * than through the global scope, so the answer does not depend on which
     * tenant the request context happens to have pinned. A customer of another
     * restaurant and one that never existed get the same answer. Returns the
     * customer (null for a walk-in) so the order can carry its name and phone.
     */
    private function customerInTenant(PosTerminal $terminal, mixed $customerId): ?Customer
    {
        if ($customerId === null) {
            return null;
        }

        $customer = Customer::withoutGlobalScopes()
            ->where('restaurant_id', $terminal->restaurant_id)
            ->whereKey((int) $customerId)
            ->first(['id', 'name', 'phone']);

        if ($customer === null) {
            throw new PosApiException('CUSTOMER_NOT_FOUND', 422);
        }

        return $customer;
    }

    /**
     * The canonical hash of the money-bearing fields (POS-BE-007). Key order
     * is fixed by construction, so equal money always hashes equal.
     */
    private function orderPayloadHash(array $data): string
    {
        return hash('sha256', json_encode([
            $data['client_transaction_id'],
            (int) $data['branch_id'],
            $data['order_type'],
            array_map(fn ($l) => [
                $l['menu_item_id'] ?? null,
                $l['variant_option_id'] ?? null,
                collect($l['option_ids'] ?? [])->map(fn ($i) => (int) $i)->sort()->values()->all(),
                (int) $l['quantity'],
                (int) ($l['discount']['amount_minor'] ?? 0),
                isset($l['price_override']) ? (int) $l['price_override']['unit_price_minor'] : null,
                (int) ($l['unit_price_minor'] ?? 0),
            ], array_values($data['lines'])),
            (int) ($data['order_discount']['amount_minor'] ?? 0),
            array_map(fn ($p) => [
                $p['client_transaction_id'],
                $p['tender_type_id'] ?? null,
                (int) $p['amount_minor'],
            ], array_values($data['payments'] ?? [])),
            // XORD-107: appended ONLY when present, so every order stored
            // before free bills keeps the hash it was stored with. Identity
            // fields only; free text does not turn a retry into a mismatch.
            ...(! empty($data['free_bill']) ? [[
                'free_bill',
                (int) $data['free_bill']['approved_by_user_id'],
                (string) $data['free_bill']['reason_code'],
                (string) ($data['free_bill']['recipient']['kind'] ?? ''),
                isset($data['free_bill']['recipient']['staff_user_id']) ? (int) $data['free_bill']['recipient']['staff_user_id'] : null,
            ]] : []),
        ]));
    }

    private function paymentPayloadHash(array $data): string
    {
        return hash('sha256', json_encode([
            $data['client_transaction_id'],
            $data['tender_type_id'] ?? null,
            (int) $data['amount_minor'],
        ]));
    }
}
