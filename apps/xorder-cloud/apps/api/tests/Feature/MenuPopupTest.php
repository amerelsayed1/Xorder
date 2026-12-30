<?php

namespace Tests\Feature;

use App\Enums\RestaurantStatus;
use App\Enums\SubscriptionStatus;
use App\Enums\TenantCapability as Cap;
use App\Models\Category;
use App\Models\MenuItem;
use App\Models\MenuPopupCard;
use App\Models\MenuViewDaily;
use App\Models\Order;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\User;
use App\Services\MenuPopupService;
use Carbon\CarbonImmutable;
use Illuminate\Database\Eloquent\ModelNotFoundException;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

/**
 * The popup that opens with the diner menu (menu-offers-dialog): hand-picked
 * best sellers, deals and combos. View only, so half of these cases pin what it
 * must NOT touch: prices, orders, the menu payload, the view count, the tills.
 */
class MenuPopupTest extends TestCase
{
    use RefreshDatabase;

    private const URL = '/api/dashboard/menu-popup';

    private Restaurant $restaurant;

    private User $admin;

    private Category $category;

    protected function setUp(): void
    {
        parent::setUp();

        // Cairo is UTC+2 in January: every edge below differs from UTC's.
        $this->travelTo(CarbonImmutable::parse('2027-01-04 12:00', 'Africa/Cairo'));

        $this->restaurant = Restaurant::factory()->withOrdering()->create([
            'slug' => 'popup', 'timezone' => 'Africa/Cairo', 'bilingual' => true,
        ]);
        $this->admin = User::factory()->restaurantAdmin($this->restaurant->id)->create();
        $this->category = Category::factory()->for($this->restaurant)->create();
    }

    // -------------------------------------------------------------- fixtures

    private function item(string $name, float $price = 50, array $attributes = []): MenuItem
    {
        return MenuItem::factory()->for($this->category)->create($attributes + [
            'restaurant_id' => $this->restaurant->id,
            'name_en' => $name, 'name_ar' => 'ع '.$name,
            'price' => $price, 'discounted_price' => null, 'is_available' => true,
        ]);
    }

    private function bestSeller(MenuItem $item, array $extra = []): array
    {
        return $extra + ['type' => 'best_seller', 'is_active' => true,
            'lines' => [['role' => 'item', 'menu_item_id' => $item->id]]];
    }

    private function deal(MenuItem $buy, MenuItem $get, array $extra = []): array
    {
        return $extra + ['type' => 'deal', 'is_active' => true,
            'title_en' => 'Two lattes, free cheesecake', 'title_ar' => 'اتنين لاتيه وتشيز كيك هدية',
            'lines' => [
                ['role' => 'buy', 'menu_item_id' => $buy->id, 'quantity' => 2],
                ['role' => 'get', 'menu_item_id' => $get->id, 'quantity' => 1],
            ]];
    }

    private function combo(array $extra = []): array
    {
        return $extra + ['type' => 'combo', 'is_active' => true, 'title_en' => 'Morning', 'price' => 90,
            'lines' => [
                ['role' => 'item', 'name_en' => 'Secret latte', 'name_ar' => 'لاتيه سري', 'quantity' => 1],
                ['role' => 'item', 'name_en' => 'Secret cake', 'name_ar' => 'كيك سري', 'quantity' => 1],
            ]];
    }

    private function save(array $card)
    {
        return $this->actingAs($this->admin)->postJson(self::URL.'/cards', $card);
    }

    private function switchOn(bool $on = true): void
    {
        $this->actingAs($this->admin)->patchJson(self::URL, ['enabled' => $on])
            ->assertOk()->assertJsonPath('data.enabled', $on);
    }

    private function popup()
    {
        return $this->getJson('/api/public/restaurants/popup/menu-popup')->assertOk();
    }

    /** @return list<string> */
    private function liveTypes(): array
    {
        return $this->popup()->json('data.*.type');
    }

    private function firstStatus(): string
    {
        return $this->actingAs($this->admin)->getJson(self::URL)->assertOk()->json('data.cards.0.status');
    }

    // ---------------------------------------------------- showing (AC-1, 3, 11)

