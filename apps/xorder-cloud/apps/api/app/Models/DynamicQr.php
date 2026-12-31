<?php

namespace App\Models;

use App\Models\Concerns\Auditable;
use App\Models\Concerns\BelongsToRestaurant;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

/**
 * A standalone dynamic QR code (docs/features/dynamic-qr, part C). Named
 * DynamicQr, not QrCode, to stay clear of the simple-qrcode facade.
 *
 * The code is issued once and never changes or comes back (BR-1). A table
 * destination is the table itself, not its token, so rotating the table's
 * QR never breaks a dynamic code that points at it (BR-4).
 */
class DynamicQr extends Model
{
    use Auditable, BelongsToRestaurant, SoftDeletes;

    public const TARGET_MENU = 'menu';

    public const TARGET_TABLE = 'table';

    public const TARGETS = [self::TARGET_MENU, self::TARGET_TABLE];

    public const CODE_LENGTH = 8;

    protected $fillable = ['label', 'target_type', 'dining_table_id', 'is_active'];

    /** Mirrors the column default, so a code just created reads as active. */
    protected $attributes = ['is_active' => true];

    protected function casts(): array
    {
        return ['is_active' => 'boolean'];
    }

    public function diningTable(): BelongsTo
    {
        return $this->belongsTo(DiningTable::class);
    }

    public function scanDays(): HasMany
    {
        return $this->hasMany(DynamicQrScanDay::class);
    }

    /**
     * Non-sequential and unique across the whole platform, from the same
     * look-alike-free alphabet as table tokens. Deleted codes count as taken
     * (withTrashed, and no tenant scope): a code is never reused.
     */
    public static function generateCode(?callable $candidate = null): string
    {
        $candidate ??= function (): string {
            $alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
            $max = strlen($alphabet) - 1;
            $code = '';
            for ($i = 0; $i < self::CODE_LENGTH; $i++) {
                $code .= $alphabet[random_int(0, $max)];
            }

            return $code;
        };

        do {
            $code = $candidate();
        } while (static::withoutGlobalScopes()->withTrashed()->where('code', $code)->exists());

        return $code;
    }

    /**
     * What the printed image encodes: the platform's own host, no restaurant
     * slug, so renaming the restaurant never breaks it (BR-2).
     */
    public function shortUrl(): string
    {
        return self::urlFor($this->code);
    }

    public static function urlFor(string $code): string
    {
        $domain = config('platform.menu_domain');
        if ($domain) {
            $scheme = config('platform.menu_secure', true) ? 'https' : 'http';
            $port = config('platform.menu_port');

            return "{$scheme}://{$domain}".($port ? ":{$port}" : '')."/q/{$code}";
        }

        return rtrim((string) config('app.url'), '/')."/q/{$code}";
    }
}
