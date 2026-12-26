<?php

namespace Tests\Feature\Pos;

use App\Enums\TenantCapability;
use App\Enums\UserStatus;
use App\Models\PosCashMovement;
use App\Models\PosShift;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\User;
use Illuminate\Support\Str;

/**
 * XORD-120, owner decision of 2026-12-14: a till that sends no acting user
 * (older builds, the documented §006 v1 relaxation) keeps opening and closing
 * shifts and moving cash; whenever an acting user IS sent, the platform checks
 * that user's capability and refuses with the existing error shapes.
 *
 * Pins behaviour that was already in place (PosShiftService::actor).
 */
class PosShiftActorTest extends PosTestCase
{
    private array $h;

    protected function setUp(): void
    {
        parent::setUp();
        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);
    }

    private function staffWith(array $caps, ?Restaurant $r = null): User
    {
        $r ??= $this->restaurant;
        $role = new Role(['name' => 'Role '.uniqid()]);
        $role->forceFill([
            'restaurant_id' => $r->id,
            'capabilities' => TenantCapability::expand($caps),
            'is_system' => false,
        ])->save();

        return User::factory()->staff($r->id, $role->id)->create();
    }

    private function open(?int $actor, ?string $key = null)
    {
        return $this->postJson('/api/pos/shifts', array_filter([
            'client_transaction_id' => $key ?? (string) Str::uuid(),
            'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(),
            'opening_float_minor' => 10000,
            'acting_user_id' => $actor,
        ], fn ($v) => $v !== null), $this->h);
    }

    private function close(string $shift, ?int $actor)
    {
        return $this->postJson("/api/pos/shifts/{$shift}/close", array_filter([
            'client_transaction_id' => (string) Str::uuid(),
            'closed_at' => now()->toIso8601String(),
            'counted_cash_minor' => 10000,
            'acting_user_id' => $actor,
        ], fn ($v) => $v !== null), $this->h);
    }

    private function cash(string $shift, string $direction, ?int $actor)
    {
        return $this->postJson('/api/pos/cash-movements', array_filter([
            'client_transaction_id' => (string) Str::uuid(),
            'shift_client_id' => $shift,
            'direction' => $direction, 'amount_minor' => 1000, 'reason' => 'float',
            'occurred_at' => now()->toIso8601String(),
            'acting_user_id' => $actor,
        ], fn ($v) => $v !== null), $this->h);
    }

    private function openShift(): string
    {
        $key = (string) Str::uuid();
        $this->open(null, $key)->assertCreated();

        return $key;
    }

    public function test_without_an_acting_user_open_cash_and_close_still_work(): void
    {
        $shift = $this->openShift();
        $this->cash($shift, 'in', null)->assertSuccessful();
        $this->cash($shift, 'out', null)->assertSuccessful();
        $this->close($shift, null)->assertOk();

        $this->assertSame(2, PosCashMovement::withoutGlobalScopes()->count());
    }

    public function test_an_acting_user_without_shift_open_is_refused(): void
    {
        $cashier = $this->staffWith([TenantCapability::POS_OPERATE->value]);

        $this->open($cashier->id)->assertForbidden()
            ->assertJsonPath('code', 'POS_CAPABILITY_MISSING')
            ->assertJsonPath('details.capability', TenantCapability::POS_SHIFT_OPEN->value);
        $this->assertSame(0, PosShift::withoutGlobalScopes()->count());

        $allowed = $this->staffWith([TenantCapability::POS_SHIFT_OPEN->value]);
        $this->open($allowed->id)->assertCreated();
    }

    public function test_an_acting_user_without_shift_close_is_refused(): void
    {
        $shift = $this->openShift();
        $cashier = $this->staffWith([TenantCapability::POS_OPERATE->value]);

        $this->close($shift, $cashier->id)->assertForbidden()
            ->assertJsonPath('code', 'POS_CAPABILITY_MISSING')
            ->assertJsonPath('details.capability', TenantCapability::POS_SHIFT_CLOSE->value);
        $this->assertNull(PosShift::withoutGlobalScopes()->sole()->closed_at);

        $this->close($shift, $this->staffWith([TenantCapability::POS_SHIFT_CLOSE->value])->id)->assertOk();
    }

    public function test_an_acting_user_without_cash_movement_is_refused_for_cash_in_and_out(): void
    {
        $shift = $this->openShift();
        $cashier = $this->staffWith([TenantCapability::POS_OPERATE->value]);

        foreach (['in', 'out'] as $direction) {
            $this->cash($shift, $direction, $cashier->id)->assertForbidden()
                ->assertJsonPath('code', 'POS_CAPABILITY_MISSING')
                ->assertJsonPath('details.capability', TenantCapability::POS_CASH_MOVEMENT->value);
        }
        $this->assertSame(0, PosCashMovement::withoutGlobalScopes()->count());

        $allowed = $this->staffWith([TenantCapability::POS_CASH_MOVEMENT->value]);
        $this->cash($shift, 'in', $allowed->id)->assertSuccessful();
        $this->cash($shift, 'out', $allowed->id)->assertSuccessful();
    }

    public function test_a_sent_acting_user_that_cannot_be_resolved_is_refused_not_ignored(): void
    {
        $shift = $this->openShift();

        $suspended = $this->staffWith([TenantCapability::POS_SHIFT_CLOSE->value, TenantCapability::POS_CASH_MOVEMENT->value]);
        $suspended->forceFill(['status' => UserStatus::SUSPENDED])->save();
        $foreign = $this->staffWith([TenantCapability::POS_CASH_MOVEMENT->value], Restaurant::factory()->create());

        foreach ([999999, $suspended->id, $foreign->id] as $id) {
            $this->cash($shift, 'out', $id)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
            $this->close($shift, $id)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
            $this->open($id)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
        }
        $this->assertSame(0, PosCashMovement::withoutGlobalScopes()->count());
    }
}
