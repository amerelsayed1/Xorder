<?php

namespace App\Http\Requests\Dashboard;

/**
 * Same shape as a saved design, but the preview still draws a design that
 * fails the scannability rules, so the owner sees why it would be refused.
 */
class PreviewQrDesignRequest extends UpdateQrDesignRequest
{
    protected bool $enforceScannability = false;
}
