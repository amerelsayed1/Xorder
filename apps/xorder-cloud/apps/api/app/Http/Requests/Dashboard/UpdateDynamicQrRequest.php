<?php

namespace App\Http\Requests\Dashboard;

use App\Models\DynamicQr;

/** Rename, retarget, enable or disable: every field optional. */
class UpdateDynamicQrRequest extends StoreDynamicQrRequest
{
    protected bool $partial = true;

    protected function targetType(): ?string
    {
        if ($this->has('target_type')) {
            return $this->input('target_type');
        }

        // A table id alone retargets within tables; validate it the same way.
        $qr = $this->route('dynamicQr');

        return $this->has('dining_table_id') && $qr instanceof DynamicQr ? $qr->target_type : null;
    }

    public function changes(): array
    {
        $data = parent::changes();
        $qr = $this->route('dynamicQr');
        $target = $data['target_type'] ?? ($qr instanceof DynamicQr ? $qr->target_type : null);

        // A table id is written only when the code (still) opens a table, and
        // only after withValidator checked it against this restaurant. On a
        // menu code a stray id is dropped, never stored (review finding 1).
        if ($target === DynamicQr::TARGET_TABLE) {
            if ($this->has('dining_table_id')) {
                $data['dining_table_id'] = (int) $this->input('dining_table_id');
            }
        } else {
            $data['dining_table_id'] = null;
        }

        return $data;
    }
}
