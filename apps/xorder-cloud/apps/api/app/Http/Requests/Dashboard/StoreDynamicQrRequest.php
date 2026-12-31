<?php

namespace App\Http\Requests\Dashboard;

use App\Models\DiningTable;
use App\Models\DynamicQr;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Validator;

/**
 * A dynamic QR code's label and destination (dynamic-qr D3: the menu or one
 * of this restaurant's tables, never a free URL, so there is no open
 * redirect). Authorisation is the route's `can:settings.update`.
 */
class StoreDynamicQrRequest extends FormRequest
{
    protected bool $partial = false;

    public function authorize(): bool
    {
        return true;
    }

    public function rules(): array
    {
        $required = $this->partial ? 'sometimes' : 'required';

        return [
            'label' => [$required, 'string', 'max:120'],
            'target_type' => [$required, Rule::in(DynamicQr::TARGETS)],
            'dining_table_id' => ['nullable', 'integer'],
            'is_active' => ['sometimes', 'boolean'],
        ];
    }

    public function withValidator(Validator $validator): void
    {
        $validator->after(function (Validator $v) {
            if ($v->errors()->isNotEmpty() || $this->targetType() !== DynamicQr::TARGET_TABLE) {
                return;
            }

            if (! $this->filled('dining_table_id')) {
                $v->errors()->add('dining_table_id', __('xorder.validation.dynamic_qr_table_required'));

                return;
            }

            $restaurant = $this->user()->restaurant;
            // Tenant-scoped query: another restaurant's table is simply not
            // found (AC-12). A table destination needs table_management on.
            $ok = $restaurant->hasFeature('table_management')
                && DiningTable::query()->whereKey($this->integer('dining_table_id'))->exists();

            if (! $ok) {
                $v->errors()->add('dining_table_id', __('xorder.validation.dynamic_qr_table_unavailable'));
            }
        });
    }

    /** The target after this request: the sent one, or the code's current one. */
    protected function targetType(): ?string
    {
        return $this->input('target_type');
    }

    /** @return array<string,mixed> The attributes to write. */
    public function changes(): array
    {
        $data = $this->validated();
        if (array_key_exists('target_type', $data)) {
            $data['dining_table_id'] = $data['target_type'] === DynamicQr::TARGET_TABLE
                ? (int) $this->input('dining_table_id')
                : null;
        }

        return $data;
    }
}
