# Changelog: pos-reconnect-sync

## 2026-12-28 (on top of `e8df7abc`; committed 2026-12-29, not released)
- Every pass sets the next timer; a sale made offline no longer waits up to four hours.
- Checks after 15, 30, then every 60 s while the platform cannot be reached.
- A full batch of 25 is followed by the next after 20 s.
- Refused records keep their 30 minutes on timed passes; 429 ends a pass and blames no record.
- Review findings fixed (see TECHNICAL.md).
