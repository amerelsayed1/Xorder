<?php

namespace App\Http\Controllers\Dashboard;

use App\Http\Controllers\Controller;
use App\Http\Requests\Dashboard\SetTenderAccountLinksRequest;
use App\Models\TenderAccountLink;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\DB;

/**
 * payment-method-multiple-accounts: the accounts each payment method may pay
 * into. Card can be linked to CIB and to Elahly; which one is the default is
 * `TenderAccountDefaultController`'s.
 *
 * Reads sit behind `settings.view`, writes behind `finance.accounts` (see the
 * request). One call replaces one method's whole set. Nothing that already
 * happened changes: no payment reads a link.
 */
class TenderAccountLinkController extends Controller
{
    public function index(): JsonResponse
    {
        return response()->json([
            'data' => TenderAccountLink::orderBy('tender_type_id')->orderBy('id')
                ->get(['tender_type_id', 'financial_account_id']),
        ]);
    }

    public function update(SetTenderAccountLinksRequest $request): JsonResponse
    {
        $data = $request->validated();
        $methodId = (int) $data['tender_type_id'];
        $wanted = array_map('intval', $data['financial_account_ids']);

        DB::transaction(function () use ($methodId, $wanted): void {
            $rows = TenderAccountLink::where('tender_type_id', $methodId)->get();

            // One by one, so each removal and each addition is audited and
            // moves the till's config version.
            $rows->reject(fn (TenderAccountLink $row) => in_array((int) $row->financial_account_id, $wanted, true))
                ->each->delete();

            $kept = $rows->pluck('financial_account_id')->map(fn ($id) => (int) $id)->all();

            foreach (array_diff($wanted, $kept) as $accountId) {
                self::link($methodId, $accountId);
            }
        });

        return response()->json([
            'data' => TenderAccountLink::where('tender_type_id', $methodId)->orderBy('id')
                ->get(['tender_type_id', 'financial_account_id']),
            'message' => __('xorder.messages.saved'),
        ]);
    }

    /**
     * Link one account to one method, once. Two admins linking the same pair at
     * the same moment both pass the lookup and one meets the unique key: the
     * pair is there either way, which is all the caller asked for. The
     * savepoint keeps that failed insert from poisoning an outer transaction
     * on PostgreSQL.
     */
    public static function link(int $methodId, int $accountId): void
    {
        if (TenderAccountLink::where('tender_type_id', $methodId)->where('financial_account_id', $accountId)->exists()) {
            return;
        }

        try {
            DB::transaction(fn () => TenderAccountLink::create([
                'tender_type_id' => $methodId,
                'financial_account_id' => $accountId,
            ]));
        } catch (UniqueConstraintViolationException) {
            // Already linked by the other save.
        }
    }
}
