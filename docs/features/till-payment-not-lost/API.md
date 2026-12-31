# API
No change. The till relies on `POST /api/pos/tables/{table}/settle` answering a known `client_transaction_id` with 200 and the stored `data.payments`, before it looks at `check_version` or the new payments. Held in place by `PosTableChecksTest::test_a_settle_retried_with_another_tender_answers_the_payment_it_holds`.
