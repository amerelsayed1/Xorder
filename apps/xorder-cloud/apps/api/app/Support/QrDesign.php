<?php

namespace App\Support;

use App\Models\Restaurant;

/**
 * The restaurant's one QR design (docs/features/dynamic-qr, BR-11 to BR-15).
 *
 * Only the picture changes: nothing here ever touches what a code encodes
 * (BR-13). A restaurant that never saved a design has none, and
 * QrCodeService then renders today's plain black-and-white code unchanged.
 *
 * Scannability comes first (BR-12): a design is refused unless the dark
 * colours have at least 3:1 contrast against a lighter background, the
 * quiet zone is at least 2 modules, and a centre logo raises the error
 * correction to H.
 */
final class QrDesign
{
    public const VERSION = 1;

    public const STYLES = ['square', 'dot', 'round'];

    public const EYES = ['square', 'circle'];

    public const LOGOS = ['none', 'restaurant', 'upload'];

    public const GRADIENTS = ['vertical', 'horizontal', 'diagonal', 'inverse_diagonal', 'radial'];

    /**
     * 3:1, not WCAG's 4.5:1 for text (D8, 2026-12-15): phone scanners read
     * well below 4.5, and 4.5 refused a client's poster that already scans.
     */
    public const MIN_CONTRAST = 3.0;

    public const TAGLINE_MAX = 60;

    public const MIN_QUIET_ZONE = 2;

    public const MAX_QUIET_ZONE = 6;

    /** A centre logo never covers more than this share of the code's width (AC-17). */
    public const LOGO_SHARE = 0.2;

    public const CTA_MAX = 40;

    /**
     * Set from the restaurant when the design is read for one: its own logo
     * (used when `logo` is "restaurant") and the menu languages the frame's
     * call to action is written in (BR-18). Never part of the stored design.
     */
    public ?string $restaurantLogoUrl = null;

    /** @var list<string> */
    public array $languages = ['en'];

    private function __construct(
        public readonly string $fg,
        public readonly string $bg,
        public readonly ?string $gradientTo,
        public readonly string $gradientType,
        public readonly string $style,
        public readonly string $eye,
        public readonly ?string $eyeColor,
        public readonly string $logo,
        public readonly ?string $logoUrl,
        public readonly bool $frame,
        public readonly string $ctaEn,
        public readonly string $ctaAr,
        public readonly int $quietZone,
        public readonly string $taglineEn = '',
        public readonly string $taglineAr = '',
    ) {}

    /** The defaults the builder starts from: today's look, in a design. */
    public static function defaults(): array
    {
        return [
            'version' => self::VERSION,
            'fg' => '#000000',
            'bg' => '#FFFFFF',
            'gradient' => null,
            'style' => 'square',
            'eye' => 'square',
            'eye_color' => null,
            'logo' => 'none',
            'logo_url' => null,
            'frame' => false,
            'cta_en' => 'Scan to order',
            'cta_ar' => 'امسح للطلب',
            'quiet_zone' => self::MIN_QUIET_ZONE,
            'tagline_en' => '',
            'tagline_ar' => '',
        ];
    }

    /** The saved design, or null when the restaurant never designed its codes. */
    public static function of(Restaurant $restaurant): ?self
    {
        $stored = $restaurant->qr_design;

        return is_array($stored) && $stored !== [] ? self::fromArray($stored, $restaurant) : null;
    }

    /** Lenient read: unknown or broken values fall back to the defaults. */
    public static function fromArray(array $data, ?Restaurant $restaurant = null): self
    {
        $d = self::defaults();
        $hex = fn ($v, $fallback) => is_string($v) && self::isHex($v) ? strtoupper($v) : $fallback;
        $pick = fn ($v, array $allowed, $fallback) => in_array($v, $allowed, true) ? $v : $fallback;

        $gradient = is_array($data['gradient'] ?? null) ? $data['gradient'] : null;
        $gradientTo = $gradient ? $hex($gradient['to'] ?? null, null) : null;

        $logo = $pick($data['logo'] ?? null, self::LOGOS, $d['logo']);
        $logoUrl = is_string($data['logo_url'] ?? null) && $data['logo_url'] !== '' ? $data['logo_url'] : null;
        if ($logo === 'upload' && $logoUrl === null) {
            $logo = 'none';
        }

        $quiet = (int) ($data['quiet_zone'] ?? $d['quiet_zone']);

        $design = new self(
            fg: $hex($data['fg'] ?? null, $d['fg']),
            bg: $hex($data['bg'] ?? null, $d['bg']),
            gradientTo: $gradientTo,
            gradientType: $pick($gradient['type'] ?? null, self::GRADIENTS, 'diagonal'),
            style: $pick($data['style'] ?? null, self::STYLES, $d['style']),
            eye: $pick($data['eye'] ?? null, self::EYES, $d['eye']),
            eyeColor: $hex($data['eye_color'] ?? null, null),
            logo: $logo,
            logoUrl: $logo === 'upload' ? $logoUrl : null,
            frame: (bool) ($data['frame'] ?? $d['frame']),
            ctaEn: self::cta($data['cta_en'] ?? null, $d['cta_en']),
            ctaAr: self::cta($data['cta_ar'] ?? null, $d['cta_ar']),
            quietZone: max(self::MIN_QUIET_ZONE, min(self::MAX_QUIET_ZONE, $quiet)),
            taglineEn: self::tagline($data['tagline_en'] ?? null),
            taglineAr: self::tagline($data['tagline_ar'] ?? null),
        );

        if ($restaurant) {
            $design->restaurantLogoUrl = $restaurant->logo_url ?: null;
            $design->languages = ContentLanguages::of($restaurant)->enabled();
        }

        return $design;
    }

