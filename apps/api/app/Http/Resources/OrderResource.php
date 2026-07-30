<?php

namespace App\Http\Resources;

use App\Models\Order;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @mixin Order
 */
class OrderResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'code' => $this->code(),
            'status' => $this->status->value,
            'items' => $this->items,
            'total' => $this->total,
            'currency' => $this->currency,
            'customer_name' => $this->customer_name,
            'customer_phone' => $this->customer_phone,
            'customer_id' => $this->customer_id,
            'table_id' => $this->table_id,
            'order_type' => $this->order_type,
            'address' => $this->whenLoaded('customerAddress', fn () => $this->customerAddress?->address),
            'note' => $this->note,
            'source' => $this->source,
            'needs_review' => $this->isFlaggedForReview(),
            'review_reason' => $this->review_reason,
            'reviewed_at' => $this->reviewed_at?->toIso8601String(),
            'created_at' => $this->created_at?->toIso8601String(),
            'updated_at' => $this->updated_at?->toIso8601String(),
        ];
    }
}
