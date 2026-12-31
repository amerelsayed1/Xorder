<?php

namespace Tests\Feature\Pos;

use App\Models\Branch;
use App\Models\Category;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\PosRefund;
use App\Models\Restaurant;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;

/**
 * XORD-109 — the platform half of the "Amendment to POS-BE-010": a refund of
 * an amount off the bill, with no lines.
 *
 * The till's `RefundEngine.quoteForAmount` gives money back against the bill
 * as a whole and names no dish. The platform records it as a refund whose
 * `lines` are empty and whose order-level `amount_minor` is the money: it
 * counts into `orders.refunded_minor` (and so into settlement_status), never
 * past what was paid, and never moves an `order_items.refunded_quantity`.
 */
class PosRefundByAmountTest extends PosTestCase
{
    private MenuItem $burger;

    private TenderType $cash;

    private ?string $deviceToken = null;

    private string $activityDir;

    protected function setUp(): void
    {
        parent::setUp();

        $this->activityDir = storage_path('framework/testing/activity-'.uniqid());
        config(['platform.activity_log_file' => true, 'logging.channels.activity.path' => $this->activityDir.'/activity.log']);
        Log::forgetChannel('activity');

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id]);
        $this->burger = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id,
            'category_id' => $category->id,
            'price' => 100.00,
            'discounted_price' => null,
        ]);

        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();
        $this->cash = $cash;
    }

    protected function tearDown(): void
    {
        Log::forgetChannel('activity');
        File::deleteDirectory($this->activityDir);

        parent::tearDown();
    }

    private function token(): string
    {
        return $this->deviceToken ??= $this->claimTerminal()['token'];
    }

    /** An order of 2 × 100.00 EGP, paid in cash, with the till's own line key. */
    private function sell(array $overrides = []): array
    {
        return $this->postJson('/api/pos/orders', array_merge([
            'client_transaction_id' => (string) Str::uuid(),
            'branch_id' => $this->branch->id,
            'order_type' => 'takeaway',
            'created_at' => '2026-09-22T08:00:00+02:00',
            'lines' => [[
                'client_line_id' => 'L1',
                'menu_item_id' => $this->burger->id,
                'quantity' => 2,
                'name_snapshot' => 'Classic Burger',
            ]],
            'payments' => [[
                'client_transaction_id' => (string) Str::uuid(),
                'tender_type_id' => $this->cash->id,
                'amount_minor' => 20000,
            ]],
        ], $overrides), $this->deviceHeaders($this->token()))->assertCreated()->json('data');
    }

    /** The by-amount request exactly as the amendment describes it: `lines: []` + `amount_minor`. */
    private function amountPayload(array $order, int $amount = 5000, array $overrides = []): array
    {
        return array_merge([
            'client_transaction_id' => (string) Str::uuid(),
            'order_id' => $order['client_transaction_id'],
            'kind' => 'refund',
            'reason' => 'goodwill',
            'occurred_at' => '2026-09-22T09:00:00+02:00',
            'lines' => [],
            'amount_minor' => $amount,
            'tenders' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $amount]],
        ], $overrides);
    }

    private function refund(array $payload)
    {
        return $this->postJson('/api/pos/refunds', $payload, $this->deviceHeaders($this->token()));
    }

    // ------------------------------------------------- the happy path

    public function test_an_amount_off_the_bill_is_recorded_without_lines(): void
    {
        $order = $this->sell();

        $body = $this->refund($this->amountPayload($order, 5000))->assertCreated()->json('data');

        $this->assertSame('CN-MAADI-2026-000001', $body['credit_note_number']);
        $this->assertSame('refund', $body['kind']);
        $this->assertSame([], $body['lines']);
        $this->assertSame(5000, $body['totals']['total_minor']);
        $this->assertSame(5000, $body['tenders'][0]['amount_minor']);
        $this->assertSame(5000, $body['order']['refunded_minor']);
        $this->assertSame('PARTIALLY_REFUNDED', $body['order']['settlement_status']);

        // Counted into the order's money; no dish moved.
        $this->assertSame(5000, (int) Order::withoutGlobalScopes()->find($order['id'])->refunded_minor);
        $this->assertSame(0, (int) OrderItem::withoutGlobalScopes()->where('order_id', $order['id'])->value('refunded_quantity'));
        $this->assertSame(0, PosRefund::withoutGlobalScopes()->first()->lines()->count());

        // The order read-back agrees.
        $reread = $this->getJson('/api/pos/orders/by-client-id/'.$order['client_transaction_id'], $this->deviceHeaders($this->token()))
            ->assertOk()->json('data');
        $this->assertSame(5000, $reread['refunded_minor']);
        $this->assertSame('PARTIALLY_REFUNDED', $reread['settlement_status']);
        $this->assertSame(0, $reread['lines'][0]['refunded_quantity']);
    }

    public function test_the_lines_key_may_be_left_out_altogether(): void
    {
        $order = $this->sell();
        $payload = $this->amountPayload($order, 5000);
        unset($payload['lines']);

        $this->refund($payload)->assertCreated()->assertJsonPath('data.lines', []);
    }

    public function test_the_whole_amount_paid_reads_refunded(): void
    {
        $order = $this->sell();

        $this->refund($this->amountPayload($order, 20000))
            ->assertCreated()
            ->assertJsonPath('data.order.settlement_status', 'REFUNDED');
    }

    public function test_it_is_audited(): void
    {
        $order = $this->sell();

        $refund = $this->refund($this->amountPayload($order, 5000))->assertCreated()->json('data');

        $file = $this->activityDir.'/activity-'.now()->format('Y-m-d').'.log';
        $rows = collect(explode("\n", trim((string) @file_get_contents($file))))
            ->map(fn ($l) => json_decode($l, true))
            ->filter(fn ($row) => ($row['action'] ?? null) === 'pos_refund.created')
            ->values();

        // The model's own Auditable row plus the service's explicit one (the
        // same pair a line refund writes); the explicit one names the note.
        $this->assertNotEmpty($rows);
        $this->assertTrue($rows->contains(fn ($row) => str_contains(json_encode($row), $refund['credit_note_number'])
            && str_contains(json_encode($row), '"total_minor":5000')));
    }

    // ------------------------------------------------- the money ceiling

    public function test_it_can_never_exceed_what_was_paid(): void
    {
        $order = $this->sell();

        $this->refund($this->amountPayload($order, 20001))
            ->assertStatus(422)
            ->assertJsonPath('code', 'REFUND_EXCEEDS_SOLD')
            ->assertJsonPath('details.order_total_minor', 20000)
            ->assertJsonPath('details.already_refunded_minor', 0)
            ->assertJsonPath('details.requested_minor', 20001);

        $this->assertSame(0, PosRefund::withoutGlobalScopes()->count());
    }

    public function test_nothing_can_be_handed_back_on_a_bill_nobody_paid(): void
    {
        $order = $this->sell(['payments' => []]);

        $this->refund($this->amountPayload($order, 100))
            ->assertStatus(422)
            ->assertJsonPath('code', 'REFUND_EXCEEDS_SOLD');

        $this->assertSame(0, PosRefund::withoutGlobalScopes()->count());
    }

    public function test_the_ceiling_is_cumulative_with_line_refunds_both_ways(): void
    {
        $order = $this->sell();

        // One burger back by line (100.00), then 100.00 by amount: all paid is back.
        $this->refund([
            'client_transaction_id' => (string) Str::uuid(),
            'order_id' => $order['client_transaction_id'],
            'occurred_at' => '2026-09-22T09:00:00+02:00',
            'lines' => [['client_line_id' => 'L1', 'quantity' => 1, 'amount_minor' => 10000]],
            'tenders' => [['tender_type_id' => $this->cash->id, 'amount_minor' => 10000]],
        ])->assertCreated();
        $this->refund($this->amountPayload($order, 10000))->assertCreated();

        // Neither path may take another minor unit.
        $this->refund($this->amountPayload($order, 1))
            ->assertStatus(422)->assertJsonPath('code', 'REFUND_EXCEEDS_SOLD')
            ->assertJsonPath('details.already_refunded_minor', 20000);

        $this->refund([
            'client_transaction_id' => (string) Str::uuid(),
            'order_id' => $order['client_transaction_id'],
            'occurred_at' => '2026-09-22T09:00:00+02:00',
            'lines' => [['client_line_id' => 'L1', 'quantity' => 1, 'amount_minor' => 1]],
            'tenders' => [['tender_type_id' => $this->cash->id, 'amount_minor' => 1]],
        ])->assertStatus(422)->assertJsonPath('code', 'REFUND_EXCEEDS_SOLD');

        $this->assertSame(20000, (int) Order::withoutGlobalScopes()->find($order['id'])->refunded_minor);
        $this->assertSame(1, (int) OrderItem::withoutGlobalScopes()->where('order_id', $order['id'])->value('refunded_quantity'));
    }

    // ------------------------------------------------- validation

    public function test_tenders_must_equal_the_amount(): void
    {
        $order = $this->sell();

        $this->refund($this->amountPayload($order, 5000, [
            'tenders' => [['tender_type_id' => $this->cash->id, 'amount_minor' => 4000]],
        ]))->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->refund($this->amountPayload($order, 5000, ['tenders' => []]))
            ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->assertSame(0, PosRefund::withoutGlobalScopes()->count());
    }

    public function test_an_amount_and_lines_together_are_refused(): void
    {
        $order = $this->sell();

        $this->refund($this->amountPayload($order, 5000, [
            'lines' => [['client_line_id' => 'L1', 'quantity' => 1, 'amount_minor' => 5000]],
        ]))->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->assertSame(0, PosRefund::withoutGlobalScopes()->count());
    }

    public function test_neither_an_amount_nor_lines_is_refused_as_before(): void
    {
        $order = $this->sell();

        $payload = $this->amountPayload($order, 5000);
        unset($payload['amount_minor']);

        // `lines: []` with no amount is what an old request with no lines was: refused.
        $this->refund($payload)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        unset($payload['lines']);
        $this->refund($payload)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
    }

    public function test_the_amount_is_a_positive_whole_number_of_minor_units(): void
    {
        $order = $this->sell();

        foreach ([0, -5, 12.5, 'ten'] as $bad) {
            $this->refund($this->amountPayload($order, 5000, ['amount_minor' => $bad]))
                ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
        }

        $this->assertSame(0, PosRefund::withoutGlobalScopes()->count());
    }

    public function test_an_amount_cannot_void_a_sale(): void
    {
        $order = $this->sell();

        $this->refund($this->amountPayload($order, 5000, ['kind' => 'void']))
            ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
    }

    // ------------------------------------------------- idempotency

    public function test_a_replay_returns_the_identical_body(): void
    {
        $order = $this->sell();
        $payload = $this->amountPayload($order, 5000);

        $first = $this->refund($payload)->assertCreated()->json('data');
        $replay = $this->refund($payload)->assertOk()->json('data');

        $this->assertSame($first, $replay);
        $this->assertSame(1, PosRefund::withoutGlobalScopes()->count());
        $this->assertSame(5000, (int) Order::withoutGlobalScopes()->find($order['id'])->refunded_minor);
    }

    public function test_the_same_key_with_a_different_amount_is_a_client_bug(): void
    {
        $order = $this->sell();
        $payload = $this->amountPayload($order, 5000);
        $this->refund($payload)->assertCreated();

        $payload['amount_minor'] = 4000;
        $payload['tenders'][0]['amount_minor'] = 4000;

        $this->refund($payload)->assertStatus(422)->assertJsonPath('code', 'IDEMPOTENCY_PAYLOAD_MISMATCH');
    }

    public function test_a_line_refunds_stored_hash_is_unchanged_by_the_amendment(): void
    {
        // Refunds already on the platform keep the hash they were stored with,
        // so their replays stay 200. This is the pre-amendment formula, verbatim.
        $order = $this->sell();
        $payload = [
            'client_transaction_id' => (string) Str::uuid(),
            'order_id' => $order['client_transaction_id'],
            'kind' => 'refund',
            'occurred_at' => '2026-09-22T09:00:00+02:00',
            'lines' => [['client_line_id' => 'L1', 'quantity' => 1, 'amount_minor' => 10000]],
            'tenders' => [['tender_type_id' => $this->cash->id, 'amount_minor' => 10000]],
        ];
        $this->refund($payload)->assertCreated();

        $expected = hash('sha256', json_encode([
            $payload['client_transaction_id'],
            (string) $payload['order_id'],
            'refund',
            [[null, 'L1', 1, 10000]],
            [[$this->cash->id, 10000]],
        ]));

        $this->assertSame($expected, PosRefund::withoutGlobalScopes()->first()->payload_hash);
    }

    public function test_a_line_refund_with_a_null_amount_is_a_line_refund_as_before(): void
    {
        // The till's request builder sends every optional key, null when unused.
        $order = $this->sell();
        $payload = [
            'client_transaction_id' => (string) Str::uuid(),
            'order_id' => $order['client_transaction_id'],
            'kind' => 'refund',
            'occurred_at' => '2026-09-22T09:00:00+02:00',
            'lines' => [['client_line_id' => 'L1', 'quantity' => 1, 'amount_minor' => 10000]],
            'amount_minor' => null,
            'tenders' => [['tender_type_id' => $this->cash->id, 'amount_minor' => 10000]],
        ];

        $this->refund($payload)->assertCreated()->assertJsonPath('data.lines.0.quantity', 1);

        $expected = hash('sha256', json_encode([
            $payload['client_transaction_id'], (string) $payload['order_id'], 'refund',
            [[null, 'L1', 1, 10000]], [[$this->cash->id, 10000]],
        ]));
        $this->assertSame($expected, PosRefund::withoutGlobalScopes()->first()->payload_hash);

        // And the same key without the null key is the same request: 200.
        unset($payload['amount_minor']);
        $this->refund($payload)->assertOk();
    }

    public function test_a_part_paid_bill_gives_back_at_most_what_was_paid(): void
    {
        // 200.00 bill, 50.00 taken so far.
        $order = $this->sell(['payments' => [[
            'client_transaction_id' => (string) Str::uuid(),
            'tender_type_id' => $this->cash->id,
            'amount_minor' => 5000,
        ]]]);

        $this->refund($this->amountPayload($order, 5001))
            ->assertStatus(422)->assertJsonPath('code', 'REFUND_EXCEEDS_SOLD');
        $this->refund($this->amountPayload($order, 5000))
            ->assertCreated()->assertJsonPath('data.order.settlement_status', 'REFUNDED');
    }

    // ------------------------------------------------- isolation + the drawer

    public function test_another_tenants_order_is_invisible(): void
    {
        $order = $this->sell();

        $other = Restaurant::factory()->create(['currency' => 'EGP']);
        $other->features()->create(['feature_key' => 'pos', 'is_enabled' => true]);
        $foreign = $this->claimForeignTerminal($other);

        // The same answer an unknown order gets (POS-BE-010: no existence leak).
        $this->postJson('/api/pos/refunds', $this->amountPayload($order, 5000), $this->deviceHeaders($foreign))
            ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->assertSame(0, PosRefund::withoutGlobalScopes()->count());
        $this->assertSame(0, (int) Order::withoutGlobalScopes()->find($order['id'])->refunded_minor);
    }

    public function test_cash_handed_back_by_amount_leaves_the_drawer_short(): void
    {
        $token = $this->token();
        $shiftKey = (string) Str::uuid();
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => $shiftKey,
            'branch_id' => $this->branch->id,
            'opened_at' => '2026-09-22T08:00:00+02:00',
            'opening_float_minor' => 50000,
        ], $this->deviceHeaders($token))->assertCreated();

        $order = $this->sell(['shift_client_id' => $shiftKey]);

        $this->refund($this->amountPayload($order, 5000, ['shift_client_id' => $shiftKey]))->assertCreated();

        $report = $this->getJson("/api/pos/shifts/{$shiftKey}/report", $this->deviceHeaders($token))
            ->assertOk()->json('data');

        $this->assertSame(65000, $report['expected_cash_minor']); // 50000 + 20000 − 5000
        $this->assertSame(5000, $report['refunds_minor']);
        $this->assertSame(5000, $report['cash_refunds_minor']);
        $this->assertSame(1, $report['refunds_count']);
    }

    private function claimForeignTerminal(Restaurant $restaurant): string
    {
        $branch = new Branch([
            'name_en' => 'Other', 'code' => 'OTHR', 'supported_order_types' => ['takeaway'],
        ]);
        $branch->restaurant_id = $restaurant->id;
        $branch->save();

        $owner = User::factory()->restaurantAdmin($restaurant->id)->create();

        $provision = $this->actingAs($owner)
            ->postJson('/api/dashboard/pos/terminals', ['name' => 'Till 1', 'branch_id' => $branch->id])
            ->assertCreated()->json('data');

        $code = $this->actingAs($owner)
            ->postJson("/api/dashboard/pos/terminals/{$provision['id']}/pairing-code")
            ->assertOk()->json('pairing_code');

        return $this->postJson('/api/pos/terminals/claim', [
            'tenant_slug' => $restaurant->slug,
            'pairing_code' => $code,
            'platform' => 'windows',
            'app_version' => '1.4.2',
            'fingerprint' => 'sha256:other-device',
        ])->assertOk()->json('device_token');
    }
}
