<?php

namespace App\Services;

use App\Enums\BillRequestStatus;
use App\Enums\OrderStatus;
use App\Enums\TableVisitStatus;
use App\Models\BillRequest;
use App\Models\DiningTable;
use App\Models\MenuSession;
use App\Models\Order;
use App\Models\OrderRound;
use App\Models\Restaurant;
use App\Models\TableCheckDraft;
use App\Models\TableVisit;
use App\Models\User;
use Illuminate\Support\Facades\DB;

class TableVisitService
{
    /** Must be called inside a transaction. Locking the table serializes scans. */
    public function activeForTable(DiningTable $table): TableVisit
    {
        DiningTable::withoutGlobalScopes()->whereKey($table->id)->lockForUpdate()->firstOrFail();

        $visit = TableVisit::withoutGlobalScopes()
            ->where('table_id', $table->id)
            ->where('status', TableVisitStatus::OPEN->value)
            ->latest('id')
            ->first();

        if ($visit !== null) {
            if (! $this->isStale($visit)) {
                return $visit;
            }

            $this->expire($visit);
        }

        $visit = new TableVisit([
            'branch_id' => $table->branch_id,
            'dining_area_id' => $table->dining_area_id,
            'table_id' => $table->id,
            'status' => TableVisitStatus::OPEN->value,
            'opened_at' => now(),
        ]);
        $visit->restaurant_id = $table->restaurant_id;
        $visit->save();

        return $visit;
    }

    /**
     * Whether the clock may close this visit: older than the limit, and with
     * no bill that staff have to settle.
     *
     * The limit exists for a party that left without anyone closing the
     * visit, so the next scan does not join their order. It must never close a
     * bill staff are working (XORD-074): a visit with a waiter or till draft,
     * or with a round sent by staff (a round with no diner session), stays
     * open however long the table sits. Where the restaurant has a till
     * (`pos`), that goes for a diner's QR rounds too, because the till is what
     * settles them. A QR-only restaurant has nobody to settle a table on the
     * platform, so there the clock closes the visit as it always has.
     */
    public function isStale(TableVisit $visit): bool
    {
        $ttl = (int) config('platform.table_session_ttl_minutes', 240);
        if ($visit->opened_at->gt(now()->subMinutes($ttl))) {
            return false;
        }

        $draft = TableCheckDraft::withoutGlobalScopes()->where('table_visit_id', $visit->id)->first();
        if (($draft?->lines ?? []) !== []) {
            return false;
        }

        $rounds = OrderRound::withoutGlobalScopes()->whereIn(
            'order_id',
            Order::withoutGlobalScopes()
                ->where('table_visit_id', $visit->id)
                ->where('status', OrderStatus::NEW->value)
                ->select('id'),
        );
        if ((clone $rounds)->whereNull('menu_session_id')->exists()) {
            return false;
        }
        if (! $rounds->exists()) {
            return true;
        }

        $restaurant = Restaurant::query()->with('features')->find($visit->restaurant_id);

        return ! ($restaurant?->hasFeature('pos') ?? false);
    }

    /** Close a forgotten visit at its absolute TTL before admitting a new party. */
    private function expire(TableVisit $visit): void
    {
        Order::withoutGlobalScopes()
            ->where('table_visit_id', $visit->id)
            ->where('status', OrderStatus::NEW->value)
            // Expired by time, so there is a when but no who.
            ->update(['status' => OrderStatus::COMPLETED->value, 'completed_at' => now(), 'updated_at' => now()]);

        $sessionIds = MenuSession::withoutGlobalScopes()
            ->where('table_visit_id', $visit->id)
            ->select('id');
        BillRequest::withoutGlobalScopes()
            ->whereIn('menu_session_id', $sessionIds)
            ->whereIn('status', [
                BillRequestStatus::REQUESTED->value,
                BillRequestStatus::SEEN->value,
                BillRequestStatus::IN_PROGRESS->value,
            ])->update([
                'status' => BillRequestStatus::COMPLETED->value,
                'completed_at' => now(),
                'updated_at' => now(),
            ]);

        MenuSession::withoutGlobalScopes()
            ->where('table_visit_id', $visit->id)
            ->whereNull('closed_at')
            ->update(['closed_at' => now(), 'updated_at' => now()]);

        $visit->forceFill([
            'status' => TableVisitStatus::CLOSED->value,
            'closed_at' => now(),
        ])->save();
    }

    /** Attach a pre-feature session lazily so deploys do not strand live diners. */
    public function attachSession(MenuSession $session): ?TableVisit
    {
        if ($session->table_visit_id !== null) {
            return $session->tableVisit;
        }
        if ($session->table === null || ! $session->isUsable()) {
            return null;
        }

        return DB::transaction(function () use ($session) {
            $visit = $this->activeForTable($session->table);
            $session->forceFill(['table_visit_id' => $visit->id])->save();
            $session->setRelation('tableVisit', $visit);

            return $visit;
        });
    }

