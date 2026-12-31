# Remove the dark-mode shortcut from the Settings menu — changelog
## 2026-12-27 — reversed by the owner (uncommitted, branch feat/floor-sections-timers)
- The Settings menu now reads: Sync now (cloud), Order history, Printer & cash drawer, divider, one theme line ("Switch to Light Mode" with a sun when dark, "Switch to Dark Mode" with a moon when light; Arabic "التبديل إلى الوضع الفاتح/الداكن"). It flips away from what is on screen and is saved with the terminal (`BrightnessController.toggle`).
- Language line: removed once the till is set up (the cloud till follows the dashboard's `default_language` after every sync, `followBusinessLanguage`); kept inside the wizard only, before any business is known.
- "Delete and set up again": offered only inside Admin Mode; no chord printed. The Ctrl/⌘+Shift+R chord works only with nobody signed in (start, lock, wizard, a till that cannot reach its database).
- Code: `packages/shared_module/lib/app/app.dart`. Tests: offline `test/features/settings_bar_test.dart` (29 passed, rewritten for the new menu, chord tests added).
- Not seen on a real till window; rendered offscreen in all four language and theme combinations.

## 2026-10-29 (unreleased, uncommitted, branch fix/settings-no-theme-toggle)
- Removed: the "Switch to dark / Switch to light" row and its moon/sun icon from the Settings dropdown.
- Unchanged: Settings › Appearance (light, dark, system), the welcome screen's own corner toggle, the language item and every other menu line; labels in `app_strings.dart`.
