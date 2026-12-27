<?php

namespace Tests\Feature\Pos;

use App\Models\PosTerminal;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\TaxRule;
use App\Models\User;

/** tax-change-safety stages 4 and 5: the heartbeat's revision, and the tills still behind. */
class PosMoneyStatusTest extends PosTestCase
{
    private function vat(string $mode = 'exclusive'): TaxRule
    {
        $rule = new TaxRule(['name' => 'VAT', 'rate_bp' => 1400, 'mode' => $mode]);
        $rule->restaurant_id = $this->restaurant->id;
        $rule->save();

        return $rule;
    }

    private function beat(string $token, array $body): void
    {
        $this->app['auth']->forgetGuards();
        $this->postJson('/api/pos/terminals/heartbeat', $body, $this->deviceHeaders($token))->assertOk();
    }

    private function moneyStatus(?User $as = null): array
    {
        return $this->actingAs($as ?? $this->owner)->getJson('/api/dashboard/pos/money-status')->assertOk()->json('data');
    }

    public function test_the_heartbeat_stores_the_revision_and_an_older_till_clears_it(): void
    {
        ['token' => $token, 'terminal' => $till] = $this->claimTerminal();

        $this->beat($token, ['money_revision' => 3, 'shift_open' => true]);
        $this->assertSame(3, (int) $till->fresh()->money_revision);

        $this->beat($token, ['shift_open' => true]);
        $this->assertNull($till->fresh()->money_revision, 'a heartbeat without it says nothing about the revision');
    }

    public function test_the_list_names_tills_with_a_shift_open_on_older_settings_and_older_builds(): void
    {
        $rule = $this->vat();
        ['token' => $behind, 'terminal' => $behindTill] = $this->claimTerminal();
        ['token' => $closed] = $this->claimTerminal(['fingerprint' => 'sha256:two']);
        ['token' => $upToDate] = $this->claimTerminal(['fingerprint' => 'sha256:three']);
        $this->claimTerminal(['fingerprint' => 'sha256:four']); // never sent a heartbeat: an older build
        $rule->update(['mode' => 'inclusive']); // revision 2

        $this->beat($behind, ['money_revision' => 1, 'shift_open' => true]);
        $this->beat($closed, ['money_revision' => 1, 'shift_open' => false]);
        $this->beat($upToDate, ['money_revision' => 2, 'shift_open' => true]);

        $data = $this->moneyStatus();

        $this->assertSame(2, $data['current_revision']);
        $this->assertCount(4, $data['tills'], 'every active till, with its state');
        $reasons = array_count_values(array_filter(array_column($data['tills'], 'reason')));
        ksort($reasons);
        $this->assertSame(['not_reporting' => 1, 'older_settings' => 1], $reasons);
        $this->assertSame(2, collect($data['tills'])->where('shift_open', true)->count());
        $older = collect($data['tills'])->firstWhere('reason', 'older_settings');
        $this->assertSame($behindTill->id, $older['id']);
        $this->assertSame(1, $older['money_revision']);
        $this->assertSame('Maadi', $older['branch']['name_en']);
    }

    public function test_a_revoked_till_is_not_listed(): void
    {
        ['terminal' => $till] = $this->claimTerminal();
        $till->forceFill(['state' => PosTerminal::STATE_REVOKED, 'revoked_at' => now()])->save();

        $this->assertSame([], $this->moneyStatus()['tills']);
    }

    public function test_another_restaurants_tills_are_never_listed(): void
    {
        $this->claimTerminal(); // ours
        $this->assertCount(1, $this->moneyStatus()['tills']);

        $other = Restaurant::factory()->create();
        $other->features()->create(['feature_key' => 'pos', 'is_enabled' => true]);
        $otherOwner = User::factory()->restaurantAdmin($other->id)->create();

        $data = $this->moneyStatus($otherOwner);

        $this->assertSame(1, $data['current_revision']);
        $this->assertSame([], $data['tills']);
    }

    public function test_a_super_admin_is_refused_not_a_server_error(): void
    {
        $admin = User::factory()->superAdmin()->create();

        $status = $this->actingAs($admin)->getJson('/api/dashboard/pos/money-status')->status();

        $this->assertTrue($status >= 400 && $status < 500, "got {$status}");
    }

    public function test_it_needs_settings_view_and_the_pos_feature(): void
    {
        $role = new Role(['name' => 'Cashier']);
        $role->forceFill(['restaurant_id' => $this->restaurant->id, 'capabilities' => []])->save();
        $staff = User::factory()->staff($this->restaurant->id, $role->id)->create();
        $this->actingAs($staff)->getJson('/api/dashboard/pos/money-status')->assertForbidden();

        $this->restaurant->features()->where('feature_key', 'pos')->update(['is_enabled' => false]);
        $this->actingAs($this->owner)->getJson('/api/dashboard/pos/money-status')->assertForbidden();
    }
}
