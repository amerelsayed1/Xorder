import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/l10n/app_strings.dart';

/// The texts rewritten to be read at a glance
/// (docs/qa/TEXT_REVIEW_2026-12-29.md): short, no dash joining two sentences,
/// and none of the warnings about money or lost data gone with the words.
void main() {
  const en = EnStrings();
  const ar = ArStrings();

  List<String> rewritten(AppStrings s) => [
    s.outOfStock('X'),
    s.chooseTableFirst,
    s.tableTaken('4'),
    s.sentOrderNeedsTable('4'),
    s.heldTicketsHelp,
    s.cartEmptyHelp,
    s.customerNeedsNameAndPhone,
    s.tablesOffline,
    s.eachTillAlone,
    s.voidLineConsequenceIrreversible,
    for (final label in ['4', null]) ...[
      s.billOutOfDate(label),
      s.billClosedElsewhere(label),
      s.tableChangedElsewhere(label),
      s.paymentCheckChanged(label),
      s.paymentBillOutOfDate(label),
    ],
    s.noTenderYet,
    s.paymentMayBeChargedBody('Card 50.00'),
    s.refundAboveLimit('500.00'),
    s.receiptQueuedToast,
    s.receiptNotPrintedToast,
    s.drawerOpenExplain,
    s.wrongPin,
    s.lockedAfterInactivity,
    s.openingFloatHelp,
    s.resumeShiftHelp('Mona'),
    s.closedWithVariance('5.00'),
    s.licenceGraceRemaining(3),
    s.terminalRejectedBody,
    s.backOfficeIsOnTheCloudHelp,
    s.backupSameDiskWarning,
    s.sendingSalesHelp,
    s.pinIsExactlyDigits(4),
    s.taxGroupsFallback,
    s.tenderOpensDrawerHint,
    s.purchaseNeedsASupplier,
    s.registerHelp,
  ];

  for (final (name, strings) in [('English', en), ('Arabic', ar)]) {
    test('$name: short, and no dash joins two sentences', () {
      for (final text in rewritten(strings)) {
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

  test('a changed bill names its table, or says "this order" without one', () {
    for (final text in [
      en.billOutOfDate,
      en.billClosedElsewhere,
      en.tableChangedElsewhere,
      en.paymentCheckChanged,
      en.paymentBillOutOfDate,
    ]) {
      expect(text('4'), contains('Table 4 '));
      expect(text(null), contains('This order '));
    }
    for (final text in [
      ar.billOutOfDate,
      ar.billClosedElsewhere,
      ar.tableChangedElsewhere,
      ar.paymentCheckChanged,
      ar.paymentBillOutOfDate,
    ]) {
      expect(text('4'), contains('الطاولة 4 '));
      expect(text(null), contains('هذا الطلب '));
    }
  });

  test('a refused payment or save does not blame another device', () {
    // One till alone can cause it: an order it moved on its own screen only.
    for (final label in ['4', null]) {
      for (final text in [en.paymentCheckChanged, en.tableChangedElsewhere]) {
        expect(text(label), isNot(contains('another')));
      }
      for (final text in [ar.paymentCheckChanged, ar.tableChangedElsewhere]) {
        expect(text(label), isNot(contains('جهاز')));
      }
    }
  });

  test('the warnings about money and lost data are still there', () {
    expect(en.paymentCheckChanged('4'), contains('Payment not recorded'));
    expect(ar.paymentCheckChanged('4'), contains('لم يُسجَّل الدفع'));
    expect(
      en.paymentMayBeChargedBody('Card 50.00'),
      allOf(
        contains('Card 50.00 may be charged'),
        contains('Write it down'),
        contains('before charging again'),
      ),
    );
    expect(
      ar.paymentMayBeChargedBody('50.00'),
      allOf(contains('50.00'), contains('اكتبه عندك'), contains('قبل التحصيل')),
    );
    expect(en.billOutOfDate('4'), contains('other changes are not'));
    expect(ar.billOutOfDate('4'), contains('لن تبقى'));
    expect(en.taxGroupsFallback, contains('zero-rated'));
    expect(ar.taxGroupsFallback, contains('نسبته صفر'));
    expect(en.backupSameDiskWarning, contains('they are lost'));
    expect(ar.backupSameDiskWarning, contains('ستضيع'));
    expect(en.terminalRejectedBody, contains('You can keep selling'));
  });

  test('days left on a licence are counted the way each language counts', () {
    expect(en.licenceGraceRemaining(1), contains('1 more day.'));
    expect(en.licenceGraceRemaining(3), contains('3 more days.'));
    expect(ar.licenceGraceRemaining(1), contains('يومًا واحدًا'));
    expect(ar.licenceGraceRemaining(2), contains('يومين'));
    expect(ar.licenceGraceRemaining(3), contains('3 أيام'));
    expect(ar.licenceGraceRemaining(12), contains('12 يومًا'));
  });
}
