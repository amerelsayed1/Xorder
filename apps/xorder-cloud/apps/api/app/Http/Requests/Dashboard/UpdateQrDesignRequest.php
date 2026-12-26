<?php

namespace App\Http\Requests\Dashboard;

use App\Services\QrCodeService;
use App\Support\QrDesign;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Validator;

/**
 * The restaurant's QR design (dynamic-qr BR-11, BR-12, BR-14). Authorisation
 * is the route's `can:settings.update`; the restaurant is always the signed-in
 * user's, never an id from the request.
 */
class UpdateQrDesignRequest extends FormRequest
{
    /** The preview renders a design even when it would be refused on save. */
    protected bool $enforceScannability = true;

    public function authorize(): bool
    {
        return true;
    }

    public function rules(): array
    {
        $hex = 'regex:/^#[0-9A-Fa-f]{6}$/';

        return [
            'fg' => ['required', 'string', $hex],
            'bg' => ['required', 'string', $hex],
            'gradient' => ['nullable', 'array'],
            'gradient.to' => ['required_with:gradient', 'string', $hex],
            'gradient.type' => ['required_with:gradient', Rule::in(QrDesign::GRADIENTS)],
            'style' => ['required', Rule::in(QrDesign::STYLES)],
            'eye' => ['required', Rule::in(QrDesign::EYES)],
            'eye_color' => ['nullable', 'string', $hex],
            'logo' => ['required', Rule::in(QrDesign::LOGOS)],
            'logo_url' => ['nullable', 'required_if:logo,upload', 'string', 'max:2048'],
            'frame' => ['required', 'boolean'],
            'cta_en' => ['nullable', 'string', 'max:'.QrDesign::CTA_MAX],
            'cta_ar' => ['nullable', 'string', 'max:'.QrDesign::CTA_MAX],
            'quiet_zone' => ['required', 'integer', 'min:'.QrDesign::MIN_QUIET_ZONE, 'max:'.QrDesign::MAX_QUIET_ZONE],
            // Print text (BR-22, BR-23). Optional so a client that never sends
            // them keeps working; missing = no tagline, footer on. There is one
            // print layout, Brand hero (D9), so there is nothing to choose, and the
            // "Powered by Xorder" footer is always printed (D10): no switch.
            'tagline_en' => ['nullable', 'string', 'max:'.QrDesign::TAGLINE_MAX],
            'tagline_ar' => ['nullable', 'string', 'max:'.QrDesign::TAGLINE_MAX],
        ];
    }

    public function withValidator(Validator $validator): void
    {
        $validator->after(function (Validator $v) {
            if ($v->errors()->isNotEmpty()) {
                return;
            }

            if ($this->input('logo') === 'upload'
                && ! app(QrCodeService::class)->isUploadsUrl($this->input('logo_url'))) {
                $v->errors()->add('logo_url', __('xorder.validation.qr_design_logo_url'));
            }

            if ($this->enforceScannability
                && ($problem = QrDesign::fromArray($this->validated())->scannabilityProblem())) {
                $v->errors()->add('fg', __($problem));
            }
        });
    }

    public function design(): QrDesign
    {
        return QrDesign::fromArray($this->validated(), $this->user()->restaurant);
    }
}
