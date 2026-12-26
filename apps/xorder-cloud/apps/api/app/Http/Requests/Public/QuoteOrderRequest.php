<?php

namespace App\Http\Requests\Public;

/**
 * XORD-083: the diner's cart, to be priced with the table's tax and service
 * before it is sent. The same lines as an order (and the same "please
 * refresh" for an old menu tab), and the table session it is for; nothing
 * about the customer, since nothing is recorded.
 */
class QuoteOrderRequest extends StoreOrderRequest
{
    public function rules(): array
    {
        $order = parent::rules();

        return array_intersect_key($order, array_flip([
            'items', 'items.*.kind', 'items.*.menu_item_id', 'items.*.combo_id',
            'items.*.option_ids', 'items.*.option_ids.*', 'items.*.qty', 'items.*.note', 'lang',
        ])) + [
            'session_token' => ['required', 'string', 'size:40'],
        ];
    }
}
