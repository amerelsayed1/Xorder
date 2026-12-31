<?php

namespace App\Http\Controllers\Dashboard;

use App\Http\Controllers\Controller;
use App\Http\Requests\Dashboard\UpdateWaiterDeviceBranchRequest;
use App\Models\Branch;
use App\Models\PosWaiterDevice;
use App\Models\PosWaiterSession;
use App\Services\AuditLogger;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * POS-BE-033, the dashboard half: the waiter phones a restaurant has, and
 * choosing the branch one works in, and revoking one. Listing rides tables.view,
 * changing tables.update (a phone is table-service equipment); every query names the caller's restaurant.
 */
class PosWaiterDeviceController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $devices = PosWaiterDevice::query()
            ->where('restaurant_id', $request->user()->restaurant_id)
            ->with('branch')
            ->orderByDesc('id')
            ->get();

        return response()->json([
            'data' => $devices->map(fn (PosWaiterDevice $d) => $this->row($d)),
            // What a phone can be set to, so the page needs no second permission.
            'branches' => Branch::where('restaurant_id', $request->user()->restaurant_id)
                ->where('is_active', true)->orderBy('id')->get(['id', 'name_en', 'name_ar']),
        ]);
    }

    public function revoke(Request $request, int $device): JsonResponse
    {
        $row = $this->find($request, $device);

        if ($row === null) {
            return response()->json(['message' => __('xorder.messages.waiter_device_not_found')], 404);
        }

        if (! $row->isRevoked()) {
            $row->forceFill(['revoked_at' => now()])->save();
        }

        // Its signed-in waiters are signed out with it.
        PosWaiterSession::query()->where('device_id', $row->id)->delete();

        return response()->json(['data' => $this->row($row)]);
    }

    /**
     * Which branch's tables this phone works, or the whole restaurant (null).
     * Takes effect on the phone's next request; the waiter stays signed in.
     */
    public function updateBranch(UpdateWaiterDeviceBranchRequest $request, int $device): JsonResponse
    {
        $row = $this->find($request, $device);

        if ($row === null) {
            return response()->json(['message' => __('xorder.messages.waiter_device_not_found')], 404);
        }

        $branchId = $request->validated('branch_id');
        $before = $row->only(['branch_id', 'branch_scope']);
        $row->forceFill([
            'branch_id' => $branchId,
            'branch_scope' => $branchId === null ? PosWaiterDevice::SCOPE_ALL : PosWaiterDevice::SCOPE_BRANCH,
        ]);

        if ($row->isDirty()) {
            $row->save();
            AuditLogger::record('pos_waiter_device.branch_changed', [
                'restaurant_id' => $row->restaurant_id,
                'actor' => $request->user(),
                'auditable' => $row,
                'description' => sprintf('Waiter phone %s: branch changed', $row->name),
                'properties' => ['before' => $before, 'after' => $row->only(['branch_id', 'branch_scope'])],
            ]);
        }

        return response()->json(['data' => $this->row($row->load('branch'))]);
    }

    private function find(Request $request, int $device): ?PosWaiterDevice
    {
        return PosWaiterDevice::query()
            ->where('restaurant_id', $request->user()->restaurant_id)
            ->find($device);
    }

    /** @return array<string,mixed> */
    private function row(PosWaiterDevice $device): array
    {
        return $device->only(['id', 'name', 'last_seen_at', 'revoked_at', 'created_at', 'branch_scope']) + [
            'branch' => $device->branch?->only(['id', 'name_en', 'name_ar', 'is_active']),
            // Its branch was deleted or deactivated: nobody can sign in on it.
            'branch_closed' => $device->branchClosed(),
        ];
    }
}
