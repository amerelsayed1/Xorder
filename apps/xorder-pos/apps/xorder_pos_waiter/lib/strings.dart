import 'package:flutter/widgets.dart';
import 'package:xorder_waiter_link/xorder_waiter_link.dart';

import 'mode.dart';

/// Everything the waiter reads, in English and Arabic (waiter-app, WA1).
/// The till's refusals arrive as codes and are worded here, so a handheld set
/// to Arabic never shows the till's English. A few strings name where the
/// handheld signs in — "the till" or "xorder.io" — so they take the [mode].
sealed class WaiterStrings {
  const WaiterStrings(this.mode);

  static WaiterStrings of(BuildContext context) {
    final mode = WaiterModeScope.of(context);
    return Localizations.localeOf(context).languageCode == 'ar' ? ArWaiterStrings(mode) : EnWaiterStrings(mode);
  }

  final WaiterMode mode;
  bool get cloud => mode == WaiterMode.cloud;

  bool get arabic;

  /// Between a line's modifiers: the comma of the language on screen.
  String get listSeparator => arabic ? '، ' : ', ';
  String get appTitle;

  // Sign in
  String get signInTitle;
  String get signInIntro;
  String get targetLabel;
  String get targetHint;
  String get usernameLabel;
  String get usernameHint;
  String get pinLabel;
  String get pinHint;
  String get signInAction;
  String get signOutAction;
  String signedInTo(String server);
  String get forgetAction;
  String forgetConfirm(String server);
  String get fillEverything;

  // The till's certificate (WA4)
  String get certificateTitle;
  String get certificateCompare;
  String certificateExpires(String date);
  String get certificateMatch;
  String get certificateChanged;
  String get certificateUntrustedCloud;

  // The shift clock
  String get shiftStartTitle;
  String get shiftStartIntro;
  String get shiftStartAction;
  String get shiftFinishAction;
  String get shiftFinishTitle;
  String shiftFinishConfirm(String since, String length);
  String shiftSince(String time);
  String shiftFinished(String length);
  String get shiftRequired;
  String get noOpenShift;

  /// "2h 05m" — hours and minutes, in mono on screen.
  String duration(Duration d);

  // Floor
  String get floorTitle;
  String get tableFree;
  String get tableOpen;
  String get tableBillAsked;
  String items(int n);
  String guests(int n);

  /// How many a free table seats: not guests, nobody is there.
  String seats(int n);

  // A diner round flagged "needs a check" (POS-BE-038)
  String get roundsToCheckTitle;
  String roundToCheck(int round);
  String roundCheckReason(String code);
  String get markRoundChecked;
  String get tableNeedsCheck;
  String get noTables;
  String floorSummary({required int open, required int paying, required int free});
  String get noArea;

  // Check
  String get menu;
  String get check;
  String get allItems;
  String get emptyCheck;
  String get sendRound;
  String get sending;
  String sent(int round);
  String get notSentYet;
  String get voided;
  String get subtotal;
  String get service;
  String get tax;
  String get discount;
  String get total;
  String get addToCheck;
  String get quantity;
  String get note;
  String get noteHint;
  String get removeLine;
  String get guestsLabel;
  String get unavailable;
  String get required;
  String chooseUpTo(int n);
  String get roundSent;
  String get checkChangedElsewhere;

  /// Taps that were waiting their turn when the add before them failed
  /// (XORD-112): said, so nobody assumes they reached the check.
  String itemsNotAdded(int n);

  /// A saved change that did not reach the check (XORD-161).
  String get notSaved;
  String get maybeNotSaved;
  String get checkBeforeRedo;
  String get noteRemoved;
  String get understood;
  String get savingChange;
  String get savingThenClose;
  String get notSentHeader;
  String notSentCount(int n);
  String sendRoundCount(int n);
  String checkTab(int n);
  String get openMenu;
  String get searchMenu;
  String get noMatches;
  String get estimate;
  String get retry;
  String get cancel;
  String get save;
  String get refresh;

