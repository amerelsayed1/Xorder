# Technical plan: XORD-180, XORD-181, XORD-182

**Status:** approved by the owner on 2026-12-29 (all four stages, section 6 included); nothing committed. Stages 1 and 2 (XORD-180) are built; results in `TEST_REPORT.md`. Stage 3 (XORD-181) is built on top of them; results in `TEST_REPORT.md`. Stage 4 (XORD-182): see `TEST_REPORT.md`. **Date:** 2026-12-29.
**Source checked:** `feat/floor-sections-timers` `e8df7abc` plus uncommitted work.
**Specification:** `docs/testing/reports/2026-12-29-waiter-apksim/REPORT.md` and the criteria below. Paths are relative to `apps/xorder-pos/`; `S:` is `packages/shared_module/lib/`, `C:` is `apps/xorder_pos_cloud/lib/data/cloud/`.

## 1. What was confirmed

**XORD-180 affects both tills, and the Offline till more.** A bill opened on a till is a copy. Every 5 seconds the till reads the tables again and moves its stored version forward, but the copy on screen stays old. The guards from XORD-044 and XORD-045 then compare the new version with itself and let the old copy through.

| Case, after the 5-second read | Cloud till | Offline till |
|---|---|---|
| Other device added an **unsent** item, cashier pays | Accepted short, item removed (seen in the app) | Accepted short (same path as the row below) |
| Other device added a **sent** item, cashier pays | Refused, but blamed on the connection (seen in the app) | **Accepted short.** 1 of 3 items charged, table cleared (repro test) |
| Cashier adds an item and saves | Not tested | **Saved over the other device's bill.** 3 items became 2 (repro test) |

Repro: `docs/testing/reports/2026-12-29-waiter-apksim/repro/xord_180_offline_test.dart.txt`, run in a scratch copy on the SQLite test engine with the Offline till's own repositories. **UNVERIFIED** on PostgreSQL; the version comparison is the same code.

**XORD-181:** the platform already sends the extras' names on sent lines, without ids. `C:platform_parked_store.dart` `_lineFrom` ignores them. The bill, receipt and stored summary all read `TicketLine.modifiers`, so filling it fixes all three.

**XORD-182:** both till apps have the same old versions (AGP 9.1.0, Kotlin 2.4.0, Gradle 9.3.1). The cloud till built in a scratch copy with the waiter app's versions. The Offline till's Android build was not tried.

## 2. Acceptance criteria

- **AC-1** A payment or save from an out-of-date bill is refused on both tills, for sent and unsent items, and nothing is recorded or removed.
- **AC-2** The refusal says the table changed, never "check the connection".
- **AC-3** An open bill the cashier has not edited updates by itself within one table read (5 seconds) and says what changed.
- **AC-4** If the cashier has edits of their own, nothing on screen is replaced silently: a strip says the table changed, payment is blocked, and "Update bill" loads the latest bill and adds back the cashier's own new items.
- **AC-5** The amount never changes under an open payment window. The window says the table changed and stops the collection, before a card is charged where possible.
- **AC-6** "Round sent to kitchen" appears only after the round was saved. A refused round goes back to unsent.
- **AC-7** Held takeaway bills get the same protection as tables (XORD-046).
- **AC-8** Extras show by name, in Arabic and English, on the bill, the receipt and in the stored order, and the price does not change.
- **AC-9** Both till apps build a debug Android APK.
- **AC-10** Existing behavior holds: offline table edits still queue and replay, a lost payment answer is still recognised (XORD-157), and "needs a check" flags still follow.

## 3. Stages

