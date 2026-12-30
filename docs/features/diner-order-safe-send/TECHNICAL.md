# Technical
- `PublicOrderController::store` looks the key up right after the restaurant is found (`answerRepeat`). Two requests at the same moment both pass that look; the unique index lets one in, the other rolls back whole and is answered with the winner's order. Any other unique violation is still an error.
- `payloadHash` covers what is ordered and where it goes, not names, shown prices or language.
- No second alert to the restaurant, no new round, no change of the table's check version on a repeat.
- `apps/menu/src/composables/useOrderSubmission.js` holds the key and the states `sending`, `placed`, `refused`, `already`, `unknown`; `App.vue` empties the basket and counts the order on `placed`; `OrderSuccessModal.vue` shows the state.
- Rollout: API and menu ship together in one deploy; the migration runs before the new code takes orders. Tills are not involved.
- Rollback: the older menu and API ignore the columns.
