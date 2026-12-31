# F · Waiter app and kitchen workflow

Date 2026-12-29, on `e8df7abc` with other agents' uncommitted changes. Nothing committed.
Paths: `W` = `apps/xorder-pos/apps/xorder_pos_waiter`, `POS` = `apps/xorder-pos/packages/shared_module/lib`, `CT` = `apps/xorder-pos/apps/xorder_pos_cloud`, `API` = `apps/xorder-cloud/apps/api`.
Proof words: **test** = shown by a test run today; **read** = traced in the code only.

## Part 1 · Screens

### Changed files (all in `W`)
`lib/theme.dart`, `lib/strings.dart`, `lib/screens/{widgets,floor_screen,check_screen,item_sheet,shift_screen,sign_in_screen}.dart`, `test/waiter_flow_test.dart` (one expected word). New: `test/waiter_layout_test.dart`, `test/support/layout_harness.dart`.

### What was checked
Every screen, sheet and dialog except those listed under "Not reached": 24 cases = Arabic and English × text 100% and 130% (the design's promise) × 320x568, 360x640, 390x844, 844x390 (phone on its side), 768x1024, 1280x800. Real IBM Plex fonts were loaded; data was long and mixed Arabic/English. Light theme only: the app has no dark theme. Each case fails on any overflow or any tap target under 48 (the selectable certificate text is excepted). Rendered pictures were also looked at (Arabic 320, 360, 768, 844; English 360, 768).

**Before the fixes all 24 cases failed; now all pass (verified).** The first run also contained a mistake in my test's back button, so "24" is not a count of app defects.

| Fixed | Was |
|---|---|
| Category chips are 48 high | 40 |
| Unsent-line marker sits on the right in Arabic | on the left |
| Cloud address reads `xorder.io/demo` in Arabic | domain on the wrong side |
| Address and PIN sit under their Arabic labels; PIN hint runs right to left | left aligned |
| Long staff name is shortened in the bar | overflowed and pushed the title |
| Table name keeps all its letters (shrinks, badges go under it) | cut to "طاولة V…", or overflow |
| Table and product tiles, and the bar, grow with text size | clipped at 130% |
| Line sheet and dialogs scroll | overflowed up to 181 px on small or sideways phones |
| Check totals scroll with the lines when the pane is short | overflowed on a sideways phone |
| "Add" shows its price on two readable lines | shrunk to a few pixels |
| Large totals shrink, never cut | could be cut |
| Arabic headings have no letter spacing; Arabic table names use the app's Arabic font | letters pulled apart / fallback font |

Wording fixed: a free table says "4 seats", not "4 guests"; Arabic counting (صنفان, 3 أصناف, 11 صنفًا); a round is "الجولة", as on the till ("الدفعة" also means payment); "تسجيل الخروج"; the cloud app no longer says "the till" in the messages for no tables, refused change and name hint; the platform's codes `unavailable`, `unknown_product`, `required_option`, `invalid_options` now say "out of stock" / "choose the options" instead of "refused that change".

### Commands and results
| Command | Result |
|---|---|
| `W`: `flutter test` before any edit | 27 passed |
| `W`: `flutter test test/waiter_layout_test.dart` before fixes | 24 failed |
| Same, after | 31 passed |
| Five old behaviours put back on purpose | 5 tests failed as they should; code restored and compared |
| `W`: `flutter test` (all, final) | 58 passed |
| `W`: `flutter analyze` | 15 info notes, all `deprecated_member_use`; 13 before, the 2 extra are the same note in the 2 new test files |
| `shared_module`: `waiter_theme_parity_test.dart` | 1 passed |
| 3 repro files (below) | 4 + 5 + 3 passed |

## Part 2 · Findings
Repro files in `repro/`: `repro_f_waiter_test.dart`, `repro_f_till_test.dart`, `repro_f_cloud_till_test.dart`. **They pass while the problem exists.** Each says at the top where to copy it to run; my copies were removed.

### Confirmed defects

**F-9 · P1 · Cloud till: "Change table" does not move an order already sent.** *test* (against a fake platform)
- Observed: the till releases the old table without telling the platform, then saving on the new table is refused as "changed". On the next refresh the order is back on the old table. `CT/lib/data/cloud/platform_parked_store.dart:621-625, 1085`. "Sell without a table" from the same screen releases the table the same way (*read*). No move endpoint was found in the API.
- Reproduce: send a round on a platform table, Change table, pick a free one, park.
- Effect: guests sit at one table, the bill is on another.
- Smallest fix: do not allow Change table once a cloud table has sent rounds, and say why. A real move needs a new contract. Owner: E now, cloud later.

**F-1 · P1 · A note, quantity, removal or guest count saved while another change is being sent is lost without a word.** *test for the note; the others use the same path, read*
- `W/lib/screens/check_screen.dart:113-115` returns "not done" and the callers say nothing. XORD-112 fixed this for adding items only.
- Reproduce: slow Wi-Fi, tap an item, open a line, write "NO NUTS", save.
- Effect: an allergy note may never reach the check.
- Smallest fix: queue these like adds, or show "not saved, try again". Owner: waiter app.
- **After this report:** fixed on the owner's go, both ways (`waiter_flow_test.dart`, group "a change saved while another is on its way"). The F-1 test in `repro/` now fails, as it should.

**F-5 · P2 · Tables opened from a handheld (offline till) have no timers or warnings.** *test*
- `POS/features/waiter_link/till_waiter_backend.dart:374` and `:476` do not pass the time. No seated time, no "not sent", no "quiet", even after 2 hours. If the cashier sent the first round, a new handheld round keeps the old time and the table shows "quiet" right after ordering.
- Effect: the floor's warnings miss exactly the tables waiters serve.
- Smallest fix: pass `now: _clock()` in both places. Owner: E.

**F-8 · P2 · Change table leaves the order on no table for a while, and changes the guest count.** *test; the crash loss is read from this*
- `POS/app/providers.dart` `moveTo`: the old row is removed before the new one is saved, so until the next park the order is only in memory. Guests become the new table's seat count (3 became 8).
- Effect: a crash in between loses the order; another device can seat the new table.
- Smallest fix: save on the new table first, then release the old; keep the guest count. Owner: E.

**F-10 · P2 · Cloud till: "quiet" counts from seating, not from the last order.** *test*. The floor reply carries no last-order time, so a table that ordered a minute ago shows quiet after 25 minutes of sitting. Smallest fix: the platform sends the last round's time (additive), the till reads it. Owner: G/cloud, then E.

**F-11 · P2 · Cloud till floor does not show that a guest asked for the bill.** *test*. The platform sends `bill_asked`, the handheld shows it, the till ignores it. Smallest fix: read the state in the store. Owner: E.

**F-2 · P2 · After a lost answer the handheld blames "another device".** *test*. The till saved the item, the phone did not hear, and the next tap says "changed on another device, redo your last change". The item is already there; a waiter who obeys adds it twice. The till itself never doubles it. Smallest fix: re-read the check after a lost answer and say "check what was added". A request id, as the cloud till has, is the full fix. Owner: waiter app, E for the link.

**F-4 · P3 · Sign out waits for the till.** *test*. With Wi-Fi down the floor stays up with no sign of work until the request times out (8 s per step). "Forget this till" uses the same call (*read*). Smallest fix: sign out on the phone first. Owner: waiter app.

**F-12 · P3 · Arabic waiters on the cloud see English section names.** *read*. `API/app/Services/WaiterCheckService.php:87` sends `name_en` first, one text only. Smallest fix: send both. Owner: G/cloud.

### Deliberate trade-offs
| What | Seen | Proof |
|---|---|---|
| No offline ordering on the handheld | Written as out of scope. Unsent items are saved on the till at once, so they survive a phone restart; only taps in flight are lost, and the number is shown | read |
| Two waiters on one table | The later change is refused and the newest check shown; nothing is merged or overwritten (XORD-044) | existing tests, not re-run |
| Restart | Phone: PIN again. Till: every waiter signs in again, since sessions are in memory | read |
| Bill-wait clock on the till | Counts from the last order, because no "asked at" time is kept | read |
| Floor out of date | Refreshes every 5 s; on failure it shows a red note and keeps the last floor, but no "last updated" time | test (note shown), read |

### Missing product decisions
| What | Seen today | Smallest step |
|---|---|---|
| F-3 open table and menu refresh | An open table is never re-read by itself (5 min, 0 reads); the menu is read once per sign-in, so a sold-out item still looks available until the till refuses it. *test* | Re-read the check with the 5 s timer; re-read the menu on refresh |
| F-7 item runs out after being added | Still sent. *test, offline till* | Decide: warn, block or allow |
| F-6 guest count | Opening from a handheld records the seat count as guests. *test* | Ask, or leave it empty |
| Stages from seating to cleaning | Only free, open, paying. No "seated, not ordered", "served", "to clean"; paying frees the table at once. *read* | Choose which stages are wanted |
| "Paying" means two things | Offline: money already taken. Cloud: guest asked for the bill. An offline waiter cannot mark "bill asked". *read* | Agree one meaning |
| Moving a table from the handheld | Not possible, till only. *read* | Decide who may move |
| Sections and waiters | No waiter is tied to a section or table, tiles do not show who serves, nothing can be reassigned. *read* | Show who opened it first |
| Shift handover | Finishing a shift gives no warning about open tables or unsent items, and hands nothing over. *read* | List open tables in the finish dialog |
| Unsent items on the floor | Handheld tiles do not mark them; any waiter's Send sends all of them. *read* | A mark on the tile |
| Several branches | The cloud handheld lists every branch's tables; the till filters to its own branch. *read* | Decide if waiters belong to a branch |

### Kitchen: what exists (all *read*)
**XORD-108 is confirmed: no kitchen ticket is printed and nothing is routed to a station.**

| Topic | Today |
|---|---|
| "Send to kitchen" | Marks the lines sent, gives them a round number and saves. **Offline, nothing reaches the kitchen**, though the app says "Sent to the kitchen" |
| Cloud | One dashboard/push notice per round: "new order", code and total. Best effort |
| Stations, drinks or bar | None |
| Additions | Shown as a later round number; no slip |
| Cancellations | At the till with a reason; the kitchen is not told. One line on a cloud table: XORD-143 |
| Partly ready, preparation timers | None. `READY` exists as an order status, but no screen sets it |
| Pickup alerts | Only for paged counter orders on the cloud, whole order at once. Waiters get none |
| Printer recovery | Receipts and reprints only (`pos_print_jobs`); nothing for the kitchen |

Effect: a restaurant without a second way to tell the kitchen (paper, voice) will miss food. This matters most for restaurants and cloud kitchens, less for a small café or truck.
Smallest first step: one kitchen slip per round through the existing print queue, with a clear "not printed" state. Until then change "Sent to the kitchen" to "Round saved" (owner's choice, till and handheld together).

## Requests to other agents
- **E:** F-5, F-8, F-9 (stop the move), F-11. F-5 is two arguments.
- **G/cloud:** last-round time on the floor (F-10), both area names (F-12), branch question.
- **Docs:** `apps/xorder-pos/CLAUDE.md` says the cloud half of the waiter link is not built; it is. The waiter design doc promises a language button on every screen; no screen has one (see owner decision 5).

## Risks and limits
- Not run on a real phone or tablet, with a real keyboard, or on real Wi-Fi. Text above 130% was not tested.
- At 320 wide and 130%, area names, the shift line and the staff name are shortened with "…"; table names and totals are not. Table names wider than 240 px are still cut.
- Not reached: the "Forget this till" menu and dialog, loading states, the error page for the menu, and the message bar with long text. Their code was read; the forget dialog was made scrollable but **not verified**.
- F-9, F-10, F-11 use a fake platform. Till repros use memory, not PostgreSQL.

## Owner decisions needed
1. What "sent to kitchen" should do and say (XORD-108).
2. Table stages, and one meaning for "paying".
3. Whether waiters belong to sections and branches, and what a handover must show.
4. Who may move a table, and from where.
5. Language: the app starts in Arabic and **no button switches it**; `toggleLanguage()` in `W/lib/state.dart:219` is called only by tests. English was checked through the tests, but a waiter cannot reach it. Add the button, or accept Arabic only?
