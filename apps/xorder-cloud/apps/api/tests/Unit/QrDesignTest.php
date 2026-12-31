<?php

namespace Tests\Unit;

use App\Support\QrDesign;
use PHPUnit\Framework\TestCase;

/**
 * dynamic-qr BR-11 / BR-12: the stored QR design and its scannability rules.
 */
class QrDesignTest extends TestCase
{
    public function test_defaults_are_black_on_white_square_without_logo_or_frame(): void
    {
        $d = QrDesign::fromArray([]);

        $this->assertSame('#000000', $d->fg);
        $this->assertSame('#FFFFFF', $d->bg);
        $this->assertSame('square', $d->style);
        $this->assertSame('square', $d->eye);
        $this->assertFalse($d->hasLogo());
        $this->assertFalse($d->frame);
        $this->assertSame('M', $d->errorCorrection());
        $this->assertNull($d->scannabilityProblem());
    }

    public function test_a_logo_raises_error_correction_to_h(): void
    {
        $this->assertSame('H', QrDesign::fromArray(['logo' => 'restaurant'])->errorCorrection());
        $this->assertSame('M', QrDesign::fromArray(['logo' => 'none'])->errorCorrection());
    }

    public function test_an_upload_logo_without_a_url_falls_back_to_none(): void
    {
        $this->assertFalse(QrDesign::fromArray(['logo' => 'upload'])->hasLogo());
    }

    public function test_contrast_ratio_matches_wcag_reference_values(): void
    {
        $this->assertEqualsWithDelta(21.0, QrDesign::contrastRatio('#000000', '#FFFFFF'), 0.01);
        $this->assertEqualsWithDelta(1.0, QrDesign::contrastRatio('#777777', '#777777'), 0.01);
        $this->assertEqualsWithDelta(4.48, QrDesign::contrastRatio('#777777', '#FFFFFF'), 0.01);
    }

    public function test_low_contrast_is_refused(): void
    {
        $this->assertSame(
            'xorder.validation.qr_design_low_contrast',
            QrDesign::fromArray(['fg' => '#999999', 'bg' => '#FFFFFF'])->scannabilityProblem(),
        );
        // 2.85:1 is under the 3:1 minimum; #777777 (4.48:1) is now accepted (D8).
        $this->assertNull(QrDesign::fromArray(['fg' => '#777777', 'bg' => '#FFFFFF'])->scannabilityProblem());
        // Yellow on white: a brand colour that cannot be a QR foreground.
        $this->assertNotNull(QrDesign::fromArray(['fg' => '#F5C400'])->scannabilityProblem());
    }

    public function test_light_on_dark_is_refused_even_with_high_contrast(): void
    {
        $this->assertSame(
            'xorder.validation.qr_design_inverted',
            QrDesign::fromArray(['fg' => '#FFFFFF', 'bg' => '#000000'])->scannabilityProblem(),
        );
    }

    public function test_gradient_end_and_corner_colour_must_also_pass(): void
    {
        $this->assertNotNull(QrDesign::fromArray([
            'fg' => '#1A2B5C', 'gradient' => ['to' => '#DDDDDD', 'type' => 'diagonal'],
        ])->scannabilityProblem());

        $this->assertNotNull(QrDesign::fromArray([
            'fg' => '#1A2B5C', 'eye_color' => '#EEEEEE',
        ])->scannabilityProblem());

        $this->assertNull(QrDesign::fromArray([
            'fg' => '#1A2B5C', 'gradient' => ['to' => '#7A1030', 'type' => 'radial'], 'eye_color' => '#B00020',
        ])->scannabilityProblem());
    }

    public function test_quiet_zone_is_never_below_two_modules(): void
    {
        $this->assertSame(2, QrDesign::fromArray(['quiet_zone' => 0])->quietZone);
        $this->assertSame(6, QrDesign::fromArray(['quiet_zone' => 50])->quietZone);
    }

    public function test_round_trip_keeps_every_field(): void
    {
        $in = [
            'version' => 1, 'fg' => '#1A2B5C', 'bg' => '#FFF8E7',
            'gradient' => ['to' => '#7A1030', 'type' => 'radial'],
            'style' => 'dot', 'eye' => 'circle', 'eye_color' => '#B00020',
            'logo' => 'upload', 'logo_url' => '/storage/qr-logos/a.webp',
            'frame' => true, 'cta_en' => 'Scan me', 'cta_ar' => 'امسح', 'quiet_zone' => 3,
            'tagline_en' => 'Place to recharge', 'tagline_ar' => 'مكان لتجديد طاقتك',
        ];

        $this->assertSame($in, QrDesign::fromArray($in)->toArray());
    }

    public function test_unknown_values_fall_back_to_defaults(): void
    {
        $d = QrDesign::fromArray(['fg' => 'red', 'style' => 'hearts', 'eye' => 'star', 'cta_en' => '   ']);

        $this->assertSame('#000000', $d->fg);
        $this->assertSame('square', $d->style);
        $this->assertSame('square', $d->eye);
        $this->assertSame('Scan to order', $d->ctaEn);
    }

    /** D8: a client's printed rust-on-grey poster (4.18:1) must be accepted. */
    public function test_three_to_one_is_the_minimum_contrast(): void
    {
        $this->assertSame(3.0, QrDesign::MIN_CONTRAST);
        $this->assertNull(QrDesign::fromArray(['fg' => '#C8513A', 'bg' => '#F7F7F7'])->scannabilityProblem());
        $this->assertNotNull(QrDesign::fromArray(['fg' => '#F5C400', 'bg' => '#FFFFFF'])->scannabilityProblem());
    }

    /** AC-26: a design saved before the print text existed has no tagline and the footer on. */
    public function test_a_design_saved_before_the_print_text_has_no_tagline_and_the_footer_on(): void
    {
        $d = QrDesign::fromArray(['fg' => '#1A2B5C', 'bg' => '#FFFFFF', 'style' => 'dot']);

        $this->assertSame('', $d->taglineEn);
        $this->assertSame('', $d->taglineAr);
        $this->assertArrayNotHasKey('powered_by', $d->toArray());
    }

    /** D10: an old saved footer switch is dropped; the footer cannot be hidden. */
    public function test_an_old_footer_switch_is_dropped(): void
    {
        $this->assertArrayNotHasKey('powered_by', QrDesign::fromArray(['powered_by' => false])->toArray());
    }

    /** D9: there is one print layout; an old `layout` key is dropped on read. */
    public function test_a_long_tagline_is_cut_and_an_old_layout_key_is_dropped(): void
    {
        $d = QrDesign::fromArray(['layout' => 'block', 'tagline_en' => '  '.str_repeat('a', 80).'  ']);

        $this->assertArrayNotHasKey('layout', $d->toArray());
        $this->assertSame(QrDesign::TAGLINE_MAX, mb_strlen($d->taglineEn));
    }
}
