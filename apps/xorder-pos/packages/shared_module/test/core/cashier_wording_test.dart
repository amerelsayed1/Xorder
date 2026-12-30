import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/l10n/app_strings.dart';

/// The rest of the cashier's texts (docs/qa/TEXT_REVIEW_2026-12-29.md): short,
/// no dash joining two sentences, one name for one thing, and every warning
/// about money, lost data and security still said.
void main() {
  const en = EnStrings();
  const ar = ArStrings();

  List<String> cashier(AppStrings s) => [
    s.wrongUsernameOrPin,
    s.wrongUsernameOrPassword,
    for (final n in [1, 2, 3, 11]) s.wrongPinAttemptsLeft(n),
    s.passwordAccountNotOnTill,
    s.passwordTryAgainLater,
    s.approvalPin,
    s.approvalRecorded('Mona', 'Ali'),
    s.reasonRequiredHelp,
    s.notPermittedBody('X'),
    s.cancelLineNothingMade,
    s.voidLineConsequenceKitchen,
    s.voidOrderConsequenceKitchen,
    s.clearTicketNothingSent,
    s.clearTicketTitle,
    s.voidLosesPayment('Card 50.00'),
    s.voidOrderConsequenceBill('50.00'),
    s.voidOrderConsequenceRecorded,
    s.voidCouldNotBeRecorded,
    s.ticketVoided,
    s.voidTicket,
    s.heldTickets,
    s.ticketParked,
    s.noHeldTickets,
    s.addToTicket,
    s.openItemAdd,
    s.backToTicket,
    s.ticketStillOpen,
    s.priceOverrideNothingSelected,
    s.priceOverrideAboveLimit('5.00', '2.00'),
    s.orderHistoryAttributionCaveat('1/1/2026'),
    s.returnDetailAmountOnly,
    s.voidedSummaryTotalNote,
    s.refundCouldNotBeIssued,
    s.receiptReprintMark,
    s.reprintCouldNotBeRecorded,
    s.receiptReprintExplain,
    s.receiptQueuedOffline,
    s.receiptSynced,
    s.receiptNoPrinterToast,
    s.receiptPreviewNote,
    s.nothingPrinted,
    s.hardwareHelp,
    s.cashCouldNotBeRecorded,
    s.dayStillOpenFrom('1/1'),
    s.dayClosedTodayNotice('1/1'),
    s.dayCouldNotBeClosed,
    for (final n in [1, 2, 3, 11]) ...[
      s.dayBlockerParkedTickets(n),
      s.tablesConflicts(n),
      s.closeShiftOpenTickets(n, '50.00'),
      s.paidOfTotal('5.00', '9.00', n),
    ],
    s.backupDayCloseFailed,
    s.tableNotMovedOffline('4'),
    s.tableNotMoved('4'),
    s.tableMoveUnknown('4', '5'),
    s.billUpdatedElsewhere('4', '+1 Latte'),
    s.billUpdatedElsewhere(null, '+1 Latte'),
    s.tendersHeading,
    s.nonCashAboveDue('5.00'),
    s.closeWithNothingDue,
    s.freeBillIntro('50.00'),
    s.freeBillNoStaff,
    s.freeBillNoReasons,
    s.freeBillNotApproved,
    s.discountGrewNote('5.00', '6.00'),
    s.discountGrewAboveApprover,
    s.paymentNotSavedBody,
    s.tableAlreadyPaidBody('Cash 50.00'),
    s.tableAlreadyPaidChanged('Cash 50.00'),
    s.customerCreateNotAllowed,
    s.expectedInDrawerHelp('9.00', '5.00', '4.00'),
    s.shiftStillOpenTitle('S-1'),
    s.moneySettingsWaiting,
    s.terminalRejectedTitle,
    s.terminalRejectedQueued,
    s.licenceExpiredNewShiftBlocked,
    s.licenceSuspended(null),
    s.licenceUnconfirmed('1/1'),
    s.licenceNotIssued,
    s.heldSyncTitle,
    s.heldSyncBlurb,
    s.heldSyncReleased,
    s.quarantineRefundHasNoLines,
    s.quarantineFreeBillSettleHeld,
    s.quarantineFreeBillCheckChanged,
    s.syncOfflineQueued(3),
    s.syncSyncedQueued(0),
    s.syncSettingsNotApplied(1),
    s.syncHeldQueued(2, 1),
    s.parkKey,
    s.lineCount(1),
    s.alreadySent(3),
    s.destructiveKeyHint,
    s.reasonOptionalHelp,
    s.shortcutStrip,
    s.waiterDevicesIntro,
    s.waiterSignInHelp,
    s.waiterCertificateHelp,
  ];

  for (final (name, strings) in [('English', en), ('Arabic', ar)]) {
    test('$name: short, and no dash joins two sentences', () {
      for (final text in cashier(strings)) {
        expect(text, isNot(contains('—')));
        expect(text, isNot(contains('null')));
        expect(
          text.split(RegExp(r'\s+')).length,
          lessThanOrEqualTo(30),
          reason: text,
        );
      }
    });
  }

  test('one name for one thing', () {
    for (final text in cashier(en)) {
      expect(
        text.toLowerCase(),
        isNot(
          matches(
            RegExp(r'\b(tickets?|tenders?|terminal|platform|queued?|park)\b'),
          ),
        ),
        reason: text,
      );
    }
    for (final text in cashier(ar)) {
      expect(text, isNot(matches(RegExp('رمز|الكود|المنصة'))), reason: text);
    }
  });

  test('the warnings about money are still there', () {
    expect(
      en.voidLosesPayment('Card 50.00'),
      allOf(contains('Card 50.00'), contains('Voiding does not return it')),
    );
    expect(ar.voidLosesPayment('50.00'), contains('الإلغاء لا يعيدها'));
    expect(en.paymentNotSavedBody, contains('may already be charged'));
    expect(ar.paymentNotSavedBody, contains('ربما خُصمت'));
    expect(en.tableAlreadyPaidBody('Cash 5.00'), contains('give it back'));
    expect(ar.tableAlreadyPaidBody('5.00'), contains('فأعدها للضيف'));
    expect(
      en.tableAlreadyPaidChanged('Cash 5.00'),
      contains('Do not collect more'),
    );
    expect(ar.tableAlreadyPaidChanged('5.00'), contains('لا تحصّل'));
    expect(en.refundCouldNotBeIssued, contains('No money was returned'));
    expect(ar.refundCouldNotBeIssued, contains('لم يخرج أي مبلغ'));
    expect(en.dayClosedTodayNotice('1/1'), contains('not counted in any day'));
    expect(ar.dayClosedTodayNotice('1/1'), contains('لا تُحسب ضمن أي يوم'));
  });

  test('the warnings about unsent work and strange devices are too', () {
    expect(en.tableMoveUnknown('4', '5'), contains('may or may not'));
    expect(ar.tableMoveUnknown('4', '5'), contains('ربما'));
    expect(en.heldSyncBlurb, contains('never deleted'));
    expect(ar.heldSyncBlurb, contains('لا تُحذف'));
    expect(en.waiterSignInHelp, contains('do not recognise'));
    expect(ar.waiterSignInHelp, contains('لا تعرفه'));
    expect(en.waiterCertificateHelp, contains('Confirm it only if both match'));
    expect(ar.waiterCertificateHelp, contains('فقط إذا تطابقت'));
    // The start screen puts the number in itself.
    expect(en.terminalRejectedQueued, contains('{count}'));
    expect(ar.terminalRejectedQueued, contains('{count}'));
  });

  test('Arabic counts read the way Arabic counts', () {
    expect(ar.wrongPinAttemptsLeft(1), contains('محاولة واحدة'));
    expect(ar.wrongPinAttemptsLeft(2), contains('محاولتان'));
    expect(ar.wrongPinAttemptsLeft(3), contains('3 محاولات'));
    expect(ar.paidOfTotal('5', '9', 1), contains('دفعة واحدة'));
    expect(ar.paidOfTotal('5', '9', 2), contains('دفعتان'));
    expect(ar.paidOfTotal('5', '9', 3), contains('3 دفعات'));
    expect(ar.lineCount(1), 'صنف واحد');
    expect(ar.lineCount(3), '3 أصناف');
    expect(en.lineCount(1), '1 item');
    expect(ar.closeShiftOpenTickets(2, '50.00'), contains('طلبان'));
    expect(ar.dayBlockerParkedTickets(11), contains('11 طلبًا'));
  });
}