    public function test_all_three_kinds_show_together_in_the_owners_order(): void
    {
        $latte = $this->item('Latte', 60);
        $cake = $this->item('Cheesecake', 80);
        $this->switchOn();
        $this->save($this->bestSeller($latte))->assertCreated();
        $this->save($this->deal($latte, $cake))->assertCreated();
        $ids = $this->save($this->combo())->assertCreated()->json('data.cards.*.id');

        $this->assertSame(['best_seller', 'deal', 'combo'], $this->liveTypes());

        $this->actingAs($this->admin)->patchJson(self::URL.'/cards/reorder', ['order' => [
            ['id' => $ids[2], 'display_order' => 0],
            ['id' => $ids[0], 'display_order' => 1],
            ['id' => $ids[1], 'display_order' => 2],
        ]])->assertOk();

        $this->popup()
            ->assertJsonPath('data.*.type', ['combo', 'best_seller', 'deal'])
            ->assertJsonPath('data.0.price', '90.00')
            ->assertJsonPath('data.1.title_en', 'Latte')
            ->assertJsonPath('data.2.lines.0', ['role' => 'buy', 'name_ar' => 'ع Latte', 'name_en' => 'Latte', 'quantity' => 2, 'image_url' => null])
            ->assertJsonPath('data.2.lines.1.role', 'get');
    }

    public function test_nothing_shows_while_the_switch_is_off_or_no_card_is_on(): void
    {
        $this->assertSame([], $this->liveTypes()); // off by default, no cards

        $id = $this->save($this->bestSeller($this->item('Latte')))->assertCreated()->json('data.cards.0.id');
        $this->assertSame([], $this->liveTypes());

        $this->switchOn();
        $this->assertSame(['best_seller'], $this->liveTypes());

        $this->actingAs($this->admin)->patchJson(self::URL."/cards/$id/status", ['is_active' => false])->assertOk();
        $this->assertSame([], $this->liveTypes());
        $this->assertSame('off', $this->firstStatus());
    }

    public function test_a_hidden_or_unknown_restaurant_serves_no_cards(): void
    {
        $this->switchOn();
        $this->save($this->bestSeller($this->item('Latte')))->assertCreated();

        $this->getJson('/api/public/restaurants/nobody/menu-popup')->assertNotFound();

        $this->restaurant->fresh()->forceFill(['status' => RestaurantStatus::SUSPENDED])->save();
        $this->assertSame([], $this->liveTypes());
    }

    public function test_an_eleventh_card_cannot_be_switched_on_by_any_route(): void
    {
        $latte = $this->item('Latte');
        foreach (range(1, 10) as $ignored) {
            $this->save($this->bestSeller($latte))->assertCreated();
        }

        $this->save($this->bestSeller($latte))->assertStatus(422)->assertJsonValidationErrors('is_active');
        $this->assertSame(10, MenuPopupCard::withoutGlobalScopes()->count());

        // Saved switched off, it is fine; then neither the switch nor an edit turns it on.
        $cards = $this->save($this->bestSeller($latte, ['is_active' => false]))->assertCreated()->json('data.cards');
        $eleventh = end($cards)['id'];
        $this->patchJson(self::URL."/cards/$eleventh/status", ['is_active' => true])->assertStatus(422);
        $this->putJson(self::URL."/cards/$eleventh", $this->bestSeller($latte))->assertStatus(422);

        // The ten already on can still be edited.
        $this->putJson(self::URL.'/cards/'.$cards[0]['id'], $this->bestSeller($latte))->assertOk();
    }

    // --------------------------------------------------------- price (AC-4)

