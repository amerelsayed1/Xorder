# Xorder full plan — what is done, what is not

Tracker for the whole platform (cloud API, dashboard, diner menu, POS tills, waiter app). Built on 2026-12-15 from the feature folders in `docs/features/`, the QA list `docs/qa/XORDER_QA_FINDINGS.md` and the git history (`main` = `48b28a6a`; working branch `feat/floor-sections-timers` = `baacf5a6` plus uncommitted work).

**How to read the status**
| Status | Meaning |
|---|---|
| **Done** | In `main` (production deploys from `main`) |
| **Committed** | In a commit on the working branch, not yet in `main` |
| **Uncommitted** | Code written and tested in the working tree, no commit yet |
| **Partial** | Some stages done, others not |
| **Planned** | Spec written (`FEATURE.md`), not built |
| **Not started** | Asked for, nothing written |
| **Check** | The feature doc and the code disagree, or nothing proves the state; needs a look |

Rules for updating: change a row only with evidence (commit, test run, or a person who looked); put the date. A QA box in `XORDER_QA_FINDINGS.md` is ticked only by a test that was run.

---

## 1. Now in flight (working branch, nothing pushed)
| Item | Status | Left to do |
|---|---|---|
| Guest paging per till — `guest-paging-per-terminal` | **Partial** — Stage 1 **Uncommitted** (per-till QR, pick your order, 1623 API + 120 Vue tests passed 2026-12-15) | Check on local stack and a phone (blocked: Mac disk full, Docker won't start); Stage 2 (day + shift numbers on the cloud, contract POS-BE-038); Stage 3 (shift counter and new slip on the till) |
| QR code builder — `dynamic-qr` | **Uncommitted** (design, Brand hero print, dynamic codes, D10–D13) | Commit; real print check; fonts need approval |
| Day order number — `shift-order-number` (XORD-036) | **Uncommitted** (POS migration 69) | Commit with POS migrations 67–70; seen on a till and on paper |
| Library size prices per item — `library-size-item-prices` | **Committed** (`261c5d80`) | Merge to `main`; XORD-076 (old tills) fixed on platform, uncommitted |
| Cloud tables shared by waiter and cashier (POS-BE-034) | **Committed** (`1977033a`, `a066a7ff`) | Merge to `main`; XORD-062, 105, 106, 126 open |
| Receipt rounds merge (XORD-038), PIN keyboard (XORD-037), cloud drain fixes (XORD-066, 067, 098) | **Uncommitted** | Commit and test on a till |
| Login tokens bound to issuer (XORD-086) | **Uncommitted** (code half) | Rotate local keys (owner) |

## 2. New, planned
| Item | Status | Next |
|---|---|---|
| **Offers and top items dialog on the diner menu** — `menu-offers-dialog` | **Planned** (spec 2026-12-15; deals display only first, D4) | Confirm O3 (two top-items options = automatic / picked); then `/implement menu-offers-dialog` |
| Guest paging per till, Stages 2–3 | **Planned** (`guest-paging-per-terminal/TECHNICAL.md`) | After Stage 1 is checked |

### Offers and top items dialog — build stages (draft, for approval)
| Stage | What | Apps |
|---|---|---|
| 1 | Offers: tables, dashboard page (create/edit/schedule/on-off, items from the menu or offer-only items), dialog setting (off / latest offer / top items, top items automatic or picked) | Cloud API, dashboard |
| 2 | Public endpoint + dialog on the diner menu (once per visit, tap item → add to cart), hourly cached top items (last 30 days, QR + till) | Cloud API, menu |
| 3 (later; v1 is display only, D4) | Deal pricing "buy 2 get 1" applied by the server on the menu and on the till; contract item + POS release | Cloud API, POS |

## 3. Feature list
| Area | Feature (`docs/features/…`) | Status | Note |
|---|---|---|---|
| Accounts | `auth-login` | **Done** | POS uses it for provisioning only |
| Accounts | `auth-password-reset` | **Partial** | API only; no web or POS screen |
| Accounts | `auth-signup` | **Partial** | API only, behind a flag; no screen |
| Accounts | `platform-users` | **Done** | |
| Accounts | `staff-management` | **Done** | |
| Accounts | `tenant-roles` | **Done** | Owner-made roles (XORD-011) not built |
| Accounts | `tenant-isolation` | **Done** | |
| Menu | `content-languages` | **Done** | XORD-005 one criterion open |
| Menu | `library-size-item-prices` | **Committed** | Doc says proposed: stale |
| Menu | `menu-editor-followups` | **Planned** | |
| Menu | `menu-offers-dialog` | **Planned** | New 2026-12-15 |
| Menu / QR | `dynamic-qr` | **Uncommitted** | |
| Guest paging | `guest-paging` (S1–S3, order-number page) | **Done** | `ecd7356b`; doc says proposed: stale |
| Guest paging | `guest-paging-shared-qr` (one counter QR, type the number) | **Done** | `9aec07d4`; doc says proposed: stale |
| Guest paging | `guest-paging-per-terminal` | **Partial** | See section 1 |
| Orders | `dashboard-order-receipt-parity` | **Check** | Doc: built on branch `feat/xord-048-order-sheet`, uncommitted; not found in `main` history |
| Orders | `live-board-to-pos` | **Check** | Live board retired (`bd74bab1`); AC-2..4 were open |
| Orders | `customers` (XORD-001) | **Done** | End-to-end run against a local cloud not done |
| Shifts | `pos-shifts` | **Done** | Partly verified |
| Shifts | `dashboard-shift-details` | **Partial** | Merged as WIP (`a5688b31`), not validated; XORD-123 (list past shifts) not started |
| Shifts | `pos-business-day` | **Check** | Doc "drafted", uncommitted at the time |
| Shifts | `shift-order-number` (XORD-036) | **Uncommitted** | |
| Money | `financial-accounts` (XORD-015) | **Partial** | Stage 1 in `main`; stage 2 not started |
| Money | `finance-account-kind-per-method` | **Done** | In `main` per XORD-015; doc says proposed: stale |
| Money | `tax-rules` | **Partial** | Till VAT done; cloud editor and "prices include tax" (XORD-028) not started |
| Receipt | `receipt-design-system` | **Check** | Doc: built, uncommitted (Oct) |
| Receipt | `receipt-logo-and-layout` (XORD-024) | **Done** | Waiting on a real print |
| Receipt | `receipt-merge-rounds` (XORD-038) | **Uncommitted** | |
| POS | `pos-pin` | **Done** | |
| POS | `pos-pin-keyboard` (XORD-037) | **Uncommitted** | |
| POS | `pos-home-screen` | **Check** | Doc: built, uncommitted (Oct) |
| POS | `pos-signin-first-home` | **Planned** | |
| POS | `pos-setup-owner-step` | **Check** | Doc: built, uncommitted (Oct) |
| POS | `pos-technician-reset-code` | **Planned** | |
| POS | `pos-terminal-delete-visibility` (XORD-042) | **Check** | Doc "drafted" |
| POS | `pos-cloud-single-till-sqlite` | **Committed** | Stages 0–6 |
| POS | `pos-cloud-sign-in-setup` | **Planned** | |
| POS | `pos-split-apps` | **Partial** | Stages 0–3, 5, 6 built; stage 4 open |
| POS | `pos-incoming-cloud-orders` | **Planned** | |
| POS | `global-status-bar` | **Check** | Doc: built, uncommitted (Oct) |
| POS | `back-office-navigation` (XORD-022) | **Partial** | Stages 1–3 in `main`; 022-A..F open, nine owner decisions |
| POS | `dropdown-consistency` (XORD-041) | **Partial** | POS done 2026-12-14; web `<select>` not started |
| POS | `settings-menu-no-theme-toggle` | **Check** | No status in doc |
| Waiter | `waiter-app` | **Partial** | WA1 built; rest planned |
| Landing | `landing-humanized` | **Done** | `ab508f83` |
| Landing | `landing-redesign-easymenu` | **Check** | Likely replaced by `landing-humanized` |

## 4. QA findings (`docs/qa/XORDER_QA_FINDINGS.md`, 147 rows, counted 2026-12-15)
| | P1 / High | P2 / Medium | P3 | Total |
|---|---|---|---|---|
| Ticked (proved by a test) | 27 | 19 | 25 | 71 |
| Open | 20 | 33 | 23 | 76 |

**Open P1 / High** (do these before new features — owner priority "cloud stability first", 2026-12-02):
| ID | Finding | State |
|---|---|---|
| XORD-008 | Back Office entry behind a permission | Not started; owner decision |
| XORD-011 | Owners create their own roles | Plan written; six owner questions |
| XORD-012 | Deleted menu items still visible | Not started |
| XORD-013 | Delete a category and its own products | Partly done 2026-12-14 |
| XORD-014 | Product–category link enforced in both databases | Guards in `main`; foreign key open |
| XORD-015 | Payment methods linked to accounts | Stage 2 waits on owner |
| XORD-022 (A, B, D, F) | Back Office navigation epic | Stages 1–3 done; rest open |
| XORD-027 | VAT 0 still charged 14% | In `main`; not seen on a till |
| XORD-037 | PIN keyboard digits | Uncommitted |
| XORD-062 | Offline round replays onto a new visit | Owner decided; open |
| XORD-065 | Voiding one line voids same items in other rounds | Plan awaiting approval |
| XORD-066 | Drain closes a shift before its orders are sent | Fixed on till, uncommitted |
| XORD-067 | Editing a line note drops free options and combo | Partly fixed, uncommitted |
| XORD-076 | Old till + size prices refused or underpaid | Fixed on platform, uncommitted |
| XORD-086 | Login tokens not bound to issuer | Code half uncommitted |
| XORD-098 | Cloud till hides a failed bundle | Fixed, uncommitted |

## 5. Next steps, in order
1. Free disk space; check guest paging Stage 1 on the local stack and a phone.
2. Commit the uncommitted work in small commits per feature (needs your go), then `/release-check` before any push to `main`.
3. Close the open P1 findings above.
4. Build `menu-offers-dialog` stages 1–2 (deals display only).
5. Refresh the stale feature docs marked **Check** or "doc says proposed: stale" (`/project-documentation update <slug>`).
