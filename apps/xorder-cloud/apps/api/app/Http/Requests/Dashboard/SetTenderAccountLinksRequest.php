<?php

namespace App\Http\Requests\Dashboard;

use App\Models\FinancialAccount;
use App\Models\TenderAccountDefault;
use App\Models\TenderAccountLink;
use App\Models\TenderType;
use Illuminate\Contracts\Validation\Validator;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

/**
 * payment-method-multiple-accounts: replace the set of accounts one payment
 * method may pay into. An empty list unlinks them all.
 *
 * The gate is the route's `can:finance.accounts`, as for a default. Every id is
 * looked up inside the caller's restaurant. An account that is NEWLY linked
 * must be active and of a kind the method pays into
 * (`FinancialAccount::KINDS_FOR_TENDER`); one that is already linked may stay
 * as it is, so a pairing saved before a rule is never dropped by an unrelated
 * save. The set must keep every account that is a default of this method:
 * choose another default first.
 */
class SetTenderAccountLinksRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    public function rules(): array
    {
        $tenant = $this->user()->restaurant_id;

        return [
            'tender_type_id' => [
                'required', 'integer',
                Rule::exists('tender_types', 'id')->where('restaurant_id', $tenant),
            ],
            'financial_account_ids' => ['present', 'array', 'max:50'],
            'financial_account_ids.*' => [
                'integer', 'distinct',
                Rule::exists('financial_accounts', 'id')->where('restaurant_id', $tenant),
            ],
        ];
    }

    public function after(): array
    {
        return [function (Validator $validator): void {
            if ($validator->errors()->isNotEmpty()) {
                return;
            }

            $methodId = (int) $this->input('tender_type_id');
            $wanted = array_map('intval', $this->input('financial_account_ids', []));

            $held = TenderAccountDefault::where('tender_type_id', $methodId)->pluck('financial_account_id')->all();

            if (array_diff($held, $wanted) !== []) {
                $validator->errors()->add('financial_account_ids', __('xorder.validation.account_link_is_default'));

                return;
            }

            $already = TenderAccountLink::where('tender_type_id', $methodId)->pluck('financial_account_id')->all();
            $added = array_values(array_diff($wanted, $already));

            if ($added === []) {
                return;
            }

            $method = TenderType::find($methodId);

            foreach (FinancialAccount::whereIn('id', $added)->get() as $account) {
                if (! $account->is_active) {
                    $validator->errors()->add('financial_account_ids', __('xorder.validation.account_inactive'));

                    return;
                }

                if ($method && ! $account->fitsTender($method->kind)) {
                    $validator->errors()->add('financial_account_ids', __('xorder.validation.account_kind_mismatch'));

                    return;
                }
            }
        }];
    }

    public function messages(): array
    {
        return [
            'tender_type_id.exists' => __('xorder.validation.account_tender'),
            'financial_account_ids.*.exists' => __('xorder.validation.account_missing'),
        ];
    }
}