    public function test_a_best_seller_shows_the_price_and_photo_of_its_menu_card(): void
    {
        $plain = $this->item('Plain', 60, ['image_url' => 'https://cdn.example.com/a.jpg']);
        $sale = $this->item('Sale', 70, ['discounted_price' => 55]);
        $sized = $this->item('Sized', 0);
        // A category-wide size group: the item's price is the first size's.
        $drinks = Category::factory()->for($this->restaurant)->create();
        $auto = $this->item('Auto', 0);
        $auto->update(['category_id' => $drinks->id]);
        $this->actingAs($this->admin)->postJson('/api/dashboard/option-groups', [
            'name_en' => 'Cup', 'is_variant' => true, 'apply_scope' => 'categories', 'category_ids' => [$drinks->id],
            'options' => [['name_en' => 'S', 'price' => 21], ['name_en' => 'L', 'price' => 33]],
        ])->assertCreated();
        $this->putJson("/api/dashboard/items/{$sized->id}", [
            'name_en' => 'Sized', 'price' => 0,
            'option_groups' => [['name_en' => 'Size', 'is_variant' => true, 'max_select' => 1,
                'options' => [['name_en' => 'S', 'price' => 40, 'discounted_price' => 35], ['name_en' => 'L', 'price' => 60]]]],
        ])->assertOk();

        $this->switchOn();
        foreach ([$plain, $sale, $sized, $auto] as $item) {
            $this->save($this->bestSeller($item))->assertCreated();
        }

        $onMenu = fn () => collect($this->getJson('/api/public/restaurants/popup/menu')->json('data.categories'))
            ->flatMap(fn ($c) => $c['menu_items'] ?? $c['items'])->keyBy('name_en');
        $assertSame = function () use ($onMenu) {
            $menu = $onMenu();
            $cards = $this->popup()->json('data');
            $this->assertCount(4, $cards);
            foreach ($cards as $card) {
                foreach (['price', 'discounted_price', 'image_url'] as $field) {
                    $this->assertSame($menu[$card['title_en']][$field], $card[$field], $card['title_en'].' '.$field);
                }
            }

            return collect($cards)->keyBy('title_en');
        };

        $cards = $assertSame();
        $this->assertSame('21.00', $cards['Auto']['price']);
        $this->assertSame('35.00', $cards['Sized']['discounted_price']);

        $plain->update(['price' => 65]);
        $this->assertSame('65.00', $assertSame()['Plain']['price']);
    }

    public function test_offer_lines_carry_the_photo_of_their_menu_item(): void
    {
        $latte = $this->item('Latte', 60, ['image_url' => 'https://cdn.example.com/latte.jpg']);
        $this->switchOn();
        $this->save($this->combo(['lines' => [
            ['role' => 'item', 'menu_item_id' => $latte->id, 'quantity' => 1],
            ['role' => 'item', 'name_en' => 'Cookie', 'name_ar' => 'كوكي', 'quantity' => 1],
        ]]))->assertCreated();

        $onMenu = collect($this->getJson('/api/public/restaurants/popup/menu')->json('data.categories'))
            ->flatMap(fn ($c) => $c['menu_items'] ?? $c['items'])->firstWhere('name_en', 'Latte');
        $this->assertNotNull($onMenu['image_url']);

        $this->popup()
            ->assertJsonPath('data.0.lines.0.image_url', $onMenu['image_url'])
            ->assertJsonPath('data.0.lines.1.image_url', null); // a typed name has no photo
    }

    // --------------------------------------------------------- dates (AC-5)

    public function test_a_card_shows_only_between_its_dates_in_the_restaurants_timezone(): void
    {
        $this->switchOn();
        $this->save($this->bestSeller($this->item('Latte'), [
            'starts_at' => '2027-01-05T09:00', 'ends_at' => '2027-01-07T18:00',
        ]))->assertCreated()
            // Comes back exactly as typed.
            ->assertJsonPath('data.cards.0.starts_at', '2027-01-05T09:00')
            ->assertJsonPath('data.cards.0.ends_at', '2027-01-07T18:00');

        $at = function (string $local): array {
            $this->travelTo(CarbonImmutable::parse($local, 'Africa/Cairo'));

            return [$this->liveTypes(), $this->firstStatus()];
        };

        $this->assertSame([[], 'scheduled'], $at('2027-01-05 08:59'));
        $this->assertSame([['best_seller'], 'live'], $at('2027-01-05 09:00'));
        $this->assertSame([['best_seller'], 'live'], $at('2027-01-07 17:59'));
        $this->assertSame([[], 'ended'], $at('2027-01-07 18:00'));
    }

