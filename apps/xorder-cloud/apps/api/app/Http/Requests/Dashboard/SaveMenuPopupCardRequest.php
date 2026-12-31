<?php

namespace App\Http\Requests\Dashboard;

use App\Http\Requests\Concerns\NormalizesNumericInput;
use App\Http\Requests\Concerns\PreservesDisabledLanguages;
use App\Models\MenuPopupCard;
use App\Models\MenuPopupCardLine;
use App\Services\MenuPopupService;
use App\Support\ContentLanguages;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Validator;

/** Create (POST) and full update (PUT) of one menu popup card. */
class SaveMenuPopupCardRequest extends FormRequest
{
    use NormalizesNumericInput;
    use PreservesDisabledLanguages {
        validated as private validatedKeepingHiddenText;
    }

    public function authorize(): bool
    {
        return $this->user()?->can($this->isMethod('post') ? 'menu.create' : 'menu.update') ?? false;
    }

    /** @return list<string> */
    protected function numericInputKeys(): array
    {
        return ['price', 'lines.*.quantity'];
    }

    /** @return list<string> */
    protected function translatedFields(): array
    {
        return ['title', 'text', 'benefit'];
    }

    /**
     * An optional text sent empty is emptied in both languages. Guests fall back
     * to the switched-off language, so one kept there would go on showing: a deal
     * just made free would still say "Half price". The form shows that fallback
     * text to the owner, so empty here is always a choice.
     */
    public function validated($key = null, $default = null)
    {
        $data = $this->validatedKeepingHiddenText();
        $enabled = ContentLanguages::of($this->user()->restaurant)->enabled();

        foreach (['text', 'benefit'] as $field) {
            $sent = array_intersect_key($data, array_flip(array_map(fn (string $lang) => "{$field}_{$lang}", $enabled)));
            if ($sent !== [] && array_filter($sent, filled(...)) === []) {
                $data["{$field}_ar"] = $data["{$field}_en"] = null;
            }
        }

        return $key === null ? $data : data_get($data, $key, $default);
    }

    public function rules(): array
    {
        return [
            'type' => ['required', Rule::in(MenuPopupCard::TYPES)],
            'title_ar' => ['nullable', 'string', 'max:150'],
            'title_en' => ['nullable', 'string', 'max:150'],
            'text_ar' => ['nullable', 'string', 'max:500'],
            'text_en' => ['nullable', 'string', 'max:500'],
            'benefit_ar' => ['nullable', 'string', 'max:120'],
            'benefit_en' => ['nullable', 'string', 'max:120'],
            'image_url' => ['nullable', 'string', 'max:2048'],
            'price' => ['nullable', 'required_if:type,'.MenuPopupCard::COMBO, 'numeric', 'min:0.01', 'max:9999999.99'],
            'is_active' => ['sometimes', 'boolean'],
            // Wall-clock time in the restaurant's timezone, as typed.
            'starts_at' => ['nullable', 'date_format:'.MenuPopupService::LOCAL_FORMAT, 'after:2000-01-01', 'before:2100-01-01'],
            'ends_at' => ['nullable', 'date_format:'.MenuPopupService::LOCAL_FORMAT, 'after:2000-01-01', 'before:2100-01-01'],

            'lines' => ['required', 'array', 'list', 'min:1', 'max:10'],
            'lines.*.role' => ['required', Rule::in([MenuPopupCardLine::ITEM, MenuPopupCardLine::BUY, MenuPopupCardLine::GET])],
            // Must be a live item of THIS restaurant.
            'lines.*.menu_item_id' => [
                'nullable', 'integer',
                Rule::exists('menu_items', 'id')
                    ->where('restaurant_id', $this->user()->restaurant_id)
                    ->whereNull('deleted_at'),
            ],
            'lines.*.name_ar' => ['nullable', 'string', 'max:150'],
            'lines.*.name_en' => ['nullable', 'string', 'max:150'],
            'lines.*.quantity' => ['sometimes', 'integer', 'min:1', 'max:99'],
        ];
    }

    public function messages(): array
    {
        return [
            'lines.required' => __('xorder.validation.menu_popup_items_required'),
            'lines.min' => __('xorder.validation.menu_popup_items_required'),
            'lines.*.menu_item_id.exists' => __('xorder.validation.menu_popup_item_gone'),
        ];
    }

    public function withValidator(Validator $validator): void
    {
        $validator->after(function (Validator $validator) {
            // The checks below read the shape the rules above guarantee.
            if ($validator->errors()->isNotEmpty()) {
                return;
            }

            $this->checkTitle($validator);
            $this->checkLines($validator);
            $this->checkDates($validator);
        });
    }

    private function checkTitle(Validator $validator): void
    {
        if ($this->input('type') === MenuPopupCard::BEST_SELLER) {
            return;
        }

        $blame = ContentLanguages::of($this->user()->restaurant)
            ->missingName($this->input('title_ar'), $this->input('title_en'), true);

        if ($blame !== null) {
            $validator->errors()->add(str_replace('name_', 'title_', $blame), __('xorder.validation.menu_popup_title_required'));
        }
    }

    private function checkLines(Validator $validator): void
    {
        $lines = $this->input('lines');
        $languages = ContentLanguages::of($this->user()->restaurant);
        $roles = array_count_values(array_column($lines, 'role'));

        $shapeOk = match ($this->input('type')) {
            MenuPopupCard::BEST_SELLER => count($lines) === 1
                && ($roles[MenuPopupCardLine::ITEM] ?? 0) === 1
                && filled($lines[0]['menu_item_id'] ?? null),
            MenuPopupCard::DEAL => isset($roles[MenuPopupCardLine::BUY], $roles[MenuPopupCardLine::GET])
                && ! isset($roles[MenuPopupCardLine::ITEM]),
            default => count($lines) === ($roles[MenuPopupCardLine::ITEM] ?? 0),
        };

        if (! $shapeOk) {
            $validator->errors()->add('lines', __('xorder.validation.menu_popup_lines_'.$this->input('type')));

            return;
        }

        foreach ($lines as $i => $line) {
            $typed = filled($line['name_ar'] ?? null) || filled($line['name_en'] ?? null);

            if (filled($line['menu_item_id'] ?? null)) {
                if ($typed) {
                    $validator->errors()->add("lines.$i.menu_item_id", __('xorder.validation.menu_popup_item_or_name'));
                }

                continue;
            }

            $blame = $languages->missingName($line['name_ar'] ?? null, $line['name_en'] ?? null, true);
            if ($blame !== null) {
                $validator->errors()->add("lines.$i.$blame", __('xorder.validation.menu_popup_item_or_name'));
            }
        }
    }

    private function checkDates(Validator $validator): void
    {
        $restaurant = $this->user()->restaurant;
        $card = $this->route('card');

        // A date left out of an update keeps its stored value.
        [$start, $end] = array_map(
            fn (string $field) => $this->has($field)
                ? MenuPopupService::toUtc($restaurant, $this->input($field))
                : ($card instanceof MenuPopupCard ? $card->{$field} : null),
            ['starts_at', 'ends_at'],
        );

        if ($start !== null && $end !== null && $end->lessThanOrEqualTo($start)) {
            $validator->errors()->add('ends_at', __('xorder.validation.menu_popup_end_after_start'));
        }
    }
}
