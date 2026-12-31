<?php

namespace App\Models;

use App\Models\Concerns\Auditable;
use App\Models\Concerns\BelongsToRestaurant;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * An account a payment method may pay into (payment-method-multiple-accounts,
 * extends XORD-015). A method can hold several; which one is the default is a
 * `TenderAccountDefault`, and a default is always one of the method's links.
 *
 * A link has no branch: the account's own `branch_id` decides where it is
 * offered.
 */
class TenderAccountLink extends Model
{
    use Auditable, BelongsToRestaurant;

    protected $fillable = ['tender_type_id', 'financial_account_id'];

    /** The activity line says which method may pay into which account. */
    protected function auditLabel(): string
    {
        $method = $this->tenderType?->name ?? '#'.$this->tender_type_id;
        $account = $this->financialAccount?->name ?? '#'.$this->financial_account_id;

        return sprintf('%s can pay into %s', $method, $account);
    }

    public function tenderType(): BelongsTo
    {
        return $this->belongsTo(TenderType::class);
    }

    public function financialAccount(): BelongsTo
    {
        return $this->belongsTo(FinancialAccount::class);
    }
}