    public function test_the_end_must_come_after_the_start(): void
    {
        $card = $this->bestSeller($this->item('Latte'), ['starts_at' => '2027-01-05T09:00']);
        $this->save(['ends_at' => '2027-01-05T09:00'] + $card)->assertStatus(422)->assertJsonValidationErrors('ends_at');
        $this->save(['ends_at' => '05/01/2027'] + $card)->assertStatus(422)->assertJsonValidationErrors('ends_at');

        // An update that sends only the end is checked against the stored start.
        $id = $this->save($card)->assertCreated()->json('data.cards.0.id');
        unset($card['starts_at']);
        $this->putJson(self::URL."/cards/$id", ['ends_at' => '2027-01-04T09:00'] + $card)
            ->assertStatus(422)->assertJsonValidationErrors('ends_at');
    }

    // -------------------------------------------------- availability (AC-6)

    public function test_an_offer_hides_while_an_item_it_uses_is_unavailable_and_then_returns(): void
    {
        $latte = $this->item('Latte');
        $desserts = Category::factory()->for($this->restaurant)->create();
        $cake = $this->item('Cheesecake');
        $cake->update(['category_id' => $desserts->id]);
        $this->switchOn();
        $this->save($this->deal($latte, $cake))->assertCreated();

        $live = fn () => [$this->liveTypes(), $this->firstStatus()];
        $this->assertSame([['deal'], 'live'], $live());

        $cake->update(['is_available' => false]);
        $this->assertSame([[], 'item_unavailable'], $live());
        $cake->update(['is_available' => true]);
        $this->assertSame([['deal'], 'live'], $live());

        $desserts->update(['is_active' => false]);
        $this->assertSame([[], 'item_unavailable'], $live());
        $desserts->update(['is_active' => true]);

        $desserts->delete();
        $this->assertSame([[], 'item_unavailable'], $live());
        $desserts->restore();
        $this->assertSame([['deal'], 'live'], $live());

        $cake->delete();
        $this->assertSame([[], 'item_unavailable'], $live());
        $this->getJson(self::URL)->assertJsonPath('data.cards.0.lines.1.is_deleted', true)
            ->assertJsonPath('data.cards.0.lines.1.name_en', 'Cheesecake');

        // The row itself gone: the line is left with no item and no name.
        $cake->forceDelete();
        $this->assertSame([[], 'item_unavailable'], $live());
        $this->getJson(self::URL)->assertJsonPath('data.cards.0.lines.1.is_deleted', true);
    }

    public function test_serving_hours_are_read_in_the_restaurants_timezone(): void
    {
        $day = ['closed' => false, 'always' => false, 'open' => '07:00', 'close' => '11:00'];
        $this->category->update(['availability_hours' => array_fill_keys(['sat', 'sun', 'mon', 'tue', 'wed', 'thu', 'fri'], $day)]);
        $this->switchOn();
        $this->save($this->bestSeller($this->item('Breakfast')))->assertCreated();

        // 08:00 in Cairo is 06:00 UTC (closed there); 12:00 is 10:00 UTC (open there).
        $this->travelTo(CarbonImmutable::parse('2027-01-04 08:00', 'Africa/Cairo'));
        $this->assertSame([['best_seller'], 'live'], [$this->liveTypes(), $this->firstStatus()]);

        $this->travelTo(CarbonImmutable::parse('2027-01-04 12:00', 'Africa/Cairo'));
        $this->assertSame([[], 'item_unavailable'], [$this->liveTypes(), $this->firstStatus()]);
    }

    // ------------------------------------------------- view only (AC-7, 8, 9)

