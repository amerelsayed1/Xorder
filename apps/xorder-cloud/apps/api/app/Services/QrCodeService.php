<?php

namespace App\Services;

use App\Models\DiningTable;
use App\Models\Restaurant;
use App\Support\QrDesign;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Intervention\Image\ImageManager;
use SimpleSoftwareIO\QrCode\Facades\QrCode;
use SimpleSoftwareIO\QrCode\Generator;
use Throwable;

class QrCodeService
{
    /** Logo PNGs decoded in this request, by path: a 120-table print reads the file once. */
    private array $logoCache = [];

    public function __construct(private readonly ImageManager $images) {}

    /**
     * Inline SVG string for on-screen preview (no image extension needed).
     *
     * Without a design (the default, and every caller that does not pass one:
     * Super Admin, the public diner QR, the tables export) this is exactly
     * the plain code it always was. With one, only the picture changes; the
     * encoded text is $url either way (dynamic-qr BR-13).
     */
    public function svgForUrl(string $url, int $size = 320, ?QrDesign $design = null): string
    {
        if ($design === null) {
            return (string) QrCode::format('svg')
                ->size($size)
                ->margin(1)
                ->errorCorrection('M')
                ->generate($url);
        }

        $logo = $this->logoPng($design);
        $svg = $this->uniqueGradientIds((string) $this->designed('svg', $size, $design, $logo !== null)->generate($url));

        if ($logo !== null) {
            $svg = $this->embedSvgLogo($svg, $size, $design, $logo);
        }

        return $design->frame ? $this->framedSvg($svg, $size, $design) : $svg;
    }

    /**
     * Binary PNG for download. A design's frame and call to action are not
     * drawn here: server-side Arabic text needs a shaping engine and fonts
     * the production image is not known to have (dynamic-qr TECHNICAL Q1).
     * The framed version is the SVG and the print templates.
     */
    public function pngForUrl(string $url, int $size = 600, ?QrDesign $design = null): string
    {
        if ($design === null) {
            return (string) QrCode::format('png')
                ->size($size)
                ->margin(2)
                ->errorCorrection('M')
                ->generate($url);
        }

        $logo = $this->logoPng($design);
        $generator = $this->designed('png', $size, $design, $logo !== null);
        if ($logo !== null) {
            $generator->mergeString($logo, QrDesign::LOGO_SHARE);
        }

        return (string) $generator->generate($url);
    }

    public function svg(Restaurant $restaurant, int $size = 320, ?QrDesign $design = null): string
    {
        return $this->svgForUrl($restaurant->publicUrl(), $size, $design);
    }

    public function png(Restaurant $restaurant, int $size = 600, ?QrDesign $design = null): string
    {
        return $this->pngForUrl($restaurant->publicUrl(), $size, $design);
    }

    public function downloadFilename(Restaurant $restaurant): string
    {
        return "qr-{$restaurant->slug}.png";
    }

    public function tableDownloadFilename(DiningTable $table): string
    {
        return "qr-table-{$table->public_token}.png";
    }

    /**
     * File name for a single table's QR inside a multi-table ZIP. Includes the
     * (slugged) label so the printed sheets are identifiable, and the token to
     * keep entries unique when two tables share a label.
     */
    public function tableZipEntryName(DiningTable $table): string
    {
        $label = Str::slug($table->label) ?: 'table';

        return "qr-{$label}-{$table->public_token}.png";
    }

    /**
     * Whether the design's logo can actually be used; the builder shows a
     * warning when it cannot, and the codes render without it.
     */
    public function logoUsable(QrDesign $design): bool
    {
        return ! $design->hasLogo() || $this->logoPng($design) !== null;
    }

    /** Whether a logo URL points into this platform's uploads (BR-14). */
    public function isUploadsUrl(?string $url): bool
    {
        return $this->uploadsPath($url) !== null;
    }

