<?php

namespace App\Http\Resources;

use App\Models\Order;
use App\Services\PosFreeBillService;
use App\Services\PosOrderService;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * One row of the dashboard's POS orders page (dashboard-pos-orders). Read-only;
 * the full order comes from GET dashboard/orders/{order}.
 *
 * @mixin Order
 */
class PosOrderListResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        /** @var Order $o */
        $o = $this->resource;
        $payments = $o->relationLoaded('payments') ? $o->payments : collect();

        return [
            'id' => $o->id,
            'code' => $o->code(),
            'invoice_number' => $o->invoice_number,
            'source' => $o->source,
            'order_type' => $o->order_type,
            'status' => $o->status->value,
            'created_at' => $o->created_at?->toIso8601String(),
            'branch' => $o->branch ? ['id' => $o->branch->id, 'name_en' => $o->branch->name_en, 'name_ar' => $o->branch->name_ar] : null,
            'table_label' => $o->table?->label,
            // A till sale's customer, when one was attached (as on the Orders page).
            'customer_name' => $o->customer_name,
            'customer_phone' => $o->customer_phone,
            'terminal' => $o->posTerminal ? ['id' => $o->posTerminal->id, 'name' => $o->posTerminal->name] : null,
            // The cashier who rang it up or settled it (null while a table is unpaid
            // and was sent from the handheld: then it is still the waiter).
            'cashier_name' => $o->pos_shift_id ? $o->actingUser?->name : null,
            // Null for till sales, and for waiter orders from before 2026-12-27.
            'waiter_name' => $o->waiter?->name,
            'shift' => $o->posShift ? ['id' => $o->posShift->id, 'opened_at' => $o->posShift->opened_at?->toIso8601String()] : null,
            'waiter_shift_id' => $o->pos_waiter_shift_id,
            // The till's own settlement word (PAID, UNPAID, REFUNDED, …), from the
            // payments taken: an unpaid ticket rung on a till has a shift but is not paid.
            'payment_status' => PosOrderService::settlementStatusFrom(
                (int) ($o->total_minor ?? 0),
                (int) $payments->sum('amount_minor'),
                (int) ($o->refunded_minor ?? 0),
                PosFreeBillService::isFreeBill($o->pos_meta),
            ),
            'total' => $o->total,
            'total_minor' => $o->total_minor,
            'currency' => $o->currency,
            'payment_methods' => $payments->map(fn ($p) => $p->tenderType?->name)->filter()->unique()->values()->all(),
        ];
    }
}