    public function test_an_order_is_priced_the_same_with_the_popup_on_and_off(): void
    {
        $latte = $this->item('Latte', 60);
        $cake = $this->item('Cheesecake', 80);
        $this->save($this->deal($latte, $cake))->assertCreated();

        $order = function () use ($latte, $cake): array {
            $this->postJson('/api/public/restaurants/popup/orders', [
                'items' => [
                    ['kind' => 'item', 'menu_item_id' => $latte->id, 'qty' => 2],
                    ['kind' => 'item', 'menu_item_id' => $cake->id, 'qty' => 1],
                ],
                'customer_name' => 'Nour', 'customer_phone' => '+201234567890', 'lang' => 'en',
            ])->assertCreated();
            $row = Order::withoutGlobalScopes()->where('restaurant_id', $this->restaurant->id)->latest('id')->firstOrFail();

            return [$row->total, $row->items];
        };

        $off = $order();
        $this->switchOn();
        $this->assertSame(['deal'], $this->liveTypes());
        $on = $order();

        $this->assertEquals(200, $off[0]);
        $this->assertEquals($off, $on);
    }

    public function test_the_diner_gets_no_item_ids_and_the_menu_gets_no_typed_names(): void
    {
        $latte = $this->item('Latte');
        $menu = fn () => $this->getJson('/api/public/restaurants/popup/menu?preview=1')->json();
        $before = $menu();
        $version = $this->restaurant->fresh()->pos_config_version;

        $this->switchOn();
        $this->save($this->bestSeller($latte))->assertCreated();
        $this->save($this->combo())->assertCreated();

        $body = $this->popup()->getContent();
        $this->assertStringNotContainsString('menu_item_id', $body);
        $this->assertStringContainsString('Secret latte', $body);

        // The menu's own response is byte for byte what it was.
        $this->assertSame($before, $menu());
        $this->assertStringNotContainsString('Secret', $this->actingAs($this->admin)
            ->getJson('/api/dashboard/items?resolve=full')->getContent());
        $this->assertSame(1, MenuItem::withoutGlobalScopes()->count());
        // Nothing for the tills to download again.
        $this->assertSame($version, $this->restaurant->fresh()->pos_config_version);
    }

