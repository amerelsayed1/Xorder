<?php

namespace Tests\Feature\Pos;

use App\Models\PosMoneyRevision;
use App\Models\TaxRule;

/** tax-change-safety stage 2: the bundle says which money revision it carries. */
class PosMoneyRevisionBundleTest extends PosTestCase
{
    private function bundleMoney(): array
    {
        ['token' => $token] = $this->claimTerminal();

        return $this->getJson('/api/pos/bootstrap', $this->deviceHeaders($token))->assertOk()->json('money');
    }

    public function test_a_restaurant_with_no_revision_yet_sends_revision_1(): void
    {
        $money = $this->bundleMoney();

        $this->assertSame(1, $money['revision']);
        $this->assertSame(1, PosMoneyRevision::withoutGlobalScopes()->where('restaurant_id', $this->restaurant->id)->count());
    }

    public function test_the_bundle_carries_the_current_revision_beside_the_rules_it_describes(): void
    {
        $this->restaurant->features()->firstOrCreate(['feature_key' => 'pos'], ['is_enabled' => true]);
        $this->actingAs($this->owner)->postJson('/api/dashboard/tax-rules', ['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'exclusive'])->assertCreated();
        $vat = TaxRule::withoutGlobalScopes()->where('restaurant_id', $this->restaurant->id)->sole();
        $this->actingAs($this->owner)->putJson("/api/dashboard/tax-rules/{$vat->id}", ['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'inclusive'])->assertOk();

        $money = $this->bundleMoney();

        $this->assertSame(2, $money['revision']);
        $this->assertSame('inclusive', $money['tax_rules'][0]['mode']);
        // Everything else in the block is as before.
        $this->assertArrayHasKey('charges', $money);
        $this->assertArrayHasKey('tender_types', $money);
    }
}
