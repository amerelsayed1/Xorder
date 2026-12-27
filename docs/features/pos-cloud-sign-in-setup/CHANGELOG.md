# Changelog — pos-cloud-sign-in-setup

## 2026-12-27 — two fixes found running the cloud app against the local Docker stack (uncommitted)
- **Cloud API:** the bootstrap bundle's `licence` now also carries `issuer_public_key` (the platform's licence public key), as `POST pos/licence/activate` already did. A debug till set up against a platform not signing with the development key (the local Docker stack runs Doppler `prd`, key id `v1`) refused its licence at the connecting step ("signed with v1, this build holds development-v1"). Additive; a release till ignores the field. `apps/xorder-cloud/apps/api/app/Services/PosBootstrapService.php`; test `PosLicenceCheckTest::test_bootstrap_and_activation_carry_enforcement`.
- **POS (owner decision 2026-12-27):** an unconfigured **cloud** till opens the setup wizard directly instead of the logo-only welcome screen; the offline app keeps the welcome screen and its Ctrl/⌘+Shift+S chord. `packages/shared_module/lib/app/router.dart` (`unconfiguredLanding`); tests in `test/features/wrong_app_boot_test.dart`; the cloud integration test and driver no longer press the chord (not run: needs PostgreSQL).
- Results: API full suite 1,644 passed; POS shared 2,934 passed / 84 skipped, cloud app 272 / 12, offline app 868 / 1.

## 2026-11-08 — built (uncommitted), xorder-pos `development` on `9f1b7d2`
- Cloud app setup starts with the owner's sign-in (`____.xorder.io`, username, password); no licence step, no licence-server field, no pairing-code screen (D2, D5).
- Only the owner (`RESTAURANT_ADMIN`) may continue; any other account gets `NOT_OWNER` before any branch or terminal call (D3). Server rule unchanged.
- The licence comes only from the bootstrap bundle and is checked at the connecting step; missing, offline-mode, both-modes, other-business or non-trading licences stop setup with a reason and "Try again" (BR-5, D4).
- Removed: `SetupMethod`, the pairing-code pane and controller path, 16 strings. Added strings (en + ar): `businessAddress`, `businessAddressHelp`, `ownerSignInHelp`, `stepOwnerSignInBlurb`, `cloudLicenceMissing`, `refusalNotOwner`.
- Offline app and child-tablet path unchanged (D6).
- End-to-end driver rewritten for the owner walk; the spent-pairing-code e2e test and the suite's own licence signing removed. Not run.

- 2026-11-29 — Business address field takes the full dashboard link. Only a debug build lets the link repoint the platform; a release build keeps `PlatformEndpoint.base` (security review: password redirection). The private-host check now needs four numeric octets, and one helper is used in both places. Tests: `setup_wizard_test.dart`, `deployment_transport_test.dart`. Uncommitted, not released.
