/// A bill closed at 0.00 because everything on it was given away (XORD-107).
///
/// The money rule is the easy half — a bill of nothing is closed with no
/// tender. What the owner asked for on 2026-12-14 is the other half: a meal
/// that left the kitchen for nothing is the one sale with no money to explain
/// it, so it carries the explanation instead. Who allowed it (a supervisor's
/// PIN, always), why (a reason from the business's own list) and who ate it
/// (the member of staff, or a customer reachable by phone).
///
/// Rejected: a note in the order's free text. Nothing can count a note, and the
/// shift report's "Free bills" line is the reason anybody records this at all.
library;

import '../../core/money/money.dart';
import 'customer.dart';
import 'reason_code.dart';

/// Who received a free bill, as the database and the platform name it.
///
/// **These strings are data** — `pos_order_free_bills.recipient_kind`'s CHECK
/// and the platform's `free_bill.recipient.kind` both list exactly these two.
enum FreeBillRecipientKind {
  staff('staff'),
  customer('customer');

  const FreeBillRecipientKind(this.wire);

  final String wire;

  static FreeBillRecipientKind? fromWire(String value) {
    for (final kind in FreeBillRecipientKind.values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }
}

/// Who ate it.
///
/// Sealed rather than one class with optional fields, because the two are
/// asked for differently and must not blur: a staff meal names a person the
/// till already knows, a customer is a name and a number somebody typed.
sealed class FreeBillRecipient {
  const FreeBillRecipient();

  FreeBillRecipientKind get kind;

  /// What the receipt and history print.
  String get displayName;
}

/// A member of staff, picked from the till's own list.
class StaffRecipient extends FreeBillRecipient {
  const StaffRecipient({required this.staffId, required this.name});

  /// `pos_users.id` — on a cloud till the platform's own user id, which is
  /// what `free_bill.recipient.staff_user_id` carries.
  final int staffId;

  /// Snapshotted, so a later rename does not rewrite who ate last month's
  /// staff meal.
  final String name;

  @override
  FreeBillRecipientKind get kind => FreeBillRecipientKind.staff;

  @override
  String get displayName => name;
}

/// A customer, by name and phone — both required.
class CustomerRecipient extends FreeBillRecipient {
  const CustomerRecipient({required this.name, required this.phone});

  final String name;

  /// Normalised the way [PosCustomer.normalisePhone] does it, so a free bill
  /// can be found again by the same number the customer list finds them by.
  final String phone;

  @override
  FreeBillRecipientKind get kind => FreeBillRecipientKind.customer;

  @override
  String get displayName => '$name · $phone';
}

/// The reason code that means "a member of staff ate it".
///
/// Matched by code, never by name: a business renames "Staff meal" to
/// "وجبة الفريق" and must not, by doing so, start asking its cooks for a phone
/// number.
const staffMealReasonCode = 'staff_meal';

/// Whether [phone], as typed, is a number anybody could call back.
///
/// The till's own rule for a customer's phone — [PosCustomer.normalisePhone]
/// and at least one digit — and deliberately no stricter: an Egyptian mobile, a
/// landline and a tourist's +44 all reach here, and a pattern that refused one
/// of them would leave a comp that cannot be closed.
bool isUsablePhone(String phone) =>
    PosCustomer.normalisePhone(phone).replaceAll('+', '').isNotEmpty;

/// The free bill as recorded, on the ticket and then on the order.
class FreeBill {
  const FreeBill({
    required this.approvedByStaffId,
    required this.approvedByName,
    required this.reasonId,
    required this.reasonCode,
    required this.recipient,
    required this.value,
    this.reasonNameEn,
    this.reasonNameAr,
    this.note,
    this.settleRefusedAtVersion,
  });

  /// The supervisor whose PIN closed it.
  final int approvedByStaffId;
  final String approvedByName;

  /// `pos_reason_codes.id`, of scope [ReasonScope.freeBill].
  final int reasonId;

  /// The stable code, which is what the platform and every report group on.
  final String reasonCode;

  /// For display only; null when the row was read without its reason.
  final String? reasonNameEn;
  final String? reasonNameAr;

  /// What the supervisor typed beside the reason. Null rather than empty.
  final String? note;

  final FreeBillRecipient recipient;

  /// What was given away: the bill **before** its discounts, service and tax
  /// included — what the customer would have paid. Never zero on a real free
  /// bill, and the number the shift report adds up.
  final Money value;

  /// Cloud tills only: the table check version the platform refused to
  /// settle this free bill at, so the drain asks for the settle again before
  /// it sends the order. Null on a counter sale and on a table the platform
  /// settled.
  ///
  /// Written with the sale, in the sale's own transaction, rather than only
  /// by a second write afterwards: a till that died between the two would
  /// leave a table bill that looked settled, and the drain would send it as
  /// an order the platform books while the table stays open there.
  final int? settleRefusedAtVersion;

  /// This free bill, marked as refused by the platform at [version].
  FreeBill refusedAt(int version) => FreeBill(
    approvedByStaffId: approvedByStaffId,
    approvedByName: approvedByName,
    reasonId: reasonId,
    reasonCode: reasonCode,
    recipient: recipient,
    value: value,
    reasonNameEn: reasonNameEn,
    reasonNameAr: reasonNameAr,
    note: note,
    settleRefusedAtVersion: version,
  );

  bool get isStaffMeal => recipient is StaffRecipient;

  String reasonName(String locale) {
    final ar = reasonNameAr;
    if (locale.startsWith('ar') && ar != null && ar.isNotEmpty) return ar;
    return reasonNameEn ?? reasonCode;
  }
}

/// What the payment screen gathered, before the engine has checked it.
///
/// Every field nullable on purpose: "the cashier did not pick a recipient" is
/// a refusal the engine names ([FreeBillIncomplete]), not a type error the
/// screen has to prevent.
class FreeBillRequest {
  const FreeBillRequest({this.reason, this.note, this.recipient});

  final ReasonCode? reason;
  final String? note;
  final FreeBillRecipient? recipient;
}
