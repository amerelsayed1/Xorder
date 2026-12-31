# 30 — Order flow: Preparing/Ready steps, cancel reasons, controlled cancels in the cloud

**Written:** 2026-12-15 · **Parent:** plan 23 (Phase 4) · **Mode:** cloud dashboard + diner tracker; POS already strong here · **Related:** plan 14 (KDS, kitchen routing).

## What exists today (verified 2026-12-15)
- **Cloud order status:** `app/Enums/OrderStatus.php`: PENDING, NEW, COMPLETED, CANCELLED. **No Preparing/Ready on the order**; `PickupStatus` (PREPARING, READY, PICKED_UP) exists only for guest paging.
- **Cloud cancel:** `Dashboard/OrderController.php:259–264` (reject with an optional free-text reason), `:323–327` (cancel stores `cancellation_reason`, free text, optional).
- **POS, already ahead of Tabrick:**
  - `domain/models/reason_code.dart`: reason codes "required by default for void and refund", scopes void, refund, discount, pay-out, price override, force-close, inventory, invoice void.
  - Permissions with limits: `order.void`, `order.item.delete_before_send`, `order.item.delete_after_send`, `refund.max`, `discount.max`, `price.override` (`domain/models/permissions.dart`).
- **Tabrick reference:** a configurable workflow per order type mapped to 5 stages, plus an optional QR approval step. **No** cancel reasons, **no** per-role limits (doc 21 §C1, C3).

## Goal
1. Cloud orders carry an **operational stage**: Awaiting acceptance (QR, optional) → New → **Preparing** → **Ready** → Completed (served / picked up / delivered) | Cancelled. Per order type, the owner can switch Preparing/Ready off (cafés skip them).
2. The diner tracker and pickup paging read the same stage. One source; `PickupStatus` is mapped or merged.
3. Cancel/reject in the cloud **uses the POS reason codes** (shared list, scope `void`) and requires permission; reason required by default, as on the POS.
4. Cancelling a paid order offers a refund in the same flow (Tabrick leaves it hanging, its BUG-03).
5. Not in scope: a visual workflow builder. Simple per-type switches are enough to compete.

## Work breakdown
1. Enum extension (additive): `PREPARING`, `READY`. The API keeps old values; a feature flag per tenant until the POS and menu SPA understand them.
2. Per order type settings: `uses_preparing`, `uses_ready`, `qr_requires_acceptance` (the latter exists as WhatsApp mode → generalise).
3. Dashboard list and detail: next-step buttons (labelled), kitchen-style board view filtered by stage (feeds plan 14 KDS).
4. Reason codes on the platform: table + API, synced to tills (POS already has the model). Cancel and reject dialogs use them.
5. Paid-order cancel → refund step (tender, amount, return-to-stock per plan 27).
6. Contract: order stage in `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md` (additive); POS shows platform stage for online orders.

## Acceptance criteria
- Pickup order: New → Preparing → Ready triggers the guest "ready" push → Picked up. Each step is labelled and audited (who/when).
- A type with Preparing/Ready off goes New → Completed.
- Cancel without a reason is refused when the reason is required; a role without `order.void` can't cancel.
- Cancelling a paid order produces a refund record and (plan 27) stock reversal.
- Old clients (pre-upgrade tills, old menu SPA) keep working: unknown stages are shown as "In progress".

## Risks
- Status enum changes touch reports (XORD-125 bases), so reports must treat PREPARING/READY as open.
- Two status systems (order + pickup) drifting: merge or map in one place.

## Open decisions
- **P30-D1:** default for new restaurants: Preparing/Ready on or off? Recommended: on for restaurants, off for cafés (no venue-type field exists; set it in onboarding).
- **P30-D2:** reason required for QR rejects too? Recommended: yes (short list, one tap).
