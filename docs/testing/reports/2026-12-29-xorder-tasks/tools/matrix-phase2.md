# Route matrix (agent H), phase 2, web side

Measured 29 Dec 2026 on the combined code, after A, B, C and D stopped editing. Made by `tools/make-matrix.py`.

**passed** = opened in the browser and the script found no sideways page scroll, wrong direction, reversed number, console error or failed request, and I found no other fault. It is **not** an approval by eye: I looked at about 45 screens myself. **failed** names the defect in `H.md`. **not run** = not opened. Nothing was blocked. Tables that slide inside their own box count as passed unless the hidden part is needed (H-09).
Load failures (H-11) and focus (H-16) are separate tests, below; they do not turn a normal page red.

## Restaurant dashboard, qa-owner
{{web}}

## Super Admin
{{admin}}

## Guest menu
`table` = the menu opened from a table link. Cart, checkout and success were opened only in the two order runs.
{{qamenu}}

| Other guest screens | Result |
|---|---|
| Menu list at `/menu/`, tracking page of a real order, order number page `/menu/p` | passed by eye, Arabic 390 only |
| Item window with options, English 360 | bar passed; **failed** H-07 |
| Menu of an expired restaurant, Arabic 390 | passed: opens and shows its item |
| Menu of a restaurant without items, Arabic 390 | **failed** H-22 |
| Review window, till counter QR, branches page, popup, 768 and 1440 for cart and checkout | not run |

## Landing
{{landing}}

## Sign-in
{{login}}

## Roles (Arabic, 1440, real page loads)
| Role | Menu | Links to refused pages | Result |
|---|---|---|---|
| qa-staff | only allowed entries | go to the home page, nothing breaks, no message | passed (H-19 is a note) |
| qa-manager | purchasing, stock and tills hidden | same | passed |
| qa-empty | all, with a trial banner; empty states show | – | passed |
| qa-expired | all, with a clear banner; add buttons hidden on lists | form links open with an active Save | **failed** H-18 |
| Roles at 390 and 768, or in English | | | not run |

## Dialogs (390, Arabic, owner)
| Test | Result |
|---|---|
| Table, category, extras, popup card, supplier, stock item, opening stock, dining area, till, tax rule, charge, unit, order details, till PIN, receive goods: open, has a title, close button, empty send | passed: message or disabled button; nothing was saved |
| Focus moves into the window | **failed** H-16, all of them |
| Escape closes | no, by A's choice; only the confirm and image windows close |
| Confirm window (delete item, cancel purchase order): opens, focus on Cancel | passed; focus afterwards is lost (H-16) |
| Image window: item at 768; restaurant logo at 768, cover at 768 and 390; industries at 390 | passed |
| Payment method and accounts | method window opened, not tested further; accounts page passed by eye |
| Licence renew or suspend, void reasons, moving staff to another role, dynamic QR code, lead details | not run |

## States
| Test | Result |
|---|---|
| Load fails, dashboard: 34 pages show an error with "try again" | passed |
| Load fails, dashboard: 7 lists and 4 edit forms | **failed** H-11 |
| Load fails, Super Admin: home, insights, restaurants, licences | passed (H-02 fixed) |
| Load fails, Super Admin: users, plans, leads, audit log, settings, edit forms | **failed** H-11 |
| Dark system theme: menu, tracking, order number page, landing, orders | passed: there is no dark theme, pages stay light and readable (Arabic 390) |
| Loading placeholders | not run |

Desktop POS and waiter app: not run, agent E is still editing.
