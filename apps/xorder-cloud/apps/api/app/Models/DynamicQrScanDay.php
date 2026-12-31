<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * One dynamic code's scan count for one day (BR-7). Nothing about the person
 * scanning is stored: no address, no user agent (BR-8). Reached only through
 * its tenant-scoped DynamicQr.
 */
class DynamicQrScanDay extends Model
{
    public $timestamps = false;

    protected $fillable = ['dynamic_qr_id', 'day', 'scans'];

    protected function casts(): array
    {
        return ['day' => 'date', 'scans' => 'integer'];
    }

    public function dynamicQr(): BelongsTo
    {
        return $this->belongsTo(DynamicQr::class);
    }
}
