<?php

namespace App\Http\Controllers\Pos;

use App\Exceptions\WaiterWireException;
use App\Http\Controllers\Controller;
use App\Http\Requests\Pos\StorePosOrderRequest;
use App\Http\Resources\PosOrderResource;
use App\Models\PosTerminal;
use App\Services\PosTableCheckService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Validation\Rule;

/**
 * POS-BE-034 — the cashier till works the same table checks as the waiter.
 * Device credential (`pos.device`); the cashier is named in `acting_user_id`.
 */
class TableCheckController extends Controller
{
    public function __construct(private readonly PosTableCheckService $service) {}

    public function floor(Request $request): JsonResponse|Response
    {
        $floor = $this->service->floor($this->terminal($request));
        $etag = '"'.$floor['floor_version'].'"';

        // A proxy that compresses the body turns a strong ETag into a weak one
        // (`W/"…"`), and a client sends back whatever it was given: compare the
        // opaque tag, not the prefix, and accept a list of tags.
        $sent = array_map(
            static fn (string $t) => trim(preg_replace('/^W\//', '', trim($t)), '"'),
            explode(',', (string) $request->header('If-None-Match')),
        );

        if (in_array($floor['floor_version'], $sent, true)) {
            return response('', 304)->header('ETag', $etag);
        }

        return response()->json($floor)->header('ETag', $etag);
    }

    public function check(Request $request, int $table): JsonResponse
    {
        return response()->json($this->service->check($this->terminal($request), $table));
    }

    /** POS-BE-038: POST /api/pos/tables/{table}/rounds/{round}/checked */
    public function roundChecked(Request $request, int $table, int $round): JsonResponse
    {
        $data = $request->validate(['acting_user_id' => ['required', 'integer']]);

        return response()->json($this->service->markRoundChecked(
            $this->terminal($request), $table, $round, (int) $data['acting_user_id'],
        ));
    }

    public function ops(Request $request, int $table): JsonResponse
    {
        $data = $request->validate([
            'base_version' => ['nullable', 'integer', 'min:0'],
            'visit_id' => ['nullable', 'integer', 'min:1'],
            'acting_user_id' => ['required', 'integer'],
            'ops' => ['required', 'array', 'min:1', 'max:50'],
            // One id twice in a batch would log once and lose the other op (XORD-081).
            'ops.*.client_op_id' => ['required', 'uuid', 'distinct'],
            'ops.*.op' => ['required', 'string'],
        ]);

        $ops = array_values($request->input('ops'));
        if (collect($ops)->contains(fn ($o) => ! is_array($o))) {
            throw new WaiterWireException('BAD_REQUEST', 400);
        }

        $out = $this->service->ops(
            $this->terminal($request), $table,
            $data['base_version'] ?? null, (int) $data['acting_user_id'], $ops,
            isset($data['visit_id']) ? (int) $data['visit_id'] : null,
        );

        return response()->json($out['check'] + ['results' => $out['results']]);
    }

    public function settle(Request $request, int $table): JsonResponse
    {
        $data = $request->validate([
            'check_version' => ['required', 'integer', 'min:0'],
            'client_transaction_id' => ['required', 'uuid'],
            'acting_user_id' => ['required', 'integer'],
            // XORD-107: a free bill may settle with `payments` [] or absent;
            // without one, payments stay required exactly as before.
            'payments' => $request->filled('free_bill')
                ? ['nullable', 'array', 'max:10']
                : ['required', 'array', 'min:1', 'max:10'],
            'payments.*.tender_type_id' => ['nullable', 'integer'],
            'payments.*.amount_minor' => ['required', 'integer', 'min:1'],
            'payments.*.reference' => ['nullable', 'string', 'max:100'],
            ...StorePosOrderRequest::freeBillRules(),
        ]);
        $data['payments'] ??= [];

        ['order' => $order, 'replay' => $replay] = $this->service->settle($this->terminal($request), $table, $data);

        return response()->json(
            ['data' => PosOrderResource::make($order->load(['orderItems', 'payments']))],
            $replay ? 200 : 201,
        );
    }

    /** Void the whole table (POS-BE-034 amendment, 2026-11-29). */
    public function void(Request $request, int $table): JsonResponse
    {
        $data = $request->validate([
            'client_op_id' => ['required', 'uuid'],
            'base_version' => ['required', 'integer', 'min:0'],
            'visit_id' => ['nullable', 'integer', 'min:1'],
            'acting_user_id' => ['required', 'integer'],
            'reason' => ['required', 'string', 'max:200'],
        ]);

        ['check' => $check, 'replay' => $replay] = $this->service->void($this->terminal($request), $table, $data);

        return response()->json($check + ['result' => $replay ? 'duplicate' : 'applied']);
    }

    /** POS-BE-040: seat the table's open check at another table (XORD-160). */
    public function move(Request $request, int $table): JsonResponse
    {
        $data = $request->validate([
            'client_op_id' => ['required', 'uuid'],
            'to_table_id' => ['required', 'integer', 'min:1', Rule::notIn([$table])],
            'base_version' => ['required', 'integer', 'min:0'],
            'visit_id' => ['required', 'integer', 'min:1'],
            'acting_user_id' => ['required', 'integer'],
        ]);

        ['check' => $check, 'replay' => $replay] = $this->service->move($this->terminal($request), $table, $data);

        return response()->json($check + ['result' => $replay ? 'duplicate' : 'applied']);
    }

    private function terminal(Request $request): PosTerminal
    {
        return $request->attributes->get('pos_terminal');
    }
}