  /// The till's answer, worded for the waiter.
  String failure(WaiterLinkFailure failure) => switch (failure.code) {
    WaiterError.unpaired => unpaired,
    WaiterError.revoked => revoked,
    WaiterError.signInRequired => signInAgain,
    WaiterError.wrongPin => wrongPin,
    WaiterError.tooManyAttempts => tooMany,
    // The platform's: this phone's branch was closed (XORD-203).
    WaiterError.notPermitted when failure.detail == 'branch_not_set' => branchNotSet,
    WaiterError.notPermitted => notPermitted,
    WaiterError.checkChanged => checkChangedElsewhere,
    WaiterError.refused => refusal(failure.detail),
    WaiterError.versionMismatch => versionMismatch,
    WaiterError.certificateChanged => certificateChanged,
    WaiterError.certificateUntrusted => certificateUntrustedCloud,
    WaiterError.shiftRequired => shiftRequired,
    WaiterError.noOpenShift => noOpenShift,
    'UNREACHABLE' => unreachable,
    _ => tillProblem,
  };

  String refusal(String? reason) => switch (reason) {
    // The till's codes, then the platform's for the same refusals.
    'out_of_stock' || 'unavailable' || 'unknown_product' => outOfStock,
    'options_required' || 'required_option' || 'invalid_options' => optionsRequired,
    'too_many_options' => tooManyOptions,
    'line_sent' => lineSent,
    'nothing_to_send' => nothingToSend,
    'payment_started' => paymentStarted,
    _ => refusedGeneric,
  };

  String get unpaired;
  String get revoked;
  String get signInAgain;
  String get wrongPin;
  String get tooMany;
  String get notPermitted;
  String get branchNotSet;
  String get versionMismatch;
  String get unreachable;
  String get tillProblem;
  String get outOfStock;
  String get optionsRequired;
  String get tooManyOptions;
  String get lineSent;
  String get nothingToSend;
  String get paymentStarted;
  String get refusedGeneric;
}

class EnWaiterStrings extends WaiterStrings {
  const EnWaiterStrings(super.mode);

