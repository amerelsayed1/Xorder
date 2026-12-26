# 25 — QR orders: branch routing, working links, guest tracking, clear accept/reject

**Written:** 2026-12-15 · **Parent:** plan 23 (Phase 0.2, 0.3, 0.4, 0.6) · **New QA rows:** XORD-144, XORD-145 (to add to `docs/qa/XORDER_QA_FINDINGS.md`) · **Mode:** cloud + menu SPA + dashboard.

## What exists today (verified 2026-12-15)
- **Branch:** `PublicOrderController::store()` sets `branch_id` only from a table session (:160–163). Pickup and delivery orders are stored **without a branch**. Observed: ORD-8, 9, 20 have no branch; POS orders show "Main branch".
- **Links:**
  - `Restaurant::publicUrl()` (`app/Models/Restaurant.php:273`) uses `{slug}.{MENU_DOMAIN}/menu/`, or falls back to `APP_URL/r/{slug}` when `MENU_DOMAIN` is unset (`config/platform.php:21`).
  - `apps/web/src/lib/host.js:39–50` builds the dashboard "View menu" link and adds `preview=1`.
  - Locally the fallback `localhost:8080/r/elmenzlawy?preview=1` **hangs on the loader**, while `elmenzlawy.localhost:8080/r/elmenzlawy` works. The counter-QR page shows `http://localhost:8080/r/elmenzlawy/p`, the same fallback.
  - Related: XORD-129 (table QR fallback 404).
- **Tracking:** guest paging exists: `PublicOrderTrackingController`, `GuestPagingService`, a token set at creation (`PublicOrderController.php:166–174`), and `tracking_url` in the response (:229). It's gated by feature `guest_paging` (`app/Enums/Feature.php:60`); off in this restaurant, so ORD-20 got no tracker.
- **Accept/reject:** `Dashboard/OrderController.php:259–264` handles reject with an optional reason; status change at :323–327. The dashboard list shows a bare chevron that accepts in one click (observed).

## Goals
1. Every QR order has a branch.
2. Every generated menu/QR link opens the menu in every supported configuration, or the app refuses to start with a clear configuration error.
3. Pickup guests get a tracking page by default, where the plan includes it.
4. Accepting and rejecting are labelled actions; rejecting asks for a reason from a short list.

## Work breakdown
- **A. Branch routing (XORD-145)**
  1. One active branch → assign it.
  2. Several branches → the menu asks "which branch?" before the cart (pickup/delivery) and remembers it. The branch QR (`counter-qr`) and table QRs carry the branch.
  3. Branch closed or not taking orders → refuse, with a message (uses branch opening hours already in settings).
  4. Migration: none (`branch_id` exists). Backfill: none (old orders stay null; reports show "No branch").
- **B. Links (XORD-144)**
  1. Make the path fallback `/r/{slug}` serve the menu SPA correctly, or remove the fallback and require `MENU_DOMAIN`, failing fast at boot in non-local environments.
  2. Point "View menu" and the counter QR at `publicUrl()` (one source of truth).
  3. Test the URL builder with `MENU_DOMAIN` set/unset, with and without a port.
  4. Check one production QR by reading the generated URL only. Don't touch production data.
- **C. Tracking default**
  1. Decide per plan (P25-D1).
  2. Show "Track your order" on the success dialog whenever `tracking_url` is present.
  3. The tracker shows Preparing → Ready (from `PickupStatus`) and a push when ready (exists).
- **D. Accept/reject UX**
  1. Replace the chevron with "Accept" (primary) and "Reject" (secondary).
  2. Reject opens a reason list: out of stock, closed, can't reach customer, other + text. Stored in `cancellation_reason` (exists).
  3. Undo toast for 5 seconds on accept.
  4. Keep the WhatsApp contact button.

## Acceptance criteria
- A pickup order in a 2-branch restaurant lands on the chosen branch's dashboard filter and till feed.
- "View menu" opens the live menu in local (no `MENU_DOMAIN`) and in production config.
- With `guest_paging` on, the pickup success screen links the tracker; READY pushes a notification.
- No status change happens without a labelled button; a reject stores its reason and shows it in order details.

## Risks
- Multi-branch picker adds a step for single-branch restaurants: skip it when there's one branch.
- Production QR codes already printed must keep resolving (keep the redirects; see the comment at `Restaurant.php:283–287`).

## Open decisions
- **P25-D1:** which plans get guest tracking by default? Recommended: every plan with pickup.
- **P25-D2:** reject reasons: fixed list, or shared with POS reason codes (`reason_code.dart`, scope `void`)? Recommended: shared.
