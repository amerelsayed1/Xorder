-- XORD-074 / XORD-084: read-only counts for the owner to run on production.
-- Written 2026-12-02 against the schema on `feat/floor-sections-timers`. Logic checked on
-- SQLite with seeded rows (see the plan reports); NOT run on PostgreSQL or production.
--
-- What it reads: orders, table_visits, order_payments, order_rounds. Counts and money totals
-- per restaurant id only: no names, phones, items or customer data.
-- What it never does: write. The transaction is READ ONLY and ends with ROLLBACK.
--
-- How to run (PostgreSQL, as a user with SELECT on these tables):
--   psql "<connection>" -f 2026-12-02-xord-074-084-production-count.sql
-- Money columns are minor units (piastres for EGP). `total` is the legacy decimal column,
-- shown because a QR-only order may have no `total_minor`.

BEGIN TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '60s';

-- Q1 (XORD-084): till sales still open AND linked to a table visit.
-- Before the XORD-084 fix, a till sale posted to a seated table joined the visit even when
-- unpaid or underpaid. Such a row on an OPEN visit blocks settle on the till
-- (`multiple_open_orders`, or `nothing_to_settle` when it is the only open order).
-- Expected after the fix ships: no new rows; existing ones stay until staff deal with them.
SELECT o.restaurant_id,
       v.status                          AS visit_status,
       COUNT(*)                          AS open_till_sales,
       SUM(o.total_minor)                AS total_minor,
       SUM(COALESCE(p.paid_minor, 0))    AS paid_minor,
       MIN(o.created_at)                 AS oldest,
       MAX(o.created_at)                 AS newest
FROM orders o
JOIN table_visits v ON v.id = o.table_visit_id
LEFT JOIN (SELECT order_id, SUM(amount_minor) AS paid_minor
           FROM order_payments GROUP BY order_id) p ON p.order_id = o.id
WHERE o.channel = 'pos'
  AND o.client_transaction_id IS NOT NULL
  AND o.status = 'NEW'
GROUP BY o.restaurant_id, v.status
ORDER BY open_till_sales DESC;

-- Q2 (XORD-084, past effect): till sales on a visit that were finished WITH the visit
-- although their payments did not cover their total: completed unpaid by a table close or
-- by the clock, or cancelled by a table void (a payment taken stays on a cancelled order).
-- A settled table's own order (paid in full at settle) is not counted.
SELECT o.restaurant_id,
       o.status                          AS order_status,
       COUNT(*)                          AS till_sales,
       SUM(o.total_minor)                AS total_minor,
       SUM(COALESCE(p.paid_minor, 0))    AS paid_minor,
       MIN(o.created_at)                 AS oldest,
       MAX(o.created_at)                 AS newest
FROM orders o
JOIN table_visits v ON v.id = o.table_visit_id
LEFT JOIN (SELECT order_id, SUM(amount_minor) AS paid_minor
           FROM order_payments GROUP BY order_id) p ON p.order_id = o.id
WHERE o.channel = 'pos'
  AND o.client_transaction_id IS NOT NULL
  AND o.status IN ('COMPLETED', 'CANCELLED')
  AND COALESCE(p.paid_minor, 0) < COALESCE(o.total_minor, 0)
GROUP BY o.restaurant_id, o.status
ORDER BY till_sales DESC;

-- Q3 (XORD-074): dine-in orders the 4-hour clock completed with no payment.
-- Signature of the clock (`TableVisitService::expire`): the visit is CLOSED with no
-- `closed_by`, and its orders are COMPLETED with no `completed_by`. A person's close
-- (`finish`: the dashboard, a till settle or void) always fills both.
-- `staff_round` = the order has a round sent by a waiter or till (no diner session):
-- that is a real bill closed unpaid. Rows with staff_round = false are QR-only orders,
-- which the clock closing is the intended behaviour at a venue without a till.
-- Caveat: `closed_by` is also emptied if the closing user was later deleted
-- (nullOnDelete); such rows would be counted here too.
SELECT o.restaurant_id,
       EXISTS (SELECT 1 FROM order_rounds r
               WHERE r.order_id = o.id AND r.menu_session_id IS NULL) AS staff_round,
       COUNT(*)                          AS orders_closed_by_clock,
       SUM(o.total_minor)                AS total_minor,
       SUM(o.total)                      AS total_decimal,
       MIN(v.closed_at)                  AS first_closed,
       MAX(v.closed_at)                  AS last_closed
FROM orders o
JOIN table_visits v ON v.id = o.table_visit_id
WHERE v.status = 'CLOSED'
  AND v.closed_by IS NULL
  AND o.status = 'COMPLETED'
  AND o.completed_by IS NULL
  AND NOT EXISTS (SELECT 1 FROM order_payments p WHERE p.order_id = o.id)
GROUP BY o.restaurant_id, 2
ORDER BY orders_closed_by_clock DESC;

ROLLBACK;
