<?php

namespace App\Services;

use App\Enums\OrderStatus;
use App\Enums\TableVisitStatus;
use App\Enums\TenantCapability;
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
    ) {}

    public function floor(PosTerminal $terminal): array
    {
        $floor = $this->checks->floor($terminal->restaurant);
        $ids = $this->branchTableIds($terminal);
        $floor['tables'] = array_values(array_filter($floor['tables'], fn ($t) => in_array($t['id'], $ids, true)));
        $floor['floor_version'] = md5(json_encode($floor['tables']));

        return $floor;
    }

    public function check(PosTerminal $terminal, int $tableId): array
    {
        return $this->checks->check($terminal->restaurant, $this->table($terminal, $tableId));
    }

    /**
     * @param  list<array<string,mixed>>  $ops  each carries client_op_id
     * @return array{check: array<string,mixed>, results: list<array<string,string>>}
     */
    public function ops(PosTerminal $terminal, int $tableId, ?int $baseVersion, int $actingUserId, array $ops): array
    {
        $table = $this->table($terminal, $tableId);
        $this->requireShift($terminal);
        $actor = $this->actor($terminal, $actingUserId);

        $ids = array_column($ops, 'client_op_id');
        $seen = DB::table('pos_table_ops')
            ->where('restaurant_id', $terminal->restaurant_id)
            ->whereIn('client_op_id', $ids)
            ->pluck('client_op_id')->flip();

        $fresh = array_values(array_filter($ops, fn ($o) => ! $seen->has($o['client_op_id'])));
        $results = array_map(fn ($o) => ['client_op_id' => $o['client_op_id'], 'result' => $seen->has($o['client_op_id']) ? 'duplicate' : 'applied'], $ops);

        if ($fresh === []) {
            return ['check' => $this->checks->check($terminal->restaurant, $table), 'results' => $results];
        }

        $check = $this->checks->apply(
            $terminal->restaurant, $actor, $table, $baseVersion,
            array_map(fn ($o) => collect($o)->except('client_op_id')->all(), $fresh),
        );

        DB::table('pos_table_ops')->insert(array_map(fn ($o) => [
            'restaurant_id' => $terminal->restaurant_id,
            'client_op_id' => $o['client_op_id'],
            'table_id' => $table->id,
            'applied_at' => now(),
        ], $fresh));

        return ['check' => $check, 'results' => $results];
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

        $existing = Order::where('client_transaction_id', $data['client_transaction_id'])->first();
        if ($existing !== null) {
            return ['order' => $existing, 'replay' => true];
        }

        $shift = $this->requireShift($terminal);
        $actor = $this->actor($terminal, (int) $data['acting_user_id']);
        $this->assertTenders($data['payments']);

        $order = DB::transaction(function () use ($terminal, $table, $data, $shift, $actor) {
            DiningTable::withoutGlobalScopes()->whereKey($table->id)->lockForUpdate()->firstOrFail();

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

            $draft = TableCheckDraft::where('table_visit_id', $visit->id)->first();
            if (($draft?->lines ?? []) !== []) {
                throw new WaiterWireException('REFUSED', 422, ['reason' => 'unsent_lines']);
            }

            $order = Order::where('table_visit_id', $visit->id)
                ->where('status', OrderStatus::NEW->value)->orderBy('id')->lockForUpdate()->first();
            if ($order === null) {
                throw new WaiterWireException('REFUSED', 422, ['reason' => 'nothing_to_settle']);
            }

            $total = (int) $order->total_minor;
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
                'pos_meta' => ['attribution' => 'user', 'via' => 'table_settle'],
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

        return ['order' => $order, 'replay' => false];
    }

    /** A stable per-payment key derived from the settle key, so a replay never mints a new one. */
    private function derivedUuid(string $key, int $i): string
    {
        $h = substr(sha1($key.'|'.$i), 0, 32);

        return substr($h, 0, 8).'-'.substr($h, 8, 4).'-5'.substr($h, 13, 3).'-a'.substr($h, 17, 3).'-'.substr($h, 20, 12);
    }

    // ------------------------------------------------------------ guards

    /** @return list<int> */
    private function branchTableIds(PosTerminal $terminal): array
    {
        return DiningTable::where('is_active', true)
            ->where('branch_id', $terminal->branch_id)->pluck('id')->map(fn ($i) => (int) $i)->all();
    }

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
        $user = User::where('restaurant_id', $terminal->restaurant_id)->find($userId);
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
