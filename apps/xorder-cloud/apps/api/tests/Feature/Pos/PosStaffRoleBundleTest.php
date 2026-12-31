<?php

namespace Tests\Feature\Pos;

use App\Enums\TenantCapability;
use App\Models\Role;
use App\Models\User;
use Illuminate\Support\Collection;

/**
 * 2026-12-27: the till's footer said "No role" for everybody, the owner
 * included, because the bundle carried a role id and capabilities but no
 * role. Each staff row now says who they are: the owner as such, a member of
 * staff by their role's name. Display only; capabilities are unchanged.
 */
class PosStaffRoleBundleTest extends PosTestCase
{
    private function bundleStaff(): Collection
    {
        ['token' => $token] = $this->claimTerminal();

        return collect($this->getJson('/api/pos/bootstrap', $this->deviceHeaders($token))->assertOk()->json('staff'));
    }

    public function test_the_owner_travels_as_the_owner(): void
    {
        $owner = $this->bundleStaff()->firstWhere('id', $this->owner->id);

        $this->assertSame(['kind' => 'owner'], $owner['role']);
    }

    public function test_a_member_of_staff_carries_their_roles_name(): void
    {
        $role = new Role(['name' => 'Shift supervisor']);
        $role->forceFill([
            'restaurant_id' => $this->restaurant->id,
            'capabilities' => TenantCapability::expand(['pos.operate']),
            'is_system' => false,
        ])->save();
        $staff = User::factory()->staff($this->restaurant->id, $role->id)->create();

        $row = $this->bundleStaff()->firstWhere('id', $staff->id);

        $this->assertSame(['kind' => 'role', 'id' => $role->id, 'name' => 'Shift supervisor'], $row['role']);
        // The role is a label; what they may do is still their capabilities.
        $this->assertContains('pos.operate', $row['capabilities']);
    }
}
