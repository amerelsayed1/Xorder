<?php

/**
 * QA fixtures for the 2026-12-29 task. Idempotent: running it twice adds nothing.
 *
 *   source <scratchpad>/qa/env.sh
 *   cd apps/xorder-cloud/apps/api && php artisan tinker --execute="require '<this file>';"
 *
 * Refuses to run on anything but the QA SQLite file. The password comes from
 * QA_PASSWORD in the environment and is never printed.
 */

use App\Enums\Feature;
use App\Enums\RoleEnum;
use App\Enums\UserStatus;
use App\Models\BillRequest;
use App\Models\Branch;
use App\Models\Category;
use App\Models\Customer;
use App\Models\CustomerAddress;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\InternalReview;
use App\Models\Lead;
use App\Models\MenuItem;
use App\Models\Option;
use App\Models\OptionGroup;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\OrderRound;
use App\Models\Plan;
use App\Models\PosTerminal;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\TableVisit;
use App\Models\TenderType;
use App\Models\User;
use App\Services\PlanEntitlementService;
use App\Services\PosOrderService;
use App\Services\PosProvisioningService;
use App\Services\PosRefundService;
use App\Services\PosShiftService;
use App\Services\TenantRoleService;
use App\Support\TenantContext;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Str;

(function () {
    $db = (string) DB::connection()->getDatabaseName();
    if (DB::connection()->getDriverName() !== 'sqlite' || ! str_ends_with($db, '/scratchpad/qa/qa.sqlite') || ! app()->environment('local')) {
        throw new RuntimeException('Not the QA database. Source qa/env.sh first.');
    }
    $password = (string) getenv('QA_PASSWORD');
    if ($password === '') {
        throw new RuntimeException('QA_PASSWORD is not set.');
    }

    // Stable ids so the services' own idempotency also protects a second run.
    $uuid = function (string $key): string {
        $h = md5('xorder-qa-2026-12-29:'.$key);

        return sprintf('%s-%s-4%s-a%s-%s', substr($h, 0, 8), substr($h, 8, 4), substr($h, 13, 3), substr($h, 17, 3), substr($h, 20, 12));
    };
    $user = function (Restaurant $r, string $username, string $name, RoleEnum $role, ?Role $tenantRole = null) use ($password): User {
        $u = User::where('restaurant_id', $r->id)->where('username', $username)->first();
        if ($u === null) {
            $u = new User;
            $u->forceFill([
                'name' => $name, 'username' => $username, 'email' => $username.'@xorder.test',
                'password' => Hash::make($password), 'role' => $role, 'restaurant_id' => $r->id,
                'status' => UserStatus::ACTIVE, 'email_verified_at' => now(),
            ]);
        }
        $u->forceFill(['role_id' => $tenantRole?->id])->save();

        return $u->refresh();
    };

    // ---- 1. Plan with every feature, and the main restaurant on it
    $plan = Plan::updateOrCreate(['name' => 'QA All Features'], [
        'price' => 1999, 'currency' => 'EGP', 'is_active' => true, 'sort_order' => 99,
        'feature_keys' => array_map(fn (Feature $f) => $f->value, Feature::cases()),
        'max_terminals' => 10,
    ]);

    $r = Restaurant::where('slug', 'mahsoub-restaurnt')->firstOrFail();
    $firstRun = $r->subscription_plan !== $plan->name;
    if ($firstRun) {
        $r->update([
            'subscription_plan' => $plan->name, 'subscription_status' => 'ACTIVE',
            'subscription_start_date' => now()->subMonth()->toDateString(),
            'subscription_end_date' => now()->addYear()->toDateString(),
            'timezone' => $r->timezone ?: 'Africa/Cairo',
        ]);
    }
    app(PlanEntitlementService::class)->sync($r->refresh());
    if ($firstRun) {
        $r->refresh()->update(['ordering_mode' => 'system', 'accepts_orders' => true]);
    }
    $r->refresh();

    TenantContext::overrideId($r->id);
    try {
        // ---- 2. Branches
        $types = ['dine_in', 'pickup', 'takeaway', 'delivery'];
        $main = Branch::where('code', 'QAMAIN')->first() ?? Branch::create([
            'code' => 'QAMAIN', 'name_ar' => 'فرع المعادي', 'name_en' => 'Maadi', 'city' => 'Cairo', 'country' => 'EG',
            'address_ar' => '١٢ شارع ٩، المعادي', 'address_en' => '12 Road 9, Maadi',
            'phone' => '+201005550101', 'whatsapp_number' => '+201005550101',
            'supported_order_types' => $types, 'sort_order' => 1,
        ]);
        $long = Branch::where('code', 'QALONG')->first() ?? Branch::create([
            'code' => 'QALONG',
            'name_ar' => 'فرع التجمع الخامس Fifth Settlement – مول كايرو فيستيفال سيتي الدور الأرضي بوابة 7 بجوار Food Court',
            'name_en' => 'Fifth Settlement التجمع الخامس – Cairo Festival City Mall, Ground Floor, Gate 7 beside the Food Court',
            'city' => 'New Cairo', 'country' => 'EG',
            'address_ar' => 'كايرو فيستيفال سيتي، الطريق الدائري، القاهرة الجديدة', 'address_en' => 'Cairo Festival City, Ring Road, New Cairo',
            'phone' => '+201005550102', 'whatsapp_number' => '+201005550102',
            'supported_order_types' => $types, 'sort_order' => 2,
        ]);

        // ---- 3. Areas and tables
        $area = fn (Branch $b, string $ar, string $en, string $type, int $o) => DiningArea::firstOrCreate(
            ['branch_id' => $b->id, 'name_en' => $en],
            ['name_ar' => $ar, 'type' => $type, 'display_order' => $o, 'is_active' => true],
        );
        $table = fn (DiningArea $a, string $label, int $seats, bool $active = true) => DiningTable::firstOrCreate(
            ['dining_area_id' => $a->id, 'label' => $label],
            ['branch_id' => $a->branch_id, 'seats_count' => $seats, 'is_active' => $active,
                'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now()],
        );
        $hall = $area($main, 'الصالة', 'Main hall', 'indoor', 1);
        $terrace = $area($main, 'التراس الخارجي', 'Terrace', 'outdoor', 2);
        $upper = $area($long, 'الدور العلوي – قسم العائلات Family section', 'Upper floor – family section', 'indoor', 1);
        foreach (range(1, 8) as $n) {
            $table($hall, "T$n", $n % 2 ? 2 : 4);
        }
        foreach (range(1, 4) as $n) {
            $table($terrace, "X$n", 6);
        }
        $table($terrace, 'X5', 6, false);
        foreach (range(1, 4) as $n) {
            $table($upper, "F$n", 8);
        }
        $table($upper, 'طاولة VIP 12 بجوار النافذة', 12);

        // ---- 4. Roles and staff
        $owner = User::where('restaurant_id', $r->id)->where('username', 'qa-owner')->firstOrFail();
        $roles = app(TenantRoleService::class);
        if (! $r->roles()->where('is_system', true)->exists()) {
            $roles->seedSystemRoles($r);
        }
        $role = function (string $name, string $ar, array $caps) use ($roles, $owner): Role {
            return Role::where('name', $name)->first()
                ?? $roles->create($owner, ['name' => $name, 'name_ar' => $ar, 'capabilities' => $caps]);
        };
        $manager = $role('QA Manager', 'مدير الفرع', [
            'orders.view', 'orders.update', 'menu.view', 'menu.create', 'menu.update', 'menu.delete',
            'tables.view', 'tables.create', 'tables.update', 'branches.view', 'branches.update', 'bills.view', 'bills.update',
            'customers.view', 'customers.create', 'reviews.view', 'reviews.update', 'analytics.view', 'reports.view',
            'settings.view', 'staff.view', 'pos.operate', 'pos.discount', 'pos.void', 'pos.refund', 'pos.shift_open',
            'pos.shift_close', 'pos.cash_movement', 'pos.reprint',
        ]);
        $limited = $role('QA Limited', 'موظف طلبات', ['orders.view', 'orders.update', 'menu.view', 'tables.view', 'pos.operate', 'pos.shift_open', 'pos.shift_close']);
        $user($r, 'qa-staff', 'سارة QA Staff', RoleEnum::RESTAURANT_STAFF, $limited);
        $user($r, 'qa-manager', 'كريم QA Manager', RoleEnum::RESTAURANT_STAFF, $manager);

        // ---- 5. Customers
        $customers = [];
        foreach ([
            ['منى عبد الرحمن', '+201001112233', 'mona@example.test', '١٥ شارع النصر، الدور ٣، شقة ١٢'],
            ['John Smith', '+201112223344', 'john@example.test', '8 Road 233, Degla, Maadi'],
            ['عبد الرحمن محمد عبد العزيز المنشاوي Abdelrahman El-Menshawy', '+201223334455', null, 'كومباوند Mountain View Hyde Park، بوابة 2، فيلا 118، التجمع الخامس، القاهرة الجديدة'],
            ['Laila لـيلى', '+201554445566', null, null],
        ] as [$name, $phone, $email, $address]) {
            $c = Customer::where('phone', $phone)->first() ?? Customer::create(compact('name', 'phone', 'email'));
            if ($address !== null && ! $c->addresses()->exists()) {
                CustomerAddress::create(['customer_id' => $c->id, 'label' => 'المنزل', 'address' => $address, 'is_default' => true]);
            }
            $customers[] = $c;
        }

        // ---- 6. Products at the edges
        $cat = Category::firstOrCreate(['name_en' => 'QA Edge cases'], ['name_ar' => 'حالات الاختبار', 'display_order' => 90, 'is_active' => true]);
        $photo = MenuItem::whereNotNull('image_url')->orderBy('id')->value('image_url');
        $item = fn (string $en, array $rest) => MenuItem::firstOrCreate(['name_en' => $en], $rest + ['category_id' => $cat->id, 'is_available' => true]);
        $longItem = $item('Slow-roasted Lamb Shoulder with Saffron Rice, Toasted Almonds, Garlic Yoghurt and Grilled Seasonal Vegetables (serves 4 to 6)', [
            'name_ar' => 'كتف ضأن مشوي على نار هادئة مع أرز بالزعفران ولوز محمص وزبادي بالثوم وخضروات موسمية مشوية Family Size (يكفي ٤ إلى ٦ أفراد)',
            'description_en' => str_repeat('Marinated overnight, roasted for six hours and carved at the table. ', 4),
            'description_ar' => str_repeat('متبل طوال الليل ومشوي لمدة ست ساعات ويقطع أمامك على الطاولة. ', 4),
            'price' => 1250.50, 'image_url' => $photo, 'display_order' => 1, 'is_featured' => true,
        ]);
        $sale = $item('Discounted Chicken Bowl', ['name_ar' => 'طبق دجاج بخصم', 'price' => 180, 'discounted_price' => 129.75, 'image_url' => $photo, 'display_order' => 2]);
        $noPhoto = $item('No-photo Lentil Soup', ['name_ar' => 'شوربة عدس بدون صورة', 'price' => 45, 'image_url' => null, 'display_order' => 3]);
        $item('Unavailable Seafood Platter', ['name_ar' => 'طبق مأكولات بحرية غير متاح', 'price' => 420, 'image_url' => $photo, 'is_available' => false, 'display_order' => 4]);
        $item('Discounted, no photo, unavailable Dessert', ['name_ar' => 'حلوى بخصم وبدون صورة وغير متاحة', 'price' => 60, 'discounted_price' => 40, 'image_url' => null, 'is_available' => false, 'display_order' => 5]);
        $item('Free Water', ['name_ar' => 'مياه مجانية', 'price' => 0, 'image_url' => null, 'display_order' => 6]);

        // An item with required sizes and optional extras, for a tall item dialog.
        $sized = $item('Kofta by weight, with extras', ['name_ar' => 'كفتة بالوزن مع إضافات', 'price' => 260, 'image_url' => $photo, 'display_order' => 7, 'description_ar' => 'اختر الوزن والصوص', 'description_en' => 'Choose a weight and sauces']);
        foreach ([
            ['Size', 'الوزن', true, 1, [['¼ kg', 'ربع كيلو', 260], ['½ kg', 'نصف كيلو', 500], ['1 kg', 'كيلو', 980]]],
            ['Sauces', 'الصوص', false, 5, [['Tahini', 'طحينة', 0], ['Garlic', 'ثومية', 0], ['Chilli', 'شطة', 5], ['Extra bread', 'عيش زيادة', 10], ['A sauce with a very long name for the narrow phone', 'صوص باسم طويل جدا لاختبار الشاشة الضيقة', 15]]],
        ] as [$en, $ar, $variant, $max, $options]) {
            $group = OptionGroup::where('menu_item_id', $sized->id)->where('name_en', $en)->first();
            if ($group === null) {
                $group = new OptionGroup(['menu_item_id' => $sized->id, 'name_en' => $en, 'name_ar' => $ar, 'is_variant' => $variant, 'is_required' => $variant, 'max_select' => $max]);
                $group->restaurant_id = $r->id;
                $group->save();
                foreach ($options as [$oen, $oar, $price]) {
                    $option = new Option(['option_group_id' => $group->id, 'name_en' => $oen, 'name_ar' => $oar, 'price' => $price, 'is_available' => true]);
                    $option->restaurant_id = $r->id;
                    $option->save();
                }
            }
        }

        // ---- 7. Guest orders, every status and type. The note is the key.
        // Same rows the public intake writes: order, round 1, server-priced lines.
        $t = fn (string $label) => DiningTable::where('label', $label)->firstOrFail();
        $guest = function (string $key, string $status, string $type, Branch $b, int $minutesAgo, array $lines, ?Customer $c = null, ?DiningTable $tbl = null, array $extra = []) use ($r) {
            $note = "QA-$key";
            if ($o = Order::where('note', $note)->first()) {
                return $o;
            }

            return DB::transaction(function () use ($note, $status, $type, $b, $minutesAgo, $lines, $c, $tbl, $extra, $r) {
                $at = now()->subMinutes($minutesAgo);
                $rows = array_map(function ($l) {
                    [$m, $q] = $l;
                    $unit = (float) ($m->discounted_price ?? $m->price);

                    return ['menu_item_id' => $m->id, 'name' => $m->name_ar, 'name_ar' => $m->name_ar, 'name_en' => $m->name_en, 'qty' => $q, 'options' => [], 'note' => $l[2] ?? null, 'unit_price' => $unit, 'line_total' => round($unit * $q, 2)];
                }, $lines);
                $total = array_sum(array_column($rows, 'line_total'));
                $visit = null;
                if ($tbl !== null && $status === 'NEW') {
                    $visit = TableVisit::where('table_id', $tbl->id)->where('status', 'OPEN')->first();
                    if ($visit === null) {
                        $visit = (new TableVisit)->forceFill(['restaurant_id' => $r->id, 'branch_id' => $b->id, 'dining_area_id' => $tbl->dining_area_id, 'table_id' => $tbl->id, 'status' => 'OPEN', 'opened_at' => $at]);
                        $visit->save();
                    }
                }
                $o = new Order([
                    'status' => $status, 'items' => $rows, 'total' => $total, 'currency' => $r->currency->value,
                    'order_type' => $type, 'note' => $note, 'source' => $extra['source'] ?? 'menu', 'branch_id' => $b->id,
                    'customer_id' => $c?->id, 'customer_name' => $c?->name, 'customer_phone' => $c?->phone,
                    'customer_address_id' => $type === 'delivery' ? $c?->addresses()->value('id') : null,
                    'table_id' => $tbl?->id, 'dining_area_id' => $tbl?->dining_area_id, 'table_visit_id' => $visit?->id,
                ]);
                $o->forceFill(['restaurant_id' => $r->id, 'created_at' => $at, 'updated_at' => $at] + ($extra['set'] ?? []))->save();
                $round = new OrderRound(['order_id' => $o->id, 'sequence' => 1, 'total' => $total, 'submitted_at' => $at]);
                $round->restaurant_id = $r->id;
                $round->save();
                foreach ($rows as $l) {
                    $i = new OrderItem(['order_id' => $o->id, 'order_round_id' => $round->id, 'name' => $l['name'], 'name_ar' => $l['name_ar'], 'name_en' => $l['name_en'], 'quantity' => $l['qty'], 'options' => [], 'note' => $l['note'], 'unit_price' => $l['unit_price'], 'line_total' => $l['line_total']]);
                    $i->forceFill(['restaurant_id' => $r->id, 'menu_item_id' => $l['menu_item_id'], 'unit_price_minor' => (int) round($l['unit_price'] * 100), 'line_total_minor' => (int) round($l['line_total'] * 100), 'price_source' => 'server'])->save();
                }

                return $o;
            });
        };
        $hummus = MenuItem::where('name_en', 'Hummus Beiruti')->firstOrFail();
        $grill = MenuItem::where('name_en', 'Mixed Grill')->firstOrFail();
        $done = fn (int $min) => ['set' => ['completed_at' => now()->subMinutes($min), 'completed_by' => $owner->id]];
        $guest('pending-whatsapp', 'PENDING', 'delivery', $main, 4, [[$grill, 2], [$hummus, 1, 'بدون ثوم']], $customers[0]);
        $guest('pending-whatsapp-long', 'PENDING', 'pickup', $long, 12, [[$longItem, 1]], $customers[2]);
        $guest('new-delivery', 'NEW', 'delivery', $main, 9, [[$longItem, 1], [$sale, 3]], $customers[2]);
        $guest('new-pickup', 'NEW', 'pickup', $long, 6, [[$sale, 1], [$noPhoto, 2]], $customers[1]);
        $dine = $guest('new-dine-in', 'NEW', 'dine_in', $main, 25, [[$hummus, 2], [$grill, 1]], null, $t('T2'));
        $guest('new-waiter', 'NEW', 'dine_in', $main, 40, [[$grill, 3]], null, $t('T5'), ['source' => 'waiter', 'set' => ['waiter_user_id' => $owner->id]]);
        $guest('completed-delivery', 'COMPLETED', 'delivery', $main, 150, [[$grill, 1]], $customers[0], null, $done(110));
        $guest('completed-pickup-old', 'COMPLETED', 'pickup', $long, 60 * 24 * 3, [[$sale, 2]], $customers[3], null, $done(60 * 24 * 3 - 20));
        $guest('completed-dine-in', 'COMPLETED', 'dine_in', $main, 60 * 26, [[$longItem, 1], [$hummus, 4]], null, $t('T7'), $done(60 * 25));
        $guest('cancelled', 'CANCELLED', 'delivery', $main, 200, [[$noPhoto, 1]], $customers[1], null, ['set' => ['cancelled_at' => now()->subMinutes(190), 'cancelled_by' => $owner->id, 'cancellation_reason' => 'العميل ألغى الطلب Customer cancelled']]);
        foreach (range(1, 24) as $n) { // enough for a second page
            $guest("history-$n", $n % 6 === 0 ? 'CANCELLED' : 'COMPLETED', ['delivery', 'pickup'][$n % 2], $n % 3 ? $main : $long, 60 * 24 * $n + 60, [[[$hummus, $grill, $sale][$n % 3], 1 + $n % 4]], $customers[$n % 4], null,
                $n % 6 === 0 ? ['set' => ['cancelled_at' => now()->subDays($n), 'cancelled_by' => $owner->id]] : $done(60 * 24 * $n + 25));
        }

        // ---- 8. Bill request and reviews
        if (! BillRequest::where('customer_note', 'QA bill')->exists()) {
            BillRequest::create(['branch_id' => $main->id, 'dining_area_id' => $dine->dining_area_id, 'table_id' => $dine->table_id, 'order_id' => $dine->id, 'public_token' => Str::random(40), 'status' => 'REQUESTED', 'customer_note' => 'QA bill', 'requested_at' => now()->subMinutes(3)]);
        }
        foreach ([[5, 'الأكل ممتاز والخدمة سريعة', 'منى', 'NEW'], [2, 'Order was late and the grill arrived cold. '.str_repeat('Long comment. ', 15), 'John', 'IN_REVIEW'], [4, null, null, 'RESOLVED']] as $i => [$rating, $comment, $name, $status]) {
            if (InternalReview::count() <= $i) {
                InternalReview::create(['branch_id' => $main->id, 'rating' => $rating, 'comment' => $comment, 'customer_name' => $name, 'status' => $status, 'contact_permission' => $i === 1, 'customer_phone' => $i === 1 ? '+201112223344' : null]);
            }
        }

        // ---- 9. Till, one closed and one open shift, sales, a refund (real services)
        $prov = app(PosProvisioningService::class);
        $till = PosTerminal::where('name', 'QA Till 1')->first() ?? $prov->provision($r, $owner, ['name' => 'QA Till 1', 'branch_id' => $main->id]);
        if (! $till->isActive()) {
            $prov->claim(['tenant_slug' => $r->slug, 'pairing_code' => $prov->issuePairingCode($till, $owner), 'platform' => 'windows', 'app_version' => '1.4.2', 'fingerprint' => 'sha256:qa-fixture-till']);
            TenantContext::overrideId($r->id); // claim() clears the pin
            $till->refresh();
            $till->forceFill(['last_seen_at' => now()])->save();
        }
        PosTerminal::where('name', 'QA Till 2 – كاشير الدور العلوي')->exists() || $prov->provision($r, $owner, ['name' => 'QA Till 2 – كاشير الدور العلوي', 'branch_id' => $long->id]);

        $cash = TenderType::where('kind', 'cash')->orderBy('id')->firstOrFail();
        $card = TenderType::where('kind', 'card')->orderBy('id')->first()
            ?? tap((new TenderType(['name' => 'Card', 'kind' => 'card']))->forceFill(['restaurant_id' => $r->id]))->save();
        $shifts = app(PosShiftService::class);
        $orders = app(PosOrderService::class);
        $sell = function (string $key, string $shift, $at, string $type, array $lines, array $split, ?Customer $c = null, int $discount = 0) use ($orders, $till, $main, $owner, $uuid) {
            if ($o = Order::where('client_transaction_id', $uuid("sale-$key"))->first()) {
                return $o;
            }
            $o = $orders->create($till, [
                'client_transaction_id' => $uuid("sale-$key"), 'branch_id' => $main->id, 'order_type' => $type,
                'customer_id' => $c?->id, 'acting_user_id' => $owner->id, 'shift_client_id' => $uuid($shift),
                'created_at' => $at->toIso8601String(), 'order_discount' => ['amount_minor' => $discount, 'reason' => 'QA'],
                'lines' => array_map(fn ($l, $i) => ['client_line_id' => "$key-$i", 'menu_item_id' => $l[0]->id, 'quantity' => $l[1], 'name_snapshot' => $l[0]->name_en], $lines, array_keys($lines)),
                'payments' => [],
            ])['order'];
            // Pay what the server priced: shares of the total, the last takes the rest.
            $left = (int) $o->total_minor;
            foreach ($split as $n => [$tender, $share]) {
                $amount = $n === count($split) - 1 && $share === null ? $left : (int) floor($o->total_minor * ($share ?? 1));
                if ($amount > 0) {
                    $orders->addPayment($till, (string) $o->client_transaction_id, ['client_transaction_id' => $uuid("pay-$key-$n"), 'tender_type_id' => $tender->id, 'amount_minor' => $amount, 'received_at' => $at->toIso8601String(), 'acting_user_id' => $owner->id, 'shift_client_id' => $uuid($shift)]);
                    $left -= $amount;
                }
            }

            return $o->refresh();
        };
        $open = function (string $key, $at) use ($shifts, $till, $main, $owner, $uuid) {
            \App\Models\PosShift::where('client_transaction_id', $uuid($key))->exists()
                || $shifts->open($till, ['client_transaction_id' => $uuid($key), 'branch_id' => $main->id, 'opening_float_minor' => 50000, 'opened_at' => $at->toIso8601String(), 'acting_user_id' => $owner->id]);
        };
        $move = function (string $key, string $shift, $at, string $dir, int $amount, string $reason) use ($shifts, $till, $owner, $uuid) {
            \App\Models\PosCashMovement::where('client_transaction_id', $uuid($key))->exists()
                || $shifts->cashMovement($till, ['client_transaction_id' => $uuid($key), 'shift_client_id' => $uuid($shift), 'acting_user_id' => $owner->id, 'direction' => $dir, 'amount_minor' => $amount, 'reason' => $reason, 'occurred_at' => $at->toIso8601String()]);
        };

        $y = now()->subDay();
        $open('shift-1', $y->copy()->subHours(6));
        $s1 = \App\Models\PosShift::where('client_transaction_id', $uuid('shift-1'))->firstOrFail();
        if ($s1->status === 'open') {
            $sell('a1', 'shift-1', $y->copy()->subHours(5), 'takeaway', [[$grill, 2], [$hummus, 1]], [[$cash, null]]);
            $sell('a2', 'shift-1', $y->copy()->subHours(4), 'takeaway', [[$longItem, 1]], [[$card, null]], $customers[2]);
            $sell('a3', 'shift-1', $y->copy()->subHours(3), 'delivery', [[$sale, 4]], [[$cash, 0.5], [$card, null]], $customers[0], 2000);
            $move('move-1', 'shift-1', $y->copy()->subHours(2), 'out', 7500, 'شراء خضروات Vegetables');
            $shifts->close($till, $uuid('shift-1'), ['client_transaction_id' => $uuid('shift-1-close'), 'counted_cash_minor' => $shifts->expectedCash($s1) - 1000, 'closed_at' => $y->toIso8601String(), 'acting_user_id' => $owner->id, 'variance_reason' => 'فرق فكة QA short by 10']);
        }
        $open('shift-2', now()->subHours(2));
        $sell('b1', 'shift-2', now()->subMinutes(100), 'takeaway', [[$hummus, 3], [$noPhoto, 1]], [[$cash, null]]);
        $refundable = $sell('b2', 'shift-2', now()->subMinutes(70), 'takeaway', [[$grill, 1], [$sale, 1]], [[$card, null]], $customers[1]);
        $sell('b3-unpaid', 'shift-2', now()->subMinutes(30), 'takeaway', [[$sale, 2]], []);
        $sell('b4-part-paid', 'shift-2', now()->subMinutes(15), 'takeaway', [[$longItem, 1]], [[$cash, 0.4]]);
        if (! \App\Models\PosRefund::where('client_transaction_id', $uuid('refund-1'))->exists()) {
            app(PosRefundService::class)->create($till, ['client_transaction_id' => $uuid('refund-1'), 'order_id' => (string) $refundable->client_transaction_id, 'kind' => 'refund', 'amount_minor' => 5000, 'tenders' => [['tender_type_id' => $card->id, 'amount_minor' => 5000]], 'reason' => 'صنف ناقص Missing item', 'occurred_at' => now()->subMinutes(50)->toIso8601String(), 'acting_user_id' => $owner->id, 'authorized_by_user_id' => $owner->id, 'shift_client_id' => $uuid('shift-2')]);
        }
    } finally {
        TenantContext::clearOverride();
    }

    // ---- 10. Second restaurant with an empty menu, third with an expired subscription
    $other = function (string $slug, string $ar, string $en, array $sub) use ($plan): Restaurant {
        $x = Restaurant::where('slug', $slug)->first() ?? Restaurant::create([
            'slug' => $slug, 'name_ar' => $ar, 'name_en' => $en, 'phone' => '+201005550200', 'whatsapp_number' => '+201005550200',
            'default_language' => 'ar', 'currency' => 'EGP', 'timezone' => 'Africa/Cairo', 'status' => 'ACTIVE', 'subscription_plan' => $plan->name,
        ] + $sub);
        app(PlanEntitlementService::class)->sync($x);
        $x->roles()->where('is_system', true)->exists() || app(TenantRoleService::class)->seedSystemRoles($x);

        return $x->refresh();
    };
    $empty = $other('qa-empty', 'مطعم بلا قائمة', 'QA Empty Menu', ['subscription_status' => 'TRIAL', 'subscription_start_date' => now()->toDateString(), 'subscription_end_date' => now()->addMonth()->toDateString()]);
    $user($empty, 'qa-empty', 'QA Empty Owner', RoleEnum::RESTAURANT_ADMIN);
    $expired = $other('qa-expired', 'مطعم اشتراكه منتهي', 'QA Expired', ['subscription_status' => 'EXPIRED', 'subscription_start_date' => now()->subYear()->toDateString(), 'subscription_end_date' => now()->subDays(10)->toDateString()]);
    $user($expired, 'qa-expired', 'QA Expired Owner', RoleEnum::RESTAURANT_ADMIN);
    TenantContext::overrideId($expired->id);
    try {
        $c = Category::firstOrCreate(['name_en' => 'Mains'], ['name_ar' => 'الأطباق الرئيسية', 'is_active' => true]);
        MenuItem::firstOrCreate(['name_en' => 'Koshari'], ['name_ar' => 'كشري', 'category_id' => $c->id, 'price' => 50, 'is_available' => true]);
    } finally {
        TenantContext::clearOverride();
    }

    // ---- 11. Leads, one per status
    foreach ([
        ['مطعم الشيف حسن', 'حسن علي', '+201001230001', 'القاهرة', 'restaurant', 'NEW', 'عايز أعرف الأسعار'],
        ['Brew & Co', 'Nour Adel', '+201001230002', 'Alexandria', 'cafe', 'CONTACTED', 'Need a demo'],
        ['عربية برجر Burger Truck', 'Omar', '+201001230003', 'Giza', 'food_truck', 'DEMO_SCHEDULED', null],
        ['Cloud Bites', 'سلمى', '+201001230004', 'Cairo', 'cloud_kitchen', 'PROPOSAL_SENT', str_repeat('رسالة طويلة جدا عن الاحتياجات. ', 12)],
        ['مجموعة مطاعم البحر الأبيض المتوسط للمأكولات البحرية Mediterranean Seafood Restaurants Group', 'Mahmoud Abdelhamid', '+201001230005', 'Mansoura', 'restaurant', 'WON', null],
        ['Old Cafe', null, '+201001230006', null, null, 'LOST', null],
    ] as [$name, $contact, $wa, $city, $type, $status, $msg]) {
        Lead::firstOrCreate(['whatsapp' => $wa], ['restaurant_name' => $name, 'contact_name' => $contact, 'city' => $city, 'business_type' => $type, 'status' => $status, 'message' => $msg, 'source' => 'qa']);
    }

    foreach (['restaurants', 'branches', 'dining_tables', 'roles', 'users', 'customers', 'menu_items', 'orders', 'order_items', 'order_payments', 'pos_terminals', 'pos_shifts', 'pos_refunds', 'bill_requests', 'internal_reviews', 'leads'] as $tbl) {
        echo $tbl, '=', DB::table($tbl)->count(), ' ';
    }
    echo "\n", json_encode(DB::table('orders')->selectRaw("status, coalesce(channel,'-') channel, coalesce(source,'-') source, order_type, count(*) n")->groupBy('status', 'channel', 'source', 'order_type')->get()), "\n";
})();