    /**
     * Seat an open visit at another table, with everything that is still open
     * on it: its orders, its guests' phones and their requests (XORD-160).
     * Closed orders keep the table they were eaten at.
     *
     * False, and nothing changed, when [$to] has a bill of its own. A visit
     * there that was only scanned is a guest already sitting at the new table:
     * their phone joins this visit.
     *
     * Call inside a transaction with both tables and [$visit] locked.
     */
    public function moveTo(TableVisit $visit, DiningTable $to, User $user): bool
    {
        $there = TableVisit::where('table_id', $to->id)
            ->where('status', TableVisitStatus::OPEN->value)
            ->orderBy('id')->lockForUpdate()->get();

        foreach ($there as $other) {
            if ($this->isStale($other)) {
                $this->expire($other);

                continue;
            }
            $busy = Order::where('table_visit_id', $other->id)
                ->whereIn('status', [OrderStatus::NEW->value, OrderStatus::PENDING->value])->exists()
                || (TableCheckDraft::where('table_visit_id', $other->id)->first()?->lines ?? []) !== [];
            if ($busy) {
                return false;
            }
        }
        foreach ($there->where('status', TableVisitStatus::OPEN) as $other) {
            MenuSession::where('table_visit_id', $other->id)
                ->whereNull('closed_at')
                ->update(['table_visit_id' => $visit->id, 'updated_at' => now()]);
            $other->forceFill([
                'status' => TableVisitStatus::CLOSED->value, 'closed_at' => now(), 'closed_by' => $user->id,
            ])->save();
        }

        $place = ['table_id' => $to->id, 'dining_area_id' => $to->dining_area_id, 'updated_at' => now()];
        Order::where('table_visit_id', $visit->id)
            ->whereIn('status', [OrderStatus::NEW->value, OrderStatus::PENDING->value])
            ->update($place);
        BillRequest::whereIn('menu_session_id', MenuSession::where('table_visit_id', $visit->id)->select('id'))
            ->whereIn('status', [
                BillRequestStatus::REQUESTED->value,
                BillRequestStatus::SEEN->value,
                BillRequestStatus::IN_PROGRESS->value,
            ])->update($place);
        MenuSession::where('table_visit_id', $visit->id)->whereNull('closed_at')->update($place);

        $visit->forceFill([
            'table_id' => $to->id,
            'dining_area_id' => $to->dining_area_id,
            'check_version' => (int) $visit->check_version + 1,
        ])->save();

        return true;
    }

    public function finish(DiningTable $table, User $user, TableVisitStatus $status): ?TableVisit
    {
        return DB::transaction(function () use ($table, $user, $status) {
            DiningTable::whereKey($table->id)->lockForUpdate()->firstOrFail();

            $visit = TableVisit::query()
                ->where('table_id', $table->id)
                ->where('status', TableVisitStatus::OPEN->value)
                ->lockForUpdate()
                ->latest('id')
                ->first();

            if ($visit === null) {
                return null;
            }

            $orderStatus = $status === TableVisitStatus::CLOSED
                ? OrderStatus::COMPLETED
                : OrderStatus::CANCELLED;
            // Closing or cancelling the visit finishes its running bill; record
            // who and when, as a direct status change would (a cancelled visit
            // carries no reason — it has none).
            $cancelStamp = $orderStatus === OrderStatus::CANCELLED
                ? ['cancelled_at' => now(), 'cancelled_by' => $user->id]
                : ['completed_at' => now(), 'completed_by' => $user->id];
            Order::where('table_visit_id', $visit->id)
                ->where('status', OrderStatus::NEW->value)
                ->update(['status' => $orderStatus->value, 'updated_at' => now()] + $cancelStamp);

            $billStatus = $status === TableVisitStatus::CLOSED
                ? BillRequestStatus::COMPLETED
                : BillRequestStatus::CANCELLED;
            $billValues = $status === TableVisitStatus::CLOSED
                ? ['completed_at' => now(), 'completed_by' => $user->id]
                : ['cancelled_at' => now()];
            BillRequest::whereIn('menu_session_id', MenuSession::where('table_visit_id', $visit->id)->select('id'))
                ->whereIn('status', [
                    BillRequestStatus::REQUESTED->value,
                    BillRequestStatus::SEEN->value,
                    BillRequestStatus::IN_PROGRESS->value,
                ])->update($billValues + ['status' => $billStatus->value, 'updated_at' => now()]);

            MenuSession::where('table_visit_id', $visit->id)
                ->whereNull('closed_at')
                ->update(['closed_at' => now(), 'updated_at' => now()]);

            $visit->forceFill([
                'status' => $status->value,
                'closed_at' => now(),
                'closed_by' => $user->id,
            ])->save();

            return $visit;
        });
    }
}