    /** Where the centre logo comes from, or null for none. */
    public function logoSource(): ?string
    {
        return match ($this->logo) {
            'restaurant' => $this->restaurantLogoUrl,
            'upload' => $this->logoUrl,
            default => null,
        };
    }

    public function toArray(): array
    {
        return [
            'version' => self::VERSION,
            'fg' => $this->fg,
            'bg' => $this->bg,
            'gradient' => $this->gradientTo ? ['to' => $this->gradientTo, 'type' => $this->gradientType] : null,
            'style' => $this->style,
            'eye' => $this->eye,
            'eye_color' => $this->eyeColor,
            'logo' => $this->logo,
            'logo_url' => $this->logoUrl,
            'frame' => $this->frame,
            'cta_en' => $this->ctaEn,
            'cta_ar' => $this->ctaAr,
            'quiet_zone' => $this->quietZone,
            'tagline_en' => $this->taglineEn,
            'tagline_ar' => $this->taglineAr,
        ];
    }

    public function hasLogo(): bool
    {
        return $this->logo !== 'none';
    }

    /** H with a centre logo (the logo hides modules), M otherwise (AC-17). */
    public function errorCorrection(): string
    {
        return $this->hasLogo() ? 'H' : 'M';
    }

    /**
     * The first scannability rule this design breaks, as a translation key,
     * or null when it is fine (BR-12). Every dark colour drawn on the code —
     * foreground, gradient end, corner colour — must be darker than the
     * background by at least 3:1 (MIN_CONTRAST); light-on-dark codes are refused.
     */
    public function scannabilityProblem(): ?string
    {
        foreach (array_filter([$this->fg, $this->gradientTo, $this->eyeColor]) as $dark) {
            if (self::luminance($dark) >= self::luminance($this->bg)) {
                return 'xorder.validation.qr_design_inverted';
            }
            if (self::contrastRatio($dark, $this->bg) < self::MIN_CONTRAST) {
                return 'xorder.validation.qr_design_low_contrast';
            }
        }

        return null;
    }

    /** WCAG 2.x contrast ratio between two #RRGGBB colours (1 to 21). */
    public static function contrastRatio(string $a, string $b): float
    {
        $la = self::luminance($a);
        $lb = self::luminance($b);

        return (max($la, $lb) + 0.05) / (min($la, $lb) + 0.05);
    }

    /** WCAG relative luminance of #RRGGBB. */
    public static function luminance(string $hex): float
    {
        [$r, $g, $b] = self::rgb($hex);
        $lin = function (int $c): float {
            $s = $c / 255;

            return $s <= 0.03928 ? $s / 12.92 : (($s + 0.055) / 1.055) ** 2.4;
        };

        return 0.2126 * $lin($r) + 0.7152 * $lin($g) + 0.0722 * $lin($b);
    }

    /** @return array{0:int,1:int,2:int} */
    public static function rgb(string $hex): array
    {
        $h = ltrim($hex, '#');

        return [hexdec(substr($h, 0, 2)), hexdec(substr($h, 2, 2)), hexdec(substr($h, 4, 2))];
    }

    public static function isHex(string $v): bool
    {
        return (bool) preg_match('/^#[0-9A-Fa-f]{6}$/', $v);
    }

    private static function tagline(mixed $v): string
    {
        return is_string($v) ? mb_substr(trim($v), 0, self::TAGLINE_MAX) : '';
    }

    private static function cta(mixed $v, string $fallback): string
    {
        if (! is_string($v)) {
            return $fallback;
        }
        $v = trim($v);

        return $v === '' ? $fallback : mb_substr($v, 0, self::CTA_MAX);
    }
}