  @override
  bool get arabic => false;
  @override
  String get appTitle => cloud ? 'XOrder Waiter Cloud' : 'XOrder Waiter Offline';
  @override
  @override
  String get signInTitle => 'Sign in';
  @override
  String get signInIntro => cloud
      ? 'Your restaurant\'s name on xorder.io, then your name and PIN as set in the dashboard.'
      : 'The till\'s address, shown under Settings › Waiter devices on the main till, then your name and PIN.';
  @override
  String get targetLabel => cloud ? 'Restaurant' : 'Till address';
  @override
  String get targetHint => cloud ? 'demo' : '192.168.1.20';
  @override
  String get usernameLabel => 'Your name';
  @override
  String get usernameHint => cloud ? 'As in the dashboard' : 'As on the till';
  @override
  String get pinLabel => 'PIN';
  @override
  String get pinHint => '4 digits or more';
  @override
  String get signInAction => 'Sign in';
  @override
  String get signOutAction => 'Sign out';
  @override
  String signedInTo(String server) => cloud ? '$server · xorder.io' : server;
  @override
  String get forgetAction => cloud ? 'Forget this restaurant' : 'Forget this till';
  @override
  String forgetConfirm(String server) => 'Forget $server on this phone? You will enter it again to sign in.';
  @override
  String get fillEverything => 'Enter all three fields.';
  @override
  String get certificateTitle => 'Is this the till?';
  @override
  String get certificateCompare =>
      'The till shows its certificate fingerprint under Settings › Waiter devices. '
      'Confirm only if it matches this one exactly.';
  @override
  String certificateExpires(String date) => 'Valid until $date';
  @override
  String get certificateMatch => 'They match';
  @override
  String get certificateChanged =>
      'The till answered with a different certificate than the one confirmed on this phone. '
      'If the till was set up again, forget it and sign in afresh; otherwise do not continue.';
  @override
  String get certificateUntrustedCloud => 'The secure connection to xorder.io could not be verified.';
  @override
  String get shiftStartTitle => 'Start your shift';
  @override
  String get shiftStartIntro => 'Start your shift to open tables.';
  @override
  String get shiftStartAction => 'Start shift';
  @override
  String get shiftFinishAction => 'Finish shift';
  @override
  String get shiftFinishTitle => 'Finish your shift?';
  @override
  String shiftFinishConfirm(String since, String length) => 'On shift since $since ($length). The finish time is recorded now.';
  @override
  String shiftSince(String time) => 'On shift since $time';
  @override
  String shiftFinished(String length) => 'Shift finished: $length.';
  @override
  String get shiftRequired => 'Start your shift to work tables.';
  @override
  String get noOpenShift => 'Your shift was already finished.';
  @override
  String duration(Duration d) => '${d.inHours}h ${(d.inMinutes % 60).toString().padLeft(2, '0')}m';
  @override
  String get floorTitle => 'Tables';
  @override
  String get tableFree => 'Free';
  @override
  String get tableOpen => 'Open';
  @override
  String get tableBillAsked => 'Paying';
  @override
  String items(int n) => n == 1 ? '1 item' : '$n items';
  @override
  String get roundsToCheckTitle => 'Needs a check';
  @override
  String roundToCheck(int round) => 'Round $round';
  @override
  String roundCheckReason(String code) => switch (code) {
    'off_site' => 'Ordered from outside the restaurant area',
    'off_network' => 'Not on the restaurant Wi-Fi',
    'new_customer' => 'First visit with this phone number',
    'no_phone' => 'No phone number given',
    _ => 'Something about this order looks unusual',
  };
  @override
  String get markRoundChecked => 'Checked';
  @override
  String get tableNeedsCheck => 'Check';
  @override
  String guests(int n) => n == 1 ? '1 guest' : '$n guests';
  @override
  String seats(int n) => n == 1 ? '1 seat' : '$n seats';
  @override
  String get noTables =>
      cloud ? 'No tables yet. Add them in the dashboard.' : 'The till has no tables. Add them in the back office.';
  @override
  String floorSummary({required int open, required int paying, required int free}) =>
      '$open open · $paying paying · $free free';
  @override
  String get noArea => 'No area';
  @override
  String get menu => 'Menu';
  @override
  String get check => 'Check';
  @override
  String get allItems => 'All';
  @override
  String get emptyCheck => 'Nothing on this table yet. Tap an item to add it.';
  @override
  String get sendRound => 'Send to kitchen';
  @override
  String get sending => 'Sending…';
  @override
  String sent(int round) => 'Round $round';
  @override
  String get notSentYet => 'Not sent';
  @override
  String get voided => 'Voided';
  @override
  String get subtotal => 'Subtotal';
  @override
  String get service => 'Service';
  @override
  String get tax => 'Tax';
  @override
  String get discount => 'Discount';
  @override
  String get total => 'Total';
  @override
  String get addToCheck => 'Add';
  @override
  String get quantity => 'Quantity';
  @override
  String get note => 'Note';
  @override
  String get noteHint => 'No onions, well done…';
  @override
  String get removeLine => 'Remove';
  @override
  String get guestsLabel => 'Guests';
  @override
  String get unavailable => 'Unavailable';
  @override
  String get required => 'Required';
  @override
  String chooseUpTo(int n) => 'Choose up to $n';
  @override
  String get roundSent => 'Sent to the kitchen.';
  @override
  String get checkChangedElsewhere => 'Table changed on another device. Check the bill, then redo your last change.';
  @override
  String itemsNotAdded(int n) =>
      n == 1 ? '1 item you tapped was not added.' : '$n items you tapped were not added.';
  @override
  String get notSaved => 'Not saved';
  @override
  String get maybeNotSaved => 'Maybe not saved';
  @override
  String get checkBeforeRedo => 'Refresh the check and look before you do it again.';
  @override
  String get noteRemoved => 'Note removed';
  @override
  String get understood => 'OK';
  @override
  String get savingChange => 'Saving…';
  @override
  String get savingThenClose => 'Saving, then closing the table.';
  @override
  String get notSentHeader => 'Not sent yet';
  @override
  String notSentCount(int n) => n == 1 ? '1 line not sent' : '$n lines not sent';
  @override
  String sendRoundCount(int n) => 'Send to kitchen ($n)';
  @override
  String checkTab(int n) => 'Check ($n)';
  @override
  String get openMenu => 'Open the menu';
  @override
  String get searchMenu => 'Search the menu';
  @override
  String get noMatches => 'Nothing matches.';
  @override
  String get estimate => '≈';
  @override
  String get retry => 'Try again';
  @override
  String get cancel => 'Cancel';
  @override
  String get save => 'Save';
  @override
  String get refresh => 'Refresh';
  @override
  String get unpaired => 'Please sign in again.';
  @override
  String get revoked => cloud
      ? 'This phone was removed in the dashboard. Sign in again to register it.'
      : 'This phone was removed on the till. Sign in again to register it.';
  @override
  String get signInAgain => 'Please sign in again.';
  @override
  String get wrongPin => 'Wrong name or PIN.';
  @override
  String get tooMany => 'Too many tries. Wait a minute and try again.';
  @override
  String get notPermitted => 'Ask a manager to do this.';
  @override
  String get branchNotSet => 'This phone has no open branch. Ask your manager to choose one for it.';
  @override
  String get versionMismatch => cloud
      ? 'This app is out of date. Update it.'
      : 'This app and the till are different versions. Update the older one.';
  @override
  String get unreachable => cloud
      ? 'Cannot reach xorder.io. Check the internet connection.'
      : 'Cannot reach the till. Check the Wi-Fi and that the till is on.';
  @override
  String get tillProblem => 'That didn\'t work. Try again.';
  @override
  String get outOfStock => 'That item is not available.';
  @override
  String get optionsRequired => 'Choose the required options first.';
  @override
  String get tooManyOptions => 'Too many options chosen.';
  @override
  String get lineSent => 'That line was already sent. Ask the cashier to void it.';
  @override
  String get nothingToSend => 'Nothing new to send.';
  @override
  String get paymentStarted => 'The cashier is taking payment for this table.';
  @override
  String get refusedGeneric => cloud ? 'xorder.io refused that change.' : 'The till refused that change.';
}

