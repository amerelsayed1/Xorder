<?php

namespace Tests\Feature\Pos;

use App\Enums\BillRequestStatus;
use App\Enums\OrderStatus;
use App\Enums\TenantCapability;
use App\Enums\UserStatus;
use App\Models\BillRequest;
use App\Models\Branch;
use App\Models\Order;
use App\Models\PosTerminal;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\User;
use App\Support\DeviceToken;
use App\Support\TenantContext;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;

/**
 * POS-BE-033 — the till's incoming feed of online orders and table requests,
 * and accept / reject / handled. SQLite cannot prove lockForUpdate: the two-till
 * race is exercised serially (the second call sees the committed winner).
 *
 * The three actions name a staff member (`acting_user_id`), who must hold
 * `pos.operate`, on a till with an open shift; each one that changes a row is
 * audited once.
 */
class PosIncomingTest extends PosTestCase
{
    private string $token;

    private string $dir;

    protected function setUp(): void
    {
        parent::setUp();

        // The audit trail is a file; give this test its own (as PosAuditActorTest).
        $this->dir = storage_path('framework/testing/pos-incoming-'.uniqid());
        config([
            'platform.activity_log_file' => true,
            'logging.channels.activity.path' => $this->dir.'/activity.log',
        ]);
        Log::forgetChannel('activity');

        $this->token = $this->claimTerminal()['token'];
        $this->switchOn($this->branch);
        $this->openShift($this->token);
    }

    protected function tearDown(): void
    {
        Log::forgetChannel('activity');
        File::deleteDirectory($this->dir);

        parent::tearDown();
    }

    /** The body of an action, by the owner unless the test names someone else. */
    private function by(array $body, ?int $actor = null): array
    {
        return $body + ['acting_user_id' => $actor ?? $this->owner->id];
    }

