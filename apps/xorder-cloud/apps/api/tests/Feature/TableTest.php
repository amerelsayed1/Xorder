<?php

namespace Tests\Feature;

use App\Enums\BillRequestStatus;
use App\Models\BillRequest;
use App\Models\Branch;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\Notification;
use App\Models\Order;
use App\Models\OrderRound;
use App\Models\Restaurant;
use App\Models\TableVisit;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class TableTest extends TestCase
{
    use RefreshDatabase;

    private Restaurant $restaurant;

    private User $admin;

    private Branch $branch;

    private DiningArea $area;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant = Restaurant::factory()->create();
        $this->admin = User::factory()->restaurantAdmin($this->restaurant->id)->create();
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        $this->branch = new Branch(['name_en' => 'Main']);
        $this->branch->restaurant_id = $this->restaurant->id;
        $this->branch->save();

        $this->area = $this->makeArea('Indoor');
    }

    private function makeArea(string $name, bool $active = true): DiningArea
    {
        $a = new DiningArea(['branch_id' => $this->branch->id, 'name_en' => $name, 'is_active' => $active]);
        $a->restaurant_id = $this->restaurant->id;
        $a->save();

        return $a;
    }

    public function test_creating_a_table_issues_a_token_and_stamps_qr_time(): void
    {
        $res = $this->actingAs($this->admin)->postJson('/api/dashboard/tables', [
            'dining_area_id' => $this->area->id, 'label' => '12', 'seats_count' => 4,
        ])->assertCreated();

        $id = $res->json('data.id');
        $table = DiningTable::find($id);
        $this->assertNotEmpty($table->public_token);
        $this->assertNotNull($table->qr_generated_at);
        // Branch is derived from the area.
        $this->assertSame($this->branch->id, $table->branch_id);
    }

    public function test_a_missing_table_name_is_named_in_arabic(): void
    {
        // It read "حقل label مطلوب" (H-17).
        app()->setLocale('ar');

        $message = $this->actingAs($this->admin)
            ->withHeaders(['Accept-Language' => 'ar', 'X-Locale' => 'ar'])
            ->postJson('/api/dashboard/tables', ['dining_area_id' => $this->area->id])
            ->assertStatus(422)
            ->json('errors.label.0');

        $this->assertStringContainsString('الاسم', $message);
        $this->assertStringNotContainsString('label', $message);
    }

    public function test_label_must_be_unique_within_an_area_but_may_repeat_across_areas(): void
    {
        $other = $this->makeArea('Outdoor');

        $this->actingAs($this->admin)->postJson('/api/dashboard/tables', [
            'dining_area_id' => $this->area->id, 'label' => '5',
        ])->assertCreated();

        // Same label, same area → rejected.
        $this->actingAs($this->admin)->postJson('/api/dashboard/tables', [
            'dining_area_id' => $this->area->id, 'label' => '5',
        ])->assertStatus(422)->assertJsonValidationErrors('label');

        // Same label, different area → allowed.
        $this->actingAs($this->admin)->postJson('/api/dashboard/tables', [
            'dining_area_id' => $other->id, 'label' => '5',
        ])->assertCreated();
    }

    public function test_disabled_area_is_not_selectable_for_new_tables(): void
    {
        $disabled = $this->makeArea('Closed', active: false);

        $this->actingAs($this->admin)->postJson('/api/dashboard/tables', [
            'dining_area_id' => $disabled->id, 'label' => '1',
        ])->assertStatus(422)->assertJsonValidationErrors('dining_area_id');
    }

    public function test_index_filters_by_area_and_status(): void
    {
        $t = $this->makeTable('A1');
        $this->makeTable('B2', $this->makeArea('Outdoor'));

        $this->actingAs($this->admin)->getJson("/api/dashboard/tables?dining_area_id={$this->area->id}")
            ->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.label', 'A1');

        $t->update(['is_active' => false]);
        $this->actingAs($this->admin)->getJson('/api/dashboard/tables?status=inactive')
            ->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.label', 'A1');
    }

    public function test_regenerate_changes_the_token(): void
    {
        $table = $this->makeTable('9');
        $old = $table->public_token;

        $this->actingAs($this->admin)->postJson("/api/dashboard/tables/{$table->id}/qr/regenerate")
            ->assertOk();

        $this->assertNotSame($old, $table->fresh()->public_token);
    }

    public function test_qr_endpoint_returns_svg_and_url(): void
    {
        $table = $this->makeTable('7');

        $this->actingAs($this->admin)->getJson("/api/dashboard/tables/{$table->id}/qr")
            ->assertOk()
            ->assertJsonPath('data.public_token', $table->public_token)
            ->assertJsonStructure(['data' => ['svg', 'url']]);
    }

    public function test_single_table_qr_downloads_as_a_png(): void
    {
        $table = $this->makeTable('7');

        $res = $this->actingAs($this->admin)
            ->get("/api/dashboard/tables/{$table->id}/qr/download")
            ->assertOk();

        $res->assertHeader('Content-Type', 'image/png');

        ob_start();
        $res->baseResponse->sendContent();
        $this->assertStringStartsWith("\x89PNG", ob_get_clean());
    }

    public function test_bulk_qr_download_returns_a_zip_of_selected_tables(): void
    {
        $a = $this->makeTable('1');
        $b = $this->makeTable('2');
        $this->makeTable('3'); // not selected — must be excluded

        $res = $this->actingAs($this->admin)
            ->post('/api/dashboard/tables/qr/download-bulk', ['ids' => [$a->id, $b->id]]);

        $res->assertOk();
        $res->assertHeader('content-type', 'application/zip');

        $tmp = tempnam(sys_get_temp_dir(), 'qrtest-').'.zip';
        file_put_contents($tmp, $res->streamedContent());
        $zip = new \ZipArchive;
        $zip->open($tmp);
        $this->assertSame(2, $zip->numFiles);
        $names = [];
        for ($i = 0; $i < $zip->numFiles; $i++) {
            $names[] = $zip->getNameIndex($i);
        }
        $zip->close();
        unlink($tmp);

        $this->assertContains("qr-1-{$a->public_token}.png", $names);
        $this->assertContains("qr-2-{$b->public_token}.png", $names);
    }

    public function test_bulk_qr_download_ignores_tables_from_other_restaurants(): void
    {
        $mine = $this->makeTable('1');

        $other = Restaurant::factory()->create();
        $otherBranch = new Branch(['name_en' => 'Other']);
        $otherBranch->restaurant_id = $other->id;
        $otherBranch->save();
        $otherArea = new DiningArea(['branch_id' => $otherBranch->id, 'name_en' => 'X', 'is_active' => true]);
        $otherArea->restaurant_id = $other->id;
        $otherArea->save();
        $theirs = new DiningTable([
            'dining_area_id' => $otherArea->id, 'label' => '9',
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $theirs->restaurant_id = $other->id;
        $theirs->branch_id = $otherBranch->id;
        $theirs->save();

        $res = $this->actingAs($this->admin)
            ->post('/api/dashboard/tables/qr/download-bulk', ['ids' => [$mine->id, $theirs->id]]);

        $res->assertOk();
        $tmp = tempnam(sys_get_temp_dir(), 'qrtest-').'.zip';
        file_put_contents($tmp, $res->streamedContent());
        $zip = new \ZipArchive;
        $zip->open($tmp);
        // Only the caller's own table survives the tenant scope.
        $this->assertSame(1, $zip->numFiles);
        $zip->close();
        unlink($tmp);
    }

    public function test_bulk_qr_download_requires_at_least_one_id(): void
    {
        $this->actingAs($this->admin)
            ->postJson('/api/dashboard/tables/qr/download-bulk', ['ids' => []])
            ->assertStatus(422);
    }

    public function test_bulk_qr_export_returns_table_data_as_json(): void
    {
        $a = $this->makeTable('1');
        $b = $this->makeTable('2');
        $this->makeTable('3'); // not selected — must be excluded

        $res = $this->actingAs($this->admin)
            ->postJson('/api/dashboard/tables/qr/download-bulk', [
                'ids' => [$a->id, $b->id], 'format' => 'json',
            ]);

        $res->assertOk();
        $res->assertJsonCount(2, 'data');
        $res->assertJsonPath('count', 2);
        $res->assertJsonPath('data.0.label', '1');
        $res->assertJsonPath('data.0.public_token', $a->public_token);
        $res->assertJsonPath('data.0.url', $a->publicUrl());
        $res->assertJsonPath('data.1.label', '2');

        // The PNG rides along inline so the export stands on its own.
        $png = base64_decode($res->json('data.0.qr_png_base64'), true);
        $this->assertStringStartsWith("\x89PNG", $png);
        $this->assertSame("qr-1-{$a->public_token}.png", $res->json('data.0.qr_filename'));
    }

    public function test_bulk_qr_export_json_ignores_tables_from_other_restaurants(): void
    {
        $mine = $this->makeTable('1');

        $other = Restaurant::factory()->create();
        $otherBranch = new Branch(['name_en' => 'Other']);
        $otherBranch->restaurant_id = $other->id;
        $otherBranch->save();
        $otherArea = new DiningArea(['branch_id' => $otherBranch->id, 'name_en' => 'X', 'is_active' => true]);
        $otherArea->restaurant_id = $other->id;
        $otherArea->save();
        $theirs = new DiningTable([
            'dining_area_id' => $otherArea->id, 'label' => '9',
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $theirs->restaurant_id = $other->id;
        $theirs->branch_id = $otherBranch->id;
        $theirs->save();

        $res = $this->actingAs($this->admin)
            ->postJson('/api/dashboard/tables/qr/download-bulk', [
                'ids' => [$mine->id, $theirs->id], 'format' => 'json',
            ]);

        $res->assertOk();
        $res->assertJsonCount(1, 'data');
        $res->assertJsonPath('data.0.id', $mine->id);
    }

    public function test_bulk_qr_download_rejects_an_unknown_format(): void
    {
        $table = $this->makeTable('1');

        $this->actingAs($this->admin)
            ->postJson('/api/dashboard/tables/qr/download-bulk', [
                'ids' => [$table->id], 'format' => 'pdf',
            ])
            ->assertStatus(422);
    }

    public function test_table_with_orders_cannot_be_deleted(): void
    {
        $table = $this->makeTable('3');
        $order = new Order(['status' => 'NEW', 'items' => [], 'total' => 0, 'currency' => 'EGP', 'table_id' => $table->id]);
        $order->restaurant_id = $this->restaurant->id;
        $order->save();

        $this->actingAs($this->admin)->deleteJson("/api/dashboard/tables/{$table->id}")
            ->assertStatus(409);
    }

    private function makeBill(DiningTable $table, BillRequestStatus $status): BillRequest
    {
        $bill = new BillRequest([
            'table_id' => $table->id, 'public_token' => BillRequest::generateToken(),
            'status' => $status, 'requested_at' => now(),
        ]);
        $bill->restaurant_id = $table->restaurant_id;
        $bill->save();

        return $bill;
    }

    private function billAlert(BillRequest $bill): Notification
    {
        $n = new Notification([
            'type' => 'bill_request.created', 'title' => 'Bill request', 'body' => 'Table wants the bill',
            'data' => ['bill_request_id' => (string) $bill->id, 'url' => '/admin/requests'],
        ]);
        $n->restaurant_id = $bill->restaurant_id;
        $n->save();

        return $n;
    }

    public function test_deleting_a_table_cancels_its_open_bill_requests(): void
    {
        $table = $this->makeTable('B1');
        $open = [
            $this->makeBill($table, BillRequestStatus::REQUESTED),
            $this->makeBill($table, BillRequestStatus::SEEN),
            $this->makeBill($table, BillRequestStatus::IN_PROGRESS),
        ];
        $done = $this->makeBill($table, BillRequestStatus::COMPLETED);
        $alert = $this->billAlert($open[0]);

        // Another restaurant's open request is untouched.
        $other = Restaurant::factory()->create();
        $otherTable = new DiningTable(['dining_area_id' => $this->area->id, 'label' => 'X', 'public_token' => DiningTable::generateToken()]);
        $otherTable->restaurant_id = $other->id;
        $otherTable->branch_id = $this->branch->id;
        $otherTable->save();
        $theirs = $this->makeBill($otherTable, BillRequestStatus::REQUESTED);

        $this->actingAs($this->admin)->deleteJson("/api/dashboard/tables/{$table->id}")->assertOk();

        $this->assertNull(DiningTable::withoutGlobalScopes()->find($table->id));
        foreach ($open as $bill) {
            $fresh = BillRequest::withoutGlobalScopes()->find($bill->id);
            $this->assertSame(BillRequestStatus::CANCELLED, $fresh->status);
            $this->assertNotNull($fresh->cancelled_at);
        }
        $this->assertSame(BillRequestStatus::COMPLETED, BillRequest::withoutGlobalScopes()->find($done->id)->status);
        $this->assertNotNull($alert->fresh()->read_at);
        $this->assertSame(BillRequestStatus::REQUESTED, BillRequest::withoutGlobalScopes()->find($theirs->id)->status);
    }

    public function test_bulk_delete_cancels_open_bill_requests_and_spares_tables_with_orders(): void
    {
        $free = $this->makeTable('B2');
        $busy = $this->makeTable('B3');
        $order = new Order(['status' => 'NEW', 'items' => [], 'total' => 0, 'currency' => 'EGP', 'table_id' => $busy->id]);
        $order->restaurant_id = $this->restaurant->id;
        $order->save();
        $freeBill = $this->makeBill($free, BillRequestStatus::REQUESTED);
        $busyBill = $this->makeBill($busy, BillRequestStatus::REQUESTED);

        $this->actingAs($this->admin)->deleteJson('/api/dashboard/tables/bulk', ['ids' => [$free->id, $busy->id]])
            ->assertOk()->assertJsonPath('deleted', 1)->assertJsonPath('skipped', 1);

        $this->assertSame(BillRequestStatus::CANCELLED, BillRequest::withoutGlobalScopes()->find($freeBill->id)->status);
        // The table that is kept keeps its live request.
        $this->assertSame(BillRequestStatus::REQUESTED, BillRequest::withoutGlobalScopes()->find($busyBill->id)->status);
        $this->assertNotNull(DiningTable::withoutGlobalScopes()->find($busy->id));
    }

    public function test_a_table_with_orders_that_cannot_be_deleted_keeps_its_open_bill_request(): void
    {
        $table = $this->makeTable('B4');
        $order = new Order(['status' => 'NEW', 'items' => [], 'total' => 0, 'currency' => 'EGP', 'table_id' => $table->id]);
        $order->restaurant_id = $this->restaurant->id;
        $order->save();
        $bill = $this->makeBill($table, BillRequestStatus::REQUESTED);

        $this->actingAs($this->admin)->deleteJson("/api/dashboard/tables/{$table->id}")->assertStatus(409);

        $this->assertSame(BillRequestStatus::REQUESTED, BillRequest::withoutGlobalScopes()->find($bill->id)->status);
    }

    public function test_live_board_reflects_occupancy_and_flags_new_orders(): void
    {
        $table = $this->makeTable('L1');
        // No session, no active orders → available, not flashing.
        $this->actingAs($this->admin)->getJson('/api/dashboard/tables/live')
            ->assertOk()
            ->assertJsonPath('data.0.occupied', false)
            ->assertJsonPath('data.0.has_new_order', false);

        // A new order makes it occupied and flags it for the flashing card.
        $order = new Order(['status' => 'NEW', 'items' => [], 'total' => 0, 'currency' => 'EGP', 'table_id' => $table->id]);
        $order->restaurant_id = $this->restaurant->id;
        $order->save();

        $this->actingAs($this->admin)->getJson('/api/dashboard/tables/live')
            ->assertOk()
            ->assertJsonPath('data.0.occupied', true)
            ->assertJsonPath('data.0.has_new_order', true);

        // Completing the order drops it from the active set → the card stops
        // flashing, and with no live guest session the table frees up.
        $order->update(['status' => 'COMPLETED']);
        $this->actingAs($this->admin)->getJson('/api/dashboard/tables/live')
            ->assertOk()
            ->assertJsonPath('data.0.occupied', false)
            ->assertJsonPath('data.0.has_new_order', false);
    }

    public function test_a_table_seated_past_the_visit_limit_with_a_bill_keeps_its_timer(): void
    {
        // XORD-127 / XORD-074: a visit older than the time limit that still
        // has a staff round is open (the till's floor shows it); the dashboard
        // must keep showing when it was seated. One with nothing on it is
        // closed by the clock and reads as free.
        $billed = $this->makeTable('T1');
        $empty = $this->makeTable('T2');
        foreach ([$billed, $empty] as $table) {
            $visit = new TableVisit([
                'branch_id' => $this->branch->id, 'dining_area_id' => $this->area->id,
                'table_id' => $table->id, 'status' => 'OPEN', 'opened_at' => now()->subMinutes(300),
            ]);
            $visit->restaurant_id = $this->restaurant->id;
            $visit->save();
            if ($table->is($billed)) {
                $order = new Order(['status' => 'NEW', 'items' => [], 'total' => 0, 'currency' => 'EGP',
                    'table_id' => $table->id, 'table_visit_id' => $visit->id]);
                $order->restaurant_id = $this->restaurant->id;
                $order->save();
                $round = new OrderRound(['order_id' => $order->id, 'sequence' => 1, 'total' => 0, 'submitted_at' => now()]);
                $round->restaurant_id = $this->restaurant->id;
                $round->save(); // no diner session: a staff round
            }
        }

        $byLabel = collect($this->actingAs($this->admin)->getJson('/api/dashboard/tables')->assertOk()->json('data'))->keyBy('label');
        $this->assertSame('occupied', $byLabel['T1']['occupancy']['state']);
        $this->assertNotNull($byLabel['T1']['occupancy']['since']);
        $this->assertSame('available', $byLabel['T2']['occupancy']['state']);
        $this->assertNull($byLabel['T2']['occupancy']['since']);
    }

    public function test_tables_list_shows_occupancy_with_counts_and_a_filter(): void
    {
        $free = $this->makeTable('T1');
        $seated = $this->makeTable('T2');
        $ordered = $this->makeTable('T3');
        $off = $this->makeTable('T4');
        $off->update(['is_active' => false]);

        // A live guest visit seats T2…
        $visit = new TableVisit([
            'branch_id' => $this->branch->id, 'dining_area_id' => $this->area->id,
            'table_id' => $seated->id, 'status' => 'OPEN', 'opened_at' => now()->subMinutes(20),
        ]);
        $visit->restaurant_id = $this->restaurant->id;
        $visit->save();

        // …and an open order (no visit) occupies T3.
        $order = new Order(['status' => 'NEW', 'items' => [], 'total' => 0, 'currency' => 'EGP', 'table_id' => $ordered->id]);
        $order->restaurant_id = $this->restaurant->id;
        $order->save();

        $res = $this->actingAs($this->admin)->getJson('/api/dashboard/tables')
            ->assertOk()
            // A switched-off table seats nobody: in "All", in neither tab.
            ->assertJsonPath('summary.occupancy', ['all' => 4, 'available' => 1, 'occupied' => 2]);
        $byLabel = collect($res->json('data'))->keyBy('label');
        $this->assertSame('available', $byLabel['T1']['occupancy']['state']);
        $this->assertSame('occupied', $byLabel['T2']['occupancy']['state']);
        $this->assertNotNull($byLabel['T2']['occupancy']['since']);
        $this->assertSame(1, $byLabel['T3']['occupancy']['active_orders']);
        $this->assertSame('inactive', $byLabel['T4']['occupancy']['state']);

        // The filter narrows the rows; the counts still describe every tab.
        $this->actingAs($this->admin)->getJson('/api/dashboard/tables?occupancy=occupied')
            ->assertOk()
            ->assertJsonCount(2, 'data')
            ->assertJsonPath('summary.occupancy.all', 4);
        $this->actingAs($this->admin)->getJson('/api/dashboard/tables?occupancy=available')
            ->assertOk()
            ->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.label', 'T1');
        $this->actingAs($this->admin)->getJson('/api/dashboard/tables?occupancy=bogus')
            ->assertStatus(422);
    }

    public function test_a_visit_past_its_time_limit_no_longer_occupies_the_table(): void
    {
        $table = $this->makeTable('Old');
        $visit = new TableVisit([
            'branch_id' => $this->branch->id, 'dining_area_id' => $this->area->id,
            'table_id' => $table->id, 'status' => 'OPEN',
            'opened_at' => now()->subMinutes((int) config('platform.table_session_ttl_minutes', 240) + 5),
        ]);
        $visit->restaurant_id = $this->restaurant->id;
        $visit->save();

        // Same rule as the live board: a forgotten visit stops counting.
        $this->actingAs($this->admin)->getJson('/api/dashboard/tables')
            ->assertOk()
            ->assertJsonPath('data.0.occupancy.state', 'available');
        $this->actingAs($this->admin)->getJson('/api/dashboard/tables/live')
            ->assertOk()
            ->assertJsonPath('data.0.occupied', false);
    }

    public function test_bulk_create_stores_each_typed_name_with_a_token(): void
    {
        $this->actingAs($this->admin)->postJson('/api/dashboard/tables/bulk', [
            'dining_area_id' => $this->area->id,
            'labels' => ['Patio 1', 'Patio 2', 'Window', 'Bar'],
        ])->assertCreated()->assertJsonCount(4, 'data');

        $labels = DiningTable::where('dining_area_id', $this->area->id)->pluck('label')->all();
        $this->assertSame(['Patio 1', 'Patio 2', 'Window', 'Bar'], $labels);
        // Every table in the batch is independently QR-ready.
        $this->assertCount(4, DiningTable::whereNotNull('public_token')->whereNotNull('qr_generated_at')->get());
    }

    public function test_bulk_create_trims_and_drops_blank_and_duplicate_names(): void
    {
        $this->actingAs($this->admin)->postJson('/api/dashboard/tables/bulk', [
            'dining_area_id' => $this->area->id,
            'labels' => ['  A  ', '', 'B', 'A', '   '],
        ])->assertCreated()->assertJsonCount(2, 'data');

        $this->assertSame(['A', 'B'], DiningTable::orderBy('id')->pluck('label')->all());
    }

    public function test_bulk_create_rejects_when_every_name_is_blank(): void
    {
        $this->actingAs($this->admin)->postJson('/api/dashboard/tables/bulk', [
            'dining_area_id' => $this->area->id, 'labels' => ['', '   '],
        ])->assertStatus(422)->assertJsonValidationErrors('labels');

        $this->assertSame(0, DiningTable::count());
    }

    public function test_bulk_create_rejects_the_whole_batch_when_a_label_already_exists(): void
    {
        $this->makeTable('Table 2');

        $this->actingAs($this->admin)->postJson('/api/dashboard/tables/bulk', [
            'dining_area_id' => $this->area->id,
            'labels' => ['Table 1', 'Table 2', 'Table 3'],
        ])->assertStatus(422)->assertJsonValidationErrors('labels');

        // No partial insert: only the pre-existing table remains.
        $this->assertSame(1, DiningTable::count());
    }

    private function makeTable(string $label, ?DiningArea $area = null): DiningTable
    {
        $area ??= $this->area;
        $t = new DiningTable([
            'dining_area_id' => $area->id, 'label' => $label,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $t->restaurant_id = $this->restaurant->id;
        $t->branch_id = $area->branch_id;
        $t->save();

        return $t;
    }
}