    /** The generator with every design option applied (AC-16, AC-17). */
    private function designed(string $format, int $size, QrDesign $design, bool $withLogo): Generator
    {
        [$fr, $fg, $fb] = QrDesign::rgb($design->fg);
        [$br, $bgG, $bb] = QrDesign::rgb($design->bg);

        $generator = (new Generator)
            ->format($format)
            ->size($size)
            ->margin($design->quietZone)
            // H only when a logo really hides modules; a logo that could not
            // be loaded leaves the code at M, like no logo (spec §9).
            ->errorCorrection($withLogo ? 'H' : 'M')
            ->color($fr, $fg, $fb)
            ->backgroundColor($br, $bgG, $bb)
            ->eye($design->eye);

        match ($design->style) {
            'dot' => $generator->style('dot', 0.8),
            'round' => $generator->style('round', 0.5),
            default => $generator->style('square'),
        };

        if ($design->gradientTo) {
            [$tr, $tg, $tb] = QrDesign::rgb($design->gradientTo);
            $generator->gradient($fr, $fg, $fb, $tr, $tg, $tb, $design->gradientType);
        }

        if ($design->eyeColor) {
            [$er, $eg, $eb] = QrDesign::rgb($design->eyeColor);
            foreach ([0, 1, 2] as $eye) {
                $generator->eyeColor($eye, $er, $eg, $eb, $er, $eg, $eb);
            }
        }

        return $generator;
    }

    /**
     * The design's logo as a small PNG, or null when there is none or it
     * cannot be used. Read only from the uploads disk: a logo URL that does
     * not point into it is never fetched (BR-14).
     */
    private function logoPng(QrDesign $design): ?string
    {
        $path = $this->uploadsPath($design->logoSource());
        if ($path === null) {
            return null;
        }
        if (array_key_exists($path, $this->logoCache)) {
            return $this->logoCache[$path];
        }

        return $this->logoCache[$path] = $this->decodeLogo($path);
    }

    private function decodeLogo(string $path): ?string
    {
        try {
            $disk = Storage::disk(config('platform.uploads.disk', 'public'));
            if (! $disk->exists($path)) {
                return null;
            }

            $image = $this->images->decodeBinary((string) $disk->get($path));
            // Small: it covers at most 20% of the code, and it rides inside
            // every table's SVG in a print run.
            $image->scaleDown(width: 160, height: 160);

            return (string) $image->encodeUsingFileExtension('png');
        } catch (Throwable) {
            return null;
        }
    }

    /** Map a stored upload URL back to its path on the uploads disk. */
    private function uploadsPath(?string $url): ?string
    {
        if (! is_string($url) || $url === '') {
            return null;
        }

        $disk = Storage::disk(config('platform.uploads.disk', 'public'));
        $probe = $disk->url('x');
        $prefix = substr((string) parse_url($probe, PHP_URL_PATH), 0, -1); // drop "x", keep the slash
        $path = (string) parse_url($url, PHP_URL_PATH);

        if ($prefix === '' || ! str_starts_with($path, $prefix)) {
            return null;
        }

        // Same host as the disk's own URLs (or the app's, for a relative
        // disk URL): a look-alike path on another site is refused.
        $host = parse_url($url, PHP_URL_HOST);
        $ownHost = parse_url($probe, PHP_URL_HOST) ?: parse_url((string) config('app.url'), PHP_URL_HOST);
        if ($host !== null && $host !== $ownHost) {
            return null;
        }

        $relative = rawurldecode(substr($path, strlen($prefix)));

        return $relative === '' || str_contains($relative, '..') ? null : $relative;
    }

    /**
     * The library merges a logo only into PNG, so the SVG gets one here: a
     * background-coloured square at the centre, at most LOGO_SHARE of the
     * width, with the logo inset in it.
     */
    /**
     * The renderer names every gradient "g1". When two codes share a page
     * (builder preview + dynamic list, a print sheet of tables) each url(#g1)
     * resolves to the first one in the document; if that one is hidden the
     * modules do not paint at all. Give each SVG its own ids.
     */
    private function uniqueGradientIds(string $svg): string
    {
        if (! preg_match_all('/\bid="(g\d+)"/', $svg, $m)) {
            return $svg;
        }
        $prefix = 'qr'.bin2hex(random_bytes(4)).'-';
        foreach (array_unique($m[1]) as $id) {
            $svg = str_replace(['id="'.$id.'"', 'url(#'.$id.')'], ['id="'.$prefix.$id.'"', 'url(#'.$prefix.$id.')'], $svg);
        }

        return $svg;
    }