class ArWaiterStrings extends WaiterStrings {
  const ArWaiterStrings(super.mode);

  /// Arabic counts one, two, three to ten and eleven up each their own way.
  static String _count(int n, {required String one, required String two, required String few, required String many}) =>
      switch (n) {
        1 => one,
        2 => two,
        _ => n % 100 >= 3 && n % 100 <= 10 ? few : many,
      };

  @override
  bool get arabic => true;
  @override
  String get appTitle => cloud ? 'XOrder ويتر كلاود' : 'XOrder ويتر أوفلاين';
  @override
  @override
  String get signInTitle => 'تسجيل الدخول';
  @override
  String get signInIntro => cloud
      ? 'اسم مطعمك على xorder.io، ثم اسمك ورقمك السري كما هما في لوحة التحكم.'
      : 'عنوان جهاز الكاشير، الظاهر تحت الإعدادات › أجهزة الويتر على الجهاز الرئيسي، ثم اسمك ورقمك السري.';
  @override
  String get targetLabel => cloud ? 'المطعم' : 'عنوان الجهاز';
  @override
  String get targetHint => cloud ? 'demo' : '192.168.1.20';
  @override
  String get usernameLabel => 'اسمك';
  @override
  String get usernameHint => cloud ? 'كما هو في لوحة التحكم' : 'كما هو على الجهاز';
  @override
  String get pinLabel => 'الرقم السري';
  @override
  String get pinHint => '4 أرقام أو أكثر';
  @override
  String get signInAction => 'دخول';
  @override
  String get signOutAction => 'تسجيل الخروج';
  @override
  String signedInTo(String server) => cloud ? '$server · xorder.io' : server;
  @override
  String get forgetAction => cloud ? 'نسيان هذا المطعم' : 'نسيان هذا الجهاز';
  @override
  String forgetConfirm(String server) => 'نسيان $server على هذا الهاتف؟ ستدخله من جديد عند تسجيل الدخول.';
  @override
  String get fillEverything => 'أدخل الحقول الثلاثة.';
  @override
  String get certificateTitle => 'هل هذا هو جهاز الكاشير؟';
  @override
  String get certificateCompare =>
      'يعرض جهاز الكاشير بصمة شهادته تحت الإعدادات › أجهزة الويتر. '
      'أكّد فقط إذا تطابقت مع هذه تمامًا.';
  @override
  String certificateExpires(String date) => 'صالحة حتى $date';
  @override
  String get certificateMatch => 'متطابقتان';
  @override
  String get certificateChanged =>
      'أجاب جهاز الكاشير بشهادة مختلفة عن المؤكدة على هذا الهاتف. '
      'إن أُعيد إعداد الجهاز، انسَه وسجّل الدخول من جديد؛ وإلا فلا تكمل.';
  @override
  String get certificateUntrustedCloud => 'تعذّر التحقق من الاتصال الآمن بـ xorder.io.';
  @override
  String get shiftStartTitle => 'ابدأ ورديتك';
  @override
  String get shiftStartIntro => 'ابدأ ورديتك لفتح الطاولات.';
  @override
  String get shiftStartAction => 'بدء الوردية';
  @override
  String get shiftFinishAction => 'إنهاء الوردية';
  @override
  String get shiftFinishTitle => 'إنهاء ورديتك؟';
  @override
  String shiftFinishConfirm(String since, String length) => 'في الوردية منذ $since ($length). سيُسجَّل وقت الإنهاء الآن.';
  @override
  String shiftSince(String time) => 'في الوردية منذ $time';
  @override
  String shiftFinished(String length) => 'انتهت الوردية: $length.';
  @override
  String get shiftRequired => 'ابدأ ورديتك للعمل على الطاولات.';
  @override
  String get noOpenShift => 'ورديتك منتهية بالفعل.';
  @override
  String duration(Duration d) => '${d.inHours}س ${(d.inMinutes % 60).toString().padLeft(2, '0')}د';
  @override
  String get floorTitle => 'الطاولات';
  @override
  String get tableFree => 'متاحة';
  @override
  String get tableOpen => 'مفتوحة';
  @override
  String get tableBillAsked => 'جارٍ الدفع';
  @override
  String items(int n) => _count(n, one: 'صنف واحد', two: 'صنفان', few: '$n أصناف', many: '$n صنفًا');
  @override
  String get roundsToCheckTitle => 'يحتاج إلى تحقق';
  @override
  String roundToCheck(int round) => 'الجولة $round';
  @override
  String roundCheckReason(String code) => switch (code) {
    'off_site' => 'طُلب من خارج نطاق المطعم',
    'off_network' => 'ليس على شبكة Wi-Fi المطعم',
    'new_customer' => 'أول زيارة بهذا الرقم',
    'no_phone' => 'لم يُكتب رقم هاتف',
    _ => 'في هذا الطلب شيء غير معتاد',
  };
  @override
  String get markRoundChecked => 'تم التحقق';
  @override
  String get tableNeedsCheck => 'تحقق';
  @override
  String guests(int n) => _count(n, one: 'ضيف واحد', two: 'ضيفان', few: '$n ضيوف', many: '$n ضيفًا');
  @override
  String seats(int n) => _count(n, one: 'مقعد واحد', two: 'مقعدان', few: '$n مقاعد', many: '$n مقعدًا');
  @override
  String get noTables =>
      cloud ? 'لا توجد طاولات بعد. أضفها من لوحة التحكم.' : 'لا توجد طاولات على الجهاز. أضفها من الإدارة.';
  @override
  String floorSummary({required int open, required int paying, required int free}) =>
      '$open مفتوحة · $paying تدفع · $free متاحة';
  @override
  String get noArea => 'بدون منطقة';
  @override
  String get menu => 'المنيو';
  @override
  String get check => 'الحساب';
  @override
  String get allItems => 'الكل';
  @override
  String get emptyCheck => 'لا شيء على هذه الطاولة بعد. اضغط على صنف لإضافته.';
  @override
  String get sendRound => 'إرسال للمطبخ';
  @override
  String get sending => 'جارٍ الإرسال…';
  @override
  String sent(int round) => 'الجولة $round';
  @override
  String get notSentYet => 'لم يُرسل';
  @override
  String get voided => 'ملغى';
  @override
  String get subtotal => 'المجموع الفرعي';
  @override
  String get service => 'الخدمة';
  @override
  String get tax => 'الضريبة';
  @override
  String get discount => 'الخصم';
  @override
  String get total => 'الإجمالي';
  @override
  String get addToCheck => 'إضافة';
  @override
  String get quantity => 'الكمية';
  @override
  String get note => 'ملاحظة';
  @override
  String get noteHint => 'بدون بصل، مستوية جيدًا…';
  @override
  String get removeLine => 'حذف';
  @override
  String get guestsLabel => 'الضيوف';
  @override
  String get unavailable => 'غير متاح';
  @override
  String get required => 'إجباري';
  @override
  String chooseUpTo(int n) => 'اختر حتى $n';
  @override
  String get roundSent => 'أُرسل للمطبخ.';
  @override
  String get checkChangedElsewhere => 'تغيّرت الطاولة من جهاز آخر. راجع الحساب ثم أعد آخر تعديل.';
  @override
  String itemsNotAdded(int n) =>
      _count(n, one: 'صنف واحد ضغطته لم يُضَف.', two: 'صنفان ضغطتهما لم يُضافا.', few: '$n أصناف ضغطتها لم تُضَف.', many: '$n صنفًا ضغطته لم يُضَف.');
  @override
  String get notSaved => 'لم يُحفظ';
  @override
  String get maybeNotSaved => 'ربما لم يُحفظ';
  @override
  String get checkBeforeRedo => 'حدّث الحساب وراجعه قبل أن تعيد التعديل.';
  @override
  String get noteRemoved => 'حذف الملاحظة';
  @override
  String get understood => 'حسنًا';
  @override
  String get savingChange => 'جارٍ الحفظ…';
  @override
  String get savingThenClose => 'جارٍ الحفظ ثم إغلاق الطاولة.';
  @override
  String get notSentHeader => 'بانتظار الإرسال';
  @override
  String notSentCount(int n) => _count(n,
      one: 'صنف واحد لم يُرسل', two: 'صنفان لم يُرسلا', few: '$n أصناف لم تُرسل', many: '$n صنفًا لم يُرسل');
  @override
  String sendRoundCount(int n) => 'إرسال للمطبخ ($n)';
  @override
  String checkTab(int n) => 'الحساب ($n)';
  @override
  String get openMenu => 'افتح المنيو';
  @override
  String get searchMenu => 'ابحث في المنيو';
  @override
  String get noMatches => 'لا نتائج.';
  @override
  String get estimate => '≈';
  @override
  String get retry => 'حاول مرة أخرى';
  @override
  String get cancel => 'إلغاء';
  @override
  String get save => 'حفظ';
  @override
  String get refresh => 'تحديث';
  @override
  String get unpaired => 'سجّل الدخول من جديد من فضلك.';
  @override
  String get revoked => cloud
      ? 'أُزيل هذا الهاتف من لوحة التحكم. سجّل الدخول من جديد لتسجيله.'
      : 'أُزيل هذا الهاتف من جهاز الكاشير. سجّل الدخول من جديد لتسجيله.';
  @override
  String get signInAgain => 'سجّل الدخول من جديد من فضلك.';
  @override
  String get wrongPin => 'الاسم أو الرقم السري خطأ.';
  @override
  String get tooMany => 'محاولات كثيرة. انتظر دقيقة وحاول مرة أخرى.';
  @override
  String get notPermitted => 'اطلب من المدير تنفيذ ذلك.';
  @override
  String get branchNotSet => 'لا يوجد فرع مفتوح لهذا الهاتف. اطلب من المدير اختيار فرع له.';
  @override
  String get versionMismatch => cloud
      ? 'هذا التطبيق قديم. حدّثه.'
      : 'هذا التطبيق وجهاز الكاشير بإصدارين مختلفين. حدّث الأقدم.';
  @override
  String get unreachable => cloud
      ? 'تعذّر الوصول إلى xorder.io. تأكد من اتصال الإنترنت.'
      : 'تعذّر الوصول لجهاز الكاشير. تأكد من الواي فاي ومن تشغيل الجهاز.';
  @override
  String get tillProblem => 'لم ينجح ذلك. حاول مرة أخرى.';
  @override
  String get outOfStock => 'هذا الصنف غير متاح.';
  @override
  String get optionsRequired => 'اختر الخيارات الإجبارية أولًا.';
  @override
  String get tooManyOptions => 'خيارات أكثر من المسموح.';
  @override
  String get lineSent => 'هذا الصنف أُرسل بالفعل. اطلب من الكاشير إلغاءه.';
  @override
  String get nothingToSend => 'لا يوجد جديد للإرسال.';
  @override
  String get paymentStarted => 'الكاشير يحصّل حساب هذه الطاولة.';
  @override
  String get refusedGeneric => cloud ? 'رفض xorder.io هذا التعديل.' : 'رفض الجهاز هذا التعديل.';
}
