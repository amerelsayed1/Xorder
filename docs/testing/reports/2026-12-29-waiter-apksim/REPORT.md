# Waiter app and cloud till, run in apksim: test and UX review

**Date:** 2026-12-29. **Branch:** `feat/floor-sections-timers` `e8df7abc` plus uncommitted work.
**Setup:** apksim 0.109.0 (Android apps on a Mac). Debug builds of the waiter app (cloud flavor) and the cloud till, in Arabic, against this repository's API on a throwaway local SQLite database with a made-up restaurant. No production system was used.

**Not covered:** the Offline till and offline waiter flavor, a real phone or till, release builds, English screens, printers, saving guests, editing or removing a line, completing "finish shift", a diner's QR round.

## 1. Do waiter orders reach the till?

Yes. Tables 1, 2 and 3 showed the same totals on both (340.00, 57.00, 127.50), with quantities, notes and sent or unsent state. The till reads the floor every 5 seconds. Exceptions are the three bugs below.

## 2. Bugs

### XORD-180 (money, P1 proposed): an open bill on the till does not follow the waiter, and can be paid short

1. The till has table 1 open at 340.00. A waiter device adds a burger, unsent; the table is now 460.00.
2. The till downloads the change within 5 seconds, but the open bill still says 340.00 (watched for 12 seconds).
3. The cashier takes 340.00. It is accepted, the order closes at 340.00 and the burger is removed. Nobody is told.

If the waiter has already **sent** the extra item, the payment is refused and nothing is recorded. The till then says "Check the connection and try again", which is the wrong reason. Reopening the table showed 247.50, and that payment worked. Pressing "Send round" on an out-of-date bill also says it was sent, although the waiter had already sent it; no duplicate round was made.

**Cause (read in the code, matches what was seen):**
- `OpenTickets._refresh` (`packages/shared_module/lib/app/providers.dart`) moves the stored table version forward, while `sale_screen.dart` copies only the "needs a check" flag to the open bill. `versionOf` then gives the payment the new version with the old bill, so the XORD-045 guard passes.
- `PlatformParkedStore._diff` removes any platform draft the old bill does not have.
- For a sent line, `_diff` throws `PlatformCheckUnsupported('sent_line_changed')`, which `payment_screen.dart` reports as a connection problem.

**The Offline till is worse (tested later the same day, `repro/`):** with 3 items on the table, 2 of them added and sent by another device, it accepted payment for 1 and cleared the table. Saving an old bill also replaced the other device's items. Run on the SQLite test engine; UNVERIFIED on PostgreSQL. Plan: `docs/features/till-open-bill-follows-table/TECHNICAL.md`.

### XORD-181 (P2 proposed): paid extras have no name on the till or the receipt

Coffee 10.00 with an extra shot shows on the till and the receipt preview as "Coffee, 15.00". The waiter app shows the extra. The code that rebuilds a sent line (end of `platform_parked_store.dart`) drops the options; the platform does send their names (`WaiterCheckService.php:1101`).

### XORD-182 (P3 proposed): the cloud till does not build for Android

The project uses Android Gradle Plugin 9.1.0 and the installed Flutter needs at least 9.1.1. A scratch copy built with the waiter app's versions (AGP 9.5.3, Kotlin 2.4.21, Gradle 9.9.1). This matters only if the till is meant to ship on Android.

## 3. UX review: waiter app

| # | Priority | Finding | Suggested change |
|---|---|---|---|
| 1 | High | A table with unsent items looks the same as a sent one, and leaving a bill gave no warning. The till does mark it "not sent to kitchen". | Show "2 not sent" on the table tile, as the till does. |
| 2 | High | There is no language switch on any screen; `toggleLanguage` is called only by tests, although TECHNICAL D-WA13 promises one. | Add it to sign-in and the tables screen. |
| 3 | Medium | In Arabic the restaurant address reads `/xorder.io` then the name, instead of `xorder.io/name`. | Force left-to-right on that field. |
| 4 | Medium | Messages cover the total and the Check or Send button for a few seconds. | Show them above the bottom bar. |
| 5 | Medium | Sign-out is one tap with no confirmation, beside a crossed-out timer icon that means "finish shift". Finish shift does confirm. | Put both, with words, in a menu under the waiter's name. |
| 6 | Medium | Plus and minus buttons have no name for screen readers. | Label them "Add one" and "Remove one". |
| 7 | Low | "Send (1)" counts lines, while the table tile counts pieces (2 teas show as 1 and as 2). | Count pieces everywhere. |
| 8 | Low | Tiles do not show how long guests have been seated; the till does. | Add minutes to the tile. |
| 9 | Low | At 150% text size the waiter's name and shift length are cut off. | Let the header wrap. |
| 10 | Low | Subtotal and total repeat the same number when there is no tax or service. | Hide the subtotal then. |
| 11 | Known | Area names appear in English. | XORD-176 |

**Works well:** large targets, state shown in words as well as color, clear prices, sold-out items blocked, clear messages for a wrong PIN, a lost server and a table changed elsewhere.

## 4. UX review: till screens reached

| # | Priority | Finding | Suggested change |
|---|---|---|---|
| 1 | High | An open bill gives no sign that a waiter changed it (XORD-180). | Update the bill and say what was added. |
| 2 | Medium | At 1280x800 only one unsent item fits on the bill; the second is hidden with no hint. | Shrink the totals area, or show "1 more below". |
| 3 | Medium | "Needs attention" was 3 of 3 tables because any unsent item counts at once, so it stops standing out. | Count it after a few minutes. |
| 4 | Low | The start screen says a PIN will be asked for when starting a shift; right after sign-in it was not. | Mention only the drawer cash. |
| 5 | Low | Setup shows "XORDER POS" as text, not the logo. Step 3 says the menu did not arrive, then step 4 loads it. | Use the logo; reword step 3. |

**Works well:** minutes and a red edge on tables, clear totals, a payment screen with one obvious action.

## 5. Logo

The waiter app now uses the till's official logo file in place of the orange "X" square, on sign-in and the start-shift screen. It was seen on sign-in (`img/waiter-sign-in-logo.png`); on the start-shift screen it is covered by the shared widget only and was not looked at. `flutter test` in the waiter app: 61 passed.