### Stage 1: refuse out-of-date bills (AC-1, 2, 6, 7, 10)
- `S:app/providers.dart`, `OpenTicketsController`: remember the version each bill was **opened or last saved** at, by bill id. The 5-second read no longer moves it. `versionOf`, `park` and `settle` use it, so payment, line void and full void are covered too.
- `S:app/router.dart` and `S:features/sale/sale_screen.dart`: open a table or held bill through one method that records that version.
- `C:platform_parked_store.dart` `save`: if the version is out of date and no edits are queued, report "table changed" before working out the differences. This also corrects the wrong message.
- `sale_screen.dart` `_sendRound`: save first, then show the message; on refusal restore the bill.
- Tests: the repro cases as permanent tests in `floor_two_tills_test.dart`; paying and voiding after a refresh; a held bill; cloud sent and unsent cases in `platform_parked_store_test.dart` and `platform_settling_orders_test.dart`; the message in `payment_check_changed_test.dart`.

**This stage alone stops the money loss.** The cashier would have to reopen the table by hand.

### Stage 2: keep the open bill current (AC-3, 4, 5)
- A pure function beside `followRoundsToCheck` in `S:domain/services/floor_overlay.dart` decides: nothing, follow, or conflict. It compares the screen with the bill as opened.
- `sale_screen.dart` applies it. `payment_screen.dart` shows the notice and stops collection.
- "Update bill" adds back only the cashier's new, unsent items. Quantity, note and discount edits made on the old copy are not carried over, and the message says so.
- New Arabic and English text in `S:core/l10n/app_strings.dart`.
- Tests: the function's cases; sale and payment screens in both languages at 1440x900 and 1280x800.

### Stage 3: names of extras (AC-8)
- `_lineFrom`: build name-only options on a sent line, at price 0, because the line's unit price already includes them.
- Add one getter on `TicketLine` that returns only real option ids. Use it wherever ids are stored or compared (order lines, the platform line match, the line key), so a name-only option never reaches the server as an id.
- Tests: price unchanged, names on receipt in both languages, no made-up id in the stored or uploaded order, a discount still finds its line.
- Not changed: orders already closed, and the text of reprints, which use the stored English summary.
- As built, also: the receipt and the reprint keep the Arabic name, extras and note when they join rounds of one dish (they were dropped, on both tills), and keep dishes with different extras apart.

### Stage 4: Android build (AC-9)
- `apps/xorder_pos_cloud/android` and `apps/xorder_pos_offline/android`: AGP 9.5.3, Kotlin 2.4.21, Gradle 9.9.1, as in the waiter app. Two files each.
- Check: `flutter build apk --debug` in both. No automated test exists for this. Release signing is out of scope.

### As built (stages 1 and 2)
The comparison is `S:domain/services/open_bill.dart` (pure), not `floor_overlay.dart`. `OpenTicketsController` keeps each bill as opened with its version (`_opened`); `changeTo`, `versionOf`, `versionToPay`, `isGone` read it. The sale screen follows or shows the strip (`bill-out-of-date`), the payment window blocks (`payment-message`), and `router.dart` `outdatedBill` guards "Change table" and "Sell without a table".

## 4. Impact

- **No API, database or waiter app change.** Till only, any rollout order; every till at a branch should be updated, because an old till can still pay short.
- **Venues:** helps restaurants and cafés with tables, and any shop with two tills. Food trucks and cloud kitchens with one till see no change.
- **Main risk:** a false "table changed" that blocks a real payment, mostly on a cloud till with queued offline edits. AC-10's existing suites guard this.
- **Mixed work:** `providers.dart`, `sale_screen.dart`, `payment_screen.dart`, `app_strings.dart` and `platform_settling_orders.dart` already hold your uncommitted changes. My edits will sit in the same files.
- **Rollback:** install the previous till. Nothing stored changes shape.

## 5. Verification

1. After each stage: the named tests, then `flutter analyze` in the touched members.
2. At the end: `scripts/check.sh`, which includes the PostgreSQL suites and needs the local server.
3. Repeat the waiter and cloud till run in apksim: unsent, sent, and with the payment window open.
4. For a person: two real tills, and a printed receipt with an extra.

## 6. Approval needed

- Payment and table-saving behavior (stages 1 and 2).
- The AC-4 rule: block payment and offer "Update bill" when both sides changed. The alternative is merging silently, which is not recommended because the total would change without the cashier noticing.
- Build tool versions in both till apps (stage 4).