    private function openShift(string $token): string
    {
        $key = (string) Str::uuid();
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => $key,
            'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(),
            'opening_float_minor' => 10000,
        ], $this->deviceHeaders($token))->assertCreated();

        return $key;
    }

    private function closeShift(string $token, string $shift): void
    {
        $this->postJson("/api/pos/shifts/{$shift}/close", [
            'client_transaction_id' => (string) Str::uuid(),
            'closed_at' => now()->toIso8601String(),
            'counted_cash_minor' => 10000,
        ], $this->deviceHeaders($token))->assertOk();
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

    /** @return list<array<string,mixed>> audit rows whose action starts with `pos_incoming.` */
    private function audited(): array
    {
        $file = $this->dir.'/activity-'.now()->format('Y-m-d').'.log';
        if (! file_exists($file)) {
            return [];
        }

        return array_values(array_filter(
            array_map(fn ($l) => json_decode($l, true), array_filter(explode("\n", file_get_contents($file)))),
            fn ($e) => str_starts_with((string) ($e['action'] ?? ''), 'pos_incoming.'),
        ));
    }

    private function switchOn(Branch $branch, bool $on = true): void
    {
        DB::table('branches')->where('id', $branch->id)->update(['online_orders_on_pos' => $on]);
    }

    private function inTenant(Restaurant $r, callable $fn): mixed
    {
        TenantContext::overrideId($r->id);
        try {
            return $fn();
        } finally {
            TenantContext::clearOverride();
        }
    }

    private function makeOrder(?Restaurant $r = null, ?Branch $b = null, array $attrs = []): Order
    {
        $r ??= $this->restaurant;
        $b ??= $this->branch;

        return $this->inTenant($r, function () use ($r, $b, $attrs) {
            $o = new Order(array_merge([
                'status' => OrderStatus::NEW,
                'items' => [['name' => 'Burger', 'qty' => 1, 'unit_price' => 100, 'line_total' => 100]],
                'total' => 100,
                'currency' => 'EGP',
                'order_type' => 'takeaway',
                'source' => 'system',
                'branch_id' => $b->id,
                'customer_name' => 'Sara',
                'customer_phone' => '01012345678',
            ], $attrs));
            $o->restaurant_id = $r->id;
            $o->save();

            return $o;
        });
    }

    private function makeRequest(?Restaurant $r = null, ?Branch $b = null): BillRequest
    {
        $r ??= $this->restaurant;
        $b ??= $this->branch;

        return $this->inTenant($r, function () use ($r, $b) {
            $x = new BillRequest([
                'branch_id' => $b->id,
                'public_token' => BillRequest::generateToken(),
                'status' => BillRequestStatus::REQUESTED,
                'requested_at' => now(),
            ]);
            $x->restaurant_id = $r->id;
            $x->save();

            return $x;
        });
    }

    private function feed(?string $cursor = null, ?string $token = null, array $headers = [])
    {
        $url = '/api/pos/incoming'.($cursor ? '?cursor='.urlencode($cursor) : '');

        return $this->getJson($url, $this->deviceHeaders($token ?? $this->token) + $headers);
    }

    /** @return array<string,mixed> */
    private function other(): array
    {
        $r = Restaurant::factory()->create(['currency' => 'EGP']);
        $r->features()->create(['feature_key' => 'pos', 'is_enabled' => true]);
        $b = new Branch(['name_en' => 'Other', 'code' => 'OTH', 'supported_order_types' => ['takeaway']]);
        $b->restaurant_id = $r->id;
        $b->save();

        return [$r, $b];
    }

    // ── feed ────────────────────────────────────────────────────────────

    public function test_first_read_returns_open_orders_and_requests_with_server_lines(): void
    {
        $o = $this->makeOrder();
        $r = $this->makeRequest();

        $res = $this->feed()->assertOk();
        $events = collect($res->json('data.events'));

        $this->assertCount(2, $events);
        $order = $events->firstWhere('kind', 'online_order');
        $this->assertSame($o->id, $order['id']);
        $this->assertSame('new', $order['state']);
        $this->assertSame('Burger', $order['items'][0]['name']);
        $this->assertSame($r->id, $events->firstWhere('kind', 'table_request')['id']);
        $this->assertNotEmpty($res->json('data.cursor'));
    }

    public function test_each_event_is_returned_once_and_idle_reads_are_304(): void
    {
        $this->makeOrder();
        $first = $this->feed()->assertOk();
        $cursor = $first->json('data.cursor');

        // Nothing changed: same cursor → empty events, and the repeat is a bodyless 304.
        $second = $this->feed($cursor)->assertOk();
        $this->assertSame([], $second->json('data.events'));
        $this->assertSame($cursor, $second->json('data.cursor'));
        $etag = $second->headers->get('ETag');
        $this->assertNotEmpty($etag);

        $this->getJson('/api/pos/incoming?cursor='.urlencode($cursor), $this->deviceHeaders($this->token) + ['If-None-Match' => $etag])
            ->assertStatus(304);
    }

    public function test_changes_in_the_cursors_own_second_arrive_once_and_none_are_lost(): void
    {
        // Fixed second, so the test never straddles a clock tick.
        $t0 = now()->subMinute()->startOfSecond();
        $a = $this->makeOrder();
        $x = $this->makeOrder();
        DB::table('orders')->whereIn('id', [$a->id, $x->id])->update(['updated_at' => $t0]);

        $cursor = $this->feed()->json('data.cursor');

        // In that same second: a NEW row, and a state change on an already-seen
        // row with a LOWER id than the new one — a plain (ts,id) cursor loses x.
        $b = $this->makeOrder();
        $this->postJson("/api/pos/online-orders/{$x->id}/accept", $this->by(['client_request_id' => (string) Str::uuid()]), $this->deviceHeaders($this->token))->assertOk();
        DB::table('orders')->whereIn('id', [$b->id, $x->id])->update(['updated_at' => $t0]);

        $events = collect($this->feed($cursor)->json('data.events'))->keyBy('id');
        $this->assertSame([$x->id, $b->id], $events->keys()->sort()->values()->all());
        $this->assertSame('accepted', $events[$x->id]['state']);

        // `a` never changed: not repeated. And a second read from the new cursor is empty.
        $this->assertArrayNotHasKey($a->id, $events->all());
        $next = $this->feed($cursor)->json('data.cursor');
        $this->assertSame([], $this->feed($next)->json('data.events'));
    }

    public function test_terminal_states_reach_the_other_tills_after_a_cursor(): void
    {
        $o = $this->makeOrder();
        $cursor = $this->feed()->json('data.cursor');

        $this->postJson("/api/pos/online-orders/{$o->id}/reject", $this->by(['client_request_id' => (string) Str::uuid(), 'reason' => 'Sold out']), $this->deviceHeaders($this->token))->assertOk();

        $ev = $this->feed($cursor)->json('data.events');
        $this->assertSame('rejected', $ev[0]['state']);
        $this->assertSame('Sold out', $ev[0]['reject_reason']);
    }

    public function test_feed_is_empty_and_actions_refused_while_the_branch_switch_is_off(): void
    {
        $o = $this->makeOrder();
        $this->switchOn($this->branch, false);

        $this->assertSame([], $this->feed()->assertOk()->json('data.events'));
        $this->postJson("/api/pos/online-orders/{$o->id}/accept", $this->by(['client_request_id' => (string) Str::uuid()]), $this->deviceHeaders($this->token))
            ->assertStatus(403)->assertJson(['code' => 'ONLINE_ORDERS_NOT_ON_POS']);
    }

    public function test_feed_records_last_feed_and_app_version(): void
    {
        $terminal = $this->claimTerminal(['fingerprint' => 'sha256:second'])['terminal'];
        $token = $this->claimTerminal(['fingerprint' => 'sha256:third'])['token'];

        $this->feed(null, $token, ['X-App-Version' => '9.9.9'])->assertOk();

        $stamped = PosTerminal::withoutGlobalScopes()->where('device_token_hash', DeviceToken::hash($token))->first();
        $this->assertNotNull($stamped->last_feed_at);
        $this->assertSame('9.9.9', $stamped->app_version);
    }

    public function test_a_garbage_cursor_is_422_and_no_token_is_401(): void
    {
        $this->feed('not-a-cursor')->assertStatus(422)->assertJson(['code' => 'INVALID_CURSOR']);
        $bad = rtrim(strtr(base64_encode(json_encode(['o' => ['ts' => "'; drop", 'seen' => []], 'b' => ['ts' => null, 'seen' => []]])), '+/', '-_'), '=');
        $this->feed($bad)->assertStatus(422)->assertJson(['code' => 'INVALID_CURSOR']);
        $this->getJson('/api/pos/incoming')->assertStatus(401);
    }

    // ── tenant and branch boundaries (AC-15) ────────────────────────────

    public function test_other_tenants_and_other_branches_are_never_seen_or_touched(): void
    {
        [$r2, $b2] = $this->other();
        $foreign = $this->makeOrder($r2, $b2);
        $foreignReq = $this->makeRequest($r2, $b2);

        $second = new Branch(['name_en' => 'Zamalek', 'code' => 'ZAM', 'supported_order_types' => ['takeaway']]);
        $second->restaurant_id = $this->restaurant->id;
        $second->save();
        $sibling = $this->makeOrder(null, $second);

        $this->assertSame([], $this->feed()->json('data.events'));

        $h = $this->deviceHeaders($this->token);
        foreach ([$foreign->id, $sibling->id] as $id) {
            $this->postJson("/api/pos/online-orders/{$id}/accept", $this->by(['client_request_id' => (string) Str::uuid()]), $h)->assertStatus(404);
            $this->postJson("/api/pos/online-orders/{$id}/reject", $this->by(['client_request_id' => (string) Str::uuid(), 'reason' => 'x']), $h)->assertStatus(404);
        }
        $this->postJson("/api/pos/table-requests/{$foreignReq->id}/handled", $this->by(['client_request_id' => (string) Str::uuid()]), $h)->assertStatus(404);

        $this->assertNull(DB::table('orders')->where('id', $foreign->id)->value('accepted_at'));
    }

    public function test_a_running_dine_in_bill_is_never_offered_to_the_till(): void
    {
        $o = $this->makeOrder();
        $now = now();
        $r = $this->restaurant->id;
        $area = DB::table('dining_areas')->insertGetId(['restaurant_id' => $r, 'branch_id' => $this->branch->id, 'type' => 'indoor', 'created_at' => $now, 'updated_at' => $now]);
        $table = DB::table('dining_tables')->insertGetId(['restaurant_id' => $r, 'branch_id' => $this->branch->id, 'dining_area_id' => $area, 'label' => '1', 'public_token' => 'tok-1', 'created_at' => $now, 'updated_at' => $now]);
        $visit = DB::table('table_visits')->insertGetId(['restaurant_id' => $r, 'branch_id' => $this->branch->id, 'table_id' => $table, 'status' => 'OPEN', 'opened_at' => $now, 'created_at' => $now, 'updated_at' => $now]);
        DB::table('orders')->where('id', $o->id)->update(['table_visit_id' => $visit]);

        $this->assertSame([], $this->feed()->json('data.events'));
        $this->postJson("/api/pos/online-orders/{$o->id}/reject", $this->by(['client_request_id' => (string) Str::uuid(), 'reason' => 'x']), $this->deviceHeaders($this->token))
            ->assertStatus(404);
        $this->assertSame('NEW', DB::table('orders')->where('id', $o->id)->value('status'));
    }

    public function test_pos_and_whatsapp_orders_are_not_online_orders_for_the_till(): void
    {
        $this->makeOrder(null, null, ['source' => 'pos']);
        $this->makeOrder(null, null, ['source' => 'whatsapp']);

        $this->assertSame([], $this->feed()->json('data.events'));
    }

    // ── accept / reject / handled ───────────────────────────────────────

    public function test_accept_is_idempotent_for_the_same_request_and_409_for_a_second_till(): void
    {
        $o = $this->makeOrder();
        $h = $this->deviceHeaders($this->token);
        $req = (string) Str::uuid();

        $first = $this->postJson("/api/pos/online-orders/{$o->id}/accept", $this->by(['client_request_id' => $req]), $h)->assertOk();
        $this->assertSame('accepted', $first->json('data.state'));
        $at = DB::table('orders')->where('id', $o->id)->value('accepted_at');

        $this->postJson("/api/pos/online-orders/{$o->id}/accept", $this->by(['client_request_id' => $req]), $h)->assertOk();
        $this->assertSame($at, DB::table('orders')->where('id', $o->id)->value('accepted_at'));

        // A second till of the same branch loses the race.
        $token2 = $this->claimTerminal(['fingerprint' => 'sha256:till-two'])['token'];
        $this->openShift($token2);
        $this->postJson("/api/pos/online-orders/{$o->id}/accept", $this->by(['client_request_id' => (string) Str::uuid()]), $this->deviceHeaders($token2))
            ->assertStatus(409)->assertJson(['code' => 'ALREADY_ACCEPTED']);

        // And cannot reject what was accepted.
        $this->postJson("/api/pos/online-orders/{$o->id}/reject", $this->by(['client_request_id' => (string) Str::uuid(), 'reason' => 'x']), $this->deviceHeaders($token2))
            ->assertStatus(409)->assertJson(['code' => 'ALREADY_ACCEPTED']);

        $this->assertSame('NEW', DB::table('orders')->where('id', $o->id)->value('status'), 'accepted is not a status');
    }

    public function test_reject_cancels_the_order_stores_the_reason_and_the_diner_status_shows_it_without_the_reason(): void
    {
        $o = $this->makeOrder();
        $h = $this->deviceHeaders($this->token);
        $req = (string) Str::uuid();

        $this->postJson("/api/pos/online-orders/{$o->id}/reject", $this->by(['client_request_id' => $req, 'reason' => 'Kitchen closed']), $h)
            ->assertOk()->assertJsonPath('data.state', 'rejected');
        $this->postJson("/api/pos/online-orders/{$o->id}/reject", $this->by(['client_request_id' => $req, 'reason' => 'Kitchen closed']), $h)->assertOk();

        $this->assertSame('CANCELLED', DB::table('orders')->where('id', $o->id)->value('status'));

        $this->getJson("/api/public/restaurants/{$this->restaurant->slug}/orders/{$o->id}/status")
            ->assertOk()
            ->assertJsonPath('data.status', 'CANCELLED')
            ->assertJsonPath('data.rejected', true)
            ->assertJsonMissingPath('data.reject_reason');

        $token2 = $this->claimTerminal(['fingerprint' => 'sha256:till-two'])['token'];
        $this->openShift($token2);
        $this->postJson("/api/pos/online-orders/{$o->id}/accept", $this->by(['client_request_id' => (string) Str::uuid()]), $this->deviceHeaders($token2))
            ->assertStatus(409)->assertJson(['code' => 'ALREADY_REJECTED']);
    }

    public function test_an_order_already_completed_or_cancelled_cannot_be_accepted(): void
    {
        $o = $this->makeOrder(null, null, ['status' => OrderStatus::COMPLETED]);

        $this->postJson("/api/pos/online-orders/{$o->id}/accept", $this->by(['client_request_id' => (string) Str::uuid()]), $this->deviceHeaders($this->token))
            ->assertStatus(409)->assertJson(['code' => 'ORDER_NOT_PENDING']);
    }

    public function test_table_request_handled_closes_once_and_is_idempotent(): void
    {
        $x = $this->makeRequest();
        $h = $this->deviceHeaders($this->token);
        $req = (string) Str::uuid();

        $this->postJson("/api/pos/table-requests/{$x->id}/handled", $this->by(['client_request_id' => $req]), $h)
            ->assertOk()->assertJsonPath('data.state', 'handled');
        $this->postJson("/api/pos/table-requests/{$x->id}/handled", $this->by(['client_request_id' => $req]), $h)->assertOk();

        $token2 = $this->claimTerminal(['fingerprint' => 'sha256:till-two'])['token'];
        $this->openShift($token2);
        $this->postJson("/api/pos/table-requests/{$x->id}/handled", $this->by(['client_request_id' => (string) Str::uuid()]), $this->deviceHeaders($token2))
            ->assertStatus(409)->assertJson(['code' => 'ALREADY_HANDLED']);
    }

    public function test_validation_and_unknown_ids(): void
    {
        $o = $this->makeOrder();
        $h = $this->deviceHeaders($this->token);

        $this->postJson("/api/pos/online-orders/{$o->id}/accept", $this->by([]), $h)->assertStatus(422);
        $this->postJson("/api/pos/online-orders/{$o->id}/reject", $this->by(['client_request_id' => (string) Str::uuid()]), $h)->assertStatus(422);
        $this->postJson('/api/pos/online-orders/999999/accept', $this->by(['client_request_id' => (string) Str::uuid()]), $h)->assertStatus(404);
    }

    // ── who may act (XORD-198) ──────────────────────────────────────────

    /** @return list<array{0:string,1:array<string,mixed>}> the three actions on fresh rows */
    private function actions(): array
    {
        $o = $this->makeOrder();
        $o2 = $this->makeOrder();
        $x = $this->makeRequest();

        return [
            ["/api/pos/online-orders/{$o->id}/accept", ['client_request_id' => (string) Str::uuid()]],
            ["/api/pos/online-orders/{$o2->id}/reject", ['client_request_id' => (string) Str::uuid(), 'reason' => 'x']],
            ["/api/pos/table-requests/{$x->id}/handled", ['client_request_id' => (string) Str::uuid()]],
        ];
    }

    private function assertNothingChanged(): void
    {
        $this->assertSame(0, DB::table('orders')->whereNotNull('accepted_at')->orWhereNotNull('rejected_at')->count());
        $this->assertSame(0, DB::table('orders')->where('status', '!=', 'NEW')->count());
        $this->assertSame(0, DB::table('bill_requests')->where('status', BillRequestStatus::COMPLETED->value)->count());
        $this->assertSame([], $this->audited());
    }

    public function test_each_action_needs_a_named_staff_member(): void
    {
        $h = $this->deviceHeaders($this->token);
        foreach ($this->actions() as [$url, $body]) {
            $this->postJson($url, $body, $h)->assertStatus(422);
            $this->postJson($url, $body + ['acting_user_id' => 'abc'], $h)->assertStatus(422);
            // `true` would otherwise read as user 1.
            $this->postJson($url, $body + ['acting_user_id' => true], $h)->assertStatus(422);
            $this->postJson($url, $body + ['acting_user_id' => 999999], $h)
                ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
        }
        $this->assertNothingChanged();
    }

    public function test_staff_of_another_restaurant_and_suspended_staff_are_unknown(): void
    {
        [$r2] = $this->other();
        $foreignOwner = User::factory()->restaurantAdmin($r2->id)->create();
        $suspended = $this->staffWith([TenantCapability::POS_OPERATE->value]);
        $suspended->forceFill(['status' => UserStatus::SUSPENDED])->save();

        $h = $this->deviceHeaders($this->token);
        foreach ([$foreignOwner, $suspended] as $who) {
            foreach ($this->actions() as [$url, $body]) {
                $this->postJson($url, $this->by($body, $who->id), $h)
                    ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
            }
        }
        $this->assertNothingChanged();
    }

    public function test_staff_without_the_cashier_permission_are_refused_and_staff_with_it_may_act(): void
    {
        $kitchen = $this->staffWith([TenantCapability::ORDERS_VIEW->value]);
        $cashier = $this->staffWith([TenantCapability::POS_OPERATE->value]);
        $h = $this->deviceHeaders($this->token);
        $actions = $this->actions();

        foreach ($actions as [$url, $body]) {
            $this->postJson($url, $this->by($body, $kitchen->id), $h)
                ->assertStatus(403)
                ->assertJsonPath('code', 'POS_CAPABILITY_MISSING')
                ->assertJsonPath('details.capability', 'pos.operate');
        }
        $this->assertNothingChanged();

        foreach ($actions as [$url, $body]) {
            $this->postJson($url, $this->by($body, $cashier->id), $h)->assertOk();
        }
        $this->assertCount(3, $this->audited());
    }

    public function test_a_till_with_no_open_shift_is_refused_before_anything_is_read(): void
    {
        $token2 = $this->claimTerminal(['fingerprint' => 'sha256:till-two'])['token'];
        $h = $this->deviceHeaders($token2);

        foreach ($this->actions() as [$url, $body]) {
            $this->postJson($url, $this->by($body), $h)->assertStatus(403)->assertJsonPath('code', 'SHIFT_REQUIRED');
        }
        // Who may act is settled first: an unknown id and a switched-off branch read the same.
        $this->postJson('/api/pos/online-orders/999999/accept', $this->by(['client_request_id' => (string) Str::uuid()]), $h)
            ->assertStatus(403)->assertJsonPath('code', 'SHIFT_REQUIRED');
        $this->switchOn($this->branch, false);
        $this->postJson('/api/pos/online-orders/999999/accept', $this->by(['client_request_id' => (string) Str::uuid()]), $h)
            ->assertStatus(403)->assertJsonPath('code', 'SHIFT_REQUIRED');

        $this->assertNothingChanged();
    }

    public function test_a_caller_who_may_not_act_cannot_tell_a_missing_order_from_a_real_one(): void
    {
        $kitchen = $this->staffWith([TenantCapability::ORDERS_VIEW->value]);
        $o = $this->makeOrder();
        $h = $this->deviceHeaders($this->token);

        $real = $this->postJson("/api/pos/online-orders/{$o->id}/accept", $this->by(['client_request_id' => (string) Str::uuid()], $kitchen->id), $h);
        $missing = $this->postJson('/api/pos/online-orders/999999/accept', $this->by(['client_request_id' => (string) Str::uuid()], $kitchen->id), $h);

        $real->assertStatus(403);
        $this->assertSame($real->json(), $missing->json());
        $this->assertSame($real->status(), $missing->status());
    }

    public function test_each_action_is_audited_once_with_the_staff_member_till_and_shift_and_a_repeat_adds_nothing(): void
    {
        $cashier = $this->staffWith([TenantCapability::POS_OPERATE->value]);
        $h = $this->deviceHeaders($this->token);
        $actions = $this->actions();

        foreach ($actions as [$url, $body]) {
            $this->postJson($url, $this->by($body, $cashier->id), $h)->assertOk();
            $this->postJson($url, $this->by($body, $cashier->id), $h)->assertOk(); // the same request again
        }

        $rows = $this->audited();
        $this->assertSame(
            ['pos_incoming.order_accepted', 'pos_incoming.order_rejected', 'pos_incoming.request_handled'],
            array_column($rows, 'action'),
        );
        $shiftId = DB::table('pos_shifts')->value('id');
        foreach ($rows as $row) {
            $this->assertSame($cashier->id, $row['actor_id']);
            $this->assertStringContainsString($cashier->name, (string) $row['actor_name']);
            $this->assertSame($this->restaurant->id, $row['tenant_id']);
            $this->assertSame($shiftId, $row['properties']['pos_shift_id']);
            $this->assertNotEmpty($row['properties']['terminal']);
            $this->assertNotEmpty($row['properties']['client_request_id']);
        }
        $this->assertSame('x', $rows[1]['properties']['reason']);
    }

    public function test_reject_records_who_cancelled_and_when(): void
    {
        $cashier = $this->staffWith([TenantCapability::POS_OPERATE->value]);
        $o = $this->makeOrder();

        $this->postJson("/api/pos/online-orders/{$o->id}/reject", $this->by(['client_request_id' => (string) Str::uuid(), 'reason' => 'Sold out'], $cashier->id), $this->deviceHeaders($this->token))
            ->assertOk();

        $row = DB::table('orders')->where('id', $o->id)->first();
        $this->assertSame($cashier->id, (int) $row->cancelled_by);
        $this->assertNotNull($row->cancelled_at);
        $this->assertSame('Sold out', $row->reject_reason);
        $this->assertSame('Sold out', $row->cancellation_reason);

        // Still nothing of it on the diner's status.
        $this->assertSame(
            ['status' => 'CANCELLED', 'rejected' => true],
            $this->getJson("/api/public/restaurants/{$this->restaurant->slug}/orders/{$o->id}/status")->assertOk()->json('data'),
        );
    }

    /** XORD-210: a rejection corrected on the dashboard is no longer a rejection anywhere. */
    public function test_a_rejected_order_corrected_to_completed_is_no_longer_rejected_for_the_diner_or_the_tills(): void
    {
        $o = $this->makeOrder();
        $h = $this->deviceHeaders($this->token);
        $body = $this->by(['client_request_id' => (string) Str::uuid(), 'reason' => 'Sold out']);
        $this->postJson("/api/pos/online-orders/{$o->id}/reject", $body, $h)->assertOk();
        $cursor = $this->feed()->json('data.cursor');

        $this->actingAs($this->owner)
            ->patchJson("/api/dashboard/orders/{$o->id}/status", ['status' => 'COMPLETED', 'expected_status' => 'CANCELLED'])
            ->assertOk();
        $this->app['auth']->forgetGuards();

        $row = DB::table('orders')->where('id', $o->id)->first();
        $this->assertSame('COMPLETED', $row->status);
        $this->assertNull($row->rejected_at);
        $this->assertNull($row->reject_reason);
        $this->assertNull($row->reject_client_request_id);
        $this->assertNull($row->cancelled_by);

        $this->assertSame(
            ['status' => 'COMPLETED'],
            $this->getJson("/api/public/restaurants/{$this->restaurant->slug}/orders/{$o->id}/status")->assertOk()->json('data'),
        );

        // The tills hear of it once more, as completed.
        $events = $this->feed($cursor)->assertOk()->json('data.events');
        $this->assertCount(1, $events);
        $this->assertSame($o->id, $events[0]['id']);
        $this->assertSame('completed', $events[0]['state']);

        // The old reject, sent again, is no longer the stored answer.
        $this->postJson("/api/pos/online-orders/{$o->id}/reject", $body, $h)
            ->assertStatus(409)->assertJsonPath('code', 'ORDER_NOT_PENDING');
    }

    public function test_an_order_cancelled_on_the_dashboard_and_corrected_was_never_a_rejection(): void
    {
        $o = $this->makeOrder();
        $set = fn (string $to, string $seen) => $this->actingAs($this->owner)
            ->patchJson("/api/dashboard/orders/{$o->id}/status", ['status' => $to, 'expected_status' => $seen, 'reason' => 'x'])
            ->assertOk();

        $set('CANCELLED', 'NEW');
        $this->assertNotNull(DB::table('orders')->where('id', $o->id)->value('cancelled_at'));
        $set('COMPLETED', 'CANCELLED');
        $this->app['auth']->forgetGuards();

        $row = DB::table('orders')->where('id', $o->id)->first();
        $this->assertSame('COMPLETED', $row->status);
        $this->assertNull($row->cancelled_at);
        $this->assertNull($row->rejected_at);
        $this->assertSame(
            ['status' => 'COMPLETED'],
            $this->getJson("/api/public/restaurants/{$this->restaurant->slug}/orders/{$o->id}/status")->assertOk()->json('data'),
        );
    }

    public function test_a_repeat_after_the_shift_closed_is_refused_and_changes_nothing(): void
    {
        $token2 = $this->claimTerminal(['fingerprint' => 'sha256:till-two'])['token'];
        $shift = $this->openShift($token2);
        $h = $this->deviceHeaders($token2);
        $o = $this->makeOrder();
        $body = $this->by(['client_request_id' => (string) Str::uuid()]);

        $this->postJson("/api/pos/online-orders/{$o->id}/accept", $body, $h)->assertOk();
        $at = DB::table('orders')->where('id', $o->id)->value('accepted_at');
        $this->closeShift($token2, $shift);

        $this->postJson("/api/pos/online-orders/{$o->id}/accept", $body, $h)
            ->assertStatus(403)->assertJsonPath('code', 'SHIFT_REQUIRED');
        $this->assertSame($at, DB::table('orders')->where('id', $o->id)->value('accepted_at'));
        $this->assertCount(1, $this->audited());
    }

    public function test_a_revoked_terminal_is_refused(): void
    {
        $t = $this->claimTerminal(['fingerprint' => 'sha256:to-revoke']);
        $this->actingAs($this->owner)->postJson("/api/dashboard/pos/terminals/{$t['terminal']->id}/revoke")->assertOk();
        $this->app['auth']->forgetGuards();

        $this->feed(null, $t['token'])->assertStatus(403)->assertJson(['code' => 'TERMINAL_REVOKED']);
    }

    public function test_the_status_endpoint_is_unchanged_for_orders_never_rejected(): void
    {
        $o = $this->makeOrder();
        $res = $this->getJson("/api/public/restaurants/{$this->restaurant->slug}/orders/{$o->id}/status")->assertOk();
        $this->assertSame(['status' => 'NEW'], $res->json('data'));
    }
}
