<?php

namespace Tests\Feature\Pos;

use App\Enums\TenantCapability;
use App\Models\Branch;
use App\Models\FinancialAccount;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\TenderAccountDefault;
use App\Models\TenderAccountLink;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Schema;

/**
 * XORD-015 stage 1: financial accounts (cash, bank, wallet), optionally tied to
 * a branch, and the account each payment method pays into per branch.
 *
 * Nothing is posted to an account in this stage; these tests cover who may
 * manage them, tenant isolation, the default rules and the bundle the till
 * downloads.
 */
class FinancialAccountsTest extends PosTestCase
{
    private function account(array $overrides = [], ?Restaurant $restaurant = null): FinancialAccount
    {
        $restaurant ??= $this->restaurant;
        $account = new FinancialAccount(array_merge(['name' => 'Cash drawer', 'kind' => 'cash'], $overrides));
        $account->restaurant_id = $restaurant->id;
        $account->currency = 'EGP';
        $account->save();

        return $account;
    }

    private function tender(?Restaurant $restaurant = null, string $kind = 'card'): TenderType
    {
        $tender = new TenderType(['name' => ucfirst($kind), 'kind' => $kind]);
        $tender->restaurant_id = ($restaurant ?? $this->restaurant)->id;
        $tender->save();

        return $tender;
    }

    private function otherTenant(): Restaurant
    {
        $other = Restaurant::factory()->create(['currency' => 'EGP']);
        $other->features()->create(['feature_key' => 'pos', 'is_enabled' => true]);

        return $other;
    }

    private function staffWith(array $capabilities): User
    {
        $role = new Role(['name' => 'Role '.uniqid()]);
        $role->forceFill([
            'restaurant_id' => $this->restaurant->id,
            'capabilities' => TenantCapability::expand($capabilities),
            'is_system' => false,
        ])->save();

        return User::factory()->staff($this->restaurant->id, $role->id)->create();
    }

    private function second_branch(Restaurant $restaurant): Branch
    {
        $branch = new Branch(['name_en' => 'Zamalek', 'code' => 'ZAM', 'supported_order_types' => ['dine_in']]);
        $branch->restaurant_id = $restaurant->id;
        $branch->save();

        return $branch;
    }

    private function bundle(): array
    {
        ['token' => $token] = $this->claimTerminal();

        return $this->getJson('/api/pos/bootstrap', $this->deviceHeaders($token))->assertOk()->json();
    }

    // ----------------------------------------------------------- accounts