    public function test_the_popup_is_not_counted_as_a_menu_view(): void
    {
        $agent = ['User-Agent' => 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Safari/604.1'];
        $views = fn () => (int) MenuViewDaily::withoutGlobalScopes()->sum('views');

        $this->getJson('/api/public/restaurants/popup/menu', $agent)->assertOk();
        $this->assertSame(1, $views());
        $this->getJson('/api/public/restaurants/popup/menu-popup', $agent)->assertOk();
        $this->assertSame(1, $views());
    }

    // ------------------------------------------------------------ validation

    public function test_each_kind_of_card_needs_its_own_parts(): void
    {
        $latte = $this->item('Latte');
        $cake = $this->item('Cheesecake');
        $typed = ['role' => 'item', 'name_en' => 'Typed'];
        $both = ['role' => 'item', 'menu_item_id' => $latte->id, 'name_en' => 'Typed'];

        $bad = [
            'type' => ['type' => 'coupon'] + $this->bestSeller($latte),
            'lines' => ['lines' => []] + $this->bestSeller($latte),
            'title_ar' => ['title_ar' => null, 'title_en' => ''] + $this->deal($latte, $cake),
            'price' => ['price' => null] + $this->combo(),
            'lines.0.menu_item_id' => ['lines' => [$both]] + $this->combo(),
            'lines.0.name_ar' => ['lines' => [['role' => 'item']]] + $this->combo(),
            'lines.0.quantity' => ['lines' => [$typed + ['quantity' => 0]]] + $this->combo(),
        ];
        foreach ($bad as $field => $card) {
            $this->save($card)->assertStatus(422)->assertJsonValidationErrors($field);
        }

        // A typed best seller, a deal with nothing to get, a combo with a "buy".
        $this->save(['lines' => [$typed]] + $this->bestSeller($latte))->assertStatus(422)->assertJsonValidationErrors('lines');
        $this->save(['lines' => [['role' => 'buy', 'menu_item_id' => $latte->id]]] + $this->deal($latte, $cake))
            ->assertStatus(422)->assertJsonValidationErrors('lines');
        $this->save(['lines' => [['role' => 'buy', 'name_en' => 'X']]] + $this->combo())
            ->assertStatus(422)->assertJsonValidationErrors('lines');

        $this->assertSame(0, MenuPopupCard::withoutGlobalScopes()->count());
    }

    public function test_arabic_digits_are_accepted_and_foreign_fields_are_dropped(): void
    {
        $card = $this->combo(['price' => '٩٠', 'benefit_en' => 'not for a combo']);
        $card['lines'][0]['quantity'] = '٣';

        $this->save($card)->assertCreated()
            ->assertJsonPath('data.cards.0.price', '90.00')
            ->assertJsonPath('data.cards.0.benefit_en', null)
            ->assertJsonPath('data.cards.0.lines.0.quantity', 3);
    }

    public function test_a_switched_off_language_keeps_its_text_when_a_card_is_edited(): void
    {
        $latte = $this->item('Latte');
        $card = $this->deal($latte, $latte);
        $id = $this->save($card)->assertCreated()->json('data.cards.0.id');

        $this->restaurant->fresh()->forceFill(['bilingual' => false, 'default_language' => 'ar'])->save();
        $this->admin = $this->admin->fresh();

        $this->actingAs($this->admin)->putJson(self::URL."/cards/$id", ['title_ar' => 'جديد', 'title_en' => null] + $card)
            ->assertOk()
            ->assertJsonPath('data.cards.0.title_ar', 'جديد')
            ->assertJsonPath('data.cards.0.title_en', 'Two lattes, free cheesecake');

        // Arabic only: the Arabic title is the one that is required.
        $this->putJson(self::URL."/cards/$id", ['title_ar' => ''] + $card)
            ->assertStatus(422)->assertJsonValidationErrors('title_ar');
    }

    public function test_emptying_a_benefit_makes_the_deal_free_in_every_language(): void
    {
        $latte = $this->item('Latte');
        $card = ['benefit_ar' => 'نصف السعر', 'benefit_en' => 'Half price'] + $this->deal($latte, $latte);
        $id = $this->save($card)->assertCreated()->json('data.cards.0.id');
        $this->restaurant->fresh()->forceFill(['bilingual' => false, 'default_language' => 'ar'])->save();
        $this->actingAs($this->admin->fresh());

        // The form posts the hidden language back with its stored text.
        $this->putJson(self::URL."/cards/$id", ['benefit_ar' => null] + $card)->assertOk()
            ->assertJsonPath('data.cards.0.benefit_ar', null)
            ->assertJsonPath('data.cards.0.benefit_en', null);
    }

    public function test_a_benefit_left_in_a_hidden_language_is_shown_until_it_is_emptied(): void
    {
        $this->switchOn();
        $latte = $this->item('Latte');
        $card = ['benefit_ar' => null, 'benefit_en' => 'Half price'] + $this->deal($latte, $latte);
        $id = $this->save($card)->assertCreated()->json('data.cards.0.id');
        $this->restaurant->fresh()->forceFill(['bilingual' => false, 'default_language' => 'ar'])->save();
        $this->actingAs($this->admin->fresh());

        // Switching a language off must not turn "half price" into "free".
        $this->popup()->assertJsonPath('data.0.benefit_en', 'Half price');

        $this->putJson(self::URL."/cards/$id", $card)->assertOk();
        $this->popup()->assertJsonPath('data.0.benefit_ar', null)->assertJsonPath('data.0.benefit_en', null);
    }

    public function test_an_edit_replaces_the_lines_and_a_deleted_item_must_be_replaced(): void
    {
        $latte = $this->item('Latte');
        $cake = $this->item('Cheesecake');
        $id = $this->save($this->deal($latte, $cake))->assertCreated()->json('data.cards.0.id');

        $cake->delete();
        $this->putJson(self::URL."/cards/$id", $this->deal($latte, $cake))
            ->assertStatus(422)->assertJsonValidationErrors('lines.1.menu_item_id');

        $this->putJson(self::URL."/cards/$id", $this->deal($latte, $latte))->assertOk()
            ->assertJsonCount(2, 'data.cards.0.lines')
            ->assertJsonPath('data.cards.0.lines.1.name_en', 'Latte')
            ->assertJsonPath('data.cards.0.status', 'live');
        $this->assertDatabaseCount('menu_popup_card_lines', 2);
    }

    /**
     * Two saves of one card overlapping: each request loaded the card before the
     * other finished. SQLite cannot run them in parallel, so the older copy is
     * handed to the service directly.
     */
    public function test_the_last_of_two_overlapping_saves_wins_whole(): void
    {
        $this->switchOn();
        $this->save($this->combo())->assertCreated();
        $service = app(MenuPopupService::class);
        $older = MenuPopupCard::firstOrFail();

        $service->update($this->restaurant, MenuPopupCard::firstOrFail(), $this->combo(['price' => 150]));
        $service->update($this->restaurant, $older, $this->combo());
        $this->assertSame('90.00', (string) MenuPopupCard::firstOrFail()->price);

        $older = MenuPopupCard::firstOrFail();
        $service->update($this->restaurant, MenuPopupCard::firstOrFail(), $this->bestSeller($this->item('Latte')));
        $service->update($this->restaurant, $older, $this->combo());
        $this->assertSame(['combo'], $this->liveTypes());

        $older = MenuPopupCard::firstOrFail();
        $service->setActive($this->restaurant, MenuPopupCard::firstOrFail(), false);
        $service->setActive($this->restaurant, $older, true);
        $this->assertSame('live', $this->firstStatus());
    }

    public function test_saving_a_card_someone_just_deleted_is_not_found(): void
    {
        $this->save($this->combo())->assertCreated();
        $service = app(MenuPopupService::class);
        $older = MenuPopupCard::firstOrFail();
        $service->delete($this->restaurant, MenuPopupCard::firstOrFail());

        $this->assertThrows(
            fn () => $service->update($this->restaurant, $older, $this->combo()),
            ModelNotFoundException::class,
        );
        $this->assertDatabaseCount('menu_popup_card_lines', 0);
    }

    public function test_a_best_seller_without_a_menu_item_hides_instead_of_failing(): void
    {
        $this->switchOn();
        $this->save($this->bestSeller($this->item('Latte')))->assertCreated();
        $this->save($this->combo())->assertCreated();
        DB::table('menu_popup_card_lines')->where('role', 'item')->whereNotNull('menu_item_id')
            ->update(['menu_item_id' => null, 'name_en' => 'Latte']);

        $this->assertSame(['combo'], $this->liveTypes());
        $this->assertSame('item_unavailable', $this->firstStatus());
    }

    public function test_values_the_database_could_not_hold_are_refused(): void
    {
        $id = $this->save($this->combo())->assertCreated()->json('data.cards.0.id');

        foreach (['0000-01-01T00:00', '2100-01-01T00:00'] as $date) {
            $this->save($this->combo(['starts_at' => $date]))
                ->assertStatus(422)->assertJsonValidationErrors('starts_at');
        }
        $this->patchJson(self::URL.'/cards/reorder', ['order' => [['id' => $id, 'display_order' => 2147483647]]])
            ->assertStatus(422);
        $this->putJson(self::URL.'/cards/abc', $this->combo())->assertNotFound();
    }

    public function test_the_number_of_kept_cards_is_limited(): void
    {
        MenuPopupCard::withoutEvents(function () {
            foreach (range(1, MenuPopupCard::MAX_TOTAL) as $i) {
                (new MenuPopupCard)->forceFill(['restaurant_id' => $this->restaurant->id, 'type' => 'combo', 'sort_order' => $i])->save();
            }
        });

        $this->save($this->combo(['is_active' => false]))
            ->assertStatus(422)->assertJsonValidationErrors('is_active');
    }

    // -------------------------------------------------- who may do it (AC-10)

    public function test_another_restaurants_cards_and_items_are_out_of_reach(): void
    {
        $id = $this->save($this->bestSeller($this->item('Latte')))->assertCreated()->json('data.cards.0.id');
        $this->switchOn();

        $other = Restaurant::factory()->create(['slug' => 'other']);
        $theirs = MenuItem::factory()->for(Category::factory()->for($other)->create())->create(['restaurant_id' => $other->id]);
        $this->save($this->bestSeller($theirs))->assertStatus(422)->assertJsonValidationErrors('lines.0.menu_item_id');

        $this->actingAs(User::factory()->restaurantAdmin($other->id)->create());
        $card = $this->bestSeller($theirs);
        $this->getJson(self::URL)->assertOk()->assertJsonPath('data.cards', []);
        $this->putJson(self::URL."/cards/$id", $card)->assertNotFound();
        $this->patchJson(self::URL."/cards/$id/status", ['is_active' => false])->assertNotFound();
        $this->deleteJson(self::URL."/cards/$id")->assertNotFound();
        $this->patchJson(self::URL.'/cards/reorder', ['order' => [['id' => $id, 'display_order' => 5]]])->assertStatus(422);

        $this->patchJson(self::URL, ['enabled' => true])->assertOk();
        $this->getJson('/api/public/restaurants/other/menu-popup')->assertOk()->assertExactJson(['data' => []]);
        $this->assertSame(['best_seller'], $this->liveTypes());
    }

    public function test_each_right_allows_only_its_own_action(): void
    {
        $latte = $this->item('Latte');
        $id = $this->save($this->bestSeller($latte))->assertCreated()->json('data.cards.0.id');
        $card = $this->bestSeller($latte);

        $calls = [
            'view' => fn () => $this->getJson(self::URL),
            'create' => fn () => $this->postJson(self::URL.'/cards', $card),
            'switch' => fn () => $this->patchJson(self::URL, ['enabled' => true]),
            'edit' => fn () => $this->putJson(self::URL."/cards/$id", $card),
            'status' => fn () => $this->patchJson(self::URL."/cards/$id/status", ['is_active' => true]),
            'reorder' => fn () => $this->patchJson(self::URL.'/cards/reorder', ['order' => [['id' => $id, 'display_order' => 0]]]),
            'delete' => fn () => $this->deleteJson(self::URL."/cards/$id"),
        ];
        // Every write verb carries "view" with it (Cap::expand).
        $allowed = [
            [Cap::MENU_VIEW, ['view']],
            [Cap::MENU_CREATE, ['view', 'create']],
            [Cap::MENU_UPDATE, ['view', 'switch', 'edit', 'status', 'reorder']],
            [Cap::ORDERS_VIEW, []],
            [Cap::MENU_DELETE, ['view', 'delete']], // last: it removes the card
        ];

        foreach ($allowed as [$cap, $may]) {
            $role = new Role(['name' => $cap->value]);
            $role->forceFill(['restaurant_id' => $this->restaurant->id, 'capabilities' => Cap::expand([$cap->value])])->save();
            $this->actingAs(User::factory()->staff($this->restaurant->id, $role->id)->create());

            foreach ($calls as $name => $call) {
                $code = $call()->status();
                in_array($name, $may, true)
                    ? $this->assertContains($code, [200, 201], "{$cap->value} should $name")
                    : $this->assertSame(403, $code, "{$cap->value} must not $name");
            }
        }
    }

    public function test_a_lapsed_subscription_can_look_but_not_save(): void
    {
        $latte = $this->item('Latte');
        $id = $this->save($this->bestSeller($latte))->assertCreated()->json('data.cards.0.id');
        $this->restaurant->fresh()->forceFill(['subscription_status' => SubscriptionStatus::EXPIRED])->save();
        $this->actingAs($this->admin->fresh());

        $this->getJson(self::URL)->assertOk();
        $this->patchJson(self::URL, ['enabled' => true])->assertForbidden();
        $this->postJson(self::URL.'/cards', $this->bestSeller($latte))->assertForbidden();
        $this->putJson(self::URL."/cards/$id", $this->bestSeller($latte))->assertForbidden();
        $this->patchJson(self::URL."/cards/$id/status", ['is_active' => false])->assertForbidden();
        $this->patchJson(self::URL.'/cards/reorder', ['order' => [['id' => $id, 'display_order' => 0]]])->assertForbidden();
        $this->deleteJson(self::URL."/cards/$id")->assertForbidden();
    }

    public function test_a_guest_cannot_reach_the_dashboard_endpoints(): void
    {
        $this->getJson(self::URL)->assertUnauthorized();
        $this->patchJson(self::URL, ['enabled' => true])->assertUnauthorized();
    }
}