    private function embedSvgLogo(string $svg, int $size, QrDesign $design, string $logoPng): string
    {
        $box = round($size * QrDesign::LOGO_SHARE, 2);
        $xy = round(($size - $box) / 2, 2);
        $pad = round($box * 0.08, 2);
        $inner = round($box - 2 * $pad, 2);
        $data = 'data:image/png;base64,'.base64_encode($logoPng);

        $overlay = sprintf(
            '<g data-qr-logo="1"><rect x="%1$s" y="%1$s" width="%2$s" height="%2$s" rx="%3$s" fill="%4$s"/>'
            .'<image x="%5$s" y="%5$s" width="%6$s" height="%6$s" preserveAspectRatio="xMidYMid meet" href="%7$s" xlink:href="%7$s"/></g>',
            $xy, $box, round($box * 0.12, 2), $design->bg, $xy + $pad, $inner, $data,
        );

        if (! str_contains($svg, 'xmlns:xlink')) {
            $svg = preg_replace('/<svg\b/', '<svg xmlns:xlink="http://www.w3.org/1999/xlink"', $svg, 1);
        }

        return (string) preg_replace('~</svg>\s*$~', $overlay.'</svg>', $svg, 1);
    }

    /**
     * The code inside a rounded frame in the foreground colour, with the call
     * to action under it in each of the menu's languages (BR-18). The text is
     * left to the viewer's renderer (browser or print), which shapes Arabic.
     */
    private function framedSvg(string $qrSvg, int $size, QrDesign $design): string
    {
        $pad = round($size * 0.05, 2);
        $lines = [];
        foreach ($design->languages as $lang) {
            $lines[] = $lang === 'ar'
                ? ['text' => $design->ctaAr, 'dir' => 'rtl', 'lang' => 'ar']
                : ['text' => $design->ctaEn, 'dir' => 'ltr', 'lang' => 'en'];
        }

        $font = round($size * 0.075, 2);
        $lineH = round($font * 1.45, 2);
        $band = round($lineH * count($lines) + $pad, 2);
        $w = round($size + 2 * $pad, 2);
        $h = round($size + 2 * $pad + $band, 2);

        $inner = preg_replace('/^\s*<\?xml[^>]*\?>\s*/', '', $qrSvg);
        $inner = preg_replace('/<svg\b/', sprintf('<svg x="%s" y="%s"', $pad, $pad), (string) $inner, 1);

        $text = '';
        foreach ($lines as $i => $line) {
            $y = round($size + 2 * $pad + $lineH * ($i + 0.72), 2);
            $text .= sprintf(
                '<text x="%s" y="%s" text-anchor="middle" direction="%s" xml:lang="%s" font-family="Cairo, Tajawal, \'Noto Sans Arabic\', Arial, sans-serif" font-size="%s" font-weight="700" fill="%s">%s</text>',
                round($w / 2, 2), $y, $line['dir'], $line['lang'], $font, $design->bg,
                htmlspecialchars($line['text'], ENT_XML1 | ENT_QUOTES, 'UTF-8'),
            );
        }

        return sprintf(
            '<?xml version="1.0" encoding="UTF-8"?>'."\n"
            .'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" version="1.1" width="%1$s" height="%2$s" viewBox="0 0 %1$s %2$s" data-qr-frame="1">'
            .'<rect x="0" y="0" width="%1$s" height="%2$s" rx="%3$s" fill="%4$s"/>'
            .'<rect x="%5$s" y="%5$s" width="%6$s" height="%6$s" rx="%7$s" fill="%8$s"/>'
            .'%9$s%10$s</svg>',
            $w, $h, round($pad * 1.6, 2), $design->fg, round($pad / 2, 2), round($size + $pad, 2), round($pad, 2), $design->bg,
            $inner, $text,
        );
    }
}
