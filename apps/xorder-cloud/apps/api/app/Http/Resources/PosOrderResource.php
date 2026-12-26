<?php

namespace App\Http\Resources;

use App\Enums\CurrencyEnum;
use App\Models\Order;
use App\Services\PosFreeBillService;
use App\Services\PosOrderService;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * The POS order wire shape (POS-BE-006). Built ONLY from stored state, so an
 * idempotent replay serialises byte-identically to the first response —
 * invoice number included. settlement_status is derived (A4), never stored.
 *
 * Expects orderItems and payments to be eager-loaded.
 *
 * @mixin Order
 */
class PosOrderResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        $currency = CurrencyEnum::tryFrom((string) $this->currency) ?? CurrencyEnum::EGP;
        $meta = $this->pos_meta ?? [];
        $mismatch = (bool) ($meta['totals_mismatch'] ?? false);

        $paid = (int) $this->payments->sum('amount_minor');
        $total = (int) ($this->total_minor ?? 0);
        $refunded = (int) ($this->refunded_minor ?? 0);

        $body = [
            'id' => $this->id,
            'client_transaction_id' => $this->client_transaction_id,
            'invoice_number' => $this->invoice_number,
            'status' => $this->status->value,
            // PAID | UNPAID | PARTIALLY_REFUNDED | REFUNDED — derived, never
            // stored (A4). `status` above never carries refund state; see
            // PosOrderService::settlementStatusFrom.
            'settlement_status' => PosOrderService::settlementStatusFrom($total, $paid, $refunded, PosFreeBillService::isFreeBill($meta)),
            'refunded_minor' => $refunded,
            'channel' => $this->channel,
            'totals' => [
                'subtotal_minor' => (int) $this->subtotal_minor,
                'discount_minor' => (int) $this->discount_minor,
                'tax_minor' => (int) $this->tax_minor,
                'charges_minor' => (int) $this->charges_minor,
                'total_minor' => $total,
                'currency' => $currency->value,
                'exponent' => $currency->exponent(),
            ],
            'totals_mismatch' => $mismatch,
            'lines' => $this->orderItems->map(fn ($item) => [
                'id' => $item->id,
                'menu_item_id' => $item->menu_item_id,
                // Echoed so the till can bind its own line to the server's id
                // in one pass, and refund by either (POS-BE-010).
                'client_line_id' => $item->client_line_id,
                'refunded_quantity' => (int) ($item->refunded_quantity ?? 0),
                'name' => $item->name,
                'name_ar' => $item->name_ar,
                'name_en' => $item->name_en,
                'quantity' => $item->quantity,
                'options' => $item->options ?? [],
                'note' => $item->note,
                'unit_price_minor' => (int) $item->unit_price_minor,
                'line_total_minor' => (int) $item->line_total_minor,
                'price_source' => $item->price_source,
            ])->values(),
            'payments' => $this->payments->map(fn ($payment) => [
                'id' => $payment->id,
                'client_transaction_id' => $payment->client_transaction_id,
                'tender_type_id' => $payment->tender_type_id,
                'amount_minor' => (int) $payment->amount_minor,
            ])->values(),
            'created_at' => $this->created_at?->toIso8601String(),
            'received_at' => $this->received_at?->toIso8601String(),
            // XORD-107 (additive): the free bill this sale was closed as, or null.
            'free_bill' => PosFreeBillService::present($meta),
        ];

        if ($mismatch) {
            // Both figures, so the till can raise its reconciliation dialog
            // (POS-R081). A mismatch is a marker on a 201, never an error.
            $body['asserted_totals'] = $meta['asserted_totals'] ?? null;
        }

        return $body;
    }
}
