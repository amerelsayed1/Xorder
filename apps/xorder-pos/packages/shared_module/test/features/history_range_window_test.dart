import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/features/history/presentation/history_widgets.dart';

/// XORD-039: History's windows are whole calendar dates on every day of the
/// year, including the two on which Egypt changes its clocks.
///
/// The window used to be computed with `Duration(days: n)`, which is n × 24
/// hours. On 29 Oct 2026 in Cairo (25 hours long) "Today" therefore ended at
/// 23:00 on the 29th, so the list filed nothing under the day and the export
/// was named `sales-2026-10-29-2026-10-28.xlsx` — which is how this was first
/// seen, as `excel_export_test` failing on that one date.
///
/// Dart reads the zone from the machine. On a machine whose zone has no
/// daylight saving (UTC, a CI runner) every day is 24 hours and the old code
/// passes too; run with `TZ=Africa/Cairo` to see it fail before the fix.
void main() {
  test('every range ends at the next midnight and starts whole dates back, '
      'on every day of 2026', () {
    for (var day = DateTime(2026); day.year == 2026;
        day = DateTime(day.year, day.month, day.day + 1)) {
      for (final (range, days) in [
        (HistoryRange.today, 1),
        (HistoryRange.week, 7),
        (HistoryRange.month, 30),
      ]) {
        // Late in the day, as a cashier would open the screen.
        final (from, to) = range.window(
          DateTime(day.year, day.month, day.day, 22, 30),
        );
        final reason = '${range.name} on $day';
        expect(to, DateTime(day.year, day.month, day.day + 1), reason: reason);
        expect(
          from,
          DateTime(day.year, day.month, day.day + 1 - days),
          reason: reason,
        );
      }
    }
  });

  test('the day the clocks go back is one whole date', () {
    final (from, to) = HistoryRange.today.window(DateTime(2026, 10, 29));
    expect((from.year, from.month, from.day), (2026, 10, 29));
    expect((to.year, to.month, to.day), (2026, 10, 30));
  });
}