    public function test_the_owner_adds_an_account_and_the_server_sets_the_currency(): void
    {
        $response = $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', [
            'name' => '  CIB main  ', 'kind' => 'bank', 'reference_label' => 'CIB 4521',
            // A client cannot choose the currency: it is the restaurant's.
            'currency' => 'USD',
        ])->assertCreated();

        $response->assertJsonPath('data.name', 'CIB main')
            ->assertJsonPath('data.kind', 'bank')
            ->assertJsonPath('data.currency', 'EGP')
            ->assertJsonPath('data.branch_id', null)
            ->assertJsonPath('data.is_active', true);

        $this->actingAs($this->owner)->getJson('/api/dashboard/financial-accounts')
            ->assertOk()->assertJsonCount(1, 'data');
    }

    public function test_an_account_can_be_tied_to_one_of_the_restaurants_branches(): void
    {
        $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', [
            'name' => 'Maadi drawer', 'kind' => 'cash', 'branch_id' => $this->branch->id,
        ])->assertCreated()->assertJsonPath('data.branch_id', $this->branch->id);
    }

    public function test_validation_refuses_a_bad_kind_a_duplicate_name_and_an_account_number(): void
    {
        $this->account(['name' => 'Cash drawer']);

        $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', ['name' => 'X', 'kind' => 'crypto'])
            ->assertStatus(422)->assertJsonValidationErrors('kind');

        $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', ['name' => ' Cash drawer ', 'kind' => 'cash'])
            ->assertStatus(422)->assertJsonValidationErrors('name');

        foreach (['1234567890123', '1234 5678 9012', 'EG38 0019 0005 0000 0000 2631 8000 2'] as $number) {
            $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', [
                'name' => 'Bank '.$number, 'kind' => 'bank', 'reference_label' => $number,
            ])->assertStatus(422)->assertJsonValidationErrors('reference_label');
        }

        $this->assertSame(1, FinancialAccount::count());
    }

    public function test_another_restaurants_branch_is_refused(): void
    {
        $other = $this->otherTenant();
        $foreign = $this->second_branch($other);

        $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', [
            'name' => 'Sneaky', 'kind' => 'cash', 'branch_id' => $foreign->id,
        ])->assertStatus(422)->assertJsonValidationErrors('branch_id');
    }

    public function test_another_restaurant_cannot_see_edit_or_disable_an_account(): void
    {
        $mine = $this->account(['name' => 'Mine']);
        $other = $this->otherTenant();
        $stranger = User::factory()->restaurantAdmin($other->id)->create();
        $theirs = $this->account(['name' => 'Theirs'], $other);

        $this->actingAs($stranger)->getJson('/api/dashboard/financial-accounts')
            ->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.id', $theirs->id);

        $this->actingAs($stranger)->putJson("/api/dashboard/financial-accounts/{$mine->id}", ['name' => 'Taken', 'kind' => 'cash'])
            ->assertNotFound();
        $this->actingAs($stranger)->deleteJson("/api/dashboard/financial-accounts/{$mine->id}")->assertNotFound();

        $this->assertSame('Mine', $mine->fresh()->name);
        $this->assertTrue($mine->fresh()->is_active);
    }

    public function test_settings_editors_can_read_accounts_but_only_finance_managers_can_write(): void
    {
        $this->account();
        $settings = $this->staffWith(['settings.update']);
        $manager = $this->staffWith(['finance.accounts']);

        $this->actingAs($settings)->getJson('/api/dashboard/financial-accounts')->assertOk();
        $this->actingAs($settings)->postJson('/api/dashboard/financial-accounts', ['name' => 'New', 'kind' => 'cash'])->assertForbidden();

        // finance.accounts implies settings.view, so the role can also read.
        $this->actingAs($manager)->getJson('/api/dashboard/financial-accounts')->assertOk();
        $this->actingAs($manager)->postJson('/api/dashboard/financial-accounts', ['name' => 'New', 'kind' => 'cash'])->assertCreated();
    }

    public function test_delete_deactivates_and_the_row_stays(): void
    {
        $account = $this->account();

        $this->actingAs($this->owner)->deleteJson("/api/dashboard/financial-accounts/{$account->id}")
            ->assertOk()->assertJsonPath('data.is_active', false);

        $this->assertNotNull(FinancialAccount::find($account->id));
    }

    public function test_an_account_is_renamed_retied_switched_off_and_back_on(): void
    {
        $zamalek = $this->second_branch($this->restaurant);
        $account = $this->account(['name' => 'Drawer', 'kind' => 'cash']);
        $url = "/api/dashboard/financial-accounts/{$account->id}";

        $this->actingAs($this->owner)->putJson($url, ['name' => 'Main drawer', 'kind' => 'cash', 'branch_id' => $this->branch->id])
            ->assertOk()->assertJsonPath('data.name', 'Main drawer')->assertJsonPath('data.branch_id', $this->branch->id);

        // Re-sending the same name is not a clash with itself: the dashboard
        // does exactly this to switch an account off and on.
        $this->actingAs($this->owner)->putJson($url, ['name' => 'Main drawer', 'kind' => 'cash', 'branch_id' => $this->branch->id, 'is_active' => false])
            ->assertOk()->assertJsonPath('data.is_active', false);
        $this->actingAs($this->owner)->putJson($url, ['name' => 'Main drawer', 'kind' => 'cash', 'branch_id' => $this->branch->id, 'is_active' => true])
            ->assertOk()->assertJsonPath('data.is_active', true);

        $this->actingAs($this->owner)->putJson($url, ['name' => 'Main drawer', 'kind' => 'bank', 'branch_id' => $zamalek->id])
            ->assertOk()->assertJsonPath('data.kind', 'bank')->assertJsonPath('data.branch_id', $zamalek->id);
    }

    public function test_an_explicit_null_is_a_validation_error_not_a_server_error(): void
    {
        foreach ([['is_active' => null], ['sort_order' => null], ['sort_order' => 1000000000000], ['sort_order' => -1]] as $bad) {
            $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', array_merge(['name' => 'X'.uniqid(), 'kind' => 'cash'], $bad))
                ->assertStatus(422)->assertJsonValidationErrors(array_key_first($bad));
        }

        $this->assertSame(0, FinancialAccount::count());
    }

    public function test_an_account_number_is_refused_in_any_script_and_in_the_name_too(): void
    {
        $numbers = [
            '٠١٢٣٤٥٦٧٨٩٠١',          // Arabic-Indic digits
            '۱۲۳۴۵۶۷۸۹۰',             // Eastern Arabic-Indic digits
            '１２３４５６７８９０',      // full-width digits
            '1234.5678.9012',         // dots between the groups
            '1234/5678/9012',
        ];
        foreach ($numbers as $number) {
            $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', ['name' => 'Ref '.uniqid(), 'kind' => 'bank', 'reference_label' => $number])
                ->assertStatus(422)->assertJsonValidationErrors('reference_label');
            $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', ['name' => $number, 'kind' => 'bank'])
                ->assertStatus(422)->assertJsonValidationErrors('name');
        }

        // A short, honest label in either language is fine.
        $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', ['name' => 'حساب البنك الأهلي', 'kind' => 'bank', 'reference_label' => 'آخر أربعة ٤٥٢١'])
            ->assertCreated();
    }

    public function test_names_are_unique_without_regard_to_case(): void
    {
        $first = $this->account(['name' => 'Cash drawer']);

        $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', ['name' => 'cash DRAWER', 'kind' => 'cash'])
            ->assertStatus(422)->assertJsonValidationErrors('name');

        // The account itself may change the case of its own name.
        $this->actingAs($this->owner)->putJson("/api/dashboard/financial-accounts/{$first->id}", ['name' => 'CASH DRAWER', 'kind' => 'cash'])
            ->assertOk();
    }

    public function test_a_branch_that_has_an_account_cannot_be_deleted_and_says_why(): void
    {
        $zamalek = $this->second_branch($this->restaurant);
        $this->account(['name' => 'Zamalek drawer', 'branch_id' => $zamalek->id]);

        $this->actingAs($this->owner)->deleteJson("/api/dashboard/branches/{$zamalek->id}")
            ->assertStatus(409)->assertJsonPath('message', __('xorder.messages.branch_has_accounts'));

        $this->assertNotNull(Branch::find($zamalek->id));
    }

    // ----------------------------------------------------------- defaults

    private function setDefault(User $user, TenderType $tender, ?int $accountId, ?int $branchId = null)
    {
        return $this->actingAs($user)->putJson('/api/dashboard/tender-account-defaults', [
            'tender_type_id' => $tender->id, 'branch_id' => $branchId, 'financial_account_id' => $accountId,
        ]);
    }

    public function test_a_business_wide_default_is_set_replaced_and_cleared_as_one_row(): void
    {
        $tender = $this->tender();
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);
        // A second bank: a card pays into a bank, not a wallet, so "replaced"
        // means one bank for another.
        $wallet = $this->account(['name' => 'Second bank', 'kind' => 'bank']);

        $this->setDefault($this->owner, $tender, $bank->id)->assertOk()
            ->assertJsonPath('data.financial_account_id', $bank->id)->assertJsonPath('data.branch_id', null);
        $this->setDefault($this->owner, $tender, $wallet->id)->assertOk();

        $this->assertSame(1, TenderAccountDefault::count());
        $this->assertSame($wallet->id, TenderAccountDefault::first()->financial_account_id);

        $this->actingAs($this->owner)->getJson('/api/dashboard/tender-account-defaults')
            ->assertOk()->assertJsonCount(1, 'data');

        $this->setDefault($this->owner, $tender, null)->assertOk();
        $this->assertSame(0, TenderAccountDefault::count());
    }

    public function test_a_branch_default_can_use_that_branchs_own_account_but_a_business_wide_one_cannot(): void
    {
        $tender = $this->tender(kind: 'cash');
        $zamalek = $this->second_branch($this->restaurant);
        $maadiDrawer = $this->account(['name' => 'Maadi drawer', 'branch_id' => $this->branch->id]);

        // Cash at Maadi -> Maadi's drawer: fine.
        $this->setDefault($this->owner, $tender, $maadiDrawer->id, $this->branch->id)->assertOk();
        // Cash at Zamalek -> Maadi's drawer: another branch's account.
        $this->setDefault($this->owner, $tender, $maadiDrawer->id, $zamalek->id)
            ->assertStatus(422)->assertJsonValidationErrors('financial_account_id');
        // Cash everywhere -> Maadi's drawer: a branch account cannot be the fallback.
        $this->setDefault($this->owner, $tender, $maadiDrawer->id, null)
            ->assertStatus(422)->assertJsonValidationErrors('financial_account_id');

        $this->assertSame(1, TenderAccountDefault::count());
    }

    public function test_a_method_only_pays_into_an_account_of_its_own_kind(): void
    {
        $cash = $this->tender(kind: 'cash');
        $card = $this->tender(kind: 'card');
        $external = $this->tender(kind: 'external');
        $walletMethod = $this->tender(kind: 'wallet');
        $other = $this->tender(kind: 'other');
        $safe = $this->account(['name' => 'Safe', 'kind' => 'cash']);
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);
        $wallet = $this->account(['name' => 'Wallet', 'kind' => 'wallet']);

        // Refused, with the reason on the account field, and nothing stored.
        foreach ([
            [$cash, $bank], [$cash, $wallet],
            [$card, $safe], [$card, $wallet],
            [$external, $safe], [$external, $wallet],
            [$walletMethod, $safe], [$walletMethod, $bank],
        ] as [$tender, $account]) {
            $this->setDefault($this->owner, $tender, $account->id)
                ->assertStatus(422)
                ->assertJsonValidationErrors('financial_account_id')
                ->assertJsonPath('errors.financial_account_id.0', __('xorder.validation.account_kind_mismatch'));
        }
        $this->assertSame(0, TenderAccountDefault::count());

        // Accepted: the matching kind, and anything for a method with no natural type.
        foreach ([
            [$cash, $safe], [$card, $bank], [$external, $bank], [$walletMethod, $wallet],
            [$other, $safe], [$other, $bank], [$other, $wallet],
        ] as [$tender, $account]) {
            $this->setDefault($this->owner, $tender, $account->id)->assertOk();
        }
        $this->assertSame(5, TenderAccountDefault::count());

        // And clearing is always allowed.
        $this->setDefault($this->owner, $cash, null)->assertOk();
    }

    public function test_the_pairing_table_is_the_tills(): void
    {
        // The offline till's `AccountRules.kindsFor`, over the platform's
        // vocabulary: `external` is a card taken on the bank's own terminal
        // (the till reads it as a card), so it pays into a bank, and `wallet` is
        // an e-wallet paying into a wallet account. Kept in step by hand and by
        // `test/domain/account_kind_rules_test.dart` there.
        $expected = [
            'cash' => ['cash'],
            'card' => ['bank'],
            'wallet' => ['wallet'],
            'external' => ['bank'],
            'other' => null,
        ];

        $this->assertSame(array_keys($expected), array_keys(FinancialAccount::KINDS_FOR_TENDER));
        foreach ($expected as $tenderKind => $allowed) {
            $this->assertSame($allowed, FinancialAccount::kindsForTender($tenderKind), $tenderKind);
            foreach (FinancialAccount::KINDS as $accountKind) {
                $account = new FinancialAccount(['name' => 'A', 'kind' => $accountKind]);
                $this->assertSame(
                    $allowed === null || in_array($accountKind, $allowed, true),
                    $account->fitsTender($tenderKind),
                    "$tenderKind -> $accountKind",
                );
            }
        }

        // A kind this build does not know is treated like `other`.
        $this->assertNull(FinancialAccount::kindsForTender('crypto'));
        $this->assertNull(FinancialAccount::kindsForTender(null));
    }

    public function test_a_pairing_saved_before_the_rule_is_kept_and_replaced_only_by_a_fitting_account(): void
    {
        $card = $this->tender(kind: 'card');
        $safe = $this->account(['name' => 'Safe', 'kind' => 'cash']);
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);

        // Written straight into the table, as before the rule existed.
        $row = new TenderAccountDefault(['tender_type_id' => $card->id, 'financial_account_id' => $safe->id]);
        $row->restaurant_id = $this->restaurant->id;
        $row->save();

        $this->actingAs($this->owner)->getJson('/api/dashboard/tender-account-defaults')
            ->assertOk()->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.financial_account_id', $safe->id);

        // Saving the same mismatch again is refused, and the old row is untouched.
        $this->setDefault($this->owner, $card, $safe->id)->assertStatus(422);
        $this->assertSame($safe->id, TenderAccountDefault::first()->financial_account_id);

        $this->setDefault($this->owner, $card, $bank->id)->assertOk();
        $this->assertSame(1, TenderAccountDefault::count());
        $this->assertSame($bank->id, TenderAccountDefault::first()->financial_account_id);
    }

    public function test_a_wallet_payment_method_can_be_created_and_pairs_with_a_wallet_account(): void
    {
        // `wallet` is a platform payment-method kind (2026-10-26), so a wallet
        // method behaves on the platform as it does on an offline till.
        $created = $this->actingAs($this->owner)->postJson('/api/dashboard/tender-types', [
            'name' => 'InstaPay', 'kind' => 'wallet',
        ])->assertCreated()->assertJsonPath('data.kind', 'wallet');

        $wallet = $this->account(['name' => 'InstaPay wallet', 'kind' => 'wallet']);
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);
        $tender = TenderType::findOrFail($created->json('data.id'));

        $this->setDefault($this->owner, $tender, $bank->id)->assertStatus(422);
        $this->setDefault($this->owner, $tender, $wallet->id)->assertOk();

        // And an unknown kind is still refused.
        $this->actingAs($this->owner)->postJson('/api/dashboard/tender-types', [
            'name' => 'Crypto', 'kind' => 'crypto',
        ])->assertStatus(422)->assertJsonValidationErrors('kind');
    }

    public function test_the_kind_refusal_is_worded_in_both_languages(): void
    {
        foreach (['en', 'ar'] as $locale) {
            app()->setLocale($locale);
            $text = __('xorder.validation.account_kind_mismatch');
            $this->assertNotSame('xorder.validation.account_kind_mismatch', $text, $locale);
            $this->assertNotSame('', $text);
        }
        app()->setLocale('en');
    }

    public function test_a_shared_account_can_be_a_default_for_any_branch(): void
    {
        $tender = $this->tender();
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);

        $this->setDefault($this->owner, $tender, $bank->id, $this->branch->id)->assertOk();
        $this->setDefault($this->owner, $tender, $bank->id, null)->assertOk();

        $this->assertSame(2, TenderAccountDefault::count());
    }

    public function test_a_disabled_account_cannot_be_a_default_and_a_default_cannot_be_disabled(): void
    {
        $tender = $this->tender();
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);
        $old = $this->account(['name' => 'Old', 'is_active' => false]);

        $this->setDefault($this->owner, $tender, $old->id)->assertStatus(422)->assertJsonValidationErrors('financial_account_id');

        $this->setDefault($this->owner, $tender, $bank->id)->assertOk();
        $this->actingAs($this->owner)->deleteJson("/api/dashboard/financial-accounts/{$bank->id}")
            ->assertStatus(422)->assertJsonValidationErrors('is_active');
        $this->actingAs($this->owner)->putJson("/api/dashboard/financial-accounts/{$bank->id}", ['name' => 'Bank', 'kind' => 'bank', 'is_active' => false])
            ->assertStatus(422)->assertJsonValidationErrors('is_active');

        $this->assertTrue($bank->fresh()->is_active);
    }

    public function test_tying_a_default_account_to_another_branch_is_refused(): void
    {
        $tender = $this->tender();
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);
        $zamalek = $this->second_branch($this->restaurant);

        $this->setDefault($this->owner, $tender, $bank->id, null)->assertOk();

        $this->actingAs($this->owner)->putJson("/api/dashboard/financial-accounts/{$bank->id}", [
            'name' => 'Bank', 'kind' => 'bank', 'branch_id' => $zamalek->id,
        ])->assertStatus(422)->assertJsonValidationErrors('branch_id');
    }

    public function test_only_finance_managers_set_defaults_a_settings_editor_cannot_redirect_the_money(): void
    {
        $tender = $this->tender();
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);

        $this->setDefault($this->staffWith(['settings.update']), $tender, $bank->id)->assertForbidden();
        $this->setDefault($this->staffWith(['finance.accounts']), $tender, $bank->id)->assertOk();
    }

    public function test_defaults_never_cross_the_tenant_boundary(): void
    {
        $other = $this->otherTenant();
        $theirTender = $this->tender($other);
        $theirAccount = $this->account(['name' => 'Theirs'], $other);
        $myTender = $this->tender();
        $myAccount = $this->account(['name' => 'Mine']);

        $this->setDefault($this->owner, $theirTender, $myAccount->id)->assertStatus(422)->assertJsonValidationErrors('tender_type_id');
        $this->setDefault($this->owner, $myTender, $theirAccount->id)->assertStatus(422)->assertJsonValidationErrors('financial_account_id');
        $this->assertSame(0, TenderAccountDefault::withoutGlobalScopes()->count());
    }

    // ------------------------------------------------------------- bundle

    public function test_the_bundle_carries_accounts_and_defaults_and_leaves_tender_types_as_they_were(): void
    {
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank', 'reference_label' => 'CIB 4521']);
        $other = $this->otherTenant();
        $this->account(['name' => 'Not mine'], $other);

        $first = $this->bundle();
        $card = collect($first['money']['tender_types'])->firstWhere('kind', 'card');
        $this->setDefault($this->owner, TenderType::find($card['id']), $bank->id)->assertOk();

        $second = $this->bundle();
        $money = $second['money'];

        $this->assertSame(['Bank'], collect($money['financial_accounts'])->pluck('name')->all());
        $this->assertSame(
            ['id', 'name', 'kind', 'currency', 'branch_id', 'reference_label', 'is_active', 'sort_order'],
            array_keys($money['financial_accounts'][0]),
        );
        $this->assertSame(
            [['tender_type_id' => $card['id'], 'branch_id' => null, 'financial_account_id' => $bank->id]],
            $money['tender_account_defaults'],
        );
        // The existing payment-method shape is untouched.
        $this->assertSame(['id', 'name', 'kind', 'is_active', 'sort_order'], array_keys($money['tender_types'][0]));
    }

    public function test_changing_an_account_or_a_default_moves_the_config_version(): void
    {
        $tender = $this->tender();
        $before = (int) $this->restaurant->fresh()->pos_config_version;

        $account = $this->actingAs($this->owner)->postJson('/api/dashboard/financial-accounts', ['name' => 'Bank', 'kind' => 'bank'])
            ->assertCreated()->json('data');
        $afterAccount = (int) $this->restaurant->fresh()->pos_config_version;
        $this->assertGreaterThan($before, $afterAccount);

        $this->setDefault($this->owner, $tender, $account['id'])->assertOk();
        $this->assertGreaterThan($afterAccount, (int) $this->restaurant->fresh()->pos_config_version);
    }

    public function test_the_activity_line_for_a_default_says_which_method_pays_into_which_account(): void
    {
        $dir = storage_path('framework/testing/audit-'.uniqid());
        config(['platform.activity_log_file' => true, 'logging.channels.activity.path' => $dir.'/activity.log']);
        Log::forgetChannel('activity');

        try {
            $card = $this->tender();
            $bank = $this->account(['name' => 'CIB main', 'kind' => 'bank']);
            $this->setDefault($this->owner, $card, $bank->id)->assertOk();
            $this->setDefault($this->owner, $card, null)->assertOk();

            $file = $dir.'/activity-'.now()->format('Y-m-d').'.log';
            $events = collect(array_map(fn ($l) => json_decode($l, true), array_values(array_filter(explode("\n", (string) file_get_contents($file))))));

            $created = $events->firstWhere('action', 'tender_account_default.created');
            $deleted = $events->firstWhere('action', 'tender_account_default.deleted');

            $this->assertNotNull($created, 'creating a default is recorded');
            $this->assertStringContainsString('Card pays into CIB main (all branches)', $created['description'] ?? '');
            $this->assertNotNull($deleted, 'clearing a default is recorded');
            $this->assertStringContainsString('Card pays into CIB main', $deleted['description'] ?? '');
            $this->assertNotNull($events->firstWhere('action', 'financial_account.created'));
        } finally {
            Log::forgetChannel('activity');
            File::deleteDirectory($dir);
        }
    }

    public function test_the_bundle_never_carries_another_restaurants_defaults(): void
    {
        $other = $this->otherTenant();
        $theirTender = $this->tender($other);
        $theirAccount = $this->account(['name' => 'Theirs'], $other);
        $row = new TenderAccountDefault(['tender_type_id' => $theirTender->id, 'financial_account_id' => $theirAccount->id]);
        $row->restaurant_id = $other->id;
        $row->save();

        $money = $this->bundle()['money'];

        $this->assertSame([], $money['financial_accounts']);
        $this->assertSame([], $money['tender_account_defaults']);
    }

    public function test_the_new_capability_is_a_standalone_verb_that_implies_only_opening_settings(): void
    {
        $this->assertSame('finance.accounts', TenantCapability::FINANCE_ACCOUNTS->value);
        $this->assertSame('finance', TenantCapability::FINANCE_ACCOUNTS->resource());
        $this->assertSame(TenantCapability::SETTINGS_VIEW, TenantCapability::FINANCE_ACCOUNTS->implies());
        $this->assertEqualsCanonicalizing(['finance.accounts', 'settings.view'], TenantCapability::expand(['finance.accounts']));
        $this->assertArrayNotHasKey('finance.accounts', TenantCapability::legacyManageMap());
    }

    // --- payment-method-multiple-accounts: several accounts per method -----

    private function setLinks(User $user, TenderType $tender, array $accountIds)
    {
        return $this->actingAs($user)->putJson('/api/dashboard/tender-account-links', [
            'tender_type_id' => $tender->id, 'financial_account_ids' => $accountIds,
        ]);
    }

    /** @return list<int> */
    private function linkedTo(TenderType $tender): array
    {
        return TenderAccountLink::where('tender_type_id', $tender->id)->orderBy('financial_account_id')
            ->pluck('financial_account_id')->map(fn ($id) => (int) $id)->all();
    }

    public function test_a_method_is_linked_to_several_accounts_and_one_of_them_is_the_default(): void
    {
        $card = $this->tender();
        $cib = $this->account(['name' => 'CIB', 'kind' => 'bank']);
        $elahly = $this->account(['name' => 'Elahly', 'kind' => 'bank']);

        $this->setLinks($this->owner, $card, [$cib->id, $elahly->id])->assertOk()->assertJsonCount(2, 'data');
        $this->assertSame([$cib->id, $elahly->id], $this->linkedTo($card));

        $this->actingAs($this->owner)->getJson('/api/dashboard/tender-account-links')->assertOk()
            ->assertJsonCount(2, 'data')
            ->assertJsonPath('data.0', ['tender_type_id' => $card->id, 'financial_account_id' => $cib->id]);

        // Elahly becomes the default; CIB stays linked.
        $this->setDefault($this->owner, $card, $elahly->id)->assertOk();
        $this->assertSame($elahly->id, TenderAccountDefault::first()->financial_account_id);
        $this->assertSame([$cib->id, $elahly->id], $this->linkedTo($card));

        // Saving the same set again changes nothing and adds no duplicate.
        $this->setLinks($this->owner, $card, [$elahly->id, $cib->id])->assertOk();
        $this->assertSame(2, TenderAccountLink::count());
    }

    public function test_a_link_must_fit_the_methods_kind_be_active_and_be_ours(): void
    {
        $card = $this->tender();
        $drawer = $this->account(['name' => 'Drawer', 'kind' => 'cash']);
        $old = $this->account(['name' => 'Old bank', 'kind' => 'bank', 'is_active' => false]);
        $theirs = $this->account(['name' => 'Their bank', 'kind' => 'bank'], $this->otherTenant());
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);

        foreach ([$drawer, $old, $theirs] as $bad) {
            // A good account in the same call is not saved either: all or nothing.
            $this->setLinks($this->owner, $card, [$bank->id, $bad->id])->assertStatus(422);
        }
        $this->setLinks($this->owner, $card, [$bank->id, $bank->id])->assertStatus(422);
        $this->actingAs($this->owner)->putJson('/api/dashboard/tender-account-links', ['tender_type_id' => $card->id])
            ->assertStatus(422)->assertJsonValidationErrors('financial_account_ids');

        $this->assertSame(0, TenderAccountLink::count());

        // `other` has no natural type: any active account will do.
        $other = $this->tender(kind: 'other');
        $this->setLinks($this->owner, $other, [$drawer->id, $bank->id])->assertOk();
        $this->assertSame([$drawer->id, $bank->id], $this->linkedTo($other));
    }

    public function test_the_default_cannot_be_unlinked_until_another_default_is_chosen(): void
    {
        $card = $this->tender();
        $cib = $this->account(['name' => 'CIB', 'kind' => 'bank']);
        $elahly = $this->account(['name' => 'Elahly', 'kind' => 'bank']);
        $this->setLinks($this->owner, $card, [$cib->id, $elahly->id])->assertOk();
        $this->setDefault($this->owner, $card, $elahly->id)->assertOk();

        $this->setLinks($this->owner, $card, [$cib->id])
            ->assertStatus(422)->assertJsonValidationErrors('financial_account_ids');
        $this->setLinks($this->owner, $card, [])->assertStatus(422);
        $this->assertSame([$cib->id, $elahly->id], $this->linkedTo($card));

        $this->setDefault($this->owner, $card, $cib->id)->assertOk();
        $this->setLinks($this->owner, $card, [$cib->id])->assertOk();
        $this->assertSame([$cib->id], $this->linkedTo($card));
    }

    public function test_a_linked_account_cannot_be_switched_off_until_it_is_unlinked(): void
    {
        $card = $this->tender();
        $cib = $this->account(['name' => 'CIB', 'kind' => 'bank']);
        $this->setLinks($this->owner, $card, [$cib->id])->assertOk();

        $this->actingAs($this->owner)->deleteJson("/api/dashboard/financial-accounts/{$cib->id}")
            ->assertStatus(422)->assertJsonValidationErrors('is_active');
        $this->assertTrue($cib->fresh()->is_active);

        $this->setLinks($this->owner, $card, [])->assertOk();
        $this->actingAs($this->owner)->deleteJson("/api/dashboard/financial-accounts/{$cib->id}")->assertOk();
        $this->assertFalse($cib->fresh()->is_active);
    }

    public function test_choosing_a_default_that_is_not_linked_links_it_in_the_same_save(): void
    {
        $card = $this->tender();
        $cib = $this->account(['name' => 'CIB', 'kind' => 'bank']);

        $this->setDefault($this->owner, $card, $cib->id)->assertOk();
        $this->assertSame([$cib->id], $this->linkedTo($card));

        // Clearing the default leaves the account linked.
        $this->setDefault($this->owner, $card, null)->assertOk();
        $this->assertSame([$cib->id], $this->linkedTo($card));
    }

    public function test_a_branch_default_is_linked_once_and_another_branchs_account_is_still_refused(): void
    {
        $cash = $this->tender(kind: 'cash');
        $zamalek = $this->second_branch($this->restaurant);
        $maadiDrawer = $this->account(['name' => 'Maadi drawer', 'branch_id' => $this->branch->id]);
        $shared = $this->account(['name' => 'Safe']);

        // A branch's own account may be linked: the link has no branch.
        $this->setLinks($this->owner, $cash, [$maadiDrawer->id, $shared->id])->assertOk();

        $this->setDefault($this->owner, $cash, $maadiDrawer->id, $this->branch->id)->assertOk();
        $this->setDefault($this->owner, $cash, $shared->id, $zamalek->id)->assertOk();
        // Linked or not, Maadi's drawer is not Zamalek's.
        $this->setDefault($this->owner, $cash, $maadiDrawer->id, $zamalek->id)
            ->assertStatus(422)->assertJsonValidationErrors('financial_account_id');

        $this->assertSame(2, TenderAccountLink::count());
    }

    public function test_only_finance_managers_link_accounts_and_links_never_cross_the_tenant_boundary(): void
    {
        $card = $this->tender();
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);

        $editor = $this->staffWith(['settings.view', 'settings.update']);
        $this->actingAs($editor)->getJson('/api/dashboard/tender-account-links')->assertOk();
        $this->setLinks($editor, $card, [$bank->id])->assertForbidden();
        $this->assertSame(0, TenderAccountLink::count());

        $this->setLinks($this->staffWith(['finance.accounts']), $card, [$bank->id])->assertOk();

        // Another restaurant's method is refused, and its admin sees none of ours.
        $other = $this->otherTenant();
        $theirCard = $this->tender($other);
        $this->setLinks($this->owner, $theirCard, [$bank->id])
            ->assertStatus(422)->assertJsonValidationErrors('tender_type_id');

        $theirAdmin = User::factory()->restaurantAdmin($other->id)->create();
        $this->actingAs($theirAdmin)->getJson('/api/dashboard/tender-account-links')->assertOk()->assertJsonCount(0, 'data');
    }

    public function test_a_pairing_linked_before_the_rule_stays_through_an_unrelated_save(): void
    {
        $card = $this->tender();
        $drawer = $this->account(['name' => 'Drawer', 'kind' => 'cash']);
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);
        // As the backfill leaves a mismatched default: linked, though it does not fit.
        (new TenderAccountLink(['tender_type_id' => $card->id, 'financial_account_id' => $drawer->id]))
            ->forceFill(['restaurant_id' => $this->restaurant->id])->save();

        $this->setLinks($this->owner, $card, [$drawer->id, $bank->id])->assertOk();
        $this->assertSame([$drawer->id, $bank->id], $this->linkedTo($card));

        // Once removed it cannot come back.
        $this->setLinks($this->owner, $card, [$bank->id])->assertOk();
        $this->setLinks($this->owner, $card, [$drawer->id, $bank->id])->assertStatus(422);
    }

    public function test_the_migration_links_every_account_that_is_already_a_default(): void
    {
        $card = $this->tender();
        $bank = $this->account(['name' => 'Bank', 'kind' => 'bank']);
        $branchBank = $this->account(['name' => 'Branch bank', 'kind' => 'bank', 'branch_id' => $this->branch->id]);

        // Defaults as they stood before the links table existed: two rows for
        // one method, one of them also repeated for a second method.
        $cash = $this->tender(kind: 'other');
        foreach ([[$card, null, $bank], [$card, $this->branch->id, $branchBank], [$cash, null, $bank]] as [$tender, $branchId, $account]) {
            (new TenderAccountDefault(['tender_type_id' => $tender->id, 'branch_id' => $branchId, 'financial_account_id' => $account->id]))
                ->forceFill(['restaurant_id' => $this->restaurant->id])->save();
        }

        Schema::drop('tender_account_links');
        $migration = require database_path('migrations/2026_12_30_000100_create_tender_account_links_table.php');
        $migration->up();

        $this->assertSame([$bank->id, $branchBank->id], $this->linkedTo($card));
        $this->assertSame([$bank->id], $this->linkedTo($cash));
        $this->assertSame(3, TenderAccountDefault::count());

        // Run again on a database that already has the table: nothing happens.
        $migration->up();
        $this->assertSame(3, TenderAccountLink::count());
    }

    public function test_the_bundle_carries_the_links_beside_the_defaults_and_a_link_moves_the_config_version(): void
    {
        $cib = $this->account(['name' => 'CIB', 'kind' => 'bank']);
        $elahly = $this->account(['name' => 'Elahly', 'kind' => 'bank']);
        $other = $this->otherTenant();
        $this->setLinksDirect($this->tender($other), $this->account(['name' => 'Not mine', 'kind' => 'bank'], $other));

        $card = TenderType::find(collect($this->bundle()['money']['tender_types'])->firstWhere('kind', 'card')['id']);
        $before = (int) $this->restaurant->fresh()->pos_config_version;

        $this->setLinks($this->owner, $card, [$cib->id, $elahly->id])->assertOk();
        $this->setDefault($this->owner, $card, $elahly->id)->assertOk();
        $this->assertGreaterThan($before, (int) $this->restaurant->fresh()->pos_config_version);

        $money = $this->bundle()['money'];

        $this->assertSame([
            ['tender_type_id' => $card->id, 'financial_account_id' => $cib->id],
            ['tender_type_id' => $card->id, 'financial_account_id' => $elahly->id],
        ], $money['tender_account_links']);
        // POS-BE-032 is untouched.
        $this->assertSame(
            [['tender_type_id' => $card->id, 'branch_id' => null, 'financial_account_id' => $elahly->id]],
            $money['tender_account_defaults'],
        );

        $afterLink = (int) $this->restaurant->fresh()->pos_config_version;
        $this->setDefault($this->owner, $card, $cib->id)->assertOk();
        $this->setLinks($this->owner, $card, [$cib->id])->assertOk();
        $this->assertGreaterThan($afterLink, (int) $this->restaurant->fresh()->pos_config_version);
    }

    private function setLinksDirect(TenderType $tender, FinancialAccount $account): void
    {
        (new TenderAccountLink(['tender_type_id' => $tender->id, 'financial_account_id' => $account->id]))
            ->forceFill(['restaurant_id' => $tender->restaurant_id])->save();
    }

    public function test_the_link_refusals_are_worded_in_both_languages(): void
    {
        foreach (['account_is_linked', 'account_link_is_default'] as $key) {
            $en = __('xorder.validation.'.$key, [], 'en');
            $ar = __('xorder.validation.'.$key, [], 'ar');
            $this->assertNotSame('xorder.validation.'.$key, $en);
            $this->assertNotSame('xorder.validation.'.$key, $ar);
            $this->assertNotSame($en, $ar);
        }
    }
}
