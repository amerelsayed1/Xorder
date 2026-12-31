<?php

namespace App\Http\Requests\Dashboard;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

/** The branch a waiter's phone works in; null is the whole restaurant (XORD-203). */
class UpdateWaiterDeviceBranchRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    /** @return array<string,mixed> */
    public function rules(): array
    {
        return [
            // Must be sent: a body without it is a mistake, not "every branch".
            'branch_id' => [
                'present', 'nullable', 'integer',
                Rule::exists('branches', 'id')
                    ->where('restaurant_id', $this->user()->restaurant_id)
                    ->where('is_active', true),
            ],
        ];
    }
}
