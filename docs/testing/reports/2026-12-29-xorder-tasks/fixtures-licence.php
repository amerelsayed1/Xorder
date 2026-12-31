<?php
// Two till licences for QA, signed with a throwaway key made here (never the project's key), so no till will accept them.
// Run like fixtures.php. Does nothing if a licence exists.
if (! str_ends_with((string) DB::connection()->getDatabaseName(), '/scratchpad/qa/qa.sqlite')) { throw new RuntimeException('Not the QA database.'); }
if (App\Models\PosLicence::count() > 0) { echo "already there\n"; return; }
config(['licence.signing_key' => base64_encode(sodium_crypto_sign_secretkey(sodium_crypto_sign_keypair())), 'licence.key_id' => 'qa-throwaway']);
$i = app(App\Services\LicenceIssuer::class);
$base = ['issued_at' => now()->subMonth()->toDateString(), 'expires_at' => now()->addYear()->toDateString(), 'grace_days' => 14, 'warn_days' => 30, 'max_terminals' => 3, 'features' => []];
$a = $i->issue(App\Models\Restaurant::where('slug', 'mahsoub-restaurnt')->firstOrFail(), $base + ['modes' => ['cloud'], 'notes' => 'QA licence']);
$b = $i->issue(null, ['expires_at' => now()->addDays(9)->toDateString()] + $base + ['modes' => ['offline'], 'customer_name' => 'مطعم الساحل الشمالي Sahel Offline Grill', 'customer_slug' => 'qa-offline-grill', 'contact_name' => 'Hany', 'contact_phone' => '+201005550199', 'contact_email' => 'hany@example.test', 'max_users' => 10]);
echo $a['licence']->licence_ref, ' ', $b['licence']->licence_ref, "\n";
