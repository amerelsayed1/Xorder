<?php

namespace Tests\Feature\Pos;

use App\Models\PosMoneyRevision;
use App\Models\Restaurant;
use App\Models\TaxRule;
use App\Models\User;
use App\Services\PosMoneyRevisions;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

/** tax-change-safety stage 1: every money-settings write keeps a revision. */
class PosMoneyRevisionsTest extends TestCase
{
    use RefreshDatabase;

    private function owner(?Restaurant $r = null): User
    {
        $r ??= Restaurant::factory()->create();
        $r->features()->create(['feature_key' => 'pos', 'is_enabled' => true]);

        return User::factory()->restaurantAdmin($r->id)->create();
    }

    /** @return list<int> */
    private function revisions(int $restaurantId): array
    {
        return PosMoneyRevision::withoutGlobalScopes()->where('restaurant_id', $restaurantId)
            ->orderBy('revision')->pluck('revision')->all();
    }

    public function test_each_write_appends_a_revision_and_supersedes_the_last(): void
    {
        $owner = $this->owner();
        $r = $owner->restaurant_id;

        $vat = $this->actingAs($owner)->postJson('/api/dashboard/tax-rules', ['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'exclusive'])
            ->assertCreated()->json('data.id');
        $this->assertSame([1], $this->revisions($r));

        $this->actingAs($owner)->putJson("/api/dashboard/tax-rules/{$vat}", ['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'inclusive'])->assertOk();
        $service = $this->actingAs($owner)->postJson('/api/dashboard/charges', ['name' => 'Service', 'kind' => 'percent', 'rate_bp' => 1200, 'taxable' => true])
            ->assertCreated()->json('data.id');
        $this->actingAs($owner)->deleteJson("/api/dashboard/charges/{$service}")->assertOk();

        $this->assertSame([1, 2, 3, 4], $this->revisions($r));

        $rows = PosMoneyRevision::withoutGlobalScopes()->where('restaurant_id', $r)->orderBy('revision')->get();
        $this->assertSame('exclusive', $rows[0]->rules['tax_rules'][0]['mode']);
        $this->assertSame('inclusive', $rows[1]->rules['tax_rules'][0]['mode']);
        $this->assertSame(1200, $rows[2]->rules['charges'][0]['rate_bp']);
        $this->assertSame([], $rows[3]->rules['charges']);
        $this->assertNotNull($rows[0]->superseded_at);
        $this->assertNotNull($rows[2]->superseded_at);
        $this->assertNull($rows[3]->superseded_at, 'only the current one is not superseded');
    }

    public function test_a_save_that_changes_nothing_moves_no_till(): void
    {
        $owner = $this->owner();
        $vat = $this->actingAs($owner)->postJson('/api/dashboard/tax-rules', ['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'exclusive'])->json('data.id');

        $this->actingAs($owner)->putJson("/api/dashboard/tax-rules/{$vat}", ['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'exclusive'])->assertOk();

        $this->assertSame([1], $this->revisions($owner->restaurant_id));
    }

    public function test_a_refused_write_records_nothing(): void
    {
        $owner = $this->owner();

        $this->actingAs($owner)->postJson('/api/dashboard/tax-rules', ['name' => 'VAT', 'rate_bp' => 99999, 'mode' => 'exclusive'])->assertStatus(422);

        $this->assertSame([], $this->revisions($owner->restaurant_id));
    }

    public function test_revisions_are_per_restaurant_and_never_cross_tenants(): void
    {
        $a = $this->owner();
        $b = $this->owner();

        $this->actingAs($a)->postJson('/api/dashboard/tax-rules', ['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'exclusive'])->assertCreated();
        $this->actingAs($b)->postJson('/api/dashboard/tax-rules', ['name' => 'Levy', 'rate_bp' => 500, 'mode' => 'exclusive'])->assertCreated();
        $this->actingAs($a)->postJson('/api/dashboard/tax-rules', ['name' => 'City', 'rate_bp' => 100, 'mode' => 'exclusive'])->assertCreated();

        $this->assertSame([1, 2], $this->revisions($a->restaurant_id));
        $this->assertSame([1], $this->revisions($b->restaurant_id));
        $bRules = app(PosMoneyRevisions::class)->find($b->restaurant_id, 1)->rules['tax_rules'];
        $this->assertSame(['Levy'], array_column($bRules, 'name'));
        $this->assertNull(app(PosMoneyRevisions::class)->find($b->restaurant_id, 2), "a's revision 2 is not b's");

        // Another tenant's rule: 404, and no revision for anyone.
        $aRule = TaxRule::withoutGlobalScopes()->where('restaurant_id', $a->restaurant_id)->first();
        $this->actingAs($b)->deleteJson("/api/dashboard/tax-rules/{$aRule->id}")->assertNotFound();
        $this->assertSame([1, 2], $this->revisions($a->restaurant_id));
        $this->assertSame([1], $this->revisions($b->restaurant_id));
    }

    public function test_a_rule_saved_outside_the_dashboard_still_records_a_revision(): void
    {
        $owner = $this->owner();
        $rule = new TaxRule(['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'exclusive']);
        $rule->restaurant_id = $owner->restaurant_id;
        $rule->save();
        $rule->update(['rate_bp' => 1500]);
        $rule->delete();

        $this->assertSame([1, 2, 3], $this->revisions($owner->restaurant_id));
        $this->assertSame(1500, app(PosMoneyRevisions::class)->find($owner->restaurant_id, 2)->rules['tax_rules'][0]['rate_bp']);
        $this->assertSame(
            app(PosMoneyRevisions::class)->snapshot($owner->restaurant_id),
            app(PosMoneyRevisions::class)->current($owner->restaurant_id)->rules,
            'the current revision always describes the live rows',
        );
    }

    public function test_a_restaurant_with_no_revision_gets_revision_1_on_first_read(): void
    {
        $owner = $this->owner();
        // Rows written before this feature: no revision exists yet.
        TaxRule::withoutEvents(function () use ($owner) {
            $rule = new TaxRule(['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'inclusive']);
            $rule->restaurant_id = $owner->restaurant_id;
            $rule->save();
        });
        $this->assertSame([], $this->revisions($owner->restaurant_id));

        $first = app(PosMoneyRevisions::class)->current($owner->restaurant_id);
        $again = app(PosMoneyRevisions::class)->current($owner->restaurant_id);

        $this->assertSame(1, $first->revision);
        $this->assertSame($first->id, $again->id);
        $this->assertSame('inclusive', $first->rules['tax_rules'][0]['mode']);
    }

    public function test_the_backfill_gives_revision_1_to_restaurants_with_rules(): void
    {
        $owner = $this->owner();
        TaxRule::withoutEvents(function () use ($owner) {
            $rule = new TaxRule(['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'exclusive']);
            $rule->restaurant_id = $owner->restaurant_id;
            $rule->save();
        });
        $empty = Restaurant::factory()->create();

        $migration = require database_path('migrations/2026_12_27_000200_create_pos_money_revisions_table.php');
        $migration->down();
        $migration->up();

        $this->assertSame([1], $this->revisions($owner->restaurant_id));
        $this->assertSame([], $this->revisions($empty->id));
        $this->assertSame(
            json_encode(app(PosMoneyRevisions::class)->snapshot($owner->restaurant_id)),
            json_encode(app(PosMoneyRevisions::class)->find($owner->restaurant_id, 1)->rules),
            'the backfill and the service write the same shape',
        );

        // The next save that changes nothing does not take revision 2.
        $this->assertSame(1, app(PosMoneyRevisions::class)->record($owner->restaurant_id)->revision);
    }
}
