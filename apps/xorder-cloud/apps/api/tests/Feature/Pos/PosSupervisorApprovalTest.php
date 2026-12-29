<?php

namespace Tests\Feature\Pos;

use App\Enums\TenantCapability;
use App\Enums\UserStatus;
use App\Models\Category;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\PosCashMovement;
use App\Models\PosRefund;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\User;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use Illuminate\Testing\TestResponse;
use PHPUnit\Framework\Attributes\DataProvider;

/**
 * POS-BE-039 — what a supervisor approved on the till is accepted although the
 * cashier who rang it lacks the permission, both people are kept, and an
 * approver who may not do the act changes nothing.
 */
class PosSupervisorApprovalTest extends PosTestCase
{
    private MenuItem $burger;

    private User $cashier;

    private array $h;

    private string $auditDir;

    protected function setUp(): void
    {
        parent::setUp();

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id]);
        $this->burger = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id,
            'price' => 100.00, 'discounted_price' => null,
        ]);
        $this->cashier = $this->staffWith([TenantCapability::POS_OPERATE]);
        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);

        $this->auditDir = storage_path('framework/testing/approval-audit-'.uniqid());
        config(['platform.activity_log_file' => true, 'logging.channels.activity.path' => $this->auditDir.'/activity.log']);
        Log::forgetChannel('activity');
    }

    protected function tearDown(): void
    {
        Log::forgetChannel('activity');
        File::deleteDirectory($this->auditDir);

        parent::tearDown();
    }

    /** @param list<TenantCapability> $caps */
    private function staffWith(array $caps, ?Restaurant $r = null): User
    {
        $r ??= $this->restaurant;
        $role = new Role(['name' => 'Role '.uniqid()]);
        $role->forceFill([
            'restaurant_id' => $r->id,
            'capabilities' => TenantCapability::expand(array_map(fn ($c) => $c->value, $caps)),
            'is_system' => false,
        ])->save();

        return User::factory()->staff($r->id, $role->id)->create();
    }

    private function auditEvent(string $action): array
    {
        return collect($this->auditEvents($action))->sole();
    }

    /** @return list<array<string,mixed>> */
    private function auditEvents(string $action): array
    {
        $lines = array_filter(explode("\n", file_get_contents($this->auditDir.'/activity-'.now()->format('Y-m-d').'.log')));

        return collect($lines)->map(fn ($l) => json_decode($l, true))->where('action', $action)->values()->all();
    }

    private function sale(array $line = [], array $overrides = []): array
    {
        return array_merge([
            'client_transaction_id' => (string) Str::uuid(),
            'branch_id' => $this->branch->id,
            'order_type' => 'takeaway',
            'created_at' => now()->toIso8601String(),
            'acting_user_id' => $this->cashier->id,
            'lines' => [array_merge([
                'client_line_id' => 'L1', 'menu_item_id' => $this->burger->id,
                'quantity' => 1, 'name_snapshot' => 'Burger',
            ], $line)],
        ], $overrides);
    }

    /** The three reductions a sale can carry, each approved by `$approver`. */
    private function reducedSale(string $act, ?int $approver): array
    {
        $by = $approver === null ? [] : ['approved_by_user_id' => $approver];

        return match ($act) {
            'line_discount' => $this->sale(['discount' => ['amount_minor' => 500, 'reason' => 'comp', ...$by]]),
            'price_override' => $this->sale(['price_override' => ['unit_price_minor' => 9500, 'reason' => 'match', ...$by]]),
            'order_discount' => $this->sale([], ['order_discount' => ['amount_minor' => 500, 'reason' => 'comp', ...$by]]),
        };
    }

    public static function reductions(): array
    {
        return [
            'line discount' => ['line_discount', TenantCapability::POS_DISCOUNT, TenantCapability::POS_PRICE_OVERRIDE],
            'order discount' => ['order_discount', TenantCapability::POS_DISCOUNT, TenantCapability::POS_PRICE_OVERRIDE],
            'price change' => ['price_override', TenantCapability::POS_PRICE_OVERRIDE, TenantCapability::POS_DISCOUNT],
        ];
    }

    #[DataProvider('reductions')]
    public function test_an_approved_reduction_on_a_cashiers_sale_is_accepted_and_names_both(string $act, TenantCapability $needed, TenantCapability $other): void
    {
        $supervisor = $this->staffWith([$needed]);

        $this->postJson('/api/pos/orders', $this->reducedSale($act, $supervisor->id), $this->h)->assertCreated();

        $order = Order::withoutGlobalScopes()->sole();
        $this->assertSame(9500, (int) $order->total_minor);
        $this->assertSame($this->cashier->id, (int) $order->acting_user_id);
        $approval = [
            'act' => $act, 'client_line_id' => $act === 'order_discount' ? null : 'L1',
            'user_id' => $supervisor->id, 'name' => $supervisor->name,
        ];
        $this->assertEquals([$approval], $order->pos_meta['approvals']);

        $event = $this->auditEvent('pos_order.created');
        $this->assertEquals([$approval], $event['properties']['approvals']);
        $this->assertStringNotContainsString($supervisor->name, json_encode(array_diff_key($event, ['properties' => 1])));
    }

    #[DataProvider('reductions')]
    public function test_a_reduction_nobody_allowed_named_is_refused(string $act, TenantCapability $needed, TenantCapability $other): void
    {
        $wrongVerb = $this->staffWith([TenantCapability::POS_OPERATE, $other]);

        foreach ([null, $wrongVerb->id, $this->cashier->id] as $approver) {
            $this->postJson('/api/pos/orders', $this->reducedSale($act, $approver), $this->h)
                ->assertForbidden()
                ->assertJsonPath('code', 'POS_CAPABILITY_MISSING')
                ->assertJsonPath('details.capability', $needed->value);
        }
        $this->assertSame(0, Order::withoutGlobalScopes()->count());
    }

    #[DataProvider('reductions')]
    public function test_an_approver_who_is_not_an_active_user_here_is_refused(string $act, TenantCapability $needed, TenantCapability $other): void
    {
        $suspended = $this->staffWith([$needed]);
        $suspended->forceFill(['status' => UserStatus::SUSPENDED])->save();
        $foreign = $this->staffWith([$needed], Restaurant::factory()->create());
        // A stranger is refused even when the cashier could have done it alone.
        $able = $this->staffWith([TenantCapability::POS_OPERATE, $needed]);

        foreach ([[$this->cashier, $suspended->id], [$this->cashier, 999999], [$this->cashier, $foreign->id], [$able, 999999], [$able, $foreign->id]] as [$cashier, $approver]) {
            $this->postJson('/api/pos/orders', ['acting_user_id' => $cashier->id] + $this->reducedSale($act, $approver), $this->h)
                ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
        }
        $this->assertSame(0, Order::withoutGlobalScopes()->count());
    }

    /** Owner, 2026-12-28: suspended before the till synced, and never needed. */
    #[DataProvider('reductions')]
    public function test_a_suspended_approver_does_not_hold_up_what_the_cashier_may_do_alone(string $act, TenantCapability $needed, TenantCapability $other): void
    {
        $suspended = $this->staffWith([$needed]);
        $suspended->forceFill(['status' => UserStatus::SUSPENDED])->save();
        $able = $this->staffWith([TenantCapability::POS_OPERATE, $needed]);

        $this->postJson('/api/pos/orders', ['acting_user_id' => $able->id] + $this->reducedSale($act, $suspended->id), $this->h)->assertCreated();

        $order = Order::withoutGlobalScopes()->sole();
        $this->assertSame($able->id, (int) $order->acting_user_id);
        $this->assertArrayNotHasKey('approvals', $order->pos_meta);
    }

    public function test_a_refund_with_a_suspended_authoriser_goes_by_the_cashiers_own_permission(): void
    {
        $suspended = $this->staffWith([TenantCapability::POS_REFUND]);
        $suspended->forceFill(['status' => UserStatus::SUSPENDED])->save();
        $able = $this->staffWith([TenantCapability::POS_REFUND]);
        $sale = $this->postJson('/api/pos/orders', $this->sale(), $this->h)->assertCreated()->json('data.client_transaction_id');

        $this->refund($sale, ['authorized_by_user_id' => $suspended->id])->assertStatus(422);
        $this->refund($sale, ['authorized_by_user_id' => $suspended->id, 'acting_user_id' => null])->assertStatus(422);
        $this->assertSame(0, PosRefund::withoutGlobalScopes()->count());

        $this->refund($sale, ['authorized_by_user_id' => $suspended->id, 'acting_user_id' => $able->id])->assertCreated();
        $this->assertNull(PosRefund::withoutGlobalScopes()->sole()->authorized_by_user_id);
    }

    public function test_every_reduction_needs_its_own_approval(): void
    {
        $supervisor = $this->staffWith([TenantCapability::POS_DISCOUNT, TenantCapability::POS_PRICE_OVERRIDE]);
        $line = [
            'menu_item_id' => $this->burger->id, 'quantity' => 1, 'name_snapshot' => 'Burger',
            'discount' => ['amount_minor' => 500, 'reason' => 'comp'],
        ];
        $approved = $line;
        $approved['discount']['approved_by_user_id'] = $supervisor->id;

        $this->postJson('/api/pos/orders', $this->sale([], ['lines' => [$approved, $line]]), $this->h)
            ->assertForbidden()->assertJsonPath('details.capability', 'pos.discount');
        $this->postJson('/api/pos/orders', $this->sale([], ['lines' => [$approved, $approved]]), $this->h)->assertCreated();
    }

    public function test_an_approver_never_lends_the_right_to_sell(): void
    {
        $noSell = $this->staffWith([TenantCapability::MENU_VIEW]);
        $supervisor = $this->staffWith([TenantCapability::POS_OPERATE, TenantCapability::POS_DISCOUNT]);

        $this->postJson('/api/pos/orders', ['acting_user_id' => $noSell->id] + $this->reducedSale('line_discount', $supervisor->id), $this->h)
            ->assertForbidden()->assertJsonPath('details.capability', 'pos.operate');
    }

    public function test_a_refused_sale_goes_through_once_when_the_till_starts_naming_the_approver(): void
    {
        $supervisor = $this->staffWith([TenantCapability::POS_DISCOUNT]);
        $before = $this->reducedSale('line_discount', null);
        $after = $before;
        $after['lines'][0]['discount']['approved_by_user_id'] = $supervisor->id;

        $this->postJson('/api/pos/orders', $before, $this->h)->assertForbidden();
        $first = $this->postJson('/api/pos/orders', $after, $this->h)->assertCreated();
        // A retry, with the approver or (a till rolled back) without, is a replay.
        foreach ([$after, $before] as $retry) {
            $this->postJson('/api/pos/orders', $retry, $this->h)->assertOk()
                ->assertJsonPath('data.id', $first->json('data.id'));
        }
        $this->assertSame(1, Order::withoutGlobalScopes()->count());
    }

    public function test_a_sale_with_no_approver_stores_no_approvals(): void
    {
        $able = $this->staffWith([TenantCapability::POS_OPERATE, TenantCapability::POS_DISCOUNT]);

        $this->postJson('/api/pos/orders', ['acting_user_id' => $able->id] + $this->reducedSale('line_discount', null), $this->h)->assertCreated();

        $this->assertArrayNotHasKey('approvals', Order::withoutGlobalScopes()->sole()->pos_meta);
    }

    /** Refunds the one burger of a plain sale. */
    private function refund(string $sale, array $overrides): TestResponse
    {
        return $this->postJson('/api/pos/refunds', array_merge([
            'client_transaction_id' => (string) Str::uuid(),
            'order_id' => $sale,
            'kind' => 'refund', 'reason' => 'cold food',
            'occurred_at' => now()->toIso8601String(),
            'acting_user_id' => $this->cashier->id,
            'lines' => [['client_line_id' => 'L1', 'quantity' => 1, 'amount_minor' => 10000]],
            'tenders' => [['amount_minor' => 10000]],
        ], $overrides), $this->h);
    }

    public function test_a_refund_and_a_void_go_by_the_authorisers_permission(): void
    {
        foreach ([['refund', TenantCapability::POS_REFUND, TenantCapability::POS_VOID], ['void', TenantCapability::POS_VOID, TenantCapability::POS_REFUND]] as [$kind, $needed, $other]) {
            $sale = $this->postJson('/api/pos/orders', $this->sale(), $this->h)->assertCreated()->json('data.client_transaction_id');
            $count = PosRefund::withoutGlobalScopes()->count();

            foreach ([null, $this->staffWith([$other])->id] as $approver) {
                $this->refund($sale, ['kind' => $kind, 'authorized_by_user_id' => $approver])
                    ->assertForbidden()->assertJsonPath('details.capability', $needed->value);
            }
            $foreign = $this->staffWith([$needed], Restaurant::factory()->create());
            $this->refund($sale, ['kind' => $kind, 'authorized_by_user_id' => $foreign->id])->assertStatus(422);
            $this->assertSame($count, PosRefund::withoutGlobalScopes()->count());

            $supervisor = $this->staffWith([$needed]);
            $this->refund($sale, ['kind' => $kind, 'authorized_by_user_id' => $supervisor->id])->assertCreated();
            $refund = PosRefund::withoutGlobalScopes()->latest('id')->first();
            $this->assertSame($this->cashier->id, (int) $refund->acting_user_id);
            $this->assertSame($supervisor->id, (int) $refund->authorized_by_user_id);
        }
    }

    public function test_a_cash_movement_goes_by_the_approvers_permission(): void
    {
        $shift = (string) Str::uuid();
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => $shift, 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 10000,
        ], $this->h)->assertCreated();
        $move = fn (string $direction, ?int $approver) => $this->postJson('/api/pos/cash-movements', [
            'client_transaction_id' => (string) Str::uuid(), 'shift_client_id' => $shift,
            'direction' => $direction, 'amount_minor' => 1000, 'reason' => 'float',
            'occurred_at' => now()->toIso8601String(),
            'acting_user_id' => $this->cashier->id, 'authorized_by_user_id' => $approver,
        ], $this->h);
        $supervisor = $this->staffWith([TenantCapability::POS_CASH_MOVEMENT]);
        $foreign = $this->staffWith([TenantCapability::POS_CASH_MOVEMENT], Restaurant::factory()->create());

        foreach ([null, $this->staffWith([TenantCapability::POS_REFUND])->id] as $approver) {
            $move('out', $approver)->assertForbidden()->assertJsonPath('details.capability', 'pos.cash_movement');
        }
        $move('out', $foreign->id)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
        $this->assertSame(0, PosCashMovement::withoutGlobalScopes()->count());

        $move('in', $supervisor->id)->assertCreated();
        $move('out', $supervisor->id)->assertCreated();
        foreach (PosCashMovement::withoutGlobalScopes()->get() as $movement) {
            $this->assertSame($this->cashier->id, (int) $movement->acting_user_id);
            $this->assertSame($supervisor->id, (int) $movement->authorized_by_user_id);
        }

        $events = $this->auditEvents('pos_cash_movement.approved');
        $this->assertCount(2, $events);
        foreach ($events as $event) {
            $this->assertSame($supervisor->id, $event['properties']['authorized_by_user_id']);
            $this->assertSame($this->cashier->id, $event['actor_id']);
        }

        // Suspended since: a new movement is refused, a replay of an old one
        // (now naming nobody) is still the same record.
        $key = PosCashMovement::withoutGlobalScopes()->latest('id')->first();
        $supervisor->forceFill(['status' => UserStatus::SUSPENDED])->save();
        $move('out', $supervisor->id)->assertStatus(422);
        $this->postJson('/api/pos/cash-movements', [
            'client_transaction_id' => $key->client_transaction_id, 'shift_client_id' => $shift,
            'direction' => 'out', 'amount_minor' => 1000, 'reason' => 'float',
            'occurred_at' => now()->toIso8601String(), 'acting_user_id' => $this->cashier->id,
        ], $this->h)->assertOk()->assertJsonPath('data.id', $key->id);
        $this->assertSame(2, PosCashMovement::withoutGlobalScopes()->count());
    }
}
