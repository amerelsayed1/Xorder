import 'package:flutter/widgets.dart';

import '../money/money.dart';

/// Every operator-facing string in the till, in both languages the product
/// supports.
///
/// **Hand-written rather than generated, and sealed rather than a map.** The
/// architecture note (`docs/pos/04-flutter-pos-architecture.md` §Localisation)
/// is explicit about why: with an abstract member per string and exactly two
/// implementations, a translation that was never written is a *compile error*.
/// An ARB file plus `gen-l10n` would instead fall back to English at runtime —
/// which on a till means the cashier who chose العربية discovers the gap
/// mid-service, in front of a customer, and nobody who could fix it is there.
///
/// Two rules keep this file honest:
///
/// * **No string is assembled from fragments at the call site.** Word order
///   differs between the two languages, so anything with a variable in it is a
///   method here, never `'${strings.x} $n ${strings.y}'` in a widget.
/// * **Numbers stay Western in both languages.** Money, quantities and
///   references are read aloud across a counter and typed back into a keypad;
///   Arabic-Indic digits are *accepted* on input (see
///   `core/utils/arabic_digits.dart`) but the till renders one digit shape, so
///   two people looking at the same screen see the same characters.
/// Wraps operator data — a business name, a plan, a branch — in Unicode
/// isolates (FSI…PDI) so the bidi algorithm reorders *inside* it and never
/// around it.
///
/// Without this, an Arabic business name in an English line drags the
/// separators and the count to the wrong side of the sentence: the licence
/// summary for «العاصمه» on a two-terminal plan renders as
/// "2 · العاصمه terminals" instead of "العاصمه · 2 terminals". The mirror
/// image happens to a Latin name inside an Arabic line. The isolate costs
/// nothing when both runs already point the same way.
String _bidi(String text) => '\u2068$text\u2069';

/// Money as a person reads it, on a screen or on a printed slip:
/// `385.00 EGP`, and `385.00 ج.م` in Arabic (owner, December 2026).
///
/// Display only. [Money.format] and [Money.currency] still say EGP, and they
/// are what is stored, sent, exported and filed with the tax authority.
extension MoneyShown on Money {
  /// [sign] is written before the figure: `-` for a discount, `+` for an extra.
  String shownIn(AppStrings strings, {String sign = ''}) =>
      strings.amountShown('$sign${format()}', currency);
}

sealed class AppStrings {
  const AppStrings();

  /// The strings for [locale], falling back to English for anything the app
  /// does not translate. Used by the delegate and by tests.
  static AppStrings of(Locale locale) =>
      locale.languageCode == 'ar' ? const ArStrings() : const EnStrings();

  /// Language subtag, for the catalogue's `displayName(locale)` selection.
  String get languageCode;

  /// The currency's word beside an amount, on screen or on paper. Only the Egyptian pound
  /// has an Arabic one; any other currency keeps its code.
  String currencyLabel(String code) => code == 'EGP' ? currencyEgp : code;

  /// [figure] and its currency, in the reading order of the language.
  ///
  /// Arabic reads the figure first, from the right, and ج.م after it on its
  /// left, as the guest menu does. The order is fixed by the isolates rather
  /// than left to whatever the amount sits in — a left-to-right widget and an
  /// Arabic sentence used to draw it in opposite orders — and the figure has
  /// its own, so a minus stays in front of it. The space does not break.
  String amountShown(String figure, String code) => languageCode == 'ar'
      ? '\u2067\u2066$figure\u2069\u00A0${currencyLabel(code)}\u2069'
      : '$figure ${currencyLabel(code)}';

  /// Which way this language runs. Drives [Directionality] through
  /// `MaterialApp.locale`, and is exposed here for the few places that need to
  /// pick a side without a `BuildContext`.
  TextDirection get direction;

  /// The language's own name, shown in the picker in that language.
  String get languageName;

  // ── Shared vocabulary ─────────────────────────────────────────────────────
  String get cancel;
  String get done;
  String get back;
  String get backArrow;
  String get continueLabel;
  String get activate;
  String get none;

  /// Order types. Which of these are *offered* comes from the branch
  /// (POS-BE-005) — this only names the ones that are.
  String get orderTypeDineIn;
  String get orderTypeTakeaway;
  String get orderTypeDelivery;
  String get orderTypeDriveThru;

  // ── Selling screen ────────────────────────────────────────────────────────
  String outOfStock(String product);
  String get nothingToCharge;
  String get ticketVoided;
  String get ticketStillOpen;
  String get roundSentToKitchen;
  String get searchHint;
  String get customAmount;

  // ── A one-off charge (§17 open item) ──────────────────────────────────────
  String get openItemTitle;
  String get openItemName;
  String get openItemNameHint;
  String get openItemPrice;
  String get openItemAdd;
  String get openItemNeedsName;
  String get openItemNeedsPrice;
  String openItemAdded(String name);
  String get shortcutStrip;
  String matchCount(int count);
  String catalogCached(int items);
  String get noItemsMatch;
  String get outOfStockBadge;

  // ── Top bar ───────────────────────────────────────────────────────────────
  String get openDrawer;

  /// Shown while a manual sync pass runs — the pill is the control on a
  /// cloud till, so the confirmation has to say what it started.
  String get syncingWithPlatform;

  /// The sync pill's four states. The leading dot is part of the caption
  /// rather than a prefix the widget glues on: the pill is one run of text,
  /// and an RTL line has to be able to put the dot on ITS start side.
  ///
  /// The counts are parameters because the words wrap around them differently
  /// — "3 queued" against "3 في الانتظار" — and because a till whose backlog
  /// is not yet known must say so rather than show a zero it has not proved.
  String get syncStatusUnavailable;
  String syncOfflineQueued(int? queued);
  String get syncChecking;
  String syncSyncedQueued(int queued);

  /// XORD-098: the platform's newer settings could not be applied.
  String syncSettingsNotApplied(int queued);

  /// The cloud pill while the drain holds records for a person (XORD-110).
  String syncHeldQueued(int held, int queued);

  /// The same states without the counts, for the start screen's status bar.
  String get syncOffline;
  String get syncSynced;
  String get syncSettingsNotAppliedPlain;
  String get syncHeld;

  /// An **offline** terminal's status pill.
  ///
  /// It never says "offline". That is this terminal's permanent and intended
  /// state, and announcing it reads as a fault on a machine where nothing is
  /// wrong. What can genuinely break is the branch server.
  String get branchDatabaseReady;
  String get branchDatabaseChecking;
  String get branchDatabaseUnreachable;
  String get lock;
  String get closeShift;
  String get noShift;

  /// The open shift as the top bar names it — "SHIFT #0001". [number] is the
  /// shift's four digits, kept Western like every other figure on the till;
  /// only the word is translated.
  String shiftLabel(String number);

  // ── Category rail ─────────────────────────────────────────────────────────
  String get categories;
  String get allItems;
  String get openTickets;
  String get tables;

  // ── Cart ──────────────────────────────────────────────────────────────────
  String get noTableYet;
  String get chooseTableFirst;
  String seatedTable(String table, int? guests);

  // POS-BE-038: a diner's QR round flagged "needs a check".
  String get roundsToCheckTitle;
  String roundToCheck(int round);
  String roundCheckReason(String code);
  String get markRoundChecked;
  String get roundCheckFailed;
  String get tableNeedsCheck;
  String walkIn(String orderType);

  /// `OPEN · RANA A. · LIVE` — one string because the separators and the order
  /// are part of it.
  String cartStatusLine(String cashier, bool online);
  String get changeTable;
  String tableTaken(String label);

  /// "Change table" on a cloud till, for an order already sent (XORD-160):
  /// it could not be moved, and is still on [label].
  String tableNotMovedOffline(String label);
  String tableNotMoved(String label);

  /// The same, when no answer came back: it may have moved.
  String tableMoveUnknown(String from, String to);

  /// "Sell without a table" for the same kind of order.
  String sentOrderNeedsTable(String label);

  /// The bill on screen is not the one its table holds, so this till's save,
  /// void or move was refused instead of overwriting it (XORD-044). Names no
  /// cause, as [paymentCheckChanged]. [label] is the table's, or null for a
  /// held ticket (XORD-046).
  String tableChangedElsewhere(String? label);

  /// Payment refused: the bill on screen is not the one its table holds
  /// (XORD-045). Names no cause: another till may have changed it, or this
  /// one. [label] is the table's, or null for a held ticket.
  String paymentCheckChanged(String? label);

  /// XORD-180: the open bill changed on another device. [label] is the
  /// table's, or null for a held ticket.
  String billUpdatedElsewhere(String? label, String changes);
  String billOutOfDate(String? label);
  String billClosedElsewhere(String? label);
  String get updateBill;
  String get clearBill;
  String paymentBillOutOfDate(String? label);
  String get cartEmptyHelp;
  String alreadySent(int lines);
  String get newRound;
  String get subtotal;
  String servicePercent(String percent);
  String vatPercent(String percent);
  String get totalCaps;
  String get closeTableCta;
  String get chargeCta;
  String get sendRoundKey;
  String get parkKey;
  String get voidTicket;

  // ── Held tickets — parked with no table ───────────────────────────────────
  String get heldTickets;
  String heldTicketsKey(int count);
  String get heldTicketsHelp;
  String get noHeldTickets;

  /// `Takeaway · 3 items` — what one held ticket is, before its total.
  String heldTicketSummary(String orderType, int items);
  String get ticketParked;

  // ── Modifier sheet ────────────────────────────────────────────────────────
  String pickGroupFirst(String group);
  String get addToTicket;
  /// Modifier sheet: a group's selection rule, its status and the footer hint.
  String get modifierRuleOne;
  String modifierRuleUpTo(int max);
  String modifierRuleExactly(int count);
  String modifierRuleRange(int min, int max);
  String get modifierRequired;
  String get modifierOptional;
  String modifierStillToChoose(List<String> groups);
  /// Chosen of allowed, kept left-to-right so "2/3" never reads "3/2".
  String modifierCount(int count, int max) => '\u2066$count/$max\u2069';

  // ── Payment ───────────────────────────────────────────────────────────────
  String get tenderCash;
  String get tenderCard;
  String get tenderWallet;
  String get tenderOnAccount;
  String get payment;
  String get backToTicket;
  String lineCount(int lines);
  String get amountDue;
  String get remainingDue;
  String totalIs(String amount);
  String paidOfTotal(String paid, String total, int tenders);
  String get tendersHeading;
  String get noTenderYet;
  String get amount;
  String get exact;
  String get clear;
  String get takePayment;
  String get enterAmountAboveZero;

  /// A card, wallet or any tender that is not cash, for more than is still
  /// due (XORD-102). [due] is formatted money.
  String nonCashAboveDue(String due);

  /// The platform will not settle this table while a diner's order from it
  /// waits for acceptance on the dashboard (XORD-119). [count] is how many,
  /// or null when the platform did not say.
  String paymentTablePendingOrders(int? count);

  /// The payment button on a bill that comes to nothing (XORD-107): there is
  /// no money to take, only the bill to close.
  String get closeWithNothingDue;

  // ── Free bill (XORD-107) ──────────────────────────────────────────────
  // A bill of 0.00 closes only with a reason, who received it and a
  // supervisor's PIN.

  String get freeBillTitle;

  /// [value] is what is being given away — the bill before its discounts.
  String freeBillIntro(String value);
  String get freeBillReasonHeading;
  String get freeBillRecipientHeading;
  String get freeBillPickStaff;
  String get freeBillNoStaff;

  /// The business has no free-bill reasons; nothing can be closed until it
  /// has one.
  String get freeBillNoReasons;
  String get freeBillContinue;
  String get freeBillNeedsReason;
  String get freeBillReasonWrongList;
  String get freeBillNeedsNote;
  String get freeBillNeedsStaff;
  String get freeBillNeedsName;
  String get freeBillNeedsPhone;

  /// What the supervisor reads on the PIN pad. [value] formatted.
  String freeBillApproveAct(String value);
  String get freeBillApproveAction;

  /// The PIN did not approve the free bill; nothing was closed.
  String get freeBillNotApproved;

  /// On the receipt and in history.
  String get freeBillLabel;
  String get freeBillReasonLabel;
  String get freeBillApprovedByLabel;
  String get freeBillReceivedByLabel;
  String get freeBillValueGiven;

  /// The Z report's line: how many bills were given away. Its value is
  /// their worth before discounts.
  String zFreeBills(int count);

  /// A discount that has grown past what was agreed for it, put to a
  /// supervisor before payment (XORD-103). [name] is the discount, [amount]
  /// what it now comes to, formatted.
  String discountGrewAct(String name, String amount);

  /// Under the prompt: what was agreed and what it is now, both formatted.
  String discountGrewNote(String agreed, String now);

  /// The supervisor who answered may not give that much either.
  String get discountGrewAboveApprover;
  String get paymentReferenceLabel;
  String get paymentReferenceRequired;
  String get paymentMethodsLoading;
  String get paymentCouldNotBeRecorded;

  // A payment taken outside the till (card, wallet) that did not save, and a
  // table the platform says is already paid (XORD-157, XORD-158).
  String get paymentNotSavedTitle;
  String get paymentNotSavedBody;
  String get savePaymentAgain;
  String paymentReferenceShown(String reference);
  String get paymentMayBeChargedTitle;
  String paymentMayBeChargedBody(String paid);
  String get tableAlreadyPaidTitle;
  String tableAlreadyPaidBody(String paid);
  String tableAlreadyPaidChanged(String paid);
  String get paymentOnAccountUnavailable;

  // ── Receipt ───────────────────────────────────────────────────────────────
  String taxRegistrationLine(String number);
  String get provisionalInvoice;
  String get receiptSubtotal;
  String receiptService(String percent);
  String receiptVat(String percent);
  String get receiptTotal;
  String get receiptPaid;
  String get receiptChange;
  String get receiptQueuedOffline;
  String get receiptSynced;
  String get receiptThanks;
  String get receiptTaxFromDevice;

  // The slip's own labels, from the owner's design of 2026-09-13.
  String get receiptDate;
  String get receiptTime;
  String get receiptOrderNumber;
  String get receiptDayOrderNumber;
  String get receiptCashier;
  String get receiptTerminal;
  String get receiptOrderType;
  String get receiptItem;
  String get receiptQty;
  String get receiptPrice;

  /// Only with a percentage. Without one the slip uses `orderDetailDiscount`.
  String receiptDiscount(String percent);
  String get receiptPaymentMethod;
  String get receiptLookForward;
  String get newSale;
  String get printAndNew;

  /// Over the receipt, for the seconds the cashier is counting coins back —
  /// the one number on that dialog that is read aloud across the counter.
  String get changeDue;

  /// What the print button says, disabled, on a till with no printer. A dead
  /// control with no explanation is a fault the cashier reports; this names
  /// the cause instead.
  String get receiptNoPrinter;

  /// The three answers the till can honestly give after trying to print, plus
  /// the one it gives when the queue could not be written either. See
  /// `PrintOutcome` — the toast used to say "queued" in every case, including
  /// the case where nothing was printed and nothing was queued.
  String get receiptPrintedToast;
  String get receiptQueuedToast;
  String get receiptNotPrintedToast;
  String get receiptNoPrinterToast;
  String get printerPaperWidth;
  String get printerPaper80;
  String get printerPaper58;
  String get printerPaperWidthHelp;
  String get printerPrintLogo;
  String get printerPrintLogoHint;

  // ── Floor ─────────────────────────────────────────────────────────────────
  String get pickATable;
  String get pickATableHelp;

  /// Shown on the floor when the branch has no tables at all. The cashier
  /// cannot add one — that is a manager's job in Management -> Floor — so the
  /// line says where they are made, and the screen still offers a way to sell.
  String get floorHasNoTables;

  /// Escape hatch off the floor: a walk-in does not occupy a table, and a
  /// branch that sells takeaway must not force one to be seated first.
  String get sellWithoutTable;
  String legendFree(int count);
  String legendOccupied(int count);
  String legendBillAsked(int count);
  String get tableFree;
  String tableLineCount(int lines);
  String get tableBillAsked;
  String tableSeats(int seats);
  String tableOpenWith(String total);
  String tableBillRequested(String total);

  /// The section tabs. [floorAllSections] is the first tab; [floorMainRoom]
  /// names the tables a manager gave no section.
  String get floorAllSections;
  String get floorMainRoom;
  String floorSectionCount(int busy, int total);

  /// The attention legend and the tile's one-line reason.
  String legendNeedsAttention(int count);
  String get tableUnsentRound;
  String tableQuietFor(String elapsed);
  String tableBillWaitingFor(String elapsed);
  String tableGuests(int guests);

  /// Compact elapsed time on a tile: `4m`, `1h 12m`.
  String elapsedMinutes(int minutes);
  String elapsedHours(int hours, int minutes);

  /// Type-to-jump: the cashier types a table number straight onto the floor.
  String floorJumpHint(String typed);
  String get floorJumpHelp;

  /// The admin pane's reorder controls.
  String get moveUp;
  String get moveDown;
  String get tableSection;
  String get tableSectionHelp;

  // ── Lock ──────────────────────────────────────────────────────────────────
  String get terminalLocked;
  String get wrongPin;

  /// Over the name tiles on the lock screen: who can take this till, one tap
  /// each, so switching user is not typing a name on a keypad screen.
  String get lockPickYourName;

  /// Too many wrong PINs at the lock screen, the open-shift sign-in or the
  /// supervisor keypad: nothing is checked until the wait is over. Says no
  /// name, so a locked username and a username nobody has read the same.
  String signInLockedOut(int seconds);

  /// Why the till is on the lock screen when nobody pressed Lock: five minutes
  /// without a touch or a key signed the cashier out.
  String get lockedAfterInactivity;

  // ── Start ─────────────────────────────────────────────────────────────────
  String get pointOfSale;
  String get renewLicence;
  String get manageLicence;
  String get licenceRequired;
  String get startShift;
  String resumeShift(String reference);
  String get cashUpStillAvailable;
  String get startShiftHelp;
  String resumeShiftHelp(String openedBy);
  String get enterKeyCap;
  String get tenantCell;
  String get branchCell;
  String get terminalCell;
  String get catalogCell;
  String get catalogSyncing;
  String catalogCachedItems(int items);

  // ── Opening and closing a shift ───────────────────────────────────────────
  String get signIn;

  /// Handing the till to a colleague. The same door as Lock — the lock screen
  /// signs in whoever's PIN it is — named for what people are doing when they
  /// reach for it.
  String get switchUser;

  /// ONE message for both halves, on purpose: saying which of the two was wrong
  /// turns the lock screen into a way of finding out which usernames exist.
  String get wrongUsernameOrPin;

  // Password sign-in on the lock screen (tablet-cloud-onboarding, Stage 4).
  String get usePasswordInstead;
  String get usePinInstead;

  /// Like [wrongUsernameOrPin], one message for both halves.
  String get wrongUsernameOrPassword;
  String get passwordNeedsConnection;
  String get passwordTryAgainLater;
  String get passwordAccountNotOnTill;

  // Change business (tablet-cloud-onboarding, Stage 5).
  String get changeBusiness;
  String get changeBusinessHelp;
  String get changeBusinessConfirm;
  String get changeBusinessPasswordHint;
  String get changeBusinessNotPermitted;
  String get changeBusinessNotAvailable;
  String get changeBusinessShiftOpen;
  String get changeBusinessUnsynced;
  String get changeBusinessWrongPassword;
  String get changeBusinessCannotCheck;
  String get changeBusinessThrottled;
  String get openTheDrawer;
  String get signInHelp;
  String get signInOnlyHelp;
  String signedInAs(String name);
  String get signOut;
  String get startShiftToSell;
  String countTheDrawerHelp(String name);

  /// Said by name rather than as a bare refusal: "Rana cannot open a shift"
  /// tells somebody what to do next, where "not permitted" sends them to
  /// retype a PIN that was already right.
  String notPermittedToOpenShift(String name);
  String get enterOpeningFloat;
  String get openShift;
  String get openingFloat;
  String get emptyDrawer;
  String get openingFloatHelp;
  String closeShiftTitle(String reference);
  String closeShiftHelp(String openedBy);

  /// Over the close-shift count when tickets are still parked on tables or
  /// held: how many, and what they come to. The audit (S3-5) watched a shift
  /// closed over an 80.00 ticket the dialog never mentioned. Closing is still
  /// allowed — the owner may close over them — so this warns, and does not
  /// refuse.
  String closeShiftOpenTickets(int count, String total);

  /// One parked ticket on that warning, when it is on no table.
  String get closeShiftHeldTicket;

  /// What the supervisor is being asked to approve, in the cashier's words.
  /// Shown only — the audit row keeps its own stable English wording, so a
  /// record written on an Arabic till still reads the same to whoever
  /// reviews it later.
  String closeShiftApproval(String reference);
  String get countTheDrawer;
  String get signInBeforeClosing;

  /// Stated as the act a manager is being asked to approve: releasing a drawer
  /// that belongs to somebody else.
  String closeShiftNotYours(String openedBy);
  String get countedInDrawer;

  /// The optional note under the count on a shift close. It goes to the
  /// platform as the close's reason, which the platform asks for whenever its
  /// own expected cash differs from the count.
  String get closeShiftNoteLabel;
  String get closeShiftNoteHint;
  String expectedInDrawerHelp(String expected, String float, String taken);
  String get varianceBalances;
  String get varianceOver;
  String get varianceShort;
  String shiftClosedTitle(String reference);
  String get drawerBalances;
  String closedWithVariance(String variance);
  String get zSales;
  String get zGrossTaken;
  String zTenderRow(String label, int count);
  String get zOpeningFloat;
  String get zExpectedInDrawer;
  String get zCounted;

  // ── Licence ───────────────────────────────────────────────────────────────
  String get licence;
  String get renewThisTerminal;
  String get licenceKeyHint;
  String get activateKey;
  String get checkForRenewal;

  /// Distinct from [noLicenceServer], which answers "this key cannot be
  /// checked". This one answers "a renewal cannot be looked for at all" —
  /// same cause, different question, and the operator's next move differs.
  String get cannotCheckForRenewal;
  String get renewalOnlineHelp;
  String get renewalOfflineHelp;
  String get licenceUpdated;
  String get capabilityOpenShift;
  String get capabilitySell;
  String get capabilityCashUp;
  String get capabilityReprint;
  String get capabilityExport;
  String get capabilityConfigure;
  String daysRemaining(int days);
  String daysPastExpiry(int days);
  String get licensedHeadline;
  String get renewalDueHeadline;
  String get expiredInGraceHeadline;
  String get expiredHeadline;
  String get notLicensedHeadline;
  String get licenceProblemHeadline;
  String get suspendedHeadline;
  String get unconfirmedHeadline;

  /// The verifier's findings. The domain decides *what* is wrong and hands back
  /// a `LicenceNotice`; only these methods put it into words, so the licence
  /// logic stays free of a locale — see `docs/pos/02-pos-requirements.md`
  /// POS-R078 for why that separation is worth keeping.
  String licenceExpiresInDays(int days);
  String licenceGraceRemaining(int days);
  String get licenceExpiredNewShiftBlocked;
  String licenceTenantMismatch(String licenceTenant, String terminalTenant);
  String licenceModeNotCovered(String mode);

  /// On an app with a fixed mode (pos-split-apps, BR-2): the licence is for
  /// the other app, named in English as the product is (D8).
  String licenceForOtherApp(String app);

  /// A licence signed for both modes, on an app that runs one (D9).
  String get licenceCoversBothModes;

  /// The whole screen an app shows on a machine the other app set up (BR-8).
  String get wrongAppTitle;
  String wrongAppBody(String installedApp, String thisApp);

  /// The branch database was set up by the other app (BR-8).
  String databaseSetUpByOtherApp(String app);
  String get licenceOtherTerminal;
  String licenceNotYetValid(String date);
  String licenceSuspended(String? reason);
  String licenceUnconfirmed(String date);
  String get licenceNotIssued;
  String licenceNotStarted(String date);
  String get licenceFileDamaged;
  String get noLicenceInstalled;
  String get licenceUnverifiable;
  String licenceSignedWithOtherKey(String signedWith, String holds);
  String get noLicenceServer;
  String get notALicenceFile;
  String get licenceKeyNotRecognised;

  /// The same refusal, from a platform we can name.
  ///
  /// Which matters more than it sounds: a key is minted by one platform and
  /// checked against whichever one this build was compiled to ask. When those
  /// differ the key is fine and the address is wrong, and a message that says
  /// only "not recognised" sends an installer hunting for a typo.
  String licenceKeyNotRecognisedBy(String address);

  /// Could not reach the platform at all. Nothing was learned about the key.
  String licenceServerUnreachable(String address);

  /// Reached it, and it answered with something that was not a licence.
  String licenceServerRefused(String address, int status);

  /// Throttled after several attempts in a minute.
  String get tooManyLicenceAttempts;

  /// The platform knows this licence and has withdrawn it.
  String get licenceRevokedByPlatform;
  String licenceSeatsFull(int? seats);

  // ── Setup wizard chrome ───────────────────────────────────────────────────
  String get productWordmark;
  String get terminalSetup;
  String get terminalNotSetUp;
  String get switchToLight;
  String get switchToDark;
  String stepOf(int step, int total);
  String get openTheTill;

  String get stepSetupType;
  String get stepLanguage;
  String get stepLanguageBlurb;
  String get stepConnection;
  String get stepConnectionBlurb;
  String get stepAccount;
  String get stepAccountBlurb;

  // A child tablet's wizard: it finds the main device rather than building
  // anything, and signs in with a manager the main device already has.
  String get stepMainDevice;
  String get stepMainDeviceBlurb;
  String get stepChildAccountBlurb;
  String get mainDeviceHelp;
  String get mainDeviceAddress;
  String get mainDeviceAddressHelp;
  String get mainDeviceIsThisTablet;
  String get connectToMainDevice;
  String mainDeviceLinked(String tenant);
  String get mainDeviceHasNoLicence;
  String allTerminalsTaken(int max);

  /// The same step on an offline till, where it is a different question.
  /// There is no platform to sign in to and no account to sign in with — this
  /// is the screen that creates the first one.
  String get stepFirstAdministrator;
  String get stepFirstAdministratorBlurb;
  String get stepLicence;
  String get stepLicenceBlurb;
  String get stepBranch;
  String get stepBranchBlurb;
  String get stepTerminal;
  String get stepTerminalBlurb;
  String get stepHardware;
  String get stepHardwareBlurb;
  String get stepMoney;
  String get stepMoneyBlurb;
  String get stepCatalogue;
  String get stepCatalogueBlurb;
  String get stepReady;
  String get stepReadyBlurb;

  String get stepConnecting;
  String get stepConnectingBlurb;
  String get settingUpThisTill;
  String get tillIsReady;
  String get connectingPaneHelp;
  String printerDetected(String printer);
  String get tryAgain;

  // The till cannot open its database (start screen). Plain sentences for the
  // person at the counter, not the installer's wizard wording.
  String get dbUnavailableTitle;
  String dbUnavailableMissing(String database);
  String get dbUnavailableUnreachable;
  String get dbUnavailableSignIn;
  String get dbUnavailableGeneric;
  String get dbUnavailableDetails;

  // XORD-075: this build and its database disagree on the schema.
  String get schemaTillBehindTitle;
  String get schemaTillBehindBody;
  String get schemaDatabaseBehindTitle;
  String get schemaDatabaseBehindBody;
  String get schemaCheckAgain;
  String schemaVersions(int database, int till);

  /// The fallback on a machine the Windows installer never ran on.
  String get noInstalledDatabase;
  String get noInstalledDatabaseHelp;
  String get useThisDatabase;

  // ── Setup: language ───────────────────────────────────────────────────────
  String get englishBlurb;
  String get arabicBlurb;
  String get languagePaneHelp;

  // ── Setup: connection ─────────────────────────────────────────────────────
  String get modeCloud;
  String get modeOffline;
  String get modeNotLicensed;

  String get syncAutomatic;
  String get syncAutomaticBlurb;
  String get syncManual;
  String get syncManualBlurb;
  String get platformAddress;
  String get platformCaps;
  String get platformAddressHelp;
  String get theDatabase;
  String get databaseHost;
  String get databaseHostHelp;
  String get databaseName;
  String get databasePort;
  String get databaseUser;
  String get databaseUserHelp;
  String get databasePassword;
  String get databasePasswordHelp;

  /// Shown when the OS keystore refused at boot, rather than simply holding
  /// nothing. The distinction matters: a password typed on a machine whose
  /// keystore is unreachable is accepted, appears to work, and is gone by
  /// tomorrow — so the operator has to be told while they are still here.
  String get keystoreUnavailable;
  String get keystoreUnavailableHelp;

  // First install: the wizard step that creates the database itself.
  String get noDatabaseYet;

  /// The role that owns the schema. Editable because `pos_admin` is what the
  /// Windows installer makes, and a machine whose PostgreSQL somebody set up by
  /// hand usually only has `postgres`.
  String get adminDatabaseUser;
  String get adminDatabaseUserHelp;

  /// CB-07: a cloud till has no back office of its own. The platform authors
  /// every row a Management pane would edit, so the till points at the
  /// dashboard rather than offering controls whose edits the next bundle
  /// would overwrite.
  /// POS-BE-014 — who the food is for, asked at the moment the money is
  /// taken, which is when a phone number gets given.
  String get walkInCustomer;
  String get selectCustomer;
  String get searchNameOrPhone;
  String get addCustomer;
  String get customerName;
  String get customerPhone;
  String get customerAddress;
  String get noCustomerFound;
  String get removeCustomer;
  String get customerNeedsNameAndPhone;
  String customerPhoneTaken(String name);
  String useExistingCustomer(String name);

  String get backOfficeIsOnTheCloud;
  String get backOfficeIsOnTheCloudHelp;
  String get dashboardAddress;
  String get copyAddress;
  String get addressCopied;
  String adminPasswordFor(String user);
  String get adminPasswordHelp;

  /// The same field on the cloud path, where the password does NOT stop at
  /// building: it is kept so Admin Mode opens on a username and a PIN.
  /// Separate wording because [adminPasswordHelp] promises the opposite.
  String get adminPasswordKeptHelp;

  // Setup step 4, first install (pos-setup-owner-step): plain words, two screens.
  String get ownerDbAccessTitle;
  String get ownerDbAccessHelp;
  String adminAccountIs(String user);
  String get ownerAccountTitle;
  String get ownerAccountHelp;
  String get ownerNameLabel;
  String get usernameLabel;
  String get signInPinLabel;
  String get confirmPinLabel;
  String pinExactHelp(int length);
  String get pinsDoNotMatch;
  String get showSecret;
  String get hideSecret;
  String get createDatabaseAndContinue;
  String get databaseCreated;

  // ── Setup: first install, step by step ────────────────────────────────────
  //
  // The bootstrap report is read by whoever is standing at a half-built till,
  // so each line says what happened rather than what was attempted.
  String get installLicenceFirst;
  String get firstPersonIncomplete;

  /// The PIN is present but the till could not accept it. Separate from
  /// [firstPersonIncomplete] because "fill everything in" is the wrong
  /// instruction for somebody who did.
  /// Both of these say the same rule in two places: one inside a form that
  /// has room for a sentence, one under a bare field that does not.
  String pinIsExactlyDigits(int length);
  String exactlyDigits(int length);

  /// The database name cannot be quoted into `CREATE DATABASE`. Named here
  /// rather than thrown, so the operator reads a sentence instead of an
  /// ArgumentError about bind parameters.
  String databaseNameInvalid(String name);

  /// Signed in, and refused the work. The remedy is a GRANT, not a password,
  /// so the words must not send anybody back to the password field.
  String permissionDenied(String user, String database);
  String createdDatabase(String database);
  String databaseAlreadyThere(String database);
  String get schemaAlreadyCurrent;
  String migrationsApplied(int count);
  String schemaUpgradeFailed(String error);
  String businessSeeded(String business);
  String get rolesAlreadyThere;
  String rolesCreated(int count);
  String ownerCreated(String name);
  String ownerAlreadyHere(String username);

  /// Somebody else is already this business's owner, so the person typed
  /// into the form was not made one. Names them by username as well as name,
  /// because the first way forward is to type that username into this form.
  String ownerAlreadyExists(String name, String username);
  String grantsApplied(String tillRole, String adminRole);
  String bootstrapAuthFailed(String user);

  /// The BUILD's missing-role case, which is nearly always the administrator
  /// role and is answered in the field right above the error bar. The wizard
  /// invites this machine by name — its own help text says a hand-installed
  /// PostgreSQL usually has only `postgres` — so the message says which field
  /// and what to put in it, rather than naming a password nobody mistyped.
  String bootstrapAdminRoleMissing(String role);

  /// The till's own role, created by the build because PostgreSQL did not
  /// have it. A report line, not a failure.
  String tillRoleCreated(String role);

  /// The administrator credential may not create roles, and the till's is not
  /// there to grant to. Names the SQL, because whoever reaches this is at a
  /// machine with a PostgreSQL they installed themselves.
  String tillRoleRefused(String role, String admin);

  /// The seed step's own auth failure — the till's account, not the
  /// administrator's. Added 2026-09-16: `_bootstrapFailure` used to answer
  /// for this too, and named the administrator regardless of which
  /// connection actually failed — so a mistyped TILL password on the
  /// cloud fallback screen was reported as the administrator's account
  /// being refused, which sent an installer chasing the wrong field.
  String catalogueAuthFailed(String user);
  String bootstrapUnreachable(String host, int port);
  String bootstrapRefused(Object raw);

  /// The build ran and the database is still not there, which is a permission
  /// on the administrator role rather than anything the operator typed.
  String bootstrapDatabaseMissing(String database, String user);
  String setupIncomplete(String missing);
  String get missingTerminalName;
  String get missingBusinessIdentity;
  String get missingBranch;
  String get missingBranchPrefix;
  String get missingTerminalId;
  String couldNotSaveSetup(Object error);
  String get platformAddressRequired;

  /// The database password was left empty. The till does not connect without
  /// one, so this is said instead of blaming PostgreSQL for a refusal it never
  /// made.
  String get databasePasswordRequired;
  String couldNotReach(String address);
  String get noPlatformAddressInForce;
  String get terminalNotRegisteredYet;

  /// On the connecting screen after a restart mid-setup: why the wizard opened
  /// on its fourth screen with nothing typed.
  String get setupResumed;

  // ── Provisioning refusals ─────────────────────────────────────────────────
  //
  // Keyed off the machine-readable `code` the repositories return, not off
  // their English `message`. The code is the contract (POS-BE-019); the prose
  // is this layer's business, which is what lets an Arabic till say why setup
  // stopped instead of falling back to the server's English.
  String get refusalPairingCodeInvalid;
  String get refusalPairingCodeSpent;
  String get refusalPairingCodeExpired;
  String get refusalCredentialsRejected;
  String get refusalNoBranches;
  String get refusalBranchUnknown;
  String refusalTenantUnknown(String tenant);
  String refusalWrongPlatform(String platform);
  String refusalPlatformUnreachable(String platform);
  String get refusalClaimUnreadable;
  String get refusalNoPlatformConfigured;
  String get refusalNoDatabaseReachable;
  String get refusalAdoptUnsupported;
  String get refusalValidationFailed;

  /// The plan's terminal count is full (`TERMINAL_SEAT_LIMIT`), said by the
  /// till when the platform's reply carried no sentence of its own (XORD-101).
  String get refusalTerminalSeatLimit;

  // ── Claim notices ─────────────────────────────────────────────────────────
  //
  // The other half of the rule above. A claim that SUCCEEDED can still have
  // news, and that news used to be an English sentence built in the repository
  // and shown verbatim — which put "Catalog will be fetched on first sync." on
  // an Arabic screen. Keyed off [ClaimNotice] for the same reason the refusals
  // are keyed off their code.
  String get claimOverTerminalCount;
  String get catalogueArrivesAtFirstSync;
  String menuDownloadRefused(String address, String answer);
  String get menuDownloadSilence;
  String menuDownloadHttp(int? status);
  String menuShapeNotUnderstood(String address);
  String get testConnection;

  /// Shown when the licence covers one terminal, so the database can only be
  /// this machine and there is no address to type.
  String get singleMachineHelp;

  /// Shown when the licence covers several terminals, so one of them holds the
  /// database the others share.
  String sharedDatabaseHelp(int terminals);
  String get sendingSales;
  String get sendingSalesHelp;

  /// Connection failures. Each names which of the four things went wrong,
  /// because an installer sent to fix the firewall when the password is wrong
  /// will not fix it.
  String unreachable(String address);
  String dnsFailure();
  String tcpFailure(int port);
  String authFailure(String user);
  String tlsFailure();

  // ── LAN encryption (ADR-006 slice C) ──────────────────────────────────────
  // The wizard's reasons a secure connection was refused, the fingerprint a
  // technician compares, and Management's view of this till's transport.
  // Fingerprints and dates are rendered beside these in mono, LTR — never
  // inside them.
  String get tlsUntrusted;
  String get tlsCertificateChanged;
  String tlsNameMismatch(String host);
  String get tlsNotOffered;
  String get serverCertificateTitle;
  String get serverCertificateCompare;
  String get serverCertificateConfirm;
  String get serverCertificatePaired;
  String get certificateValidUntil;
  String get copyFingerprint;
  String get fingerprintCopied;
  String get dbUnavailableSecureConnection;
  String get insecureLanWarning;
  String get lanEncryptionTitle;
  String get serverCertificateThisMachine;
  String get serverCertificateNone;
  String get lanEncryptedPinned;
  String get lanEncryptedVerified;
  String get lanEncryptionTurnOff;
  String get lanEncryptionTurnOffTitle;
  String get lanEncryptionTurnOffBody;
  String get lanEncryptionTurnOn;
  String get lanEncryptionTurnOnBody;
  String get lanEncryptionNotRecorded;

  /// `config.json` refused the change, so it was not made: a setting that
  /// only lasts until the next restart is not one to show as in force.
  String get lanEncryptionNotSaved;
  String get lanEncryptionNoCertificate;

  String queryFailure(String database);

  /// The connection test WORKED. Said out loud, because its good outcome used
  /// to be the absence of red — indistinguishable from a button doing nothing.
  String connectionOk(String database);

  /// Reached Postgres, and there is no database by that name yet — the
  /// first-install case. Names the remedy, which is on the same screen: the
  /// old wording ("the database did not answer as expected") sent installers
  /// checking a name that was right all along.
  String missingDatabase(String database);

  /// Reached Postgres, and there is no such ROLE. Its own sentence because
  /// [authFailure] used to answer for it and sent the operator to a password
  /// field — and a role PostgreSQL has never heard of has no password to get
  /// right.
  String roleMissing(String role);

  // ── Setup: licence ────────────────────────────────────────────────────────
  String get licenceKey;

  /// The platform a typed key is sent to. Shown on the licence step because
  /// its absence made the commonest failure unreadable — a key issued by one
  /// platform and checked against another is refused correctly, and "not
  /// recognised" sends the installer hunting for a typo that is not there.
  String get licenceServer;
  String get licenceServerHelp;
  String get activateOnline;
  String get licenceOnlineHelp;
  String get licenceOfflineHelp;

  /// What the licence bought, on one line under the activation panel.
  ///
  /// The tenant name is operator data in whichever script the business
  /// registered under, so it is isolated inside the sentence — see [_bidi].
  String licenceCoverage(String tenant, String? plan, int terminals);
  String get cashUpNeverGated;

  // ── Setup: account ────────────────────────────────────────────────────────
  String get business;
  String get businessAddress;
  String get businessAddressHelp;
  String get ownerSignInHelp;
  String get stepOwnerSignInBlurb;
  String get cloudLicenceMissing;
  String get refusalNotOwner;
  String get createdDataFile;
  String get dataFileAlreadyThere;
  String get dataFileRefused;
  String get eachTillAlone;

  /// Cloud tables on the platform (POS-BE-034): the floor's sync line.
  String get tablesShared;
  String get tablesOffline;
  String tablesWaiting(int n);
  String tablesConflicts(int n);

  /// Which tables the refused changes were for, after [tablesConflicts].
  String tablesConflictsAt(String tables);
  String get tablesDismiss;
  String get username;
  String get pinTypeHint;
  String get password;
  String get managerPassword;
  String get manualCredentialsWarning;
  String connectedTo(String tenant);
  String branchesRetrieved(int branches);
  String get connectAndPullConfiguration;

  // ── Setup: branch, terminal, hardware ─────────────────────────────────────
  String get noOrderTypesConfigured;
  String get branchPaneHelp;
  String get terminalName;
  String get terminalNameProvisionedHelp;
  String get terminalNameManualHelp;
  String get registered;
  String get registerThisTerminal;
  String get registerHelp;
  String get whichTillIsThis;
  String get tillAwaitingDevice;
  String get aNewTill;
  String get aNewTillBlurb;
  String get terminalNameHint;
  String get alreadySetUp;
  String get useThisTill;

  // pos-replace-till-on-setup
  String get replaceExistingTill;
  String tillInServiceSeen(String when);
  String get tillInServiceNeverSeen;
  String get tillBlockedShiftOpen;
  String tillBlockedUnsent(int count);
  String get replaceThisTill;
  String get replaceTillHelp;
  String replaceTillTitle(String name);
  String replaceTillBody(String name, String? lastSeen);
  String get refusalTerminalShiftOpen;
  String get adoptTerminalHelp;
  String get registerCloudHelp;
  String get terminalId;
  String get terminalIdHelp;
  String get findPrinters;
  String get lookingForPrinters;
  String get testPrint;
  String get testReceiptSent;
  String get nothingPrinted;
  String get cashDrawerAttached;
  String get cashDrawerAttachedBlurb;
  String get scannerAttached;
  String get scannerAttachedBlurb;
  String get hardwareHelp;

  // ── Setup: money, catalogue, summary ──────────────────────────────────────
  String get currency;
  String currencyValue(String code, int decimals);
  String get serviceCharge;
  String get serviceChargeValue;
  String get vat;
  String get vatValue;
  String get rounding;
  String get roundingValue;

  // ── Management: money rules, authored on an offline till ──────────────────
  String get moneyRules;
  String get moneyComesFromPlatform;
  String get serviceDineInOnly;
  String get ratesFromThisTerminal;
  String get ratesNotSetYet;
  String get saveRates;
  String get ratesSaved;

  // ── Management: the floor ─────────────────────────────────────────────────
  String get floorPlanHint;
  String get paneDining;
  String get tabAccount;
  String get floorComesFromPlatform;
  String get addTable;
  String get addSeveralTables;
  String get bulkTablesTitle;
  String get bulkTablePrefix;
  String get bulkTableStart;
  String get bulkTableQuantity;
  String get bulkTableDefaultPrefix;
  String bulkTablePreview(String first, String last, int count);
  String bulkTablesCreated(int count);
  String bulkTablesCreate(int count);
  String bulkTableQuantityInvalid(int max);
  String get bulkTableStartInvalid;
  String get bulkTableSeatsInvalid;
  String get bulkTablePrefixInvalid;
  String bulkTableClashes(String names);
  String get tableLabel;
  String get tableSeatsLabel;
  String get tableArea;
  String get takeOutOfService;
  String get noTablesYet;
  String tableSummary(int tables);
  String get fromDeviceConfiguration;
  String get deviceTaxHelp;
  String get downloadMenu;
  String get downloadAgain;
  String itemsCached(int items);

  /// Shown when the download succeeded but returned nothing. A menu is on the
  /// critical path of taking money in a way a printer is not, so an empty one
  /// is reported as a problem rather than as a successful download of zero.
  String get menuEmpty;
  String get menuEmptyHelp;
  String get cataloguePaneHelp;

  /// Offline: the same step reads the till's OWN database, so "download" and
  /// "refreshes in the background" are both untrue there.
  String get readMenu;
  String get readMenuAgain;
  String get cataloguePaneHelpOffline;

  /// The same empty menu, on a till that syncs nothing. Neither "the download
  /// worked" nor "it refreshes in the background" is true there — the menu
  /// arrives when somebody types it into Management, and never otherwise.
  String get menuEmptyHelpOffline;

  String catalogueDownloadFailed(Object error);
  String get summaryLanguage;
  String get summaryConnection;
  String get summaryThisMachine;
  String get summaryUpstream;
  String get summaryBusiness;
  String get summaryBranch;
  String get summaryTerminal;
  String get summaryPrinter;
  String get summaryNoPrinter;
  String get summaryCashDrawer;
  String get summaryScanner;
  String get summaryAttached;
  String get summaryMenu;
  String get summaryLicence;
  String get summaryHelp;
  String get notSet;

  // ── Terminal reset ────────────────────────────────────────────────────────
  String get resetTerminal;
  String get resetTerminalTitle;
  String get resetTerminalBody;
  String get resetTerminalShiftOpen;
  String get resetTerminalShiftUnknown;
  String get resetTerminalConfirm;
  String get resetTerminalHint;
  String get paneTerminal;
  String get paneTerminalBlurb;

  // ── New tax and fee settings waiting for the next shift (tax-change-safety BR-6)
  String get moneySettingsWaiting;

  // ── Terminal no longer recognised ─────────────────────────────────────────
  String get terminalRejectedTitle;
  String get terminalRejectedBody;
  String get terminalRejectedQueued;

  // ── Forced re-setup (Cmd+Shift+S) ─────────────────────────────────────────
  // Hard reset (setup wizard): erase this machine's memory of the till.
  String get hardResetButton;
  String get hardResetTitle;
  String get hardResetBody;
  String get hardResetConfirm;
  String hardResetFailed(String error);
  String get forceResetTitle;
  String get forceResetBody;
  String get forceResetShiftOpen;
  String get forceResetQueued;
  String get forceResetConfirm;
  String get forceResetAlsoHard;
  String get forceResetHardNeedsPin;
  String get forceResetHardShiftOpen;
  String get forceResetHardUnsent;
  String get forceResetHardUnknown;

  /// The hard reset after an ordinary one that could not check the till.
  String get forceResetHardHeld;
  String get forceResetSignInTitle;
  String get forceResetSignInHelp;
  String get forceResetSignInRefused;

  // ── Settings menu bar ─────────────────────────────────────────────────────
  String get settings;
  String get syncNow;
  String get management;

  /// The macOS Window menu. The app's own name above it is a brand and is
  /// never translated; this one is an ordinary word.
  String get windowMenu;

  // ── Management ────────────────────────────────────────────────────────────
  //
  // What a permission MEANS, in the words a manager ticking the box needs. The
  // capability name is never shown on its own: `price.override` tells a
  // business owner nothing, and a permission screen nobody understands is a
  // permission screen everybody ticks.
  String get capOperate;
  String get capCatalogView;
  String get capCatalogManage;
  String get capPurchaseManage;
  String get capStaffManage;
  String get capTerminalManage;
  String get capSettingsManage;
  String get capDiscountApply;
  String get capPriceOverride;
  String get capOrderVoid;
  String get capOrderItemCancel;
  String get capOrderItemVoid;
  String get capOrderViewAll;
  String get capCashOpenWithoutSale;
  String get capShiftViewExpectedCash;
  String get capCashVarianceView;
  String get capDayClose;
  String get capDayForceClose;
  String get capOrderRefund;
  String get capReceiptReprint;
  String get capShiftOpen;
  String get capShiftClose;
  String get capCashMovement;
  String get capReportsView;
  String get capBackupManage;
  String get capAdminEnter;
  String get capPaymentRemove;
  String get capCustomersCreate;
  String get capOrderTypesManage;
  String get capBrandingManage;
  String get capFinanceAccounts;
  String get actFinancialAccountSaved;
  String get actTenderAccountDefaultSaved;
  String get actTenderAccountLinksSaved;
  String get refusalAccountNameMissing;
  String get refusalAccountNameTaken;
  String get refusalAccountReference;
  String get refusalAccountNameNumber;
  String get refusalAccountBranchUnknown;
  String get refusalAccountMethodUnknown;
  String get refusalAccountUnavailable;
  String get refusalAccountOtherBranch;
  String get refusalAccountKindMismatch;
  String get accountsNotMatching;
  String accountsNoMatchingKind(String kind);
  String get refusalAccountIsDefault;
  String get refusalAccountIsLinked;
  String get refusalAccountLinkIsDefault;
  String get paneFinanceAccounts;
  String get financeAccountsBlurb;
  String get accountsAdd;
  String get accountsEdit;
  String get accountsNone;
  String get accountsNoneHint;
  String get accountKindCash;
  String get accountKindBank;
  String get accountKindWallet;
  String get accountName;
  String get accountType;
  String get accountBranch;
  String get accountAllBranches;
  String get accountBranchHint;
  String get accountReferenceLabel;
  String get accountReferenceHint;
  String get accountSwitchOn;
  String get accountsComeFromPlatform;
  String get accountsDefaultsTitle;
  String get accountsDefaultsHint;
  String get accountsNoMethods;
  String get accountsPaysIntoAll;
  String get accountsPaysInto;
  String get accountsSameAsAll;
  String get accountsNoAccount;
  String get accountsLinked;
  String get accountsNoneLinked;
  String get accountsLinkAdd;
  String get accountsLinkFirst;
  String get accountsIsDefault;
  String accountsUnlink(String name);
  String get actBusinessLogoSaved;
  String get actBusinessLogoRemoved;
  String get logoRefusedEmpty;
  String get logoRefusedTooLarge;
  String get logoRefusedUnsupported;
  String get logoRefusedUnreadable;
  String get logoRefusedTooSmall;
  String get logoRefusedTooBig;
  String get businessLogoTitle;
  String get businessLogoHint;
  String get businessLogoNone;
  String get businessLogoChoose;
  String get businessLogoReplace;
  String get businessLogoRemove;
  String get businessLogoFromPlatform;
  String get businessLogoNeedPermission;
  String get businessLogoReadFailed;
  String get businessLogoSavedNote;
  String get businessLogoRemovedNote;
  String get orderTypesNeedPermission;
  String get contentLanguagesTitle;
  String get contentLanguagesHint;
  String get contentLanguagesArabic;
  String get contentLanguagesEnglish;
  String get contentLanguagesFromPlatform;
  String get contentLanguagesNeedPermission;
  String get actContentLanguagesSaved;
  String get customerCreateNotAllowed;
  String get capReportExport;

  /// Taking a payment back off an unsettled bill: the act, in words, for the
  /// supervisor prompt; its button; and what the screen says if it is still
  /// refused.
  String removePaymentTitle(String what);
  String get removePaymentAction;
  String get removePaymentRefused;

  String get capGroupSelling;
  String get capGroupMoney;
  String get capGroupDrawer;
  String get capGroupBackOffice;

  /// Joins a list of names — "Rana and Nour", "رنا ونور". The separator is part
  /// of the language, not of the loop that builds the list.
  String get listAnd;
  String get listSeparator;

  // Why a write did not happen, in a sentence that says what to do next.
  String refusalNotPermitted(String capability);
  String refusalRoleStillHeld(String names);
  String get refusalRoleIsSystemDefined;

  /// Names the number, because "upgrade your licence" without one sends a
  /// manager to the phone with no idea what to ask for.
  String refusalUserSeatsExhausted(int maxUsers);
  String refusalUsernameTaken(String username);
  String get refusalWouldLockEveryoneOut;
  String get refusalEditedElsewhere;
  String get refusalAdministratorCredentialRequired;
  String get refusalNoDatabaseConfigured;
  String get refusalOwnerMustKeepEverything;
  String refusalCashiersAreNotAdministrators(String capabilities);
  String refusalCannotGrantWhatYouLack(String capabilities);
  String refusalManagedByPlatform(String what);

  /// One owner per business. Each says how ownership actually moves —
  /// disable, then appoint — because a refusal that only says "no" is tried
  /// again.
  String refusalOwnerAlreadyExists(String ownerName);
  String get refusalOwnerIsFixed;
  String get refusalOwnerIsNotAnExtraRole;

  /// Says who CAN, so the manager asking knows the owner is the one to ask.
  String get refusalOwnerPinIsTheirs;

  /// Why a purchase order cannot move as asked. The button that was pressed
  /// was showing, so each says what changed and what to do instead.
  String get refusalPurchaseAlreadySent;
  String get refusalPurchaseGoodsArrived;
  String get refusalPurchaseCancelled;
  String get refusalPurchaseHasNoLines;
  String get refusalPurchaseQuantityNotPositive;
  String get refusalPurchaseCannotCancelArrived;
  String get refusalPurchaseAllArrived;
  String get refusalPurchaseFollowsTheGoods;
  String refusalInvoiceHasPayments(String paid);
  String get refusalInvoicePaidInFull;

  /// Stock is never converted between units. [quantity] is already formatted,
  /// in Latin digits.
  String refusalStockHeldInAnotherUnit(
    String item,
    String quantity,
    String heldUnit,
    String askedUnit,
  );

  // §107 — risk levels, on the role editor's badges.
  String get riskLow;
  String get riskMedium;
  String get riskHigh;
  String get riskCritical;
  String get roleCannotGrant;
  String get roleNew;
  String get roleTemplateExplain;
  String roleTemplateCount(int count);

  // §105, §16 — one person's exceptions and ceilings.
  String grantsFor(String name);
  String get grantsExplain;
  String get grantsExtraRoles;
  String get grantsCeilings;
  String get grantsDiscountCeiling;
  String get grantsNoCeiling;
  String get grantsExceptions;
  String get grantsFromRole;
  String get grantsAllowed;
  String get grantsDenied;
  String get grantsAction;

  // §40 — payment methods as data.
  String get tenderTypes;
  String get tenderTypesHint;
  String get tenderTypesComeFromPlatform;
  String get tenderNew;
  String get tenderEdit;
  String get tenderNameEn;
  String get tenderNameAr;
  String get tenderCode;
  String get tenderKind;
  String tenderKindName(String wire);
  String get tenderCountsAsCash;
  String get tenderCountsAsCashHint;
  String get tenderOpensDrawer;
  String get tenderOpensDrawerHint;
  String get tenderRequiresReference;
  String get tenderRefundAllowed;
  String get tenderActive;
  String get tenderActiveHint;
  String get tenderRetired;

  // §38 — service charges.
  String get serviceCharges;
  String get serviceChargesHint;
  String get serviceChargesFallback;
  String get chargeNew;
  String get chargeEdit;
  String get chargeName;
  String get chargeHow;
  String get chargePercentage;
  String get chargeFixed;
  String get chargeAppliesTo;
  String get chargeAppliesToHint;
  String get chargeTaxable;
  String get chargeTaxableHint;
  String get chargeAutomatic;
  String get chargeOptional;
  String get chargeOptionalHint;
  String get chargeActive;
  String get currencyEgp;

  // §36-37 — suppliers and purchase orders.
  String get suppliers;
  String get supplierNew;
  String get supplierEdit;
  String get supplierName;
  String get supplierContact;
  String get supplierEmail;
  String get supplierPaymentTerms;
  String get supplierTermsHint;
  String get supplierCode;
  String get supplierNotes;
  String get supplierActive;
  String get supplierActiveHint;
  String get supplierCashOnDelivery;
  String supplierTermDays(int days);
  String get purchaseOrders;
  String get purchaseOrderNew;
  String get purchaseOrderEdit;
  String get purchaseNoOrdersYet;
  String get purchaseNoSuppliersYet;
  String get purchaseNeedsASupplier;
  String get purchaseNeedsALine;
  String get purchaseItem;
  String get purchaseQty;
  String get purchaseUnitCost;
  String get purchaseAddLine;
  String purchaseLineCount(int count);
  String get purchaseSend;
  String get purchaseReceive;
  String purchaseReceiveInto(String reference);
  String get purchaseReceiveHint;
  String get purchaseOrdered;
  String get purchaseOutstanding;
  String get purchaseArrived;
  String purchaseBookIn(int lines);
  String get statusDraft;
  String get statusSent;
  String get statusPartReceived;
  String get statusReceived;
  String get statusCancelled;

  // §37 — supplier invoices and payments.
  String get supplierInvoices;
  String get invoiceNew;
  String get invoiceEdit;
  String get invoiceHint;
  String get invoiceNumber;
  String get invoiceTotal;
  String get invoiceTax;
  String get invoiceTaxFromRate;
  String get invoiceIssued;
  String get invoiceDue;
  String invoiceDueOnTerms(int days);
  String get invoiceAgainstOrder;
  String get invoiceNoOrder;
  String get invoiceAgreesWithDelivery;
  String get invoiceBilledMore;
  String get invoiceBilledLess;
  String invoiceDaysLate(int days);
  String get invoiceNoneOutstanding;
  String get invoiceVoid;
  String get invoiceVoidWhy;
  String get invoicePay;
  String get notes;
  String paymentTo(String supplier);
  String get paymentDoesNotTouchTheDrawer;
  String get paymentFromTheDrawer;
  String get paymentFromTheDrawerHint;
  String get paymentAgainst;
  String get paymentAmount;
  String get paymentMethod;
  String get methodCash;
  String get methodTransfer;
  String get methodCheque;
  String get methodCard;
  String get methodOther;
  String get paymentReference;
  String get paymentOnAccount;
  String get paymentOnAccountHint;
  String get paymentPay;
  String get paymentNeedsAnAmount;
  String paymentMoreThanTheBill(String room);
  String get paymentsList;
  String get paymentNonePaidYet;
  String get paymentVoid;
  String get paymentVoidWhy;
  String get reasonListEmpty;

  // The Activity pane (§49). One per audit action this build writes.
  String get actStaffCreated;
  String get actStaffUpdated;
  String get actStaffDisabled;
  String get actStaffReactivated;
  String get actStaffPinReset;
  String get actStaffRoleChanged;
  String get actStaffGrantsChanged;
  String get actRoleCreated;
  String get actRoleUpdated;
  String get actRoleDeleted;
  String get actPermissionOverridden;
  String get actShiftOpened;
  String get actShiftClosed;
  String get actReceiptReprinted;
  String get actCategoryCreated;
  String get actCategoryUpdated;
  String get actCategoryArchived;
  String get actCategoryRestored;
  String get actCategoryDeleted;
  String get actProductCreated;
  String get actProductUpdated;
  String get actProductArchived;
  String get actProductRestored;
  String get actProductRepriced;
  String get actMoneyConfigChanged;
  String get actReceiptProfileChanged;
  String get actTableCreated;
  String get actTableUpdated;
  String get actTableArchived;
  String get actTableRestored;
  String get actPurchaseOrderStatusChanged;
  String get actStockReceived;
  String get actSupplierSaved;
  String get actSupplierInvoiceSaved;
  String get actSupplierInvoiceVoided;
  String get actSupplierPaid;
  String get actSupplierPaymentVoided;
  String get actServiceChargeSaved;
  String get actTenderTypeSaved;
  String get actOrderTypeSaved;
  String get actTaxGroupSaved;
  String get actComboSaved;
  String get actProductOptionsChanged;
  String get actOptionGroupSaved;
  String get actOptionGroupRepriced;
  String get actOptionGroupDeleted;
  String get fieldYes;
  String get fieldNo;
  String get unitEach;
  String get unitKilogram;
  String get unitGram;
  String get unitLitre;
  String get unitMillilitre;
  String get unitBox;
  String get unitPack;
  String get supplierOwes;
  String get supplierOverdue;

  // Management chrome.
  String get fieldTaxGroup;
  String get fieldTaxGroupHint;
  String get fieldTaxGroupDefault;
  String get taxGroups;
  String get taxGroupsHint;
  String get taxGroupsFallback;
  String get taxGroupNew;
  String get taxGroupEdit;
  String get taxGroupHint;
  String get taxGroupName;
  String get taxGroupNeedsAName;
  String get taxGroupRate;
  String get taxGroupRateNotValid;
  String get taxGroupDefault;
  String get taxGroupDefaultHint;
  String get taxGroupIsDefault;
  String get taxGroupActive;
  String get taxGroupActiveHint;
  String get orderTypes;
  String get orderTypesHint;
  String get orderTypesComeFromPlatform;
  String get orderTypeName;
  String get orderTypeNeedsAName;
  String get orderTypeRequiresTable;
  String get orderTypeRequiresTableHint;
  String get orderTypeRequiresCustomer;
  String get orderTypeRequiresCustomerHint;
  String get orderTypeRequiresAddress;
  String get orderTypeRequiresAddressHint;
  String get orderTypeOffered;
  String get orderTypeOfferedHint;
  String get orderTypeNotOffered;
  String get orderTypeChipTable;
  String get orderTypeChipCustomer;
  String get orderTypeChipAddress;
  String get paneTaxes;
  String get paneTaxesHint;

  // BO-1: the back office's tabs, and Settings' side nav.
  String get backOffice;
  String get tabHome;
  String get tabSales;
  String get tabReports;
  String get tabMenu;
  String get tabInventory;
  String get tabPurchasing;
  String get tabFinance;
  String get tabSystem;
  String get tabSettings;
  // The owner's map (14 Sep 2026): People as a tab again, and the map's words
  // for the items it names differently from the panes' own headings.
  String get tabPeople;
  String get reportsSummary;
  // Reports' five breakdowns, in the map's words.
  String get reportsSales;
  String get reportsItems;
  String get reportsPaymentMethods;
  String get reportsBranches;
  String get reportsEmployees;
  String get reportsSalesBlurb;
  String get reportsItemsBlurb;
  String get reportsPaymentMethodsBlurb;
  String get reportsBranchesBlurb;
  String get reportsEmployeesBlurb;
  String get reportColumnPayments;
  String get reportColumnSeller;
  String get reportColumnVoids;
  String get reportAllItems;
  String get reportItemsNote;
  String get reportSellerNotRecorded;
  String get reportStaffNote;
  String get reportNoStaffSales;
  String reportBranchesNote(String? branch);
  String get rolesAndPermissions;
  String get paneDevices;
  String get settingsOrdersInvoices;
  String get settingsLanguage;
  String get settingsLook;
  // BO-4: Home — the landing page's greeting and tiles. Its cards and quick
  // actions went on 15 Sep 2026 (duplicates of the status bar and the menu
  // bar); the three `home…` words below outlived them in the Sync pane.
  String get paneHomeBlurb;
  String homeWelcome(String name);
  String get homeCardLastBackup;
  String get homeNotSet;
  String get homeNever;
  String get homeToday;
  String homeDayOpen(String date, String time);
  String homeDayClosed(String date);
  String get homeNoDayYet;
  String get homeSalesUnavailable;
  String get homeKpiNetSales;
  String get homeKpiOrders;
  String get homeKpiAverage;
  String get homeVsPreviousDay;
  String get homeNoComparison;
  // BO-9: Finance — overview, revenue, payments and taxes, read-only.
  String get financeOverview;
  String get financeOverviewBlurb;
  String get financeRevenue;
  String get financeRevenueBlurb;
  String get financeTaxes;
  String get financeTaxesBlurb;
  String get financePeriodToday;
  String get financePeriodThisWeek;
  String get financePeriodThisMonth;
  String get financePeriodLastMonth;
  String get financeBusinessDates;
  String get financeKpiRevenue;
  String get financeKpiCollected;
  String get financeKpiOnAccount;
  String get financeKpiTax;
  String get financeTendersTitle;
  String get financeOnAccountNote;
  String get financeNothingCollected;
  String get financeGross;
  String get financeDiscounts;
  String get financeRefunds;
  String get financeNet;
  String get financeOrders;
  String get financeAverage;
  String get financeDate;
  String get financeTotal;
  String get financeRefundsNote;
  String get financeMethod;
  String get financeAmount;
  String get financeLedgerTitle;
  String get financeInvoice;
  String get financeTime;
  String get financeLedgerTotal;
  String financeLedgerTruncated(int count);
  String get financeNoPayments;
  String get financeTaxName;
  String get financeTaxRate;
  String get financeTaxBase;
  String get financeTaxCharged;
  String get financeTaxRefunded;
  String get financeTaxNet;
  String get financeTaxUnattributed;
  String get financeTaxNote;
  String get financeNoTaxes;
  String get financeUnavailable;
  String get financeNoFigures;
  // BO-10: Finance — expenses, drawers, bills due and transactions.
  String get financeExpenses;
  String get financeExpensesBlurb;
  String get financeDrawers;
  String get financeDrawersBlurb;
  String get financeBills;
  String get financeBillsBlurb;
  String get financeTransactions;
  String get financeTransactionsBlurb;
  String get financeKpiExpenses;
  String get financeExpensesWithSuppliers;
  String get financeExpensesPayOutsOnly;
  String get financeSuppliersOnPlatform;
  String get financeSuppliersNotPermitted;
  String get financeCountedOnce;
  String get financePayOuts;
  String get financeSupplierPayments;
  String get financeNoExpenses;
  String get financeRecentExpenses;
  String get financeViewAll;
  String get financeType;
  String get financeDetails;
  String get financeKpiDrawers;
  String financeOpenDrawerCount(int count);
  String get financeNoOpenDrawers;
  String get financeOpenedBy;
  String get financeOpenedAt;
  String get financeFloat;
  String get financeCashTaken;
  String get financePaidIn;
  String get financePaidOut;
  String get financeExpected;
  String get financeDrawersNote;

  // ── People › Shifts and Finance › Settlements ─────────────────────────────
  String get shiftsBlurb;
  String get settlementsBlurb;
  String get shiftsAllTills;
  String get shiftsAllCashiers;
  String get shiftsAllStatuses;
  String get shiftStatusOpen;
  String get shiftStatusClosed;
  String get shiftStatusForceClosed;
  String get shiftsCashier;
  String get shiftsOpenedClosed;
  String get shiftsOverShort;
  String get shiftsClosedAt;
  String get settlementsCountedBy;
  String get settlementsNoteApproval;
  String settlementsApprovedBy(String name);
  String get settlementsKpiCount;
  String get settlementsKpiOver;
  String get settlementsKpiShort;
  String get settlementsKpiNet;
  String get shiftsNone;
  String get settlementsNone;
  String get shiftsNeedReports;
  String shiftsCut(int limit);
  String shiftStillOpenTitle(String reference);
  String shiftReportSubtitle(String till, String openedBy);
  String shiftReportCountedBy(String name);
  String shiftReportNote(String note);
  String get shiftsVarianceHidden;
  String get shiftsExpectedNote;

  // ── People › Waiter shifts ────────────────────────────────────────────────
  String get waiterShiftsBlurb;
  String get waiterShiftsWaiter;
  String get waiterShiftsStarted;
  String get waiterShiftsFinished;
  String get waiterShiftsLength;
  String get waiterShiftsHandheld;
  String get waiterShiftsOnShift;
  String get waiterShiftsTotals;
  String get waiterShiftsCount;
  String get waiterShiftsHours;
  String get waiterShiftsNone;
  String get waiterShiftsNeedReports;
  String get waiterShiftsNote;
  String get financeAsOf;
  String get financeBucketOverdue;
  String get financeBucketToday;
  String get financeBucketWeek;
  String get financeBucketLater;
  String get financeTotalOwed;
  String get financeSupplier;
  String get financeDueDate;
  String get financePaid;
  String get financeOutstanding;
  String get financeNoBills;
  String get financeBillsNote;
  String get financeRecentTransactions;
  String get financeReference;
  String get financeStatus;
  String get financeKindSale;
  String get financeKindPayOut;
  String get financeKindSupplierInvoice;
  String get financeKindSupplierPayment;
  String get financeStatusPaid;
  String get financeStatusPartlyPaid;
  String get financeStatusUnpaid;
  String get financeStatusPartlyRefunded;
  String get financeStatusRefunded;
  String get financeStatusOpen;
  String get financeStatusVoided;
  String get financeStatusRecorded;
  String get financeNoTransactions;
  String financeTransactionsTruncated(int count);
  String get financeTransactionsNote;
  String get settingsGeneral;
  // Settings › General's two cards, and Language and Appearance (BO-8).
  String get settingsAppearance;
  String get paneAppearanceBlurb;
  String get appearanceThisTerminal;
  String get appearanceLanguage;
  String get appearanceTheme;
  String get themeSystem;
  String get themeLight;
  String get themeDark;
  String get themeSystemHint;
  String get backupLastCopy;
  String get backupNowNeedsPermission;
  String get manage;
  String get backToTill;
  String get paneStaff;
  String get paneStaffBlurb;

  /// The Sales tab's one pane: the order history, re-hosted (BO-2).
  String get paneSalesBlurb;

  // BO-6: the Reports tab — period, tiles, charts, terminals and insights.
  // Net sales, orders and the average are Home's words (`homeKpi…`), and the
  // table's gross, discounts and till are the day close's and the history's:
  // one figure, one word, on every tab that shows it.
  String get paneReportsBlurb;
  String get reportPeriodToday;
  String get reportPeriodWeek;
  String get reportPeriodMonth;
  String get reportPeriodCustom;
  String get reportVsPrevious;
  String get reportNoComparison;
  String get reportKpiRefunds;
  String reportRefundCount(int count);
  String get reportTrend;
  String get reportTopProducts;
  String get reportTopProductsNote;
  String get reportRankQuantity;
  String get reportRankAmount;
  String get reportColumnQuantity;
  String get reportColumnAmount;
  String get reportNoProducts;

  // ── profit ──
  String get profitTitle;
  String get profitColumnCost;
  String get profitColumnAmountNet;
  String get profitColumnProfit;
  String get profitColumnMargin;
  String get profitKpiProfit;
  String get profitKpiCoverage;
  String get profitUncostedRevenue;
  String get profitNoCostTag;
  String get profitNothingCosted;
  String get profitNote;
  String get profitTaxNote;
  String get profitCoverageNote;
  String get reportPayments;
  String get reportOnAccount;
  String get reportNoPayments;
  String get reportTerminals;
  String get reportBranchTotal;
  String get reportUnregistered;
  String get reportInsights;
  String get reportInsightBestDay;
  String get reportInsightTopTerminal;
  String get reportInsightGrowth;
  String get reportInsightsNone;
  String get reportUnavailable;
  String get reportNoDatabase;

  // ── Excel export (BO-11) ──────────────────────────────────────────
  // The button on Reports and on the Sales list, and the words inside the
  // file. The file's headings are the screen's own words wherever the screen
  // has one; these are only what a sheet needs that a screen does not say.
  String get exportExcel;
  String get exportExcelDialogTitle;
  String exportExcelSaved(String path);
  String exportExcelFailed(String reason);
  String get exportSheetSummary;
  String get exportPeriodFrom;
  String get exportPeriodTo;
  String get exportColumnFigure;
  String get exportColumnValue;
  String get exportColumnNote;
  String get exportColumnDate;
  String get exportColumnOccurredAt;
  String get exportColumnShare;
  String get exportColumnRank;
  String get exportColumnProduct;
  String get paneMenu;
  String get paneMenuBlurb;
  String get panePurchasing;
  String get panePurchasingBlurb;
  String get paneRoles;
  String get paneRolesBlurb;
  String get paneActivity;
  String get paneActivityBlurb;

  // ── Backup and restore ────────────────────────────────────────────
  // One contiguous block here and in each implementation below, so this lands
  // as a single insert rather than forty interleavings.
  String get paneBackup;
  String get paneBackupBlurb;
  String get backupSameDiskWarning;
  String get backupToolsMissing;
  String get backupToolsMissingHelp;
  String get backupSearchedIn;
  String get backupDestination;
  String get backupDestinationHint;
  String get backupTakeNow;
  String get backupTaking;
  String get backupAutomatic;
  String get backupAutomaticHint;
  String get backupHistory;
  String get backupNoneYet;
  String get backupNoVerifiedCopy;
  String backupLastVerified(String when);
  String backupStale(int days);
  String get backupOutcomeVerified;
  String get backupOutcomeUnverified;
  String get backupOutcomeFailed;
  String get backupTriggerManual;
  String get backupTriggerDayClose;
  String get backupFailureToolsMissing;
  String get backupFailureDestinationUnwritable;
  String get backupFailureDumpRefused;
  String get backupFailureArchiveUnreadable;
  String get backupFailureArchiveIncomplete;
  String backupTablesFound(int count);
  String get backupRestoreAction;
  String backupRestoreTitle(String when);
  String get backupRestoreBlocked;
  String restoreBlockerOpenShifts(int count);
  String restoreBlockerOpenDay(int count);
  String restoreBlockerPendingSync(int count);
  String backupRestorePendingSyncWarning(int count);
  String backupRestoreHeldSyncWarning(int count);
  String backupRestoreOrdersLost(int count, String value);
  String get backupRestoreEverythingElseLost;
  String get backupRestoreNoWayBack;
  String get backupRestoreConfirm;
  String get backupRestoreKeep;
  String get backupRestoreDone;
  String backupRestoreFailed(String detail);
  String backupRestoreSafetyCopyKept(String folder);
  String backupRestoreSnapshotFailed(String reason);
  String get backupAccount;
  String get backupAccountHint;
  String get backupAccountStored;
  String get backupAccountMissing;
  String get backupAccountSaved;
  String get backupCopyAction;
  String backupCopyDone(String path);
  String backupCopyFailed(String detail);
  String get backupRestoreFromFile;
  String get backupFileGone;
  String get backupOpenPane;
  String get backupDayCloseWorking;
  String get backupDayCloseFailed;
  String get actBackupTaken;
  String get actBackupRestored;
  String get actAdminEntered;
  String get actAdminExited;
  String get actAdminTimedOut;
  String get actAdminRefused;
  String get actAdminLockedOut;
  String get actSyncRecordReleased;
  String get actLanEncryptionChanged;

  // ── Admin Mode ────────────────────────────────────────────────────────────
  //
  // The back office as a session: a hidden shortcut, a username and PIN, and
  // a lock when nobody has touched it for a while.
  /// The header inside Admin Mode: the page's own name, and nothing else.
  ///
  /// It was "XOrder POS › Admin › page" — the owner disliked it (15 Sep 2026):
  /// the product is on the window, the bar's menus and the Exit button
  /// already say where you are, and "المسؤول" was a third word for the back
  /// office. The tab strip that also said so went the same day, which leaves
  /// this the one thing on the screen naming the page.
  String adminTitle(String pane);
  String get exitAdminMode;

  /// The window bar's one-word way out of Admin Mode: the same act as
  /// [exitAdminMode], worded for a bar that has no room for a sentence.
  String get logOut;
  String get adminSignInTitle;
  String adminSignInHelp(int minutes);
  String get yourPin;
  String get openAdminMode;

  /// One refusal for every way of being wrong — an unknown username, a wrong
  /// password, a PIN for an account that has a password, and the right
  /// secret from somebody without `admin.enter` all read the same, so the
  /// form is no way of finding out who may get in.
  String get adminSignInRefused;

  /// The same refusal, and how many more tries this terminal allows before
  /// the door shuts for a while — the shape the supervisor's keypad uses.
  String adminSignInAttemptsLeft(int attempts);

  /// Too many wrong tries: nothing is checked until the wait is over.
  String adminSignInLockedOut(int seconds);

  /// Asked once per till, and only of somebody whose username and PIN already
  /// got them in: installs from before Admin Mode never kept this password.
  String get adminDatabasePasswordNeeded;
  String get adminDatabasePasswordRefused;

  // ── Admin Mode password (ADR-006b slice D) ────────────────────────────
  /// The door's secret field. A password — or, the one time somebody has
  /// none yet, their PIN; [adminPasswordFirstTime] says so under it.
  String get adminPasswordLabel;
  String get adminPasswordFirstTime;

  /// The step a PIN-only account is held at until it chooses a password.
  String get adminSetPasswordTitle;
  String adminSetPasswordHelp(int minLength);
  String get adminNewPassword;
  String get adminConfirmPassword;
  String get adminSavePassword;
  String get adminPasswordStepExpired;

  /// Why a new password was refused — see `AdminText.passwordProblem`.
  String get passwordSameAsPin;
  String passwordTooShort(int minLength);
  String passwordTooLong(int maxLength);
  String get passwordSameAsUsername;
  String get passwordsDoNotMatch;

  /// The technician's way back in when the owner's password is forgotten.
  String get technicianResetLink;
  String get technicianResetTitle;
  String get technicianResetHelp;
  String get technicianResetAction;
  String technicianResetDone(String name);
  String get technicianResetNobody;

  /// Management › Staff: taking somebody's password away.
  String get clearPasswordAction;
  String clearPasswordTitle(String name);
  String get clearPasswordConsequence;
  String get keepPassword;
  String get passwordSetLabel;
  String get refusalOwnerPasswordIsTheirs;
  String get actStaffPasswordSet;
  String get actStaffPasswordCleared;
  // ── end of the Admin Mode password block ──────────────────────────────
  String adminLockedAfter(int minutes);
  String get adminModeSettingsHint;
  String get adminLockAfter;
  String adminMinutes(int minutes);
  String get adminShortcut;
  // ── end of the backup block ────────────────────────────────────
  String get backOfficePassword;
  String get backOfficeUnreachable;
  String get backOfficeRefused;
  String get checking;

  // Staff pane.
  String get addSomebody;
  String staffCount(int active, int total);

  /// The same line on a till whose licence caps user accounts. States the cap
  /// where the count already is, so a manager sees the ceiling coming instead
  /// of meeting it as a refusal halfway through hiring somebody.
  String staffCountLicensed(int active, int total, int licensed);
  String get notSaved;
  String get close;
  String get settingsOrders;
  String get settingsPrinter;
  // Waiter handhelds (waiter-app, WA1).
  String get settingsWaiterDevices;
  String get waiterDevicesTitle;
  String get waiterDevicesIntro;
  String get waiterDevicesUnavailable;
  String get waiterLinkOn;
  String get waiterLinkOff;
  String get waiterLinkTurnOn;
  String get waiterLinkTurnOff;
  String get waiterLinkAddress;
  String get waiterSignInHelp;
  String get waiterDevicesNone;
  String get waiterCertificateTitle;
  String get waiterCertificateHelp;
  String get waiterDeviceRevoke;
  String get waiterDeviceRevoked;
  String waiterDeviceLastSeen(String when);
  String waiterLinkFailed(String error);
  String get settingsAbout;
  String get printerSettingsTitle;
  String get printerNoneChosen;
  String get aboutBusiness;
  String get ownerRoleName;
  String get poweredBy;
  String get aboutBranch;
  String get aboutDevice;
  String aboutVersionLine(String version);
  String get aboutTechnical;
  String get aboutDeviceId;
  String get aboutDatabaseHost;
  String get aboutCopyDeviceId;
  String get aboutCopied;
  String aboutCopyright(int year);
  String get aboutDatabase;

  // Back office › System › Sync.
  String get paneSync;
  String get paneSyncBlurb;
  String get syncOfflineTill;
  String get syncBranchServer;

  // Back office › System › Sync › Held sync items (D1/D2/D13).
  String get heldSyncTitle;
  String get heldSyncBlurb;
  String get heldSyncNone;
  String get heldSyncRetry;
  String get heldSyncReleased;
  String get heldSyncNotYours;
  String get heldSyncAttempts;
  String get heldSyncRetryFailed;
  String get heldKindSale;
  String get heldKindShiftOpen;
  String get heldKindShiftClose;
  String get heldKindCashMovement;
  String get heldKindRefund;
  String get heldKindCustomer;
  String get heldKindOther;
  String get quarantineValidationFailed;
  String get quarantineIdempotencyPayloadMismatch;
  String get quarantineMenuItemNotFound;
  String get quarantineBranchNotInTenant;
  String get quarantineCustomerNotFound;
  String get quarantineRefundExceedsSold;
  String get quarantineSaleNeverQueued;
  String get quarantineRefundHasNoLines;
  String get quarantineTenderNotFromPlatform;
  String get quarantineLocalSourceMissing;
  String get quarantineFreeBillSettleHeld;
  String get quarantineFreeBillCheckChanged;
  String get quarantineUnknown;

  // Back office › Settings › Printer & cash drawer.
  String get printerNotYours;
  String get printerSaved;

  // Back office › Settings › User.
  String get paneUser;
  String get paneUserBlurb;
  String get userNameLabel;
  String get userRole;
  String get userNoRole;
  String get userPermissions;
  String get userSeeRoles;
  String get userExitHint;

  // Back office: the owner's map's items `pos/ia-screens` built, as the
  // header and the bar name them.
  String get paneReturns;
  String get paneShifts;
  String get paneWaiterShifts;
  String get paneSettlements;
  String get panePrinterBlurb;
  String get paneAbout;
  String get paneAboutBlurb;
  String get receiptPreviewAction;
  String get receiptPreviewNote;
  String get paneUnits;
  String get paneUnitsBlurb;

  // CB-09: on a cloud till the platform authors buying and stock.
  String get purchasingComesFromPlatform;
  String get purchasingOnPlatformEntry;
  String get unitNew;
  String get unitEdit;
  String get unitNameEn;
  String get unitNameAr;
  String get unitCode;
  String get unitCodeHelp;
  String get unitEtaCode;
  String get unitEtaCodeHelp;
  String get unitAllowsFraction;
  String get unitAllowsFractionHelp;
  String get unitFractionChip;
  String get unitActive;
  String get unitRetired;
  String get actUnitSaved;
  String get paneItems;
  String get paneItemsBlurb;
  String get itemNew;
  String get itemEdit;
  String get itemName;
  String get itemNameAr;
  String get itemUnit;
  String get itemOnMenu;
  String get itemOnMenuHint;
  String get itemsEmpty;
  String get fieldTrackStock;
  String get fieldTrackStockHint;
  String get actStockItemSaved;
  String get paneStock;
  String get paneStockBlurb;
  String get stockColumnItem;
  String get stockColumnOnHand;
  String get stockColumnAvgCost;
  String get stockColumnValue;
  String get stockNoCostNote;
  String stockExcludesUncosted(int count);
  String get paneCustomers;
  String get paneCustomersBlurb;
  String get customersSearchHint;
  String get customersNone;
  String get customersNoMatch;
  String get customersColumnCustomer;
  String get customersColumnOrders;
  String get customersColumnSpent;
  String get customersColumnLast;
  String get customersNever;
  String get customersDetailAverage;
  String get customersDetailRefunded;
  String get customersDetailRecent;
  String get customersNoOrders;
  String get customersPhone;
  String get customersEmail;
  String get customersAddress;
  String get customersNote;
  String get customersBranchOnly;
  String get financeProfitLoss;
  String get financeProfitLossBlurb;
  String get plSales;
  String get plTax;
  String get plRevenue;
  String get plCostOfGoods;
  String get plGrossProfit;
  String get plGrossProfitPartial;
  String get plExpenses;
  String get plOperatingResult;
  String get plOperatingResultPartial;
  String get plLeavesOut;
  String get plCaveatNoCost;
  String get plCaveatSupplier;
  String get plCaveatRent;
  String get plCaveatService;
  String get plPaidToSuppliers;
  String get plSuppliersUnread;
  String plMargin(String share);
  String plCostedShare(String share);
  String get stockSetCost;
  String get stockOpeningCostField;
  String get stockOpeningCostHint;
  String get refusalOpeningCostNotPositive;
  String get refusalOpeningCostAlreadyCosted;
  String get refusalOpeningCostItemUnknown;
  String get actStockCostSet;
  String stockOpeningCostTitle(String item);
  String stockTotalValue(String amount);
  String get stockEmpty;
  String get purchaseUnit;
  String purchaseAddAsItem(String name);
  String get you;
  String extraCapabilities(int count);
  String get resetPin;
  String newPinFor(String name);
  String get disable;
  String get enable;
  String get noRole;
  String get fieldName;
  String get fieldUsername;
  String get fieldPin;
  String get fieldRole;

  // BO-7: Settings › Users — tiles, filters, table and the role matrix.
  String get usersKpiStaff;
  String get usersKpiActive;

  /// Under the active count: its share of every account, disabled included.
  String usersActiveShare(int percent);
  String get usersKpiShifts;
  String get usersKpiShiftsNote;
  String get usersKpiRoles;
  String get staffStatusAll;
  String get staffStatusActive;
  String get staffStatusDisabled;
  String get usersAllRoles;
  String get usersSearchHint;
  String get usersColumnStatus;

  /// "Last shift", never "last login": no sign-in is recorded, and a column
  /// that says login and shows shifts would be wrong about every cashier who
  /// signed in and sold without opening a drawer.
  String get usersColumnLastShift;
  String get usersOnShiftNow;
  String get usersNeverOnShift;
  String get usersNoneMatch;
  String get manageRoles;
  String get roleMatrixTitle;

  /// Under the matrix: it counts role grants, not what one person may do.
  String get roleMatrixNote;
  String get add;
  String get setPin;
  String get nameAndUsernameRequired;

  // Roles pane.
  String get noRolesYet;
  String permissionCount(int held, int total);
  String get createdByInstaller;
  String get discard;
  String get save;

  // Activity pane.
  String get nothingRecordedYet;

  /// Both names when a permission was lent. Which is which is the whole
  /// reason the approver is stored separately from the actor.
  String approvedByLine(String actor, String approver);

  // Supervisor override.
  String get supervisorApproval;
  String get notPermittedTitle;
  String notPermittedBody(String capability);

  // ── Management: the menu pane ─────────────────────────────────────────────
  String get menuComesFromPlatform;
  String menuSummary(int categories, int items);
  String get noCategoriesYet;
  String get nothingInCategoryYet;

  /// How many items one section holds, under its name on the Sections page and
  /// in the Menu page's header for it.
  String sectionItemCount(int count);

  /// The Sections page's one-line description: sections only, items live on the
  /// Menu page.
  String get paneSectionsBlurb;
  String get addCategory;
  String get addItem;
  String get rename;
  String get takeOffTheRail;
  String get putBackOnTheRail;
  String deleteSectionTitle(String name);
  String get edit;
  String get offSale;
  String get backOnSale;
  String get newCategory;
  String get renameCategory;
  String get newItem;
  String get editItem;
  String get fieldNameArabic;
  String get fieldPrice;
  String get fieldSku;

  /// A field label with "optional" appended. One string rather than a label
  /// plus a suffix at the call site: the separator and the side the word falls
  /// on are both part of it, and neither survives being assembled in a widget.
  String optionalField(String label);
  String get fieldOfferPrice;
  String get rateIsNotANumber;
  String get priceIsNotANumber;
  String get offerPriceIsNotANumber;

  // ── Management: sizes and extras ──────────────────────────────────────────
  // The cloud dashboard's words, in both languages, taken from its i18n file
  // (`item.*`, `extras.*`) rather than rewritten: the owner's instruction is
  // that the desktop and the cloud say the same thing, and a manager who uses
  // both should not have to learn two names for one switch. Its "(s)" plurals
  // are kept as it writes them for the same reason.
  String get extrasTitle;
  String get extrasSubtitle;
  String get extrasNew;
  String get extrasEdit;
  String get extrasNone;
  String extrasUsedBy(int n);
  String get extrasNotUsed;
  String extrasDeleteWarning(int n);
  String extrasOptionsSummary(int n);
  String get extrasApplyTo;
  String get extrasScopeItems;
  String get extrasScopeItemsHint;
  String get extrasScopeCategories;
  String get extrasScopeAll;
  String get extrasPickCategories;
  String extrasAppliesCategories(int n);
  String get extrasLibraryNameEn;
  String get extrasLibraryNameAr;
  String get extrasLibraryNameHint;
  String get extrasMenuNameEn;
  String get extrasMenuNameAr;
  String get extrasLibraryName;
  String get extrasMenuName;
  String get extrasMenuNamePlaceholder;
  String get extrasMenuNameHint;
  String extrasShownAs(String name);
  String get itemOptions;
  String get itemNoOptions;
  String get itemAddGroup;
  String get itemGroupNameEn;
  String get itemGroupNameAr;
  String get itemRequired;
  String get itemVariant;
  String get itemVariantHint;
  String get itemPricedBySize;
  String get itemDefaultSize;
  String get itemOptionDiscount;
  String get itemOptionDiscountHint;
  String get itemMaxSelect;
  String get itemOptionEn;
  String get itemOptionAr;
  String get itemAddOption;
  String get itemAddFromLibrary;
  String get itemFromLibrary;
  String get itemLibraryEmpty;
  String get itemManageLibrary;
  String get deleteLabel;
  String get deleteConfirmGeneric;
  String get savingLabel;

  // Why a size or extra was refused. See `OptionGroupProblem`.

  // ── combos ──
  String get combosTitle;
  String get combosSubtitle;
  String get combosNew;
  String get combosEdit;
  String get combosNone;
  String get comboName;
  String get comboPrice;
  String get comboCategory;
  String get comboSku;
  String get comboAvailable;
  String get comboAvailableHint;
  String get comboChoices;
  String get comboAddGroup;
  String get comboGroupName;
  String get comboMinSelect;
  String get comboMaxSelect;
  String get comboAddOption;
  String get comboOptionProduct;
  String get comboOptionDelta;
  String get comboRemove;
  String get comboRetired;
  String get refusalComboNameMissing;
  String get refusalComboCategoryMissing;
  String get refusalComboPriceNegative;
  String get refusalComboNoGroups;
  String get refusalComboGroupNameMissing;
  String get refusalComboGroupEmpty;
  String get refusalComboSelectionRange;
  String get refusalComboMinAboveOptions;
  String get refusalComboDuplicateOption;
  String get refusalComboDeltaNegative;
  String get refusalComboCategoryUnknown;
  String get refusalComboTaxGroupUnknown;
  String get refusalComboProductUnknown;
  String get refusalComboSkuTaken;
  String comboGroupsSummary(int groups, int options);

  String get refusalGroupNameMissing;
  String get refusalGroupScopeNeedsLibrary;
  String get refusalGroupCategoriesMissing;
  String refusalGroupChoicesOutOfRange(int max);
  String get refusalGroupNegativeCounts;
  String get refusalGroupNeedsMoreThanAllows;
  String refusalGroupTooManyOptions(int max);
  String get refusalGroupRequiredButEmpty;
  String get refusalOptionNameMissing;
  String get refusalOptionTwice;
  String get refusalOptionNegativePrice;
  String get refusalOptionSaleNotBelowPrice;
  String get refusalGroupTwice;
  String get refusalGroupTypedOnAnotherItem;
  String refusalGroupNotInLibrary(String name);
  String refusalGroupAlreadyReaches(String name);
  String refusalGroupSecondSizes(int count, String names);
  String refusalGroupWouldGiveSecondSizes(String item);
  String get refusalGroupBelongsToOneItem;
  String get refusalGroupBelongsToLibrary;
  String get refusalGroupForeignOption;
  String get refusalGroupForeignCategory;

  // Why an item or a category was refused. See `CatalogProblem`.
  String get refusalItemNameMissing;
  String get refusalOfferAbovePrice;
  String get refusalCategoryNameMissing;
  String get refusalSkuTaken;
  String get refusalCategoryUnavailable;
  String get refusalCategoryHasItems;

  /// A save that failed for a reason this screen has no sentence for. Said
  /// instead of leaving the editor frozen on "Saving…".
  String get refusalSaveFailed;

  // ── Reasons ───────────────────────────────────────────────────────────────
  // The chrome around the reason picker. The reasons THEMSELVES are rows in
  // `pos_reason_codes` and are named by the business in both languages —
  // translating them here would mean a business's own wording could not
  // survive a language switch.
  String get reasonRequiredBadge;
  String get reasonOptionalBadge;
  String get reasonNote;
  String get reasonNoteHint;
  String get reasonRequiredHelp;
  String get reasonOptionalHelp;
  String get reasonNeedsNoteHelp;

  // ── Irreversible acts ─────────────────────────────────────────────────────
  String get cannotBeUndone;
  String get amountMicroLabel;

  /// The keyboard contract, stated under the buttons. A person who has just
  /// been told an act cannot be undone should not have to discover by pressing
  /// something which key does what.
  String get destructiveKeyHint;

  // ── Manager approval ──────────────────────────────────────────────────────
  String get approvalRequired;
  String get approvalAction;
  String get approvalRequestedBy;
  String get approvalPin;
  String get approvalAboveLimit;
  String get approvalDone;

  /// How many tries are left before the keypad stops accepting. Pluralised,
  /// because "1 attempts left" is the kind of detail that makes a person
  /// distrust everything else on the screen.
  String wrongPinAttemptsLeft(int attempts);

  /// Names **both** people. An approval that records only the manager cannot
  /// answer "who asked for this", which is the question a month-end review
  /// actually asks.
  String approvalRecorded(String approver, String requester);

  // ── Discounts ─────────────────────────────────────────────────────────────
  String get discountTitle;
  String get discountWholeOrder;
  String get discountThisLine;
  String get discountPresets;
  String get discountCustom;
  String get discountPercent;
  String get discountAmount;
  String get discountNoneOffered;
  String get discountRemove;
  String get discountApplyAction;
  String get discountNewTotal;
  String get discountNotApplicable;
  String get discountNeedsCustomer;
  String get discountAlreadyOn;
  String get discountNothingToDiscount;

  /// The manager-approval sentence, with both figures. A supervisor told only
  /// "above the limit" has to ask two questions before deciding.
  String discountAboveLimitNote(String limit, String requested);

  /// What the supervisor is being asked to approve, in words.
  String discountApprovalAct(String amount);

  /// Short enough for a cart line: "approved by Hana M.".
  String approvedByShort(String approver);

  // ── Cancelling and voiding a line ─────────────────────────────────────────
  String get cancelLineAction;
  String get voidLineAction;
  String get keepLineAction;
  String get lineVoidedChip;
  String get cancelLineNothingMade;

  /// The question, naming the item. Two different questions on purpose: one is
  /// routine, the other is waste.
  String cancelLineTitle(String item);
  String voidLineTitle(String item);

  /// What voiding a cooked line actually does, in the order the handoff sets:
  /// what happens · what it does to work already done · what cannot be undone.
  String voidLineConsequenceRemoved(String amount);
  String get voidLineConsequenceKitchen;
  String get voidLineConsequenceIrreversible;

  // ── Voiding a whole order ─────────────────────────────────────────────────
  String get voidOrderAction;
  String get keepOrderAction;
  String get clearTicketTitle;
  String get clearTicketNothingSent;
  String voidLosesPayment(String paid);
  String voidOrderTitle(String reference);
  String voidOrderConsequenceBill(String amount);
  String get voidOrderConsequenceKitchen;
  String get voidOrderConsequenceRecorded;

  /// Shown after the void, naming what it was recorded as. A cashier who is
  /// told "done" and nothing else has no way to find it again.
  String voidOrderRecorded(String invoice);

  /// The write failed and the ticket is deliberately still on screen.
  String get voidCouldNotBeRecorded;

  // ── Order history ─────────────────────────────────────────────────────────
  String get orderHistoryTitle;

  /// Says what slice is on screen. A list that shows "today" without saying so
  /// looks like a list of everything, and somebody hunting last week's receipt
  /// concludes it is gone.
  String get orderHistoryToday;
  String get orderHistoryLast7Days;
  String get orderHistoryLast30Days;
  String get orderHistorySearchHint;
  String get orderHistoryEveryone;
  String orderHistoryCount(int count);

  // The strip over the list (BO-3). Each figure carries a line saying what it
  // leaves out, because four numbers that do not add up to each other are
  // otherwise a report somebody rings about.
  String get orderSummaryTotal;

  /// Voided and fully refunded sales are struck through on the list and left
  /// out of the total.
  String get orderSummaryTotalNote;
  String get orderSummaryCount;

  /// How many of the invoices counted are struck through. [count] > 0.
  String orderSummaryCountDead(int count);
  String get orderSummaryPaid;
  String get orderSummaryPaidNote;
  String get orderSummaryOutstanding;
  String get orderSummaryOutstandingNote;

  // The pager under the list: "Showing 51–100 of 213". Words and figures are
  // separate pieces, never one interpolated sentence, so each figure is its
  // own left-to-right run inside an Arabic line.
  String get orderPagerShowing;
  String get orderPagerOf;
  String get orderPagerPrevious;
  String get orderPagerNext;
  String get orderHistoryEmpty;
  String get orderHistoryEmptyFiltered;
  String get orderHistoryClearFilters;
  String get orderHistoryPickAnOrder;
  String get orderHistoryUnavailable;

  /// The person at the till may not browse the branch's orders.
  String get orderHistoryNotPermitted;

  // Column headings.
  String get orderColumnInvoice;
  String get orderColumnTime;
  String get orderColumnType;
  String get orderColumnWhere;
  String get orderColumnStaff;
  String get orderColumnTotal;
  String get orderColumnStatus;

  // Detail pane.
  String get orderDetailLines;
  String get orderDetailPayments;
  String get orderDetailDiscounts;
  String get orderDetailNoPayments;
  String get orderDetailSubtotal;
  String get orderDetailDiscount;
  String get orderDetailService;
  String get orderDetailVat;
  String get orderDetailTotal;
  String get orderDetailServedBy;

  /// Every order written before the till recorded a seller.
  String get orderDetailServedByUnknown;
  String orderDetailVoidedBy(String name);
  String get orderDetailVoidedLine;
  String orderDetailGuests(int count);
  String orderDetailApprovedBy(String name);

  // Sales list and sale details (plan 17 S1).
  String get orderColumnPayment;

  /// The methods a sale was paid in, every one of a split bill (BO-2) —
  /// beside [orderColumnPayment], which says where the money stands.
  String get orderColumnMethod;

  /// The till that rang the sale up (BO-2).
  String get orderColumnTerminal;
  String get orderHistoryEveryMethod;
  String get orderHistoryEveryTerminal;

  /// The list is narrowed to the viewer's own sales because they do not hold
  /// `order.view_all`. Said on screen, or a cashier concludes the rest of the
  /// day's sales are missing.
  String get orderHistoryOwnSalesOnly;

  /// `served_by` before [reliableFrom] credited shared-PIN sales to one person.
  /// [reliableFrom] is a Latin-digit date in both languages.
  String orderHistoryAttributionCaveat(String reliableFrom);

  // Sales › Returns (المرتجعات): one row per refund. The refund's number and
  // every figure are drawn apart from these words, in mono, so no number sits
  // inside an Arabic sentence.
  String get returnsSearchHint;
  String returnsCount(int count);
  String get returnsSummaryCount;
  String get returnsSummaryTotal;
  String get returnsSummaryTotalNote;
  String get returnsEmpty;
  String get returnsEmptyFiltered;
  String get returnsUnavailable;
  String get returnsPickARefund;
  String get returnColumnRefund;
  String get returnColumnInvoice;
  String get returnColumnCashier;
  String get returnColumnReason;
  String get returnColumnLines;
  String get returnColumnAmount;

  /// The way from a refund to the sale it gave money back on, in Orders.
  String get returnDetailOpenSale;

  /// A refund that names no items — an amount against the bill as a whole.
  String get returnDetailAmountOnly;
  String get returnDetailReturnedTo;

  /// `RefundKind`, by `refundKindLabel` — never the wire word.
  String get refundKindFull;
  String get refundKindPartial;

  // Sales › Cancelled orders (الطلبات الملغاة): the list under
  // `HistoryPreset.voided`, with who voided each sale, when and why.
  String get orderColumnVoidReason;
  String get orderColumnVoidedBy;
  String get orderColumnVoidedAt;
  String get voidedSummaryCount;
  String get voidedSummaryTotal;
  String get voidedSummaryTotalNote;
  String get voidedOrdersEmpty;
  /// Followed by the date in mono, never interpolated: a date inside an
  /// Arabic sentence is one bidi run away from reading backwards.
  String get orderDetailBusinessDay;
  String get orderDetailTerminal;
  String get orderDetailActivity;
  String get saleEventPrinted;
  String get saleEventPrintPending;
  String get saleEventReprinted;
  String get saleEventReprintPending;
  String get saleEventReprintRequested;
  String get saleEventVoided;
  String get saleEventRefunded;
  String get paymentStatusUnpaid;
  String get paymentStatusPartiallyPaid;
  String get paymentStatusPaid;
  String get paymentStatusPartiallyRefunded;
  String get paymentStatusRefunded;

  // Status names, in the order they appear in `OrderStatus`.
  String get orderStatusDraft;
  String get orderStatusOpen;
  String get orderStatusSentToKitchen;
  String get orderStatusReady;
  String get orderStatusPaid;
  String get orderStatusClosed;
  String get orderStatusVoided;
  String get orderStatusCancelled;
  String get orderStatusRefunded;
  String get orderStatusPartiallyRefunded;

  // ── Refunds ───────────────────────────────────────────────────────────────
  String get refundAction;
  String refundTitle(String invoice);

  /// The number shown at every step. §18 is explicit that the remaining
  /// refundable value must be visible throughout — a cashier who cannot see it
  /// finds out they have over-refunded when the till refuses.
  String get refundRemaining;
  String get refundByItems;
  String get refundByAmount;
  String get refundAmountLabel;
  String get refundReturnTo;
  String get refundSubtotal;
  String get refundDiscount;
  String get refundService;
  String get refundVat;
  String get refundTotal;
  String refundConfirm(String amount);
  String get refundNothingSelected;
  String get refundAlreadyRefunded;
  String refundIssued(String amount);
  String get refundCouldNotBeIssued;
  String get refundNeedsApproval;
  String get refundItemsRemaining;

  /// Why the flow is not offered at all.
  String get refundDisabled;
  String refundOutsideWindow(String window);
  String get refundNothingLeft;
  String refundMoreThanRemains(int asked, int remaining);
  String refundAboveLimit(String limit);
  String refundAboveRemaining(String remaining);
  String get refundReasonNeeded;
  String get refundTenderNeeded;
  String get refundReceiptRequiredNote;

  /// The window names, for the sentence that says why a sale is too old.
  String get refundWindowSameShift;
  String get refundWindowSameDay;
  String get refundWindow7Days;
  String get refundWindow30Days;
  String get refundWindowUnlimited;

  /// Refunds already issued against an order, shown in its detail pane.
  String get refundsAlreadyGiven;
  String refundGivenBy(String name);

  // ── Price override ────────────────────────────────────────────────────────
  String get priceOverrideAction;

  /// The chip on a repriced cart line. Mono, short, and not a sentence.
  String get priceOverrideChip;
  String priceOverrideTitle(String item);
  String get priceOverrideMenuPrice;
  String get priceOverrideNewPrice;
  String get priceOverrideLineTotal;
  String get priceOverrideRestore;
  String get priceOverrideNothingSelected;
  String get priceOverrideUnchanged;
  String get priceOverrideBelowZero;

  /// Why a supervisor is being asked. A price override past the ceiling is the
  /// same act as a discount past it, and says so.
  String priceOverrideAboveLimit(String reduction, String limit);
  String priceOverrideApplied(String price);

  // ── Reprinting a receipt ──────────────────────────────────────────────────

  /// Stamped across the top of a reprinted slip. Uppercase, mono, boxed — it
  /// has to survive being photographed and photocopied.
  String get receiptReprintMark;

  /// Also on the slip, so a reprint cannot be used to claim a refund that has
  /// already been given.
  String receiptRefundedMark(String amount);

  String get receiptReprintAction;
  String receiptReprintTitle(String invoice);
  String get receiptReprintExplain;
  String get receiptReprintConfirm;

  /// The audit ledger could not be written, so nothing was printed. An
  /// unrecorded reprint is exactly the one somebody wanted.
  String get reprintCouldNotBeRecorded;

  // ── A line's note ─────────────────────────────────────────────────────────
  String lineNoteTitle(String item);
  String get lineNoteHint;

  // ── Combos (§17) ──────────────────────────────────────────────────────────
  String get comboBadge;
  String comboChoose(String group);
  String get comboAddToTicket;
  String comboPickMore(int count);
  String get comboIncluded;

  // ── Importing a menu from a spreadsheet ───────────────────────────────────
  // §17, §113 — the e-receipt queue.
  String get paneEta;
  String get paneEtaBlurb;
  String get etaQueueClear;
  String etaQueueOutstanding(int count);
  String etaQueueLate(int count);
  String etaQueueRejected(int count);
  String get etaQueueOldest;
  String get etaQueueExplain;
  String get etaColumnReceipt;
  String get etaColumnAge;
  String get etaColumnStatus;
  String etaAgeHours(int hours);
  String etaStatusLabel(String status);
  String get etaDueSoon;
  String get etaLate;
  String etaProblemProfile(int count);
  String etaProblemFailed(String detail);
  String get etaReconcileNow;
  String etaReconcileDone(int sales, int refunds, int waiting);
  String get etaOpenPane;

  // §17, §113 — who the receipt says sold the food.
  String get paneReceiptBlurb;
  String get receiptProfileExplain;

  /// CB-08: on a cloud till the platform authors the legal identity, so the
  /// pane reads it and says where it is typed.
  String get receiptProfileComesFromPlatform;
  String get receiptProfileOnThePaper;
  String get receiptProfileForTheAuthority;
  String get receiptProfileSave;
  String get receiptProfileSaved;
  String get receiptProfileNoDatabase;
  String get receiptEtaReady;
  String get receiptEtaIncomplete;
  String get receiptEtaNotSetUp;
  String get receiptTradeName;
  String get receiptPhone;
  String get receiptHeaderNote;
  String get receiptFooterNote;
  String get receiptRegistrationNumber;
  String get receiptActivityCode;
  String get receiptBranchCode;
  String get receiptBranchAddress;
  String get receiptCountry;
  String get receiptGovernorate;
  String get receiptCity;
  String get receiptStreet;
  String get receiptBuildingNumber;
  String get receiptPostalCode;
  String get receiptFloor;
  String get receiptRoom;
  String get receiptLandmark;

  String get menuImportAction;
  String get menuImportTitle;
  String get menuImportExplain;
  String get menuImportChooseFile;
  String get menuImportReading;
  String menuImportWillCreate(int count);
  String menuImportWillUpdate(int count);
  String menuImportUnchanged(int count);
  String menuImportNewCategories(String names);
  String get menuImportNothingToDo;
  String get menuImportProblemsTitle;
  String menuImportProblemsCount(int count);

  /// A spreadsheet line, numbered as the spreadsheet numbers it.
  String menuImportLine(int lineNumber);
  String get menuImportNeverDeletes;
  String menuImportApply(int count);
  String menuImportDone(int created, int updated);

  // ── §27's expanded cash-up ────────────────────────────────────────────────
  String get zSubtotal;
  String get zDiscounts;
  String get zService;
  String get zVat;
  String get zRefunds;
  String get zVoids;
  String get zNet;
  String get zCashIn;
  String get zCashOut;
  String get zDrawerOpens;
  String get zVariance;

  /// Shown in place of the expected figure while a blind count is in progress.
  String get zHiddenUntilCounted;

  /// In place of the expected figure AFTER the count, under the strict blind
  /// policy, for somebody who may not see the variance (XORD-134). Not
  /// [zHiddenUntilCounted]: the count is done by then.
  String get zShownToSupervisor;

  /// The heading after a close whose result is withheld from the person who
  /// counted (strict blind policy): neither "balances" nor the variance.
  String get closedCountRecorded;

  // ── Money in and out of the drawer (§22) ──────────────────────────────────
  String get payInTitle;
  String get payOutTitle;
  String get payInAction;
  String get payOutAction;
  String get cashAmountLabel;
  String get cashNothingEntered;
  String cashAboveCeiling(String ceiling);
  String get cashRecorded;
  String get cashCouldNotBeRecorded;
  String get cashNoOpenShift;

  // ── Opening the drawer with no sale (§23) ─────────────────────────────────
  String get drawerOpenTitle;
  String get drawerOpenExplain;
  String get drawerOpenAction;
  String get drawerOpened;
  String get drawerCouldNotOpen;

  // ── The trading day (§28) ─────────────────────────────────────────────────
  String get dayCloseTitle;
  String dayCloseFor(String date);
  String get dayCloseNothingOpen;
  String get dayCloseClear;
  String get dayCloseBlockersTitle;
  String dayBlockerOpenShifts(int count);
  /// Seated tables and held tickets together: both are money the till has
  /// taken responsibility for and not yet collected.
  String dayBlockerParkedTickets(int count);
  String dayBlockerUnpaidOrders(int count);
  String get dayCloseAction;
  String get dayForceCloseAction;
  String get dayForceReasonLabel;
  String dayClosed(String gross);

  /// A trading day opened on an earlier date is still open (nobody closed the
  /// night). [date] is `YYYY-MM-DD`. Sales keep going into it until somebody
  /// closes it from the start screen.
  String dayStillOpenFrom(String date);

  /// The same two facts in a few words, for the status bar under every screen:
  /// the full sentences above are its tooltip.
  String dayStillOpenShort(String date);
  String dayClosedTodayShort(String date);

  /// Selling after [date]'s business day was closed: these sales are not filed
  /// under any day.
  String dayClosedTodayNotice(String date);
  String get dayCouldNotBeClosed;
  String get dayGross;
}

/// English. The reference wording — the Arabic below is a translation of this,
/// not of an earlier draft of it.
final class EnStrings extends AppStrings {
  const EnStrings();

  @override
  String get languageCode => 'en';
  @override
  TextDirection get direction => TextDirection.ltr;
  @override
  String get languageName => 'English';

  @override
  String get reasonRequiredBadge => 'REASON REQUIRED';
  @override
  String get reasonOptionalBadge => 'REASON OPTIONAL';
  @override
  String get reasonNote => 'NOTE';
  @override
  String get reasonNoteHint => 'Anything worth recording';
  @override
  String get reasonRequiredHelp => 'The reason will be recorded.';
  @override
  String get reasonOptionalHelp => 'Optional. What you write is saved.';
  @override
  String get reasonNeedsNoteHelp => 'This reason needs a note.';
  @override
  String get cannotBeUndone => 'CANNOT BE UNDONE';
  @override
  String get amountMicroLabel => 'AMOUNT';
  @override
  String get destructiveKeyHint => 'Press Esc to go back';
  @override
  String get approvalRequired => 'APPROVAL REQUIRED';
  @override
  String get approvalAction => 'ACTION';
  @override
  String get approvalRequestedBy => 'REQUESTED BY';
  @override
  String get approvalPin => 'MANAGER PIN';
  @override
  String get approvalAboveLimit => 'Above the limit';
  @override
  String get approvalDone => 'Done';
  @override
  String wrongPinAttemptsLeft(int attempts) => attempts == 1
      ? 'Wrong PIN. One attempt left.'
      : 'Wrong PIN. $attempts attempts left.';
  @override
  String approvalRecorded(String approver, String requester) =>
      'Approved by $approver for $requester. Both names are recorded.';
  @override
  String get discountTitle => 'Discount';
  @override
  String get discountWholeOrder => 'Whole order';
  @override
  String get discountThisLine => 'This line';
  @override
  String get discountPresets => 'OFFERED HERE';
  @override
  String get discountCustom => 'OR TYPE ONE';
  @override
  String get discountPercent => 'Percent';
  @override
  String get discountAmount => 'Amount';
  @override
  String get discountNoneOffered =>
      'No discounts are set up. You can type one.';
  @override
  String get discountRemove => 'Remove discount';
  @override
  String get discountApplyAction => 'Apply discount';
  @override
  String get discountNewTotal => 'NEW TOTAL';
  @override
  String get discountNotApplicable =>
      'That discount is not offered on this order right now.';
  @override
  String get discountNeedsCustomer =>
      'That discount needs a customer on the order.';
  @override
  String get discountAlreadyOn =>
      'There is already a discount here. Remove it first.';
  @override
  String get discountNothingToDiscount => 'There is nothing to discount.';
  @override
  String discountAboveLimitNote(String limit, String requested) =>
      'The manual discount limit here is $limit. This discount is $requested.';
  @override
  String discountApprovalAct(String amount) => 'Discount $amount';
  @override
  String approvedByShort(String approver) => 'approved by $approver';
  @override
  String get cancelLineAction => 'Remove line';
  @override
  String get voidLineAction => 'Void line';
  @override
  String get keepLineAction => 'Keep it';
  @override
  String get lineVoidedChip => 'VOID';
  @override
  String get cancelLineNothingMade =>
      'Nothing has been made yet. The item is just removed.';
  @override
  String cancelLineTitle(String item) => 'Remove $item?';
  @override
  String voidLineTitle(String item) => 'Void $item?';
  @override
  String voidLineConsequenceRemoved(String amount) =>
      'The line comes off the bill and $amount is no longer charged.';
  @override
  String get voidLineConsequenceKitchen =>
      'The kitchen already made this. It will be recorded as waste.';
  @override
  String get voidLineConsequenceIrreversible =>
      'This can\'t be undone. The item stays on the bill, marked as voided.';
  @override
  String get voidOrderAction => 'Void order';
  @override
  String get keepOrderAction => 'Keep order';
  @override
  String get clearTicketTitle => 'Void this order?';
  @override
  String get clearTicketNothingSent =>
      'Nothing was sent to the kitchen. No record is kept.';
  @override
  String voidLosesPayment(String paid) =>
      '$paid is on this bill and may already be charged. Voiding does not '
      'return it. Return it on the bank machine or payment app.';
  @override
  String voidOrderTitle(String reference) => 'Void $reference?';
  @override
  String voidOrderConsequenceBill(String amount) =>
      'The whole bill of $amount is cancelled.';
  @override
  String get voidOrderConsequenceKitchen =>
      'Everything sent to the kitchen will be recorded as waste.';
  @override
  String get voidOrderConsequenceRecorded =>
      "This can't be undone. Your name and reason will be recorded.";
  @override
  String voidOrderRecorded(String invoice) => 'Voided and recorded as $invoice';
  @override
  String get voidCouldNotBeRecorded =>
      'Not voided. The order is still here. Try again.';

  @override
  String get orderHistoryTitle => 'Orders';
  @override
  String get orderHistoryToday => 'Today';
  @override
  String get orderHistoryLast7Days => 'Last 7 days';
  @override
  String get orderHistoryLast30Days => 'Last 30 days';
  @override
  String get orderHistorySearchHint => 'Invoice, table or customer';
  @override
  String get orderHistoryEveryone => 'Everyone';
  @override
  String orderHistoryCount(int count) =>
      count == 1 ? '1 order' : '$count orders';
  @override
  String get orderSummaryTotal => 'Total sales';
  @override
  String get orderSummaryTotalNote => 'Voided and refunded left out';
  @override
  String get orderSummaryCount => 'Invoices';
  @override
  String orderSummaryCountDead(int count) =>
      'Of which $count voided or refunded';
  @override
  String get orderSummaryPaid => 'Paid';
  @override
  String get orderSummaryPaidNote => 'Taken, before refunds';
  @override
  String get orderSummaryOutstanding => 'Outstanding';
  @override
  String get orderSummaryOutstandingNote => 'Owed on unpaid and part-paid sales';
  @override
  String get orderPagerShowing => 'Showing';
  @override
  String get orderPagerOf => 'of';
  @override
  String get orderPagerPrevious => 'Previous';
  @override
  String get orderPagerNext => 'Next';
  @override
  String get orderHistoryEmpty => 'No orders yet in this period.';
  @override
  String get orderHistoryEmptyFiltered => 'No orders match these filters.';
  @override
  String get orderHistoryClearFilters => 'Clear filters';
  @override
  String get orderHistoryPickAnOrder => 'Pick an order to see it.';
  @override
  String get orderHistoryUnavailable => 'Could not load the orders. Try again.';
  @override
  String get orderHistoryNotPermitted =>
      'You do not have permission to see the branch\'s orders.';
  @override
  String get orderColumnInvoice => 'Invoice';
  @override
  String get orderColumnTime => 'Time';
  @override
  String get orderColumnType => 'Type';
  @override
  String get orderColumnWhere => 'Table';
  @override
  String get orderColumnStaff => 'Staff';
  @override
  String get orderColumnTotal => 'Total';
  @override
  String get orderColumnStatus => 'Status';
  @override
  String get orderDetailLines => 'Items';
  @override
  String get orderDetailPayments => 'Paid with';
  @override
  String get orderDetailDiscounts => 'Discounts';
  @override
  String get orderDetailNoPayments => 'No payment was taken.';
  @override
  String get orderDetailSubtotal => 'Subtotal';
  @override
  String get orderDetailDiscount => 'Discount';
  @override
  String get orderDetailService => 'Service';
  @override
  String get orderDetailVat => 'VAT';
  @override
  String get orderDetailTotal => 'Total';
  @override
  String get orderDetailServedBy => 'Served by';
  @override
  String get orderDetailServedByUnknown => 'Not recorded';
  @override
  String orderDetailVoidedBy(String name) => 'Voided by $name';
  @override
  String get orderDetailVoidedLine => 'Voided';
  @override
  String orderDetailGuests(int count) => count == 1 ? '1 guest' : '$count guests';
  @override
  String orderDetailApprovedBy(String name) => 'Approved by $name';
  @override
  String get orderColumnPayment => 'Payment';
  @override
  String get orderColumnMethod => 'Paid with';
  @override
  String get orderColumnTerminal => 'Till';
  @override
  String get orderHistoryEveryMethod => 'Every payment method';
  @override
  String get orderHistoryEveryTerminal => 'Every till';
  @override
  String get orderHistoryOwnSalesOnly => 'Your sales only';
  @override
  String orderHistoryAttributionCaveat(String reliableFrom) =>
      'Cashier names are reliable only from $reliableFrom. Before that, '
      'people sharing a PIN had their sales recorded under one name.';
  @override
  String get returnsSearchHint => 'Refund no. or invoice';
  @override
  String returnsCount(int count) =>
      count == 1 ? '1 refund' : '$count refunds';
  @override
  String get returnsSummaryCount => 'Refunds';
  @override
  String get returnsSummaryTotal => 'Total refunded';
  @override
  String get returnsSummaryTotalNote => 'Given back, in every method';
  @override
  String get returnsEmpty => 'No refunds in this period.';
  @override
  String get returnsEmptyFiltered => 'No refunds match this search.';
  @override
  String get returnsUnavailable => 'Could not load the refunds. Try again.';
  @override
  String get returnsPickARefund => 'Pick a refund to see it.';
  @override
  String get returnColumnRefund => 'Refund';
  @override
  String get returnColumnInvoice => 'Original invoice';
  @override
  String get returnColumnCashier => 'Refunded by';
  @override
  String get returnColumnReason => 'Reason';
  @override
  String get returnColumnLines => 'Items';
  @override
  String get returnColumnAmount => 'Amount';
  @override
  String get returnDetailOpenSale => 'Open the sale';
  @override
  String get returnDetailAmountOnly =>
      'Refunded from the whole bill, not from specific items.';
  @override
  String get returnDetailReturnedTo => 'Returned to';
  @override
  String get refundKindFull => 'Full refund';
  @override
  String get refundKindPartial => 'Part refund';
  @override
  String get orderColumnVoidReason => 'Void reason';
  @override
  String get orderColumnVoidedBy => 'Voided by';
  @override
  String get orderColumnVoidedAt => 'Voided at';
  @override
  String get voidedSummaryCount => 'Voided orders';
  @override
  String get voidedSummaryTotal => 'Voided total';
  @override
  String get voidedSummaryTotalNote => 'Not collected, not in sales';
  @override
  String get voidedOrdersEmpty => 'No voided orders in this period.';
  @override
  String get orderDetailBusinessDay => 'Business day';
  @override
  String get orderDetailTerminal => 'Till';
  @override
  String get orderDetailActivity => 'Activity';
  @override
  String get saleEventPrinted => 'Receipt printed';
  @override
  String get saleEventPrintPending => 'Receipt waiting for the printer';
  @override
  String get saleEventReprinted => 'Copy printed';
  @override
  String get saleEventReprintPending => 'Copy waiting for the printer';
  @override
  String get saleEventReprintRequested => 'Copy requested';
  @override
  String get saleEventVoided => 'Order voided';
  @override
  String get saleEventRefunded => 'Money refunded';
  @override
  String get paymentStatusUnpaid => 'Unpaid';
  @override
  String get paymentStatusPartiallyPaid => 'Part paid';
  @override
  String get paymentStatusPaid => 'Paid';
  @override
  String get paymentStatusPartiallyRefunded => 'Part refunded';
  @override
  String get paymentStatusRefunded => 'Refunded';
  @override
  String get orderStatusDraft => 'Draft';
  @override
  String get orderStatusOpen => 'Open';
  @override
  String get orderStatusSentToKitchen => 'In kitchen';
  @override
  String get orderStatusReady => 'Ready';
  @override
  String get orderStatusPaid => 'Paid';
  @override
  String get orderStatusClosed => 'Closed';
  @override
  String get orderStatusVoided => 'Voided';
  @override
  String get orderStatusCancelled => 'Cancelled';
  @override
  String get orderStatusRefunded => 'Refunded';
  @override
  String get orderStatusPartiallyRefunded => 'Part refunded';

  @override
  String get refundAction => 'Refund';
  @override
  String refundTitle(String invoice) => 'Refund $invoice';
  @override
  String get refundRemaining => 'Left to refund';
  @override
  String get refundByItems => 'By item';
  @override
  String get refundByAmount => 'By amount';
  @override
  String get refundAmountLabel => 'Amount to give back';
  @override
  String get refundReturnTo => 'Give back to';
  @override
  String get refundSubtotal => 'Subtotal';
  @override
  String get refundDiscount => 'Discount';
  @override
  String get refundService => 'Service';
  @override
  String get refundVat => 'VAT';
  @override
  String get refundTotal => 'Refund';
  @override
  String refundConfirm(String amount) => 'Refund $amount';
  @override
  String get refundNothingSelected => 'Choose what to give back first.';
  @override
  String get refundAlreadyRefunded => 'Already refunded';
  @override
  String refundIssued(String amount) => 'Refunded $amount';
  @override
  String get refundCouldNotBeIssued =>
      'Refund not recorded. No money was returned. Try again.';
  @override
  String get refundNeedsApproval => 'A supervisor has to approve this amount.';
  @override
  String get refundItemsRemaining => 'left';
  @override
  String get refundDisabled => 'Refunds are switched off for this business.';
  @override
  String refundOutsideWindow(String window) =>
      'This sale is outside the refund window ($window).';
  @override
  String get refundNothingLeft => 'This order has nothing left to refund.';
  @override
  String refundMoreThanRemains(int asked, int remaining) =>
      'You asked for $asked, and $remaining is left.';
  @override
  String refundAboveLimit(String limit) =>
      'Above the $limit refund limit. It can\'t be approved on this till.';
  @override
  String refundAboveRemaining(String remaining) =>
      'Only $remaining is left on this order.';
  @override
  String get refundReasonNeeded => 'Give a reason for the refund.';
  @override
  String get refundTenderNeeded => 'Say how the money goes back.';
  @override
  String get refundReceiptRequiredNote =>
      'This business asks for the original receipt.';
  @override
  String get refundWindowSameShift => 'same shift';
  @override
  String get refundWindowSameDay => 'same day';
  @override
  String get refundWindow7Days => '7 days';
  @override
  String get refundWindow30Days => '30 days';
  @override
  String get refundWindowUnlimited => 'no limit';
  @override
  String get refundsAlreadyGiven => 'Refunded';
  @override
  String refundGivenBy(String name) => 'by $name';

  @override
  String get priceOverrideAction => 'Change price';
  @override
  String get priceOverrideChip => 'PRICE';
  @override
  String priceOverrideTitle(String item) => 'Change the price of $item';
  @override
  String get priceOverrideMenuPrice => 'Menu price';
  @override
  String get priceOverrideNewPrice => 'New price, each';
  @override
  String get priceOverrideLineTotal => 'Line total';
  @override
  String get priceOverrideRestore => 'Back to menu price';
  @override
  String get priceOverrideNothingSelected => 'Pick an item on the order first.';
  @override
  String get priceOverrideUnchanged => 'That is the price it already has.';
  @override
  String get priceOverrideBelowZero => "The price can't be below zero.";
  @override
  String priceOverrideAboveLimit(String reduction, String limit) =>
      'This takes $reduction off. Your limit is $limit. A supervisor can '
      'approve it.';
  @override
  String priceOverrideApplied(String price) => 'Price changed to $price';

  @override
  String get receiptReprintMark => 'REPRINT, NOT THE ORIGINAL';
  @override
  String receiptRefundedMark(String amount) => 'REFUNDED $amount';
  @override
  String get receiptReprintAction => 'Reprint receipt';
  @override
  String receiptReprintTitle(String invoice) => 'Reprint $invoice';
  @override
  String get receiptReprintExplain =>
      'It prints marked as a reprint. Your name will be recorded.';
  @override
  String get receiptReprintConfirm => 'Print';
  @override
  String get reprintCouldNotBeRecorded =>
      'Not printed. The reprint could not be recorded. Try again.';
  @override
  String lineNoteTitle(String item) => 'Note for $item';
  @override
  String get lineNoteHint => 'No onions, well done, on the side…';
  @override
  String get comboBadge => 'MEAL';
  @override
  String comboChoose(String group) => 'Choose $group';
  @override
  String get comboAddToTicket => 'Add meal';
  @override
  String comboPickMore(int count) =>
      count == 1 ? 'Choose 1 more' : 'Choose $count more';
  @override
  String get comboIncluded => 'included';
  @override
  String get paneEta => 'E-receipts';
  @override
  String get paneEtaBlurb =>
      'E-receipts the tax authority has not accepted yet';
  @override
  String get etaQueueClear => 'Everything has been filed.';
  @override
  String etaQueueOutstanding(int count) =>
      count == 1 ? '1 receipt waiting' : '$count receipts waiting';
  @override
  String etaQueueLate(int count) =>
      count == 1 ? '1 past its deadline' : '$count past their deadline';
  @override
  String etaQueueRejected(int count) =>
      count == 1 ? '1 refused' : '$count refused';
  @override
  String get etaQueueOldest => 'Oldest';
  @override
  String get etaQueueExplain =>
      'Each receipt must be sent within 24 hours. A refused receipt needs '
      'fixing. It will not clear on its own.';
  @override
  String get etaColumnReceipt => 'Receipt';
  @override
  String get etaColumnAge => 'Age';
  @override
  String get etaColumnStatus => 'Status';
  @override
  String etaAgeHours(int hours) => hours < 1 ? 'under an hour' : '${hours}h';
  @override
  String etaStatusLabel(String status) => switch (status) {
    'pending' => 'Not sealed',
    'signed' => 'Ready to send',
    'submitted' => 'Sent, awaiting a verdict',
    'accepted' => 'Filed',
    'rejected' => 'Refused',
    'cancelled' => 'Closed by hand',
    _ => status,
  };
  @override
  String get etaDueSoon => 'Due soon';
  @override
  String get etaLate => 'Late';
  @override
  String etaProblemProfile(int count) => count == 1
      ? 'E-receipts are not being sent. Fix 1 thing in your receipt details.'
      : 'E-receipts are not being sent. Fix $count things in your receipt details.';
  @override
  String etaProblemFailed(String detail) =>
      'E-receipts were not sent. $detail';
  @override
  String get etaReconcileNow => 'File missing receipts now';
  @override
  String etaReconcileDone(int sales, int refunds, int waiting) {
    if (sales + refunds + waiting == 0) return 'Nothing was missing.';
    final parts = [
      if (sales > 0) sales == 1 ? '1 sale receipt' : '$sales sale receipts',
      if (refunds > 0)
        refunds == 1 ? '1 refund receipt' : '$refunds refund receipts',
    ];
    final queued = parts.isEmpty ? '' : 'Added ${parts.join(' and ')}.';
    final waits = waiting == 0
        ? ''
        : waiting == 1
        ? ' 1 refund is waiting for its sale to be filed first.'
        : ' $waiting refunds are waiting for their sales to be filed first.';
    return '$queued$waits'.trim();
  }
  @override
  String get etaOpenPane => 'Open E-receipts';

  @override
  String get paneReceiptBlurb =>
      'The business details on receipts and e-receipts';
  @override
  String get receiptProfileExplain =>
      'These details appear on every printed receipt and every e-receipt.';
  @override
  String get receiptProfileComesFromPlatform =>
      'Your receipt details come from XOrder. Change them on the dashboard, '
      'in Settings → Point of sale → Receipt details. They arrive here at the '
      'next sync.';
  @override
  String get receiptProfileOnThePaper => 'On the paper';
  @override
  String get receiptProfileForTheAuthority => 'For the tax authority';
  @override
  String get receiptProfileSave => 'Save';
  @override
  String get receiptProfileSaved => 'Saved.';
  @override
  String get receiptProfileNoDatabase =>
      "This till has no database, so receipt details can't be saved.";
  @override
  String get receiptEtaReady =>
      'Complete. Receipts from this branch have everything the tax authority '
      'needs.';
  @override
  String get receiptEtaIncomplete =>
      'Not complete. Receipts still print, but e-receipts are not sent until '
      'you fix the fields marked below.';
  @override
  String get receiptEtaNotSetUp =>
      'Not set up yet. Fill this in before you send your first e-receipt.';
  @override
  String get receiptTradeName => 'Trade name';
  @override
  String get receiptPhone => 'Phone';
  @override
  String get receiptHeaderNote => 'Note above the items';
  @override
  String get receiptFooterNote => 'Note at the bottom';
  @override
  String get receiptRegistrationNumber => 'Tax registration number';
  @override
  String get receiptActivityCode => 'Activity code';
  @override
  String get receiptBranchCode => 'Branch code';
  @override
  String get receiptBranchAddress => 'Branch address';
  @override
  String get receiptCountry => 'Country';
  @override
  String get receiptGovernorate => 'Governorate';
  @override
  String get receiptCity => 'City';
  @override
  String get receiptStreet => 'Street';
  @override
  String get receiptBuildingNumber => 'Building number';
  @override
  String get receiptPostalCode => 'Postal code';
  @override
  String get receiptFloor => 'Floor';
  @override
  String get receiptRoom => 'Room';
  @override
  String get receiptLandmark => 'Landmark';

  @override
  String get menuImportAction => 'Import from a spreadsheet';
  @override
  String get menuImportTitle => 'Import the menu';
  @override
  String get menuImportExplain =>
      'A CSV or Excel file with a category, a name and a price on each row.';
  @override
  String get menuImportChooseFile => 'Choose a file';
  @override
  String get menuImportReading => 'Reading the file…';
  @override
  String menuImportWillCreate(int count) =>
      count == 1 ? 'Adds 1 item' : 'Adds $count items';
  @override
  String menuImportWillUpdate(int count) =>
      count == 1 ? 'Changes 1 item' : 'Changes $count items';
  @override
  String menuImportUnchanged(int count) =>
      count == 1 ? '1 row already matches' : '$count rows already match';
  @override
  String menuImportNewCategories(String names) => 'New categories: $names';
  @override
  String get menuImportNothingToDo =>
      'Every row already matches the menu. Nothing to do.';
  @override
  String get menuImportProblemsTitle => 'Fix these and try again';

  @override
  String menuImportLine(int lineNumber) => 'Line $lineNumber';
  @override
  String menuImportProblemsCount(int count) =>
      count == 1 ? '1 problem' : '$count problems';
  @override
  String get menuImportNeverDeletes =>
      'Nothing is removed. Items not in the file are left alone.';
  @override
  String menuImportApply(int count) =>
      count == 1 ? 'Import 1 item' : 'Import $count items';
  @override
  String menuImportDone(int created, int updated) =>
      'Imported. $created added, $updated changed.';

  @override
  String get zSubtotal => 'Subtotal';
  @override
  String get zDiscounts => 'Discounts given';
  @override
  String get zService => 'Service';
  @override
  String get zVat => 'VAT';
  @override
  String get zRefunds => 'Refunded';
  @override
  String get zVoids => 'Voided';
  @override
  String get zNet => 'Net takings';
  @override
  String get zCashIn => 'Cash in';
  @override
  String get zCashOut => 'Cash out';
  @override
  String get zDrawerOpens => 'Drawer opened without a sale';
  @override
  String get zVariance => 'Difference';
  @override
  String get zHiddenUntilCounted => 'Hidden until you have counted';
  @override
  String get zShownToSupervisor => 'A supervisor has this figure';
  @override
  String get closedCountRecorded =>
      'Count saved. A supervisor will tell you if it matches.';
  @override
  String get payInTitle => 'Cash in';
  @override
  String get payOutTitle => 'Cash out';
  @override
  String get payInAction => 'Record cash in';
  @override
  String get payOutAction => 'Record cash out';
  @override
  String get cashAmountLabel => 'Amount';
  @override
  String get cashNothingEntered => 'Enter an amount above zero.';
  @override
  String cashAboveCeiling(String ceiling) =>
      'That is above the $ceiling limit for one payment out.';
  @override
  String get cashRecorded => 'Recorded';
  @override
  String get cashCouldNotBeRecorded => 'Not saved. Nothing changed. Try again.';
  @override
  String get cashNoOpenShift => 'Open a shift before moving cash.';
  @override
  String get drawerOpenTitle => 'Open the drawer?';
  @override
  String get drawerOpenExplain => 'Your name and the time will be recorded.';
  @override
  String get drawerOpenAction => 'Open drawer';
  @override
  String get drawerOpened => 'Drawer opened, and recorded';
  @override
  String get drawerCouldNotOpen =>
      'The drawer did not open. Check the receipt printer connection.';
  @override
  String get dayCloseTitle => 'Close the day';
  @override
  String dayCloseFor(String date) => 'Trading day $date';
  @override
  String get dayCloseNothingOpen => 'No trading day is open at this branch.';
  @override
  String get dayCloseClear => 'Everything is settled. You can close the day.';
  @override
  String get dayCloseBlockersTitle => 'These are still open';
  @override
  String dayBlockerOpenShifts(int count) => count == 1
      ? '1 till still has a drawer open'
      : '$count tills still have drawers open';
  @override
  String dayBlockerParkedTickets(int count) =>
      count == 1 ? '1 order is still held' : '$count orders are still held';
  @override
  String dayBlockerUnpaidOrders(int count) =>
      count == 1 ? '1 order has not been paid' : '$count orders have not been paid';
  @override
  String get dayCloseAction => 'Close the day';
  @override
  String get dayForceCloseAction => 'Close anyway';
  @override
  String get dayForceReasonLabel => 'Why are you closing over these?';
  @override
  String dayClosed(String gross) => 'Day closed. Gross $gross';
  @override
  String dayStillOpenFrom(String date) =>
      'The day of $date is still open. Close it from the start screen when '
      'you finish.';
  @override
  String dayStillOpenShort(String date) => 'Day $date is still open';
  @override
  String dayClosedTodayShort(String date) => 'Day $date was already closed';
  @override
  String dayClosedTodayNotice(String date) =>
      'The day of $date is already closed. New sales are not counted in any '
      'day.';
  @override
  String get dayCouldNotBeClosed => 'The day was not closed. Try again.';
  @override
  String get dayGross => 'Gross';

  @override
  String get cancel => 'Cancel';
  @override
  String get done => 'Done';
  @override
  String get back => 'Back';
  @override
  String get backArrow => '← Back';
  @override
  String get continueLabel => 'Continue';
  @override
  String get activate => 'Activate';
  @override
  String get none => 'None';

  @override
  String get orderTypeDineIn => 'Dine-in';
  @override
  String get orderTypeTakeaway => 'Takeaway';
  @override
  String get orderTypeDelivery => 'Delivery';
  @override
  String get orderTypeDriveThru => 'Drive-thru';

  @override
  String outOfStock(String product) => '$product is sold out.';
  @override
  String get nothingToCharge => 'Nothing to charge.';
  @override
  String get ticketVoided => 'Order voided.';
  @override
  String get ticketStillOpen =>
      'This till has an open order. Take payment or void it before closing '
      'the shift.';
  @override
  String get roundSentToKitchen => 'Round sent to the kitchen.';
  @override
  @override
  @override
  String get searchHint => 'Scan a barcode or search for an item';
  @override
  String get customAmount => 'Custom amount';
  @override
  String get openItemTitle => 'Charge for something not on the menu';
  @override
  String get openItemName => 'What is it?';
  @override
  String get openItemNameHint => 'Delivery, corkage, birthday cake…';
  @override
  String get openItemPrice => 'Price, each';
  @override
  String get openItemAdd => 'Add to order';
  @override
  String get openItemNeedsName => 'Enter a name. It prints on the receipt.';
  @override
  String get openItemNeedsPrice => 'Enter a price of zero or more.';
  @override
  String openItemAdded(String name) => '$name added';
  @override
  String get shortcutStrip => 'F2 SEARCH   F4 HOLD   F9 PAY   ESC CLOSE';
  @override
  String matchCount(int count) => '$count matches';
  @override
  String catalogCached(int items) => 'MENU SAVED · $items ITEMS';
  @override
  String get noItemsMatch => 'No items match.';
  @override
  String get outOfStockBadge => 'OUT';

  @override
  String get openDrawer => 'Open drawer';
  @override
  String get syncingWithPlatform => 'Syncing with XOrder…';
  @override
  String get syncStatusUnavailable => '● Sync status unavailable';
  @override
  String syncOfflineQueued(int? queued) =>
      '● Offline · ${queued ?? '—'} waiting';
  @override
  String get syncChecking => '● Checking sync…';
  @override
  String syncSyncedQueued(int queued) => '● Synced · $queued waiting';
  @override
  String syncSettingsNotApplied(int queued) =>
      '● Settings not updated · $queued waiting';
  @override
  String syncHeldQueued(int held, int queued) =>
      '● $held not sent · $queued waiting';
  @override
  String get syncOffline => '● Offline';
  @override
  String get syncSynced => '● Synced';
  @override
  String get syncSettingsNotAppliedPlain => '● Settings not updated';
  @override
  String get syncHeld => '● Records held';
  @override
  String get branchDatabaseReady => '● Branch server';
  @override
  String get branchDatabaseChecking => '● Checking branch server…';
  @override
  String get branchDatabaseUnreachable => '● Branch server unreachable';
  @override
  String get lock => 'Lock';
  @override
  String get closeShift => 'Close shift';
  @override
  String get noShift => 'NO SHIFT';
  @override
  String shiftLabel(String number) => 'SHIFT #$number';

  @override
  String get categories => 'Categories';
  @override
  String get allItems => 'All items';
  @override
  String get openTickets => 'Open tickets';
  @override
  String get tables => 'Tables';

  @override
  String get noTableYet => 'No table yet';
  @override
  String get chooseTableFirst => 'Choose a table first.';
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
  String get roundCheckFailed =>
      'Could not mark it as checked. Check the connection and try again.';
  @override
  String get tableNeedsCheck => 'Check';
  @override
  String seatedTable(String table, int? guests) =>
      guests == null ? table : '$table · $guests guests';
  @override
  String walkIn(String orderType) => '$orderType · walk-in';
  @override
  String cartStatusLine(String cashier, bool online) =>
      'OPEN · ${cashier.toUpperCase()} · ${online ? 'LIVE' : 'OFFLINE'}';
  @override
  String get changeTable => 'Change table';
  @override
  String tableTaken(String label) =>
      'Table $label is taken. Pick an empty one.';
  @override
  String tableNotMovedOffline(String label) =>
      'No connection. The order is still on table $label. Try again when you '
      'are back online.';
  @override
  String tableNotMoved(String label) =>
      'Not moved. The order is still on table $label.';
  @override
  String tableMoveUnknown(String from, String to) =>
      'No answer. The order may or may not have moved. Check tables $from and '
      '$to before you continue.';
  @override
  String sentOrderNeedsTable(String label) =>
      'Table $label was already sent. It must stay on a table.';
  @override
  String tableChangedElsewhere(String? label) => label == null
      ? 'This order does not match the saved one. Check the bill, then try '
            'again.'
      : 'Table $label does not match this bill. Check the bill, then try '
            'again.';
  @override
  String paymentCheckChanged(String? label) => label == null
      ? 'Payment not recorded. This order does not match the saved one. Go '
            'back and check the bill.'
      : 'Payment not recorded. Table $label does not match this bill. Go '
            'back and check the bill.';
  @override
  String billUpdatedElsewhere(String? label, String changes) => label == null
      ? 'This order changed on another device: $changes'
      : 'Table $label changed on another device: $changes';
  @override
  String billOutOfDate(String? label) => label == null
      ? 'This order changed on another device. Update the bill to '
            'continue. Items you added are kept, other changes are not.'
      : 'Table $label changed on another device. Update the bill to '
            'continue. Items you added are kept, other changes are not.';
  @override
  String billClosedElsewhere(String? label) => label == null
      ? 'This order was closed or moved on another device.'
      : 'Table $label was closed or moved on another device.';
  @override
  String get updateBill => 'Update bill';
  @override
  String get clearBill => 'Clear bill';
  @override
  String paymentBillOutOfDate(String? label) => label == null
      ? 'This order changed on another device. Go back and check the bill '
            'before payment.'
      : 'Table $label changed on another device. Go back and check the '
            'bill before payment.';
  @override
  String get cartEmptyHelp => 'Tap an item, or press F2 to search.';
  @override
  String alreadySent(int lines) => 'Already sent · ${lineCount(lines)}';
  @override
  String get newRound => 'New round';
  @override
  String get subtotal => 'Subtotal';
  @override
  String servicePercent(String percent) => 'Service $percent%';
  @override
  String vatPercent(String percent) => 'VAT $percent%';
  @override
  String get totalCaps => 'TOTAL';
  @override
  String get closeTableCta => 'CLOSE TABLE';
  @override
  String get chargeCta => 'CHARGE';
  @override
  String get sendRoundKey => 'Send round  F4';
  @override
  String get parkKey => 'Hold  F4';
  @override
  String get voidTicket => 'Void order';

  @override
  String get heldTickets => 'Held orders';
  @override
  String heldTicketsKey(int count) => 'Held  $count';
  @override
  String get heldTicketsHelp =>
      'Tap an order to open it. The one on screen will be held.';
  @override
  String get noHeldTickets => 'No held orders.';
  @override
  String heldTicketSummary(String orderType, int items) =>
      items == 1 ? '$orderType · 1 item' : '$orderType · $items items';
  @override
  String get ticketParked => 'Order held. Find it under Held.';

  @override
  String pickGroupFirst(String group) => 'Pick a ${group.toLowerCase()} first.';
  @override
  String get addToTicket => 'Add to order';
  @override
  String get modifierRuleOne => 'Pick one';
  @override
  String modifierRuleUpTo(int max) => 'Pick up to $max';
  @override
  String modifierRuleExactly(int count) => 'Pick $count';
  @override
  String modifierRuleRange(int min, int max) => 'Pick $min to $max';
  @override
  String get modifierRequired => 'Required';
  @override
  String get modifierOptional => 'Optional';
  @override
  String modifierStillToChoose(List<String> groups) =>
      'Still to choose: ${groups.join(', ')}';

  @override
  String get tenderCash => 'Cash';
  @override
  String get tenderCard => 'Card';
  @override
  String get tenderWallet => 'Wallet · InstaPay';
  @override
  String get tenderOnAccount => 'On account';
  @override
  String get payment => 'Payment';
  @override
  String get backToTicket => '← Back to order';
  @override
  String lineCount(int lines) => lines == 1 ? '1 item' : '$lines items';
  @override
  String get amountDue => 'Amount due';
  @override
  String get remainingDue => 'Remaining due';
  @override
  String totalIs(String amount) => 'Total $amount';
  @override
  String paidOfTotal(String paid, String total, int tenders) =>
      '$paid paid of $total · $tenders payment${tenders == 1 ? '' : 's'}';
  @override
  String get tendersHeading => 'Payments';
  @override
  String get noTenderYet => 'Choose a payment method or enter an amount.';
  @override
  String get amount => 'Amount';
  @override
  String get exact => 'Exact';
  @override
  String get clear => 'CLR';
  @override
  String get takePayment => 'TAKE PAYMENT';
  @override
  String get enterAmountAboveZero => 'Enter an amount above zero.';
  @override
  String nonCashAboveDue(String due) =>
      'Only cash gives change. Take up to $due this way, or take the rest in '
      'cash.';
  @override
  String paymentTablePendingOrders(int? count) => switch (count) {
    null || 1 =>
      'An order from this table is waiting to be accepted on the dashboard. '
          'Accept or reject it there, then take payment. The table stays open.',
    final n =>
      '$n orders from this table are waiting to be accepted on the dashboard. '
          'Accept or reject them there, then take payment. The table stays open.',
  };
  @override
  String get closeWithNothingDue => 'CLOSE, NOTHING TO PAY';
  @override
  String get freeBillTitle => 'Free bill';
  @override
  String freeBillIntro(String value) =>
      'This bill is free. Giving away $value needs a reason, who received it '
      "and a supervisor's PIN.";
  @override
  String get freeBillReasonHeading => 'WHY';
  @override
  String get freeBillRecipientHeading => 'WHO RECEIVED IT';
  @override
  String get freeBillPickStaff => 'Pick the member of staff who had the meal.';
  @override
  String get freeBillNoStaff =>
      'No staff on this till. Pick another reason, or add the person in '
      'Management.';
  @override
  String get freeBillNoReasons =>
      'No free-bill reasons are set up. Add one in Management, then close the '
      'bill.';
  @override
  String get freeBillContinue => 'CONTINUE TO APPROVAL';
  @override
  String get freeBillNeedsReason => 'Pick why this bill is free.';
  @override
  String get freeBillReasonWrongList => 'Pick a reason from this list.';
  @override
  String get freeBillNeedsNote => 'Write what happened.';
  @override
  String get freeBillNeedsStaff => 'Pick who had the staff meal.';
  @override
  String get freeBillNeedsName => "Type the customer's name.";
  @override
  String get freeBillNeedsPhone => "Enter the customer's phone number.";
  @override
  String freeBillApproveAct(String value) => 'Give this bill away · $value';
  @override
  String get freeBillApproveAction => 'Approve free bill';
  @override
  String get freeBillNotApproved =>
      'Not approved. The bill is still open. A supervisor must enter their '
      'PIN.';
  @override
  String get freeBillLabel => 'FREE BILL';
  @override
  String get freeBillReasonLabel => 'Reason';
  @override
  String get freeBillApprovedByLabel => 'Approved by';
  @override
  String get freeBillReceivedByLabel => 'Received by';
  @override
  String get freeBillValueGiven => 'Value given away';
  @override
  String zFreeBills(int count) => 'Free bills × $count';
  @override
  String discountGrewAct(String name, String amount) =>
      'Keep $name at $amount';
  @override
  String discountGrewNote(String agreed, String now) =>
      'Approved at $agreed. The bill changed, so it is now $now.';
  @override
  String get discountGrewAboveApprover =>
      "This discount is above this supervisor's limit. Ask someone with a "
      'higher limit, or lower the discount.';
  @override
  String get paymentReferenceLabel => 'Authorisation / reference';
  @override
  String get paymentReferenceRequired => 'Enter the payment reference first.';
  @override
  String get paymentMethodsLoading => 'Loading payment methods…';
  @override
  String get paymentCouldNotBeRecorded =>
      'The payment was not recorded. Check the connection and try again.';
  @override
  String get paymentNotSavedTitle => 'Not saved yet. Do not charge again.';
  @override
  String get paymentNotSavedBody =>
      'This payment may already be charged. Check the connection and press '
      'SAVE PAYMENT AGAIN. If it still fails, check the bank machine or '
      'payment app.';
  @override
  String get savePaymentAgain => 'SAVE PAYMENT AGAIN';
  @override
  String paymentReferenceShown(String reference) => 'Ref. $reference';
  @override
  String get paymentMayBeChargedTitle => 'Check before charging again';
  @override
  String paymentMayBeChargedBody(String paid) =>
      '$paid may be charged, but it is not on this bill. Write it down, then '
      'check the bank machine or payment app before charging again.';
  @override
  String get tableAlreadyPaidTitle => 'This bill was already paid';
  @override
  String tableAlreadyPaidBody(String paid) =>
      'Already paid with $paid. Nothing more is due. If you just took another '
      'payment, give it back.';
  @override
  String tableAlreadyPaidChanged(String paid) =>
      'Paid with $paid, then the bill changed. Do not collect more. Ask a '
      'manager to check it on the dashboard.';
  @override
  String get paymentOnAccountUnavailable =>
      'On-account payment is not available here yet.';

  @override
  String taxRegistrationLine(String number) => 'TAX REG $number';
  @override
  String get provisionalInvoice => 'PROVISIONAL';
  @override
  String get receiptSubtotal => 'Subtotal';
  @override
  String receiptService(String percent) => 'Service ($percent%)';
  @override
  String receiptVat(String percent) => 'VAT ($percent%)';
  @override
  String get receiptTotal => 'Total';
  @override
  String get receiptPaid => 'Amount Paid';
  @override
  String get receiptChange => 'Change';
  @override
  String get receiptQueuedOffline => 'NOT SENT TO XORDER YET';
  @override
  String get receiptSynced => 'SENT TO XORDER';
  @override
  String get receiptThanks => 'Thank You';
  @override
  String get receiptTaxFromDevice => 'TAX FROM DEVICE CONFIG';
  @override
  String get receiptDate => 'Date';
  @override
  String get receiptTime => 'Time';
  @override
  String get receiptOrderNumber => 'Order #';
  @override
  String get receiptDayOrderNumber => 'Order no.';
  @override
  String get receiptCashier => 'Cashier';
  @override
  String get receiptTerminal => 'Till';
  @override
  String get receiptOrderType => 'Order type';
  @override
  String get receiptItem => 'Item';
  @override
  String get receiptQty => 'Qty';
  @override
  String get receiptPrice => 'Price';
  @override
  String receiptDiscount(String percent) => 'Discount ($percent%)';
  @override
  String get receiptPaymentMethod => 'Payment Method';
  @override
  String get receiptLookForward => 'We look forward to seeing you again';
  @override
  String get newSale => 'New sale';
  @override
  String get printAndNew => 'Print & new';
  @override
  String get changeDue => 'CHANGE DUE';
  @override
  String get receiptNoPrinter => 'No printer configured';
  @override
  String get receiptPrintedToast => 'Receipt printed.';
  @override
  String get receiptQueuedToast =>
      'The printer is not responding. The receipt will print on the next try.';
  @override
  String get receiptNotPrintedToast =>
      'Receipt not printed. Check the printer and the connection.';
  @override
  String get receiptNoPrinterToast =>
      'Not printed. No printer is set up on this till.';
  @override
  String get printerPaperWidth => 'Paper width';
  @override
  String get printerPaper80 => '80mm roll (576 dots)';
  @override
  String get printerPaper58 => '58mm roll (384 dots)';
  @override
  String get printerPaperWidthHelp =>
      'Measure the paper roll, not the printer. If the width is wrong, '
      'receipts are cut off at the edge.';

  @override
  String get printerPrintLogo => 'Print logo on receipts';
  @override
  String get printerPrintLogoHint =>
      'When the business has a logo. About 15mm of paper per receipt.';

  @override
  String get pickATable => 'Pick a table';
  @override
  String get pickATableHelp =>
      'Tap a table to open a new bill or add to an existing one.';
  @override
  String get floorHasNoTables =>
      'No tables on this branch yet. A manager adds them in Management, '
      'under Floor.';
  @override
  String get sellWithoutTable => 'Sell without a table';
  @override
  String legendFree(int count) => 'FREE $count';
  @override
  String legendOccupied(int count) => 'OCCUPIED $count';
  @override
  String legendBillAsked(int count) => 'BILL ASKED $count';
  @override
  String get tableFree => 'FREE';
  @override
  String tableLineCount(int lines) => '$lines LINES';
  @override
  String get tableBillAsked => 'BILL ASKED';
  @override
  String tableSeats(int seats) => '$seats seats';
  @override
  String tableOpenWith(String total) => 'Open · $total';
  @override
  String tableBillRequested(String total) => 'Bill requested · $total';
  @override
  String get floorAllSections => 'All';
  @override
  String get floorMainRoom => 'Main room';
  @override
  String floorSectionCount(int busy, int total) => '$busy/$total';
  @override
  String legendNeedsAttention(int count) => 'ATTENTION $count';
  @override
  String get tableUnsentRound => 'NOT SENT TO KITCHEN';
  @override
  String tableQuietFor(String elapsed) => 'QUIET $elapsed';
  @override
  String tableBillWaitingFor(String elapsed) => 'BILL WAITING $elapsed';
  @override
  String tableGuests(int guests) => '$guests guests';
  @override
  String elapsedMinutes(int minutes) => '${minutes}m';
  @override
  String elapsedHours(int hours, int minutes) => '${hours}h ${minutes}m';
  @override
  String floorJumpHint(String typed) => 'Jump to  $typed';
  @override
  String get floorJumpHelp =>
      'Type a table number and press Enter to open it. Esc clears.';
  @override
  String get moveUp => 'Move up';
  @override
  String get moveDown => 'Move down';
  @override
  String get tableSection => 'Section';
  @override
  String get tableSectionHelp =>
      'Such as Terrace, Bar or Upstairs. Tables in the same section share a '
      'tab. Leave empty for the main room.';

  @override
  String get terminalLocked => 'TERMINAL LOCKED';
  @override
  String get wrongPin => 'Wrong PIN. Try again.';
  @override
  String get lockPickYourName => 'WHO IS BACK?';
  @override
  String signInLockedOut(int seconds) => seconds < 60
      ? 'Too many wrong attempts. Try again in $seconds '
            '${seconds == 1 ? 'second' : 'seconds'}.'
      : 'Too many wrong attempts. Try again in ${(seconds + 59) ~/ 60} '
            '${(seconds + 59) ~/ 60 == 1 ? 'minute' : 'minutes'}.';
  @override
  String get lockedAfterInactivity =>
      'Locked. Your order is saved. Sign in to continue.';

  @override
  String get pointOfSale => 'POINT OF SALE';
  @override
  String get renewLicence => 'Renew licence';
  @override
  String get manageLicence => 'Manage licence';
  @override
  String get licenceRequired => 'Licence required';
  @override
  String get startShift => 'Start shift';
  @override
  String resumeShift(String reference) => 'Resume $reference';
  @override
  String get cashUpStillAvailable =>
      'Cash-up and reprint for the last shift are still available.';
  @override
  String get startShiftHelp =>
      'You will be asked for your PIN and the cash already in the drawer.';
  @override
  String resumeShiftHelp(String openedBy) =>
      'Opened by $openedBy and not closed yet.';
  @override
  String get enterKeyCap => 'ENTER';
  @override
  String get tenantCell => 'TENANT';
  @override
  String get branchCell => 'BRANCH';
  @override
  String get terminalCell => 'TILL';
  @override
  String get catalogCell => 'CATALOG';
  @override
  String get catalogSyncing => 'syncing…';
  @override
  String catalogCachedItems(int items) => 'cached · $items items';

  @override
  String get signIn => 'Sign in';
  @override
  String get switchUser => 'Switch user';
  @override
  String get wrongUsernameOrPin => 'Wrong username or PIN. Try again.';
  @override
  String get usePasswordInstead => 'Use password';
  @override
  String get usePinInstead => 'Use PIN';
  @override
  String get wrongUsernameOrPassword =>
      'Wrong username or password. Try again.';
  @override
  String get passwordNeedsConnection =>
      'Cannot reach XOrder. Check the connection, or use your PIN.';
  @override
  String get passwordTryAgainLater =>
      'Too many attempts. Wait a minute, or use your PIN.';
  @override
  String get passwordAccountNotOnTill =>
      'Your account is not on this till yet. Try again soon, or ask a manager.';
  @override
  String get changeBusiness => 'Change business';
  @override
  String get changeBusinessHelp =>
      'Moves this tablet to another business. It deletes the sales, settings '
      'and licence on this tablet. Nothing on XOrder is deleted. The old till '
      'stays in the old business until you remove it on the dashboard.';
  @override
  String get changeBusinessConfirm => 'Delete and change business';
  @override
  String get changeBusinessPasswordHint =>
      'Type your password again to confirm.';
  @override
  String get changeBusinessNotPermitted =>
      'Only someone who can manage tills can change the business.';
  @override
  String get changeBusinessNotAvailable =>
      "This app can't change the business.";
  @override
  String get changeBusinessShiftOpen => 'Close the open shift first.';
  @override
  String get changeBusinessUnsynced =>
      'Some sales have not reached XOrder yet. Go online and let them send '
      'first.';
  @override
  String get changeBusinessWrongPassword => 'That password is not right.';
  @override
  String get changeBusinessCannotCheck =>
      'Cannot check the password without a connection. Connect and try again.';
  @override
  String get changeBusinessThrottled =>
      'Too many sign-in attempts from this network. Wait a minute and try again.';
  @override
  String get openTheDrawer => 'Open the drawer';
  @override
  String get signInHelp =>
      'Your name and your PIN. The shift is opened in your name.';
  @override
  String get signInOnlyHelp => 'Your name and your PIN.';
  @override
  String signedInAs(String name) => 'Signed in as $name';
  @override
  String get signOut => 'Sign out';
  @override
  String get startShiftToSell => 'Start a shift to sell.';
  @override
  String countTheDrawerHelp(String name) =>
      '$name · count what is in the drawer before you start.';
  @override
  String notPermittedToOpenShift(String name) =>
      '$name is not permitted to open a shift.';
  @override
  String get enterOpeningFloat =>
      'Enter the opening float, or 0.00 if the drawer is empty.';
  @override
  String get openShift => 'Open shift';
  @override
  String get openingFloat => 'Opening float';
  @override
  String get emptyDrawer => 'Empty';
  @override
  String get openingFloatHelp => 'Count the cash in the drawer and enter it.';
  @override
  String closeShiftTitle(String reference) => 'Close $reference';
  @override
  String closeShiftHelp(String openedBy) =>
      'Opened by $openedBy. Count the drawer, then confirm.';
  @override
  String closeShiftOpenTickets(int count, String total) => count == 1
      ? '1 order is still open, $total. It is not in this count.'
      : '$count orders are still open, $total in all. They are not in this count.';
  @override
  String get closeShiftHeldTicket => 'Held';
  @override
  String closeShiftApproval(String reference) =>
      'Close $reference and count the drawer';
  @override
  String get countTheDrawer => 'Count the drawer and enter the total.';
  @override
  String get signInBeforeClosing => 'Sign in before closing a shift.';
  @override
  String closeShiftNotYours(String openedBy) =>
      'Close a drawer opened by $openedBy';
  @override
  String get countedInDrawer => 'Counted in the drawer';
  @override
  String get closeShiftNoteLabel => 'Note (optional)';
  @override
  String get closeShiftNoteHint => 'Anything worth knowing about this count';
  @override
  String expectedInDrawerHelp(String expected, String float, String taken) =>
      'Expected $expected: $float to start, plus $taken taken in cash.';
  @override
  String get varianceBalances => 'BALANCES';
  @override
  String get varianceOver => 'OVER';
  @override
  String get varianceShort => 'SHORT';
  @override
  String shiftClosedTitle(String reference) => '$reference closed';
  @override
  String get drawerBalances => 'The drawer balances.';
  @override
  String closedWithVariance(String variance) =>
      'Shift closed with a difference of $variance.';
  @override
  String get zSales => 'Sales';
  @override
  String get zGrossTaken => 'Gross taken';
  @override
  String zTenderRow(String label, int count) => '  $label × $count';
  @override
  String get zOpeningFloat => 'Opening float';
  @override
  String get zExpectedInDrawer => 'Expected in drawer';
  @override
  String get zCounted => 'Counted';

  @override
  String get licence => 'Licence';
  @override
  String get renewThisTerminal => 'Renew this till';
  @override
  String get licenceKeyHint => 'XORD-0000-0000-0000';
  @override
  String get activateKey => 'Activate key';
  @override
  String get checkForRenewal => 'Check for renewal';
  @override
  String get cannotCheckForRenewal =>
      "This version can't check for a renewal online.";
  @override
  String get renewalOnlineHelp =>
      'Renewals arrive on their own. This till checks when it starts and '
      'before each shift. Use the buttons above to check now.';
  @override
  String get renewalOfflineHelp =>
      "This till can't reach XOrder, so it can't renew. Connect it to the "
      'internet and check again.';
  @override
  String get licenceUpdated => 'Licence updated.';
  @override
  String get capabilityOpenShift => 'Open a new shift';
  @override
  String get capabilitySell => 'Sell on an open shift';
  @override
  String get capabilityCashUp => 'Cash up, X/Z report';
  @override
  String get capabilityReprint => 'Reprint a receipt';
  @override
  String get capabilityExport => 'Export data';
  @override
  String get capabilityConfigure => 'Change configuration';
  @override
  String daysRemaining(int days) => '$days days remaining';
  @override
  String daysPastExpiry(int days) => '$days days past expiry';
  @override
  String get licensedHeadline => 'Licensed';
  @override
  String get renewalDueHeadline => 'Renewal due';
  @override
  String get expiredInGraceHeadline => 'Expired, still working for now';
  @override
  String get expiredHeadline => 'Expired';
  @override
  String get notLicensedHeadline => 'Not licensed';
  @override
  String get licenceProblemHeadline => 'Licence problem';
  @override
  String get suspendedHeadline => 'Suspended';
  @override
  String get unconfirmedHeadline => 'Not confirmed';

  @override
  String licenceExpiresInDays(int days) => days == 1
      ? 'Licence expires in 1 day.'
      : 'Licence expires in $days days.';
  @override
  String licenceGraceRemaining(int days) =>
      'Licence expired. You can sell for $days more '
      'day${days == 1 ? '' : 's'}. Renew it now.';
  @override
  String get licenceExpiredNewShiftBlocked =>
      'Licence expired. You can finish and close the open shift. Renew the '
      'licence to start a new one.';
  @override
  String licenceTenantMismatch(String licenceTenant, String terminalTenant) =>
      'This licence belongs to $licenceTenant, but this till is set up for '
      '"$terminalTenant".';
  @override
  String licenceModeNotCovered(String mode) =>
      'This licence does not cover ${mode.toLowerCase()} tills.';
  @override
  String licenceForOtherApp(String app) =>
      'This licence is for $app. Install that app here, or ask for a licence '
      'for this one.';
  @override
  String get licenceCoversBothModes =>
      'This licence covers both cloud and offline. Ask XOrder for a new one '
      'that covers only one of them.';
  @override
  String get wrongAppTitle => 'This computer uses the other XOrder POS app';
  @override
  String wrongAppBody(String installedApp, String thisApp) =>
      'This computer was set up with $installedApp. Open that app to keep '
      'selling. To use $thisApp instead, first uninstall $installedApp and '
      'remove its settings.';
  @override
  String databaseSetUpByOtherApp(String app) =>
      'This database belongs to $app. Use that app, or create a new database '
      'for this one.';
  @override
  String get licenceOtherTerminal =>
      'This licence is registered to another till.';
  @override
  String licenceNotYetValid(String date) =>
      'This licence starts on $date. Check the date and time on this till.';
  @override
  String licenceSuspended(String? reason) =>
      'This licence is suspended${reason == null || reason.isEmpty ? '' : ': $reason'}. '
      'You can finish and close the open shift, but not start a new one. Contact your supplier.';
  @override
  String licenceUnconfirmed(String date) =>
      'The licence was last checked on $date. You can finish and close the '
      'open shift. Connect to the internet to start a new one.';
  @override
  String get licenceNotIssued =>
      'XOrder has no licence for this business. You can finish and close the '
      'open shift, but not start a new one. Contact your supplier.';
  @override
  String licenceNotStarted(String date) =>
      'This licence starts on $date. A new shift can be started from then.';
  @override
  String get licenceFileDamaged => 'This licence file is damaged.';
  @override
  String get noLicenceInstalled => 'No licence installed.';
  @override
  String get licenceUnverifiable =>
      'This licence file could not be verified. Ask your supplier for a new '
      'one.';
  @override
  String licenceSignedWithOtherKey(String signedWith, String holds) =>
      'This licence was made for a different version of XOrder POS. Ask your '
      'supplier for the right version of the app, or a licence made for this '
      'one. (Licence key "$signedWith", app key "$holds")';
  @override
  String get noLicenceServer =>
      "This version can't check a key online. Ask your supplier for the .xlic "
      'file, then use "Activate from file".';
  @override
  String get notALicenceFile =>
      'That is not a licence file. Choose the .xlic file from your supplier.';
  @override
  String get licenceKeyNotRecognised => 'That licence key was not recognised.';
  @override
  String licenceKeyNotRecognisedBy(String address) =>
      '$address does not know this licence key. Check the key, and check that '
      'this is the address that issued it.';
  @override
  String licenceServerUnreachable(String address) =>
      'Could not reach $address, so the key was not checked. Check the '
      'connection, or activate from the .xlic file, which needs no internet.';
  @override
  String licenceServerRefused(String address, int status) =>
      '$address has a problem (error $status). Your key was not refused. Try '
      'again shortly, or activate from the .xlic file.';
  @override
  String get tooManyLicenceAttempts =>
      'Too many attempts. Wait a minute and try again. The key was not '
      'refused.';
  @override
  String get licenceRevokedByPlatform =>
      'This licence has been withdrawn. Contact your supplier.';
  @override
  String licenceSeatsFull(int? seats) => seats == null
      ? 'Your key is correct, but every device on this licence is in use. Ask your supplier to free an old device or add another.'
      : seats == 1
      ? 'Your key is correct, but this licence covers 1 device and it is in use. Ask your supplier to free the old device or add another.'
      : 'Your key is correct, but this licence covers $seats devices and all are in use. Ask your supplier to free an old device or add another.';

  @override
  String get productWordmark => 'XORDER POS';
  @override
  String get terminalSetup => 'TILL SETUP';
  @override
  String get terminalNotSetUp => 'This till has not been set up.';
  @override
  String get switchToLight => 'Switch to Light Mode';
  @override
  String get switchToDark => 'Switch to Dark Mode';
  @override
  String stepOf(int step, int total) => 'Step $step of $total';
  @override
  String get openTheTill => 'Open the till';

  @override
  @override
  String get stepSetupType => 'Setup type';


  @override
  String get stepLanguage => 'Language';
  @override
  String get stepLanguageBlurb => 'Choose the language for this till.';
  @override
  String get stepConnection => 'Connection';
  @override
  String get stepConnectionBlurb => 'Where does this till send its sales?';
  @override
  String get stepMainDevice => 'Main device';
  @override
  String get stepMainDeviceBlurb =>
      'This tablet sells through the business\'s main device.';
  @override
  String get stepChildAccountBlurb =>
      "A manager's username and PIN from the main device.";
  @override
  String get mainDeviceHelp =>
      'The licence, staff and menu come from the main device. Enter its '
      'address and the till database password used when it was set up.';
  @override
  String get mainDeviceAddress => 'Main device address';
  @override
  String get mainDeviceAddressHelp =>
      'You can find it in Settings on the main device. Reserve this address '
      'on the router so it does not change.';
  @override
  String get mainDeviceIsThisTablet =>
      "That is this tablet's own address. Enter the main device's address, "
      'such as 192.168.1.20.';
  @override
  String get connectToMainDevice => 'Connect to the main device';
  @override
  String mainDeviceLinked(String tenant) =>
      'Connected to $tenant\'s main device. This tablet uses its licence.';
  @override
  String get mainDeviceHasNoLicence =>
      'The main device has not shared its licence yet. Open XOrder POS there, '
      'wait for the start screen, then connect again.';
  @override
  String allTerminalsTaken(int max) => max == 1
      ? 'The licence covers 1 till, and it is already registered. Retire it on the main device, or ask for a bigger licence.'
      : 'The licence covers $max tills, and all of them are registered. Retire one on the main device, or ask for a bigger licence.';
  @override
  String get stepAccount => 'Sign in';
  @override
  String get stepFirstAdministrator => 'First administrator';
  @override
  String get stepFirstAdministratorBlurb =>
      'Create the account that will open this till.';
  @override
  String get stepAccountBlurb =>
      'Your business, and who is setting up this till.';
  @override
  String get stepLicence => 'Licence';
  @override
  String get stepLicenceBlurb => 'Activate this till.';
  @override
  String get stepBranch => 'Branch';
  @override
  String get stepBranchBlurb => 'Which branch is this till in?';
  @override
  String get stepTerminal => 'Till';
  @override
  String get stepTerminalBlurb =>
      'Name this till, so you can find it in reports.';
  @override
  String get stepHardware => 'Hardware';
  @override
  String get stepHardwareBlurb => 'Printer, cash drawer and scanner.';
  @override
  String get stepMoney => 'Money';
  @override
  String get stepMoneyBlurb => 'Confirm currency, tax and service charge.';
  @override
  String get stepCatalogue => 'Menu';
  @override
  String get stepCatalogueBlurb => 'Download the menu for offline use.';
  @override
  String get stepReady => 'Ready';
  @override
  String get stepReadyBlurb => 'Check everything, then open the till.';
  @override
  String get stepConnecting => 'Connecting';
  @override
  String get stepConnectingBlurb =>
      'Getting your settings from XOrder. Nothing to do here.';
  @override
  String get settingUpThisTill => 'Setting up this till…';
  @override
  String get tillIsReady => 'This till is set up.';
  @override
  String get connectingPaneHelp =>
      'The menu, floor plan, taxes and staff come from your XOrder account. '
      'There is nothing to type here.';
  @override
  String printerDetected(String printer) => 'Printer found: $printer.';
  @override
  String get tryAgain => 'Try again';
  @override
  String get dbUnavailableTitle => "This till can't open its database";
  @override
  String dbUnavailableMissing(String database) =>
      'The database "$database" is not on this computer. It may have been '
      'deleted. Your installer can restore a backup or set this till up again.';
  @override
  String get dbUnavailableUnreachable =>
      "This till can't reach its database. Check that the computer holding it "
      'is on and on the same network, then try again.';
  @override
  String get dbUnavailableSignIn =>
      "The database refused this till's login. Ask your installer to check "
      "the till's database account.";
  @override
  String get dbUnavailableGeneric =>
      'Something went wrong while opening the till. Try again. If it keeps '
      'happening, call your installer.';
  @override
  String get dbUnavailableDetails => 'Details for support';
  @override
  String get schemaTillBehindTitle => 'Update this till';
  @override
  String get schemaTillBehindBody =>
      'The database uses a newer version of XOrder POS than this till. '
      'Install the same version here before selling. Other tills still work.';
  @override
  String get schemaDatabaseBehindTitle => 'Update the database first';
  @override
  String get schemaDatabaseBehindBody =>
      "This till is newer than its database and can't sell yet. Run the same "
      'installer version on the computer holding the database, then press '
      'Check again. Opening Admin Mode here also tries to update it.';
  @override
  String get schemaCheckAgain => 'Check again';
  @override
  String schemaVersions(int database, int till) =>
      'Database $database · this till $till';
  @override
  String get noInstalledDatabase => 'No installed database found';
  @override
  String get noInstalledDatabaseHelp =>
      'No XOrder database was found on this computer. Enter the PostgreSQL '
      "address, the till's account, and an administrator account that can "
      'create the database.';
  @override
  String get useThisDatabase => 'Use this database';

  @override
  String get englishBlurb => 'Left-to-right layout.';
  @override
  String get arabicBlurb =>
      'Right-to-left layout, Arabic-Indic digits accepted.';
  @override
  String get languagePaneHelp =>
      "This changes the till's language only. It does not change your menu.";

  @override
  String get modeCloud => 'Cloud';
  @override
  String get modeOffline => 'Offline';
  @override
  String get modeNotLicensed => 'Not covered by this licence.';
  @override
  String get syncAutomatic => 'Automatic';
  @override
  String get syncAutomaticBlurb =>
      'Send sales as soon as the connection allows.';
  @override
  String get syncManual => 'Manual';
  @override
  String get syncManualBlurb => 'Send sales when staff choose to.';
  @override
  String get platformAddress => 'XOrder address';
  @override
  String get platformCaps => 'XORDER SERVER';
  @override
  String get platformAddressHelp =>
      'Where this till sends its sales. You can keep selling when there is no '
      'internet. Sales are saved here first.';
  @override
  String get theDatabase => 'Database';
  @override
  String get databaseHost => 'Database address';
  @override
  String get databaseHostHelp =>
      'The computer on this network that holds the database for all tills.';
  @override
  String get databaseName => 'Database name';
  @override
  String get databasePort => 'Port';
  @override
  String get databaseUser => 'Database user';
  @override
  String get databaseUserHelp =>
      "Use the till's own limited account, not an administrator account.";
  @override
  String get databasePassword => 'Database password';
  @override
  String get databasePasswordHelp =>
      'Saved on this computer only. You will need it again if you reinstall '
      'this till.';
  @override
  String get keystoreUnavailable => "This computer can't save the password";
  @override
  String get keystoreUnavailableHelp =>
      'This computer could not save the password. You can finish setup, but '
      'it will be lost at the next restart and setup will open again. On '
      "macOS, unlock the login keychain. On Windows, sign in with this till's "
      'own Windows account. If it keeps happening, call your installer.';
  @override
  String get noDatabaseYet => 'This machine has no database yet';
  @override
  String get adminDatabaseUser => 'Administrator role';
  @override
  String get walkInCustomer => 'Walk-in customer';
  @override
  String get selectCustomer => 'Select customer';
  @override
  String get searchNameOrPhone => 'Name, or any part of the number';
  @override
  String get addCustomer => 'Add a customer';
  @override
  String get customerName => 'Name';
  @override
  String get customerPhone => 'Phone';
  @override
  String get customerAddress => 'Address (for delivery)';
  @override
  String get noCustomerFound => 'No customer found.';
  @override
  String get removeCustomer => 'Take off';
  @override
  String get customerNeedsNameAndPhone => 'Enter a name and phone number.';
  @override
  String customerPhoneTaken(String name) =>
      'This number is already saved for $name.';
  @override
  String useExistingCustomer(String name) => 'Use $name';
  @override
  String get backOfficeIsOnTheCloud => 'THE BACK OFFICE IS ON THE DASHBOARD';
  @override
  String get backOfficeIsOnTheCloudHelp =>
      'Change the menu, staff, tables and tax in the XOrder dashboard. Sales, '
      'shifts and the cash drawer are on this till.';
  @override
  String get dashboardAddress => 'DASHBOARD ADDRESS';
  @override
  String get copyAddress => 'Copy the address';
  @override
  String get addressCopied => 'Address copied.';
  @override
  String get adminDatabaseUserHelp =>
      "The PostgreSQL administrator that creates the database, not the till's "
      'account. The XOrder installer makes "pos_admin". Otherwise it is '
      'usually "postgres", or your own account name on a Mac.';
  @override
  String adminPasswordFor(String user) => '$user password';
  @override
  String get adminPasswordHelp =>
      'The PostgreSQL account that may create databases — not the till\'s. '
      'Used once, here, and never written to this machine.';
  @override
  String get adminPasswordKeptHelp =>
      'Used to create the database, then saved on this computer so Admin Mode '
      'does not ask for it.';
  @override
  String get ownerDbAccessTitle => 'Database access';
  @override
  String get ownerDbAccessHelp =>
      'The PostgreSQL administrator password. It is used once and not saved. '
      'Ask whoever installed PostgreSQL here. If there is no password, leave '
      'it empty.';
  @override
  String adminAccountIs(String user) => 'Account: $user';
  @override
  String get ownerAccountTitle => 'Create the owner account';
  @override
  String get ownerAccountHelp =>
      'The owner signs in to the till with this username and PIN.';
  @override
  String get ownerNameLabel => 'Owner name';
  @override
  String get usernameLabel => 'Username';
  @override
  String get signInPinLabel => 'Sign-in PIN';
  @override
  String get confirmPinLabel => 'Confirm PIN';
  @override
  String pinExactHelp(int length) =>
      "Exactly $length digits. You can't see it again later, only change it.";
  @override
  String get pinsDoNotMatch => 'The two PINs are not the same.';
  @override
  String get showSecret => 'Show';
  @override
  String get hideSecret => 'Hide';
  @override
  String get createDatabaseAndContinue => 'Create database and continue';
  @override
  String get databaseCreated => 'Database created.';

  @override
  String get installLicenceFirst =>
      'Install the licence first. It says which business this database is for.';
  @override
  String get firstPersonIncomplete =>
      "Enter the owner's name, username and a 4-digit PIN. Without them "
      'nobody can sign in.';
  @override
  String pinIsExactlyDigits(int length) => 'The PIN must be $length digits.';
  @override
  String exactlyDigits(int length) => 'Exactly $length digits.';
  @override
  String databaseNameInvalid(String name) =>
      '"$name" can\'t be a database name. Start with a letter and use only English letters, digits and underscores. Try "${name.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_')}".';
  @override
  String permissionDenied(String user, String database) =>
      'The password is right, but "$user" can\'t create tables in "$database". '
      "Ask the database's owner to allow it, or let setup create a new "
      'database.';
  @override
  String createdDatabase(String database) => 'Created $database.';
  @override
  String databaseAlreadyThere(String database) =>
      '$database was already there.';
  @override
  String get schemaAlreadyCurrent => 'The schema was already current.';
  @override
  String migrationsApplied(int count) => 'Applied $count migration(s).';
  @override
  String schemaUpgradeFailed(String error) =>
      'The database is older than this version of XOrder POS and could not be '
      'updated. Some screens may not work. Take a backup and call support. '
      'Database message: $error';
  @override
  String businessSeeded(String business) =>
      '$business and its first branch are on this computer.';
  @override
  String get rolesAlreadyThere => 'The roles were already there.';
  @override
  String rolesCreated(int count) => 'Created $count system roles.';
  @override
  String ownerCreated(String name) => 'Created $name as the owner.';
  @override
  String ownerAlreadyHere(String username) =>
      '$username already exists. The PIN was not changed.';
  @override
  String ownerAlreadyExists(String name, String username) =>
      '$name is already the owner, and a business has only one. To continue '
      'as $name, enter the username $username and create the database again. '
      'The PIN stays the same. If the owner has changed, first disable $name '
      'in Management on a working till.';
  @override
  String grantsApplied(String tillRole, String adminRole) =>
      'Permissions are set for $tillRole and $adminRole.';
  @override
  String bootstrapAuthFailed(String user) =>
      'PostgreSQL refused "$user" or its password. Enter the administrator '
      "account here, not the till's.";
  @override
  String bootstrapAdminRoleMissing(String role) =>
      'PostgreSQL has no account called "$role". Enter one that exists. It is '
      'usually "postgres", or your own account name on a Mac.';
  @override
  String tillRoleCreated(String role) =>
      'Created the "$role" account for this till.';
  @override
  String tillRoleRefused(String role, String admin) =>
      'The till needs the account "$role", and "$admin" can\'t create it. Use an administrator that can, usually "postgres", or create it yourself:\n CREATE ROLE "$role" LOGIN PASSWORD \'the password typed above\';';
  @override
  String catalogueAuthFailed(String user) =>
      'PostgreSQL refused "$user" or its password. This is the till\'s '
      "account, not the administrator's. Check the database password above "
      'and create the database again.';
  @override
  String bootstrapUnreachable(String host, int port) =>
      'No answer from $host:$port. Check that PostgreSQL is running on this '
      'computer.';
  @override
  String bootstrapRefused(Object raw) =>
      'Connected, but the database refused. $raw';
  @override
  String bootstrapDatabaseMissing(String database, String user) =>
      'There is no database called "$database", and "$user" can\'t create one. '
      'Give that account the CREATEDB permission, or choose a database that '
      'exists.';
  @override
  String setupIncomplete(String missing) =>
      'Setup is missing $missing. Go back to the Till step, register this '
      'till, then try again.';
  @override
  String get missingTerminalName => 'a till name';
  @override
  String get missingBusinessIdentity => 'the business identity';
  @override
  String get missingBranch => 'a branch';
  @override
  String get missingBranchPrefix => 'the branch invoice prefix';
  @override
  String get missingTerminalId => 'a till ID';
  @override
  String couldNotSaveSetup(Object error) =>
      "Could not save this till's setup: $error";
  @override
  String get platformAddressRequired =>
      'Enter the XOrder address first, or choose Offline to keep sales in '
      'this building only.';
  @override
  String get databasePasswordRequired =>
      'Enter the database password first. If PostgreSQL has no password on '
      'this computer, type anything.';
  @override
  String couldNotReach(String address) =>
      'Could not reach $address. Check the address, and that the server is on '
      'and on this network.';
  @override
  String get noPlatformAddressInForce =>
      'There is no XOrder address. Go back to the Connection step and enter '
      'one.';
  @override
  String get terminalNotRegisteredYet =>
      "This till is not registered yet, so it can't get the menu.";
  @override
  String get setupResumed =>
      'Setup continued from where it stopped. This till was already linked, '
      'so no code was needed.';

  @override
  String get refusalPairingCodeInvalid =>
      'That setup code is wrong. Check it with whoever added this till on the '
      'dashboard.';
  @override
  String get refusalPairingCodeSpent =>
      'That setup code has already been used. Issue a new one from the '
      'dashboard.';
  @override
  String get refusalPairingCodeExpired =>
      'That setup code has expired. Issue a new one from the dashboard.';
  @override
  String get refusalCredentialsRejected =>
      'Wrong username or password. Check them with a manager, or use a setup '
      'code.';
  @override
  String get refusalNoBranches =>
      'This business has no branches yet. Add one in the dashboard first.';
  @override
  String get refusalBranchUnknown =>
      'That branch is not on this server any more. Pick another.';
  @override
  String refusalTenantUnknown(String tenant) =>
      'No business named "$tenant" exists on this server. Check the short '
      'name on the previous step.';
  @override
  String refusalWrongPlatform(String platform) =>
      '$platform is not an XOrder server. Check the XOrder address on the '
      'Connection step.';
  @override
  String refusalPlatformUnreachable(String platform) =>
      'Could not reach $platform. Check the XOrder address on the Connection '
      'step, then try again.';
  @override
  String get refusalClaimUnreadable =>
      "This till could not read XOrder's answer. Update the app, or use a "
      'code from the dashboard.';
  @override
  String get refusalNoPlatformConfigured =>
      'This till has no XOrder address yet. Go back to the Connection step '
      'and enter one.';
  @override
  String get refusalNoDatabaseReachable =>
      "This till can't reach the branch database yet. Go back to the "
      'Connection step and test it.';
  @override
  String get refusalAdoptUnsupported =>
      'This server has no tills created in advance. Name this till and '
      'register it.';
  @override
  String get refusalValidationFailed =>
      'Enter the username and password of someone who can add a till.';
  @override
  String get refusalTerminalSeatLimit =>
      'Your plan has no room for another till. Remove one you no longer use '
      'on the dashboard, or upgrade the plan, then try again.';
  @override
  String get claimOverTerminalCount =>
      'This till is registered, but you now have more tills than your plan '
      'allows. Ask the owner to remove one or upgrade the plan.';
  @override
  String get catalogueArrivesAtFirstSync =>
      'The menu has not arrived yet. It will come with the first sync.';
  @override
  String menuDownloadRefused(String address, String answer) =>
      'Could not download the menu. $address answered: $answer. Check the '
      'XOrder address and try again.';
  @override
  String get menuDownloadSilence => 'silence';
  @override
  String menuDownloadHttp(int? status) => 'HTTP $status';
  @override
  String menuShapeNotUnderstood(String address) =>
      'This till could not read the menu from $address. Update the app and '
      'try again.';
  @override
  String get testConnection => 'Test connection';
  @override
  String get singleMachineHelp =>
      'This licence covers one till, so the database stays on this computer. '
      'It is the only copy, so take backups.';
  @override
  String sharedDatabaseHelp(int terminals) =>
      'This licence covers $terminals tills. One computer holds the database and the others use it over this network. Enter its address, or this computer\'s own if the database is here.';
  @override
  String get sendingSales => 'Sending sales';
  @override
  String get sendingSalesHelp =>
      'The till sells offline either way. This sets when sales are sent.';

  @override
  String unreachable(String address) =>
      'Could not reach $address. Check the address, and that the server is on '
      'and on this network.';
  @override
  String dnsFailure() =>
      'That server name was not found. Use its IP address instead.';
  @override
  String tcpFailure(int port) =>
      'No answer on port $port. Check that PostgreSQL is running, that '
      'listen_addresses includes this network, and that the firewall allows '
      'it.';
  @override
  String authFailure(String user) =>
      'PostgreSQL refused the username or password. Check that the account '
      '"$user" exists and the password is right.';
  @override
  String tlsFailure() =>
      'The secure connection to the database failed, so this till did not '
      'connect. Check that the server is on, then try again.';
  @override
  String get tlsUntrusted =>
      'This till has not connected to this database server before. Compare '
      'the fingerprint below with the one on the main device before you trust '
      'it.';
  @override
  String get tlsCertificateChanged =>
      "The database server's fingerprint has changed. If the main device was "
      'set up again, compare the new fingerprint and confirm it. If not, stop '
      'and call your technician. Someone may be intercepting the network.';
  @override
  String tlsNameMismatch(String host) =>
      'This till trusts this server, but not at the address "$host". Use the '
      "main device's computer name or the address it had when it was set up, "
      'or run its setup again.';
  @override
  String get tlsNotOffered =>
      'The database server does not allow a secure connection. Run setup on '
      'the main device again and tick "Let other tills on this network use '
      'this database".';
  @override
  String get serverCertificateTitle => 'Database server certificate';
  @override
  String get serverCertificateCompare =>
      'Compare this fingerprint with the one on the main device, in '
      'Management › Devices. Confirm only if every character matches.';
  @override
  String get serverCertificateConfirm => 'They match. Trust this server';
  @override
  String get serverCertificatePaired =>
      'Paired. This till accepts only the certificate with this fingerprint.';
  @override
  String get certificateValidUntil => 'Valid until';
  @override
  String get copyFingerprint => 'Copy the fingerprint';
  @override
  String get fingerprintCopied => 'Fingerprint copied';
  @override
  String get dbUnavailableSecureConnection =>
      'This till could not confirm that this is your own database server, so '
      'it did not connect. Call your installer. Do not change any network '
      'settings.';
  @override
  String get insecureLanWarning =>
      "This till's connection to the database is not encrypted. It was turned "
      'off in Management › Devices.';
  @override
  String get lanEncryptionTitle => 'Network encryption';
  @override
  String get serverCertificateThisMachine =>
      'Other tills use this fingerprint to check they are connecting to this '
      'computer. Read it to whoever is setting one up.';
  @override
  String get serverCertificateNone =>
      "Other tills can't connect to this computer. Its setup did not allow it.";
  @override
  String get lanEncryptedPinned =>
      'Encrypted. This till trusts only the database server certificate with '
      'this fingerprint.';
  @override
  String get lanEncryptedVerified =>
      "Encrypted, and verified against this computer's trusted certificate "
      'authorities.';
  @override
  String get lanEncryptionTurnOff => 'Turn encryption off';
  @override
  String get lanEncryptionTurnOffTitle => 'Send database traffic unencrypted?';
  @override
  String get lanEncryptionTurnOffBody =>
      "Anyone on this network will be able to read your sales and this till's "
      "database password. Do this only if the database server can't use "
      'encryption. It works only on this local network, and the server must '
      'allow it. This is recorded, and the start screen will show a warning.';
  @override
  String get lanEncryptionTurnOn => 'Turn encryption back on';
  @override
  String get lanEncryptionTurnOnBody =>
      "This is the database server's fingerprint. Compare it with the one on "
      'the main device. Confirm only if every character matches.';
  @override
  String get lanEncryptionNotRecorded =>
      'Nothing was changed, because it could not be recorded in the activity '
      'log.';
  @override
  String get lanEncryptionNotSaved =>
      'Nothing was changed, because this till could not save it. Check that '
      'the disk has space and try again.';
  @override
  String get lanEncryptionNoCertificate =>
      'Encryption is still off, because the database server sent no '
      'fingerprint. Check that it is running and that its setup turned '
      'encryption on.';
  @override
  String queryFailure(String database) =>
      'Connected, but the database did not answer as expected. Check that '
      '"$database" is the right database.';
  @override
  String connectionOk(String database) =>
      'Connected to "$database". This till can use it.';
  @override
  String missingDatabase(String database) =>
      'The login works, but there is no database called "$database" yet. That '
      'is normal on a first install. Continue, and the next step creates it.';
  @override
  String roleMissing(String role) =>
      'PostgreSQL has no account called "$role". Create it in PostgreSQL, or '
      'enter one that exists above.';

  @override
  String get licenceKey => 'Licence key';
  @override
  String get licenceServer => 'Licence server';
  @override
  String get licenceServerHelp =>
      'Where the key is checked. Change it only if your licence came from '
      'another server. Leave it empty to use the usual address.';
  @override
  String get activateOnline => 'Activate online';
  @override
  String get licenceOnlineHelp =>
      'XOrder checks the key online and sends the licence to this till.';
  @override
  String get licenceOfflineHelp =>
      "This version can't activate a key online. Ask your supplier for one "
      'that can.';
  @override
  String licenceCoverage(String tenant, String? plan, int terminals) =>
      '${_bidi(tenant)}${plan == null ? '' : ' · ${_bidi(plan)}'} · ${terminals == 1 ? '1 till' : '$terminals tills'}';
  @override
  String get cashUpNeverGated =>
      'You can always close the shift, reprint and export your data, even '
      'without a licence.';

  @override
  String get business => 'Business';
  @override
  String get businessAddress => 'Business address';
  @override
  String get businessAddressHelp =>
      'Your dashboard address, as in cafe-nile.xorder.io. You can paste the full link.';
  @override
  String get ownerSignInHelp =>
      'Only the business owner can set up a till. The password is used once '
      'and never saved here.';
  @override
  String get stepOwnerSignInBlurb =>
      'Sign in with the business owner’s dashboard account.';
  @override
  String get cloudLicenceMissing =>
      "XOrder has no licence for this business, so this till can't sell yet. "
      'Ask XOrder for a cloud licence, then press Try again.';
  @override
  String get refusalNotOwner =>
      'Only the business owner can set up a till. Sign in with the owner’s '
      'dashboard account.';
  @override
  String get createdDataFile => 'Created this till’s encrypted data file.';
  @override
  String get dataFileAlreadyThere => 'This till’s data file is already here.';
  @override
  String get dataFileRefused =>
      "This till's data file could not be opened, so it can't sell yet. Press "
      'Try again. If it keeps failing, use a full reset for this device.';
  @override
  String get eachTillAlone =>
      'Tables, open orders and the cash drawer on this till do not show on '
      'other tills.';
  @override
  String get tablesShared =>
      'Tables are shared with the waiters and the other tills.';
  @override
  String get tablesOffline =>
      'Offline. Tables may be out of date. Your changes will be sent later.';
  @override
  String tablesWaiting(int n) =>
      n == 1 ? '1 change waiting to be sent' : '$n changes waiting to be sent';
  @override
  String tablesConflicts(int n) => n == 1
      ? '1 change was not saved. The table changed on another device.'
      : '$n changes were not saved. The tables changed on another device.';
  @override
  String tablesConflictsAt(String tables) =>
      'Check $tables and add what is missing.';
  @override
  String get tablesDismiss => 'Dismiss';
  @override
  String get username => 'Username';
  @override
  String get pinTypeHint => 'Press Enter or Tab, then type the PIN';
  @override
  String get password => 'Password';
  @override
  String get managerPassword => 'Manager password';
  @override
  String get manualCredentialsWarning =>
      "Don't use the owner's account here. Use one that can only add a till, "
      'because this password also opens the dashboard.';
  @override
  String connectedTo(String tenant) => 'Connected to $tenant';
  @override
  String branchesRetrieved(int branches) => branches == 1
      ? '1 branch found. Nothing is registered yet.'
      : '$branches branches found. Nothing is registered yet.';
  @override
  String get connectAndPullConfiguration => 'Connect & pull configuration';

  @override
  String get noOrderTypesConfigured => 'No order types configured';
  @override
  String get branchPaneHelp =>
      'The branch sets the order types on this till and the start of its '
      'invoice numbers.';
  @override
  String get terminalName => 'Till name';
  @override
  String get terminalNameProvisionedHelp =>
      'This name was set on the dashboard. Change it there.';
  @override
  String get terminalNameManualHelp =>
      'Shown on receipts and shift reports. Use the name your staff use.';
  @override
  String get registered => 'Registered';
  @override
  String get registerThisTerminal => 'Register this till';
  @override
  String get registerHelp =>
      'Adds this till to the business and gives it an invoice prefix.';
  @override
  String get whichTillIsThis => 'WHICH TILL IS THIS?';
  @override
  String get tillAwaitingDevice =>
      'Created in the dashboard, waiting for a device.';
  @override
  String get aNewTill => 'A new till';
  @override
  String get aNewTillBlurb =>
      'Not on the dashboard yet. It uses one place in your plan.';
  @override
  String get terminalNameHint => 'Counter 1';
  @override
  String get alreadySetUp => 'Set up';
  @override
  String get useThisTill => 'Use this till';
  @override
  String get replaceExistingTill => 'OR REPLACE A TILL IN USE';
  @override
  String tillInServiceSeen(String when) =>
      'In use on another computer · last seen $when';
  @override
  String get tillInServiceNeverSeen => 'In service on another computer';
  @override
  String get tillBlockedShiftOpen =>
      'Its shift is still open. Close it on that till first, or force-close '
      'it from the dashboard.';
  @override
  String tillBlockedUnsent(int count) =>
      '$count ${count == 1 ? 'sale' : 'sales'} not sent yet. Let that till '
      'send them first.';
  @override
  String get replaceThisTill => 'Replace this till';
  @override
  String get replaceTillHelp =>
      'Moves that till, with its name and history, to this computer. The '
      'other computer is signed out. It does not use another place in your '
      'plan.';
  @override
  String replaceTillTitle(String name) => 'Replace "$name"?';
  @override
  String replaceTillBody(String name, String? lastSeen) =>
      'This computer becomes "$name" and keeps its name and history. The old computer${lastSeen == null ? '' : ' (last seen $lastSeen)'} will be signed out and stop working. Sales it has not sent to XOrder stay on it.';
  @override
  String get refusalTerminalShiftOpen =>
      'That till still has an open shift. Close it there, or force-close it '
      'from the dashboard, then try again.';
  @override
  String get adoptTerminalHelp =>
      'Uses a till already created on the dashboard, with its name and '
      'branch. It does not use another place in your plan.';
  @override
  String get registerCloudHelp =>
      'Registering connects this till to your XOrder account and downloads '
      "the menu. You can't skip this step.";
  @override
  String get terminalId => 'Till ID';
  @override
  String get terminalIdHelp =>
      'Created once for this computer and never changes. Reinstalling keeps '
      'it. A new computer gets a new one.';
  @override
  String get findPrinters => 'Find printers';
  @override
  String get lookingForPrinters => 'Looking…';
  @override
  String get testPrint => 'Test print';
  @override
  String get testReceiptSent => 'Test receipt sent.';
  @override
  String get nothingPrinted => 'Nothing printed. Check the printer.';
  @override
  String get cashDrawerAttached => 'Cash drawer attached';
  @override
  String get cashDrawerAttachedBlurb => 'Opened by the printer kick port.';
  @override
  String get scannerAttached => 'Barcode scanner attached';
  @override
  String get scannerAttachedBlurb =>
      'Keyboard-wedge scanners need no configuration.';
  @override
  String get hardwareHelp =>
      'All optional. The till can sell without a printer.';

  @override
  String get currency => 'Currency';
  @override
  String currencyValue(String code, int decimals) =>
      '$code · $decimals decimals';
  @override
  String get serviceCharge => 'Service charge';
  @override
  String get serviceChargeValue => '12% · dine-in only';
  @override
  String get vat => 'VAT';
  @override
  String get vatValue => '14% · on subtotal + service';
  @override
  String get rounding => 'Rounding';
  @override
  String get roundingValue => 'Half-up, once at the tax line';
  @override
  String get moneyRules => 'Money';
  @override
  String get moneyComesFromPlatform => 'Taxes on this till come from XOrder.';
  @override
  String get serviceDineInOnly => 'Dine-in only';
  @override
  String get ratesFromThisTerminal =>
      'These rates apply to every new order on this till. Changing them '
      'changes what customers pay.';
  @override
  String get ratesNotSetYet =>
      'No rates are set, so this till uses its built-in ones and says so on '
      'receipts. Set your own. Zero is allowed.';
  @override
  String get saveRates => 'Save rates';
  @override
  String get ratesSaved => 'Saved. New orders use these rates.';
  @override
  String get floorPlanHint => 'The tables your guests sit at';
  @override
  String get paneDining => 'Dining areas & tables';
  @override
  String get tabAccount => 'Account';
  @override
  String get floorComesFromPlatform =>
      'The floor plan on this till comes from XOrder.';
  @override
  String get addTable => 'Add table';
  @override
  String get addSeveralTables => 'Add several';
  @override
  String get bulkTablesTitle => 'Add several tables';
  @override
  String get bulkTablePrefix => 'Name';
  @override
  String get bulkTableStart => 'First number';
  @override
  String get bulkTableQuantity => 'How many';
  @override
  String get bulkTableDefaultPrefix => 'Table';
  @override
  String bulkTablePreview(String first, String last, int count) =>
      '$count tables: $first to $last';
  @override
  String bulkTablesCreated(int count) => 'Added $count tables';
  @override
  String bulkTablesCreate(int count) => 'Add $count tables';
  @override
  String bulkTableQuantityInvalid(int max) => 'Enter a number from 1 to $max.';
  @override
  String get bulkTableStartInvalid =>
      'Enter a first number from 1, up to 9999 for the last table.';
  @override
  String get bulkTableSeatsInvalid => 'A table seats at least one person.';
  @override
  String get bulkTablePrefixInvalid => 'That name is too long.';
  @override
  String bulkTableClashes(String names) =>
      'These names already exist in this branch: $names. Change the name or the first number.';
  @override
  String get tableLabel => 'Label';
  @override
  String get tableSeatsLabel => 'Seats';
  @override
  String get tableArea => 'Area';
  @override
  String get takeOutOfService => 'Out of service';
  @override
  String get noTablesYet => 'No tables yet. Add your first one.';
  @override
  String tableSummary(int tables) => '$tables tables';
  @override
  String get fromDeviceConfiguration => 'From device configuration';
  @override
  String get deviceTaxHelp =>
      'These rates are saved on this till, and receipts say so.';
  @override
  String get downloadMenu => 'Download menu';
  @override
  String get downloadAgain => 'Download again';
  @override
  String itemsCached(int items) => items == 1
      ? '1 item saved on this till.'
      : '$items items saved on this till.';
  @override
  String get menuEmpty => 'No menu on this till';
  @override
  String get menuEmptyHelp =>
      'Your menu has no items yet. You can finish setup, but add items before '
      'you sell. They arrive here on their own.';
  @override
  String get menuEmptyHelpOffline =>
      'There are no items yet. Finish setup, then add your menu in Management '
      'before you sell.';
  @override
  String get cataloguePaneHelp =>
      'The menu is saved on this till, so you can sell without internet. It '
      'updates on its own.';
  @override
  String get readMenu => 'Check the menu';
  @override
  String get readMenuAgain => 'Check again';
  @override
  String get cataloguePaneHelpOffline =>
      'This reads the menu already on this computer. A new till has an empty '
      'menu. Add yours in Management after setup.';
  @override
  String catalogueDownloadFailed(Object error) =>
      'Could not download the menu: $error';
  @override
  String get summaryLanguage => 'Language';
  @override
  String get summaryConnection => 'Connection';
  @override
  String get summaryThisMachine => 'This computer';
  @override
  String get summaryUpstream => 'Upstream';
  @override
  String get summaryBusiness => 'Business';
  @override
  String get summaryBranch => 'Branch';
  @override
  String get summaryTerminal => 'Till';
  @override
  String get summaryPrinter => 'Printer';
  @override
  String get summaryNoPrinter => 'No printer. Receipts will wait';
  @override
  String get summaryCashDrawer => 'Cash drawer';
  @override
  String get summaryScanner => 'Scanner';
  @override
  String get summaryAttached => 'Attached';
  @override
  String get summaryMenu => 'Menu';
  @override
  String get summaryLicence => 'Licence';
  @override
  String get summaryHelp =>
      'You can change all of this later in Settings, except the till ID.';
  @override
  String get notSet => '—';
  @override
  String get resetTerminal => 'Reset this till';
  @override
  String get resetTerminalTitle => 'Reset this till?';
  @override
  String get resetTerminalBody =>
      'You will set up the branch, till name and database again. Your sales '
      'stay in the database. The till ID and licence stay the same.';
  @override
  String get resetTerminalShiftOpen =>
      'Close the open shift before resetting. Its drawer has not been counted yet.';
  @override
  String get resetTerminalShiftUnknown =>
      'Could not check if a shift is open. Check the database connection and '
      'try again.';
  @override
  String get resetTerminalConfirm => 'Reset and run setup';
  @override
  String get resetTerminalHint =>
      'Use this to move the till to another branch server, or if its database '
      'password is lost. Your sales stay in the database. Close the shift '
      'first.';
  @override
  String get paneTerminal => 'Till';
  @override
  String get paneTerminalBlurb => 'Set up this till again';

  @override
  String get moneySettingsWaiting =>
      'New tax and fee settings start from the next shift. Table bills '
      'already use them.';
  @override
  String get terminalRejectedTitle => 'This till is no longer linked to XOrder';
  @override
  String get terminalRejectedBody =>
      'This till is no longer linked to XOrder. You can keep selling. Sales '
      'are saved here and sent once it is set up again.';
  @override
  String get terminalRejectedQueued =>
      '{count} sale(s) saved here. They will be sent once this till is set up '
      'again.';

  @override
  String get hardResetButton => 'Full reset of this till';
  @override
  String get hardResetTitle => 'Erase this till and start over?';
  @override
  String get hardResetBody =>
      "This erases this till's setup, saved passwords and licence. You will "
      'need the licence key to start again. It does not delete any database, '
      'sale or backup, or anything on XOrder.';
  @override
  String get hardResetConfirm => 'Erase and start over';
  @override
  String hardResetFailed(String error) =>
      'Could not erase everything: $error';
  @override
  String get forceResetTitle => 'Delete this till and set it up again?';
  @override
  String get forceResetBody =>
      'This removes the business, branch and till setup from this computer. '
      'You can then connect it to another account. Nothing on XOrder is '
      'deleted.';
  @override
  String get forceResetShiftOpen =>
      '{ref} is still open. It will not be closed, and its cash will never be '
      'counted.';
  @override
  String get forceResetQueued =>
      'Sales not sent to XOrder: {count}. They stay on this computer, but '
      'will never be sent after the reset.';
  @override
  String get forceResetConfirm => 'Delete and set up again';
  @override
  String get forceResetAlsoHard =>
      "Full reset: also erase the licence, saved passwords and this till's "
      'identity';
  @override
  String get forceResetHardNeedsPin =>
      'Not available, because no PIN could be checked. Use the normal reset.';
  @override
  String get forceResetHardShiftOpen =>
      'Not available while a shift is open. Close the shift first, or use the '
      'normal reset.';
  @override
  String get forceResetHardUnsent =>
      'Not available while sales have not been sent to XOrder. Let them send '
      'first, or use the normal reset.';
  @override
  String get forceResetHardUnknown =>
      "Not available. This till can't tell if a shift is open or if sales are "
      'unsent. Use the normal reset.';
  @override
  String get forceResetHardHeld =>
      'Not available. The last reset did not check for an open shift or '
      'unsent sales. Finish setup so the till can check, then reset.';
  @override
  String get forceResetSignInTitle => 'Who is resetting this till?';
  @override
  String get forceResetSignInHelp =>
      'Enter the username and PIN of someone who can manage tills.';
  @override
  String get forceResetSignInRefused =>
      "This account can't reset the till, or the details are wrong.";

  @override
  String get settings => 'Settings';
  @override
  String get syncNow => 'Sync now';
  @override
  String get management => 'Management';
  @override
  String get windowMenu => 'Window';

  @override
  String get capOperate => 'Sell at the till';
  @override
  String get capCatalogView => 'See the menu';
  @override
  String get capCatalogManage => 'Add and change menu items and prices';
  @override
  String get capPurchaseManage =>
      'Order stock, book in deliveries and pay suppliers';
  @override
  String get capStaffManage => 'Add staff, set roles and reset PINs';
  @override
  String get capTerminalManage => 'Register and reset tills';
  @override
  String get capSettingsManage => 'Change business settings and tax';
  @override
  String get capDiscountApply => 'Apply a discount';
  @override
  String get capPriceOverride => 'Override a price';
  @override
  String get capOrderVoid => 'Void an order or a sent line';
  @override
  String get capOrderItemCancel => 'Remove an item before the kitchen sees it';
  @override
  String get capOrderItemVoid => 'Remove an item the kitchen has already made';
  @override
  String get capOrderViewAll => 'See every order this branch has taken';
  @override
  String get capCashOpenWithoutSale => 'Open the drawer without a sale';
  @override
  String get capShiftViewExpectedCash =>
      'See what the drawer should hold, before counting it';
  @override
  String get capCashVarianceView => 'See the difference after counting';
  @override
  String get capDayClose => 'Close the trading day';
  @override
  String get capDayForceClose =>
      'Close the day while tables or orders are still open';
  @override
  String get capOrderRefund => 'Refund a sale';
  @override
  String get capReceiptReprint => 'Reprint a receipt';
  @override
  String get capShiftOpen => 'Open a shift';
  @override
  String get capShiftClose => 'Close a shift and count the drawer';
  @override
  String get capCashMovement => 'Cash in, cash out and petty expenses';
  @override
  String get capReportsView => 'See reports';
  @override
  String get capBackupManage => 'Back up and restore the database';
  @override
  String get capAdminEnter => 'Open Admin Mode';
  @override
  String get capPaymentRemove => 'Take a payment off an unsettled bill';

  @override
  String get capCustomersCreate => 'Add a customer from the order';

  @override
  String get capOrderTypesManage => 'Choose which order types are sold';

  @override
  String get capBrandingManage => 'Change the business logo';
  @override
  String get capFinanceAccounts =>
      'Manage money accounts';
  @override
  String get actFinancialAccountSaved =>
      'Changed a money account';
  @override
  String get actTenderAccountDefaultSaved =>
      'Changed where a payment method pays in';
  @override
  String get actTenderAccountLinksSaved =>
      'Changed which accounts a payment method can use';
  @override
  String get refusalAccountNameMissing =>
      'An account needs a name.';
  @override
  String get refusalAccountNameTaken =>
      'You already have an account with this name.';
  @override
  String get refusalAccountReference =>
      'Use a short label such as the last four digits, not a full account number.';

  @override
  String get refusalAccountNameNumber =>
      "Don't use an account number as the name. Use a short name, and put the "
      'last few digits in the reference.';
  @override
  String get refusalAccountBranchUnknown =>
      'Choose one of your branches.';
  @override
  String get refusalAccountMethodUnknown =>
      'Choose one of your payment methods.';
  @override
  String get refusalAccountUnavailable =>
      'Choose an account that is switched on.';
  @override
  String get refusalAccountOtherBranch =>
      'This account belongs to a different branch.';
  @override
  String get refusalAccountKindMismatch =>
      'This account does not fit the payment method. Cash needs a cash '
      'account, cards a bank account, and wallets a wallet account.';
  @override
  String get accountsNotMatching => 'Does not match this method';
  @override
  String accountsNoMatchingKind(String kind) =>
      'No $kind account yet. Add one above.';
  @override
  String get refusalAccountIsDefault =>
      'This account is the default for a payment method. Choose another account for it first.';
  @override
  String get refusalAccountIsLinked =>
      'A payment method still pays into this account. Remove it from that payment method first.';
  @override
  String get refusalAccountLinkIsDefault =>
      'This account is the default for this payment method. Choose another default first.';
  @override
  String get paneFinanceAccounts =>
      'Accounts';
  @override
  String get financeAccountsBlurb =>
      'Where your money is kept, and which account each payment method uses. '
      'No money is recorded in accounts yet, so sales, shifts and reports '
      'stay the same.';
  @override
  String get accountsAdd =>
      'Add account';
  @override
  String get accountsEdit =>
      'Edit account';
  @override
  String get accountsNone =>
      'No accounts yet';
  @override
  String get accountsNoneHint =>
      'Add a cash drawer, bank account or wallet, then choose one for each '
      'payment method.';
  @override
  String get accountKindCash =>
      'Cash';
  @override
  String get accountKindBank =>
      'Bank';
  @override
  String get accountKindWallet =>
      'Wallet';
  @override
  String get accountName =>
      'Account name';
  @override
  String get accountType =>
      'Type';
  @override
  String get accountBranch =>
      'Branch';
  @override
  String get accountAllBranches =>
      'All branches';
  @override
  String get accountBranchHint =>
      'Choose "All branches" if the whole business uses this account.';
  @override
  String get accountReferenceLabel =>
      'Reference (optional)';
  @override
  String get accountReferenceHint =>
      'A short label, such as the last four digits. Never the full account '
      'number.';
  @override
  String get accountSwitchOn =>
      'Switch on';
  @override
  String get accountsComeFromPlatform =>
      'Accounts come from XOrder. Change them on the dashboard. They arrive '
      'here at the next sync.';
  @override
  String get accountsDefaultsTitle =>
      'Where each payment method pays in';
  @override
  String get accountsDefaultsHint =>
      'Add the accounts each method can use, then choose its default. '
      'A branch can use its own.';
  @override
  String get accountsNoMethods =>
      'Add a payment method first.';
  @override
  String get accountsPaysIntoAll =>
      'All branches';
  @override
  String get accountsPaysInto =>
      'Pays into';
  @override
  String get accountsSameAsAll =>
      'Same as all branches';
  @override
  String get accountsNoAccount =>
      'No account';
  @override
  String get accountsLinked => 'Accounts';
  @override
  String get accountsNoneLinked => 'No account yet';
  @override
  String get accountsLinkAdd => 'Add an account';
  @override
  String get accountsLinkFirst =>
      'Add an account to this method first.';
  @override
  String accountsUnlink(String name) => 'Remove $name';
  @override
  String get accountsIsDefault => 'Default';

  @override
  String get actBusinessLogoSaved => 'Changed the business logo';

  @override
  String get actBusinessLogoRemoved => 'Removed the business logo';

  @override
  String get logoRefusedEmpty => 'That file is empty.';

  @override
  String get logoRefusedTooLarge =>
      'That picture is too large. Use one under 2 MB.';

  @override
  String get logoRefusedUnsupported => 'Use a PNG or JPG picture.';

  @override
  String get logoRefusedUnreadable =>
      'That picture could not be read. Try saving it again as a PNG or JPG.';

  @override
  String get logoRefusedTooSmall =>
      'That picture is too small. Use one at least 64 × 64 pixels.';

  @override
  String get logoRefusedTooBig =>
      'That picture is too big. Use one no larger than 4096 × 4096 pixels.';

  @override
  String get businessLogoTitle => 'Business logo';

  @override
  String get businessLogoHint =>
      "Shown on this till's start screen. PNG or JPG, up to 2 MB.";

  @override
  String get businessLogoNone =>
      'No logo yet. The XOrder mark is shown until you add one.';

  @override
  String get businessLogoChoose => 'Choose a picture…';

  @override
  String get businessLogoReplace => 'Replace picture';

  @override
  String get businessLogoRemove => 'Remove logo';

  @override
  String get businessLogoFromPlatform =>
      'This logo comes from XOrder. Change it on the dashboard. It arrives '
      'here at the next sync.';

  @override
  String get businessLogoNeedPermission =>
      'Changing the logo needs the “Change the business logo” permission.';

  @override
  String get businessLogoReadFailed => 'That file could not be opened.';

  @override
  String get businessLogoSavedNote => 'Logo saved.';

  @override
  String get businessLogoRemovedNote => 'Logo removed.';

  @override
  String get orderTypesNeedPermission =>
      'Choosing which order types are sold needs permission. Ask the owner.';

  @override
  String get contentLanguagesTitle => 'Menu languages';

  @override
  String get contentLanguagesHint =>
      'The language you write your menu in. Names already written in the '
      "other language are kept. This does not change the till's own language.";

  @override
  String get contentLanguagesArabic => 'Arabic only';

  @override
  String get contentLanguagesEnglish => 'English only';

  @override
  String get contentLanguagesFromPlatform =>
      'Menu languages come from XOrder. Change them on the dashboard.';

  @override
  String get contentLanguagesNeedPermission =>
      'Changing the menu languages needs permission. Ask the owner.';

  @override
  String get actContentLanguagesSaved => 'Changed the menu languages';

  @override
  String get customerCreateNotAllowed =>
      "You can't add customers. Ask a manager, or pick a saved customer.";
  @override
  String get capReportExport => 'Export reports and sales to Excel';
  @override
  String removePaymentTitle(String what) => 'Take $what off this bill';
  @override
  String get removePaymentAction => 'Take it off';
  @override
  String get removePaymentRefused =>
      'A supervisor must approve removing this payment.';

  @override
  String get capGroupSelling => 'Selling';
  @override
  String get capGroupMoney => 'Money and corrections';
  @override
  String get capGroupDrawer => 'The drawer';
  @override
  String get capGroupBackOffice => 'Back office';

  @override
  String get listAnd => ' and ';
  @override
  String get listSeparator => ', ';

  @override
  String refusalNotPermitted(String capability) =>
      'You need permission to $capability.';
  @override
  String refusalRoleStillHeld(String names) =>
      'This role is still held by $names. Move them to another role first.';
  @override
  String get refusalRoleIsSystemDefined =>
      'This role came with XOrder POS. You can rename it and change its '
      'permissions, but not delete it.';
  @override
  String refusalUserSeatsExhausted(int maxUsers) => maxUsers == 1
      ? 'Your licence allows 1 user, and it is in use. Disable someone who has left, or ask your supplier for a bigger licence.'
      : 'Your licence allows $maxUsers users, and all are in use. Disable someone who has left, or ask your supplier for a bigger licence.';
  @override
  String refusalUsernameTaken(String username) =>
      '"$username" is already used. Choose another username.';
  @override
  String get refusalWouldLockEveryoneOut =>
      'This is the last account that can manage staff. Give someone else that '
      'permission first.';
  @override
  String get refusalEditedElsewhere =>
      'Someone changed this on another till while you were editing. Close it '
      'and open it again.';
  @override
  String get refusalAdministratorCredentialRequired =>
      'Management needs the back-office database password. Close this screen '
      'and open Management again to enter it.';
  @override
  String get refusalNoDatabaseConfigured =>
      'This till has no branch database yet. Finish setup first.';
  @override
  String get refusalOwnerMustKeepEverything =>
      "The owner always has every permission. You can't remove any.";
  @override
  String refusalCashiersAreNotAdministrators(String capabilities) =>
      "Cashiers can't have this permission: $capabilities. Use a supervisor "
      'or manager role.';

  @override
  String refusalCannotGrantWhatYouLack(String capabilities) =>
      "You can't give $capabilities, because you don't have it yourself. Ask "
      'someone who does.';

  @override
  String refusalManagedByPlatform(String what) => switch (what) {
    'staff' => 'Staff come from XOrder. Change them on the dashboard.',
    'catalogue' => 'The menu comes from XOrder. Change it on the dashboard.',
    'floor' => 'The floor plan comes from XOrder. Change it on the dashboard.',
    'money' =>
      'Taxes and charges come from XOrder. Change them on the dashboard.',
    _ => 'This comes from XOrder. Change it on the dashboard.',
  };

  @override
  String refusalOwnerAlreadyExists(String ownerName) =>
      '$ownerName is already the owner, and a business has only one. To '
      'change the owner, disable $ownerName first, then choose Owner for the '
      'new person.';
  @override
  String get refusalOwnerIsFixed =>
      "The owner's role and permissions can't be changed. To change the "
      'owner, disable them first, then choose Owner for someone else.';
  @override
  String get refusalOwnerPinIsTheirs =>
      "Only the owner can change the owner's PIN. They do it here, from their "
      'own row.';
  @override
  String get refusalOwnerIsNotAnExtraRole =>
      "Owner can't be an extra role. Choose it as the person's main role.";

  @override
  String get refusalPurchaseAlreadySent =>
      "This order was already sent to the supplier. You can't change it or "
      'send it again.';
  @override
  String get refusalPurchaseGoodsArrived =>
      "You can't change this order, because some goods have already arrived.";
  @override
  String get refusalPurchaseCancelled =>
      "This order was cancelled and can't be reopened. Create a new one.";
  @override
  String get refusalPurchaseHasNoLines =>
      'This order is empty. Add items before sending it.';
  @override
  String get refusalPurchaseQuantityNotPositive =>
      'Every line needs a quantity above zero.';
  @override
  String get refusalPurchaseCannotCancelArrived =>
      "You can't cancel this order, because some goods have already arrived. "
      'It stays open for the rest.';
  @override
  String get refusalPurchaseAllArrived =>
      "Everything on this order has arrived, so it can't be cancelled.";
  @override
  String get refusalPurchaseFollowsTheGoods =>
      'To mark this order as received, receive the goods.';
  @override
  String refusalInvoiceHasPayments(String paid) =>
      'There is $paid paid against this invoice. Void the payments first.';
  @override
  String get refusalInvoicePaidInFull =>
      'That invoice is already paid in full.';
  @override
  String refusalStockHeldInAnotherUnit(
    String item,
    String quantity,
    String heldUnit,
    String askedUnit,
  ) =>
      '$item has $quantity $heldUnit in stock. Stock is never converted from '
      'one unit to another, so while any is held it is counted and booked in '
      'as $heldUnit only, not $askedUnit.';


  @override
  String get riskLow => 'Low';
  @override
  String get riskMedium => 'Medium';
  @override
  String get riskHigh => 'High';
  @override
  String get riskCritical => 'Critical';
  @override
  String get roleCannotGrant => 'you do not hold this';
  @override
  String get roleNew => 'New role';
  @override
  String get roleTemplateExplain =>
      'Start from one of these, then change it as you like.';
  @override
  String roleTemplateCount(int count) =>
      count == 1 ? '1 permission' : '$count permissions';

  @override
  String grantsFor(String name) => 'Permissions for $name';
  @override
  String get grantsExplain =>
      'Changes for this person only. Tap a permission to give it or take it '
      'away.';
  @override
  String get grantsExtraRoles => 'Also holds';
  @override
  String get grantsCeilings => 'Limits';
  @override
  String get grantsDiscountCeiling => 'Largest discount';
  @override
  String get grantsNoCeiling => 'none';
  @override
  String get grantsExceptions => 'Permissions';
  @override
  String get grantsFromRole => 'from their role';
  @override
  String get grantsAllowed => 'granted';
  @override
  String get grantsDenied => 'taken away';
  @override
  String get grantsAction => 'Permissions';

  @override
  String get tenderTypes => 'Payment methods';
  @override
  String get tenderTypesHint =>
      'The payment methods this till offers, and which ones go in the drawer.';
  @override
  String get tenderTypesComeFromPlatform =>
      'Payment methods come from XOrder. Change them on the dashboard. They '
      'arrive here at the next sync.';
  @override
  String get tenderNew => 'New payment method';
  @override
  String get tenderEdit => 'Payment method';
  @override
  String get tenderNameEn => 'Name';
  @override
  String get tenderNameAr => 'Arabic name';
  @override
  String get tenderCode => 'Code';
  @override
  String get tenderKind => 'Kind';
  @override
  String tenderKindName(String wire) => switch (wire) {
    'cash' => 'Cash',
    'card' => 'Card',
    'wallet' => 'Wallet',
    'account' => 'On account',
    'voucher' => 'Voucher',
    _ => 'Other',
  };
  @override
  String get tenderCountsAsCash => 'Counts as cash';
  @override
  String get tenderCountsAsCashHint =>
      'Counted in the drawer when a shift is closed.';
  @override
  String get tenderOpensDrawer => 'Opens the drawer';
  @override
  String get tenderOpensDrawerHint =>
      'Turn on for vouchers you keep in the drawer.';
  @override
  String get tenderRequiresReference => 'Needs a reference';
  @override
  String get tenderRefundAllowed => 'Money can go back this way';
  @override
  String get tenderActive => 'Offered at the till';
  @override
  String get tenderActiveHint =>
      'Turn off to stop using it. Past sales do not change.';
  @override
  String get tenderRetired => 'retired';

  @override
  String get serviceCharges => 'Service charges';
  @override
  String get serviceChargesHint =>
      'Charges added to the bill, and the orders they apply to.';
  @override
  String get serviceChargesFallback =>
      'No charges set. The service charge rate on the Tax page is used.';
  @override
  String get chargeNew => 'New charge';
  @override
  String get chargeEdit => 'Charge';
  @override
  String get chargeName => 'Name on the bill';
  @override
  String get chargeHow => 'How it is worked out';
  @override
  String get chargePercentage => 'A percentage';
  @override
  String get chargeFixed => 'A fixed amount';
  @override
  String get chargeAppliesTo => 'Applies to';
  @override
  String get chargeAppliesToHint =>
      'If you choose none, it applies to every order.';
  @override
  String get chargeTaxable => 'VAT is charged on it';
  @override
  String get chargeTaxableHint =>
      'Turn off if you collect this fee for someone else.';
  @override
  String get chargeAutomatic => 'Added without being asked';
  @override
  String get chargeOptional => 'The customer may decline it';
  @override
  String get chargeOptionalHint =>
      'Staff can then remove it from a bill without permission.';
  @override
  String get chargeActive => 'In use';
  @override
  String get currencyEgp => 'EGP';

  @override
  String get suppliers => 'Suppliers';
  @override
  String get supplierNew => 'New supplier';
  @override
  String get supplierEdit => 'Supplier';
  @override
  String get supplierName => 'Name';
  @override
  String get supplierContact => 'Who to call';
  @override
  String get supplierEmail => 'Email';
  @override
  String get supplierPaymentTerms => 'Days to pay';
  @override
  String get supplierTermsHint =>
      'How many days you have to pay an invoice. Zero means pay on delivery.';
  @override
  String get supplierCode => 'Your reference for them';
  @override
  String get supplierNotes => 'Notes';
  @override
  String get supplierActive => 'Still buying from them';
  @override
  String get supplierActiveHint =>
      'Turn off to hide this supplier from new orders. Their history is kept.';
  @override
  String get supplierCashOnDelivery => 'cash on delivery';
  @override
  String supplierTermDays(int days) => '$days days';
  @override
  String get purchaseOrders => 'Purchase orders';
  @override
  String get purchaseOrderNew => 'New order';
  @override
  String get purchaseOrderEdit => 'Order';
  @override
  String get purchaseNoOrdersYet => 'Nothing has been ordered yet.';
  @override
  String get purchaseNoSuppliersYet =>
      'No suppliers yet. Add one to start ordering.';
  @override
  String get purchaseNeedsASupplier => 'Add a supplier first.';
  @override
  String get purchaseNeedsALine =>
      'Add at least one item, with a name, a quantity and a unit cost.';
  @override
  String get purchaseItem => 'Item';
  @override
  String get purchaseQty => 'Quantity';
  @override
  String get purchaseUnitCost => 'Unit cost';
  @override
  String get purchaseAddLine => 'Add a line';
  @override
  String purchaseLineCount(int count) => count == 1 ? '1 line' : '$count lines';
  @override
  String get purchaseSend => 'Send';
  @override
  String get purchaseReceive => 'Receive';
  @override
  String purchaseReceiveInto(String reference) => 'Receive against $reference';
  @override
  String get purchaseReceiveHint =>
      'Each box shows what has not arrived yet. Change it if you received '
      'less.';
  @override
  String get purchaseOrdered => 'Ordered';
  @override
  String get purchaseOutstanding => 'Still owed';
  @override
  String get purchaseArrived => 'Arrived';
  @override
  String purchaseBookIn(int lines) =>
      lines == 1 ? 'Receive 1 item' : 'Receive $lines items';
  @override
  String get statusDraft => 'draft';
  @override
  String get statusSent => 'sent';
  @override
  String get statusPartReceived => 'part received';
  @override
  String get statusReceived => 'received';
  @override
  String get statusCancelled => 'cancelled';

  @override
  String get supplierInvoices => 'Invoices';
  @override
  String get invoiceNew => 'Enter an invoice';
  @override
  String get invoiceEdit => 'Invoice';
  @override
  String get invoiceHint =>
      'Enter the total and tax printed on the invoice. The net amount is '
      'calculated for you.';
  @override
  String get invoiceNumber => 'Their invoice number';
  @override
  String get invoiceTotal => 'Total on the invoice';
  @override
  String get invoiceTax => 'Of which VAT';
  @override
  String get invoiceTaxFromRate => 'or take it out at';
  @override
  String get invoiceIssued => 'Invoice date';
  @override
  String get invoiceDue => 'Due';
  @override
  String invoiceDueOnTerms(int days) => days == 0
      ? 'Due · on delivery'
      : days == 1
      ? 'Due · 1 day after invoice date'
      : 'Due · $days days after invoice date';
  @override
  String get invoiceAgainstOrder => 'Billing which order';
  @override
  String get invoiceNoOrder => 'No order';
  @override
  String get invoiceAgreesWithDelivery => 'Agrees with what arrived.';
  @override
  String get invoiceBilledMore =>
      'More than what arrived. Check with the supplier before you pay.';
  @override
  String get invoiceBilledLess =>
      'Less than what arrived. The rest may come on another invoice.';
  @override
  String invoiceDaysLate(int days) => days == 1 ? '1 day late' : '$days days late';
  @override
  String get invoiceNoneOutstanding => 'Nothing owed. Every invoice is paid.';
  @override
  String get invoiceVoid => 'Cancel';
  @override
  String get invoiceVoidWhy => 'Why is this invoice being cancelled?';
  @override
  String get invoicePay => 'Pay';
  @override
  String get notes => 'Notes';
  @override
  String paymentTo(String supplier) => 'Pay $supplier';
  @override
  String get paymentDoesNotTouchTheDrawer =>
      'No shift is open here, so the drawer does not change. This is recorded '
      'as paid from the office.';
  @override
  String get paymentFromTheDrawer => 'Take it from the till drawer';
  @override
  String get paymentFromTheDrawerHint =>
      'Turn on if you took the money from the drawer. Leave off if it came '
      'from the office.';
  @override
  String get paymentAgainst => 'Against';
  @override
  String get paymentAmount => 'Amount';
  @override
  String get paymentMethod => 'How it was paid';
  @override
  String get methodCash => 'Cash';
  @override
  String get methodTransfer => 'Transfer';
  @override
  String get methodCheque => 'Cheque';
  @override
  String get methodCard => 'Card';
  @override
  String get methodOther => 'Other';
  @override
  String get paymentReference => 'Reference';
  @override
  String get paymentOnAccount => 'On account';
  @override
  String get paymentOnAccountHint =>
      'Pays towards what you owe this supplier, not a specific invoice.';
  @override
  String get paymentPay => 'Record the payment';
  @override
  String get paymentNeedsAnAmount => 'How much was paid?';
  @override
  String paymentMoreThanTheBill(String room) =>
      'Only $room is left on that invoice. Put the rest on account.';
  @override
  String get paymentsList => 'Payments';
  @override
  String get paymentNonePaidYet => 'Nothing has been paid yet.';
  @override
  String get paymentVoid => 'Reverse';
  @override
  String get paymentVoidWhy => 'Why is this payment being reversed?';
  @override
  String get reasonListEmpty =>
      'No reasons are configured for this. Add some in Settings first.';

  @override
  String get actStaffCreated => 'Added somebody';
  @override
  String get actStaffUpdated => 'Changed a staff record';
  @override
  String get actStaffDisabled => 'Disabled somebody';
  @override
  String get actStaffReactivated => 'Brought somebody back';
  @override
  String get actStaffPinReset => 'Reset a PIN';
  @override
  String get actStaffRoleChanged => 'Changed somebody\'s role';
  @override
  String get actStaffGrantsChanged => 'Changed somebody\'s permissions';
  @override
  String get actRoleCreated => 'Created a role';
  @override
  String get actRoleUpdated => 'Changed a role';
  @override
  String get actRoleDeleted => 'Deleted a role';
  @override
  String get actPermissionOverridden => 'Approved something for somebody';
  @override
  String get actShiftOpened => 'Opened a shift';
  @override
  String get actShiftClosed => 'Closed a shift';
  @override
  String get actReceiptReprinted => 'Reprinted a receipt';
  @override
  String get actCategoryCreated => 'Added a category';
  @override
  String get actCategoryUpdated => 'Changed a category';
  @override
  String get actCategoryArchived => 'Archived a category';
  @override
  String get actCategoryRestored => 'Restored a category';
  @override
  String get actCategoryDeleted => 'Deleted a category';
  @override
  String get actProductCreated => 'Added a menu item';
  @override
  String get actProductUpdated => 'Changed a menu item';
  @override
  String get actProductArchived => 'Archived a menu item';
  @override
  String get actProductRestored => 'Restored a menu item';
  @override
  String get actProductRepriced => 'Changed a price';
  @override
  String get actMoneyConfigChanged => 'Changed the tax and rounding rules';
  @override
  String get actReceiptProfileChanged => 'Changed what the receipt says';
  @override
  String get actTableCreated => 'Added a table';
  @override
  String get actTableUpdated => 'Changed a table';
  @override
  String get actTableArchived => 'Archived a table';
  @override
  String get actTableRestored => 'Restored a table';
  @override
  String get actPurchaseOrderStatusChanged => 'Moved a purchase order on';
  @override
  String get actStockReceived => 'Booked in a delivery';
  @override
  String get actSupplierSaved => 'Added or changed a supplier';
  @override
  String get actSupplierInvoiceSaved => 'Entered a supplier invoice';
  @override
  String get actSupplierInvoiceVoided => 'Cancelled a supplier invoice';
  @override
  String get actSupplierPaid => 'Paid a supplier';
  @override
  String get actSupplierPaymentVoided => 'Reversed a payment to a supplier';
  @override
  String get actServiceChargeSaved => 'Changed a service charge';
  @override
  String get actTenderTypeSaved => 'Changed a payment method';
  @override
  String get actOrderTypeSaved => 'Changed an order type';
  @override
  String get actTaxGroupSaved => 'Changed a tax rate';
  @override
  String get actComboSaved => 'Saved a combo';
  @override
  String get actProductOptionsChanged => "Changed an item's sizes or extras";
  @override
  String get actOptionGroupSaved => 'Changed a sizes or extras group';
  @override
  String get actOptionGroupRepriced => 'Changed the price of a size or extra';
  @override
  String get actOptionGroupDeleted => 'Deleted a sizes or extras group';
  @override
  String get fieldYes => 'yes';
  @override
  String get fieldNo => 'no';
  @override
  String get unitEach => 'each';
  @override
  String get unitKilogram => 'kg';
  @override
  String get unitGram => 'g';
  @override
  String get unitLitre => 'L';
  @override
  String get unitMillilitre => 'ml';
  @override
  String get unitBox => 'box';
  @override
  String get unitPack => 'pack';
  @override
  String get supplierOwes => 'owed';
  @override
  String get supplierOverdue => 'overdue';

  @override
  String get fieldTaxGroup => 'Tax rate';
  @override
  String get fieldTaxGroupHint =>
      'Keep the default unless this item has a different tax rate.';
  @override
  String get fieldTaxGroupDefault => 'Default';
  @override
  String get taxGroups => 'Named rates';
  @override
  String get taxGroupsHint =>
      'Set a rate for each kind of item. Items without a group use the '
      'default rate.';
  @override
  String get taxGroupsFallback =>
      'No tax groups yet. Every item is charged the rate above, even '
      'zero-rated ones.';
  @override
  String get taxGroupNew => 'New rate';
  @override
  String get taxGroupEdit => 'Rate';
  @override
  String get taxGroupHint =>
      'Zero-rated and exempt are both 0%, but they are different on a tax '
      'return. Say which one in the name.';
  @override
  String get taxGroupName => 'What your accountant calls it';
  @override
  String get taxGroupNeedsAName => 'A rate needs a name.';
  @override
  String get taxGroupRate => 'Rate';
  @override
  String get taxGroupRateNotValid => 'A rate is a number between 0 and 100.';
  @override
  String get taxGroupDefault => 'The fallback rate';
  @override
  String get taxGroupDefaultHint =>
      'Used for items without their own rate. Only one group can be the '
      'default, so this replaces the current one.';
  @override
  String get taxGroupIsDefault => 'FALLBACK';
  @override
  String get taxGroupActive => 'In use';
  @override
  String get taxGroupActiveHint =>
      'If you turn this off, its items use the default rate. Check which '
      'items use it first.';
  @override
  String get orderTypes => 'Order types';
  @override
  String get orderTypesHint => 'What each kind of order needs before payment.';
  @override
  String get orderTypesComeFromPlatform =>
      'Order types come from XOrder. You can only view them here.';
  @override
  String get orderTypeName => 'What you call it';
  @override
  String get orderTypeNeedsAName => 'An order type needs a name.';
  @override
  String get orderTypeRequiresTable => 'Has a table';
  @override
  String get orderTypeRequiresTableHint =>
      'Turns on the floor plan, so staff choose a table for this kind of '
      'order.';
  @override
  String get orderTypeRequiresCustomer => 'Needs a customer';
  @override
  String get orderTypeRequiresCustomerHint =>
      'This is saved, but the till does not ask for a customer yet.';
  @override
  String get orderTypeRequiresAddress => 'Needs an address';
  @override
  String get orderTypeRequiresAddressHint => 'For delivery, and only delivery.';
  @override
  String get orderTypeOffered => 'Sold here';
  @override
  String get orderTypeOfferedHint =>
      'Turn off to hide it on the till. Past orders do not change.';
  @override
  String get orderTypeNotOffered => 'not sold';
  @override
  String get orderTypeChipTable => 'TABLE';
  @override
  String get orderTypeChipCustomer => 'CUSTOMER';
  @override
  String get orderTypeChipAddress => 'ADDRESS';
  @override
  String get paneTaxes => 'Tax';
  @override
  String get paneTaxesHint => 'The tax rates you charge.';
  @override
  String get backOffice => 'Back office';
  @override
  String get tabHome => 'Dashboard';
  @override
  String get tabSales => 'Sales';
  @override
  String get tabReports => 'Reports';
  @override
  String get tabMenu => 'Menu';
  @override
  String get tabInventory => 'Inventory';
  @override
  String get tabPurchasing => 'Purchasing';
  @override
  String get tabFinance => 'Finance';
  @override
  String get tabSystem => 'Management';
  @override
  String get tabSettings => 'Settings';
  @override
  String get tabPeople => 'People';
  @override
  String get reportsSummary => 'Business summary';
  @override
  String get reportsSales => 'Sales';
  @override
  String get reportsItems => 'Items';
  @override
  String get reportsPaymentMethods => 'Payment methods';
  @override
  String get reportsBranches => 'Branches & devices';
  @override
  String get reportsEmployees => 'Employees';
  @override
  String get reportsSalesBlurb =>
      'Each business day of the period: orders, gross, discounts, refunds and '
      'net';
  @override
  String get reportsItemsBlurb =>
      'Every product sold in the period, by quantity or by amount';
  @override
  String get reportsPaymentMethodsBlurb =>
      "What was collected, by payment method, and each one's share";
  @override
  String get reportsBranchesBlurb =>
      'Sales of each till in this branch, and the branch total';
  @override
  String get reportsEmployeesBlurb =>
      'Sales, refunds and voids, by the person who made them';
  @override
  String get reportColumnPayments => 'Payments';
  @override
  String get reportColumnSeller => 'Seller';
  @override
  String get reportColumnVoids => 'Voids';
  @override
  String get reportAllItems => 'All items';
  @override
  String get reportItemsNote =>
      'Units sold after refunds and voids, before order discounts and service '
      'charges. A refund is taken off the day of the sale, so this will not '
      'match net sales.';
  @override
  String get reportSellerNotRecorded => 'No seller recorded';
  @override
  String get reportStaffNote =>
      'Each sale, refund or void counts for the person who made it.';
  @override
  String get reportNoStaffSales =>
      'Nobody sold, refunded or voided anything in this period.';
  @override
  String reportBranchesNote(String? branch) =>
      'Only the tills of ${branch ?? 'this branch'} are shown.';
  @override
  String get rolesAndPermissions => 'Roles & permissions';
  @override
  String get paneDevices => 'Devices';
  @override
  String get settingsOrdersInvoices => 'Orders & invoices settings';
  @override
  String get settingsLanguage => 'Language';
  @override
  String get settingsLook => 'Appearance';
  @override
  String get paneHomeBlurb => 'How today is going';
  @override
  String homeWelcome(String name) => 'Welcome, $name';
  @override
  String get homeCardLastBackup => 'Last backup';
  @override
  String get homeNotSet => 'Not set';
  @override
  String get homeNever => 'Never';
  @override
  String get homeToday => 'Today';
  @override
  String homeDayOpen(String date, String time) =>
      'Business day $date · open since $time';
  @override
  String homeDayClosed(String date) =>
      'No business day is open. These are the figures for $date, the last '
      'day closed.';
  @override
  String get homeNoDayYet =>
      'No business day has been opened yet, so there are no sales to show.';
  @override
  String get homeSalesUnavailable =>
      'Today\'s figures could not be read from the database.';
  @override
  String get homeKpiNetSales => 'Net sales';
  @override
  String get homeKpiOrders => 'Orders';
  @override
  String get homeKpiAverage => 'Average order';
  @override
  String get homeVsPreviousDay =>
      'vs the previous day, same time since opening';
  @override
  String get homeNoComparison => 'No earlier day to compare with';
  @override
  String get financeOverview => 'Overview';
  @override
  String get financeOverviewBlurb =>
      'Money taken in this period, by payment method.';
  @override
  String get financeRevenue => 'Revenue';
  @override
  String get financeRevenueBlurb =>
      'Sales, discounts and refunds by business day. Same figures as Reports.';
  @override
  String get financeTaxes => 'Taxes';
  @override
  String get financeTaxesBlurb =>
      'Tax charged by rate, less what refunds gave back.';
  @override
  String get financePeriodToday => 'Today';
  @override
  String get financePeriodThisWeek => 'This week';
  @override
  String get financePeriodThisMonth => 'This month';
  @override
  String get financePeriodLastMonth => 'Last month';
  @override
  String get financeBusinessDates => 'Business dates';
  @override
  String get financeKpiRevenue => 'Revenue (net sales)';
  @override
  String get financeKpiCollected => 'Collected';
  @override
  String get financeKpiOnAccount => 'On account';
  @override
  String get financeKpiTax => 'Tax, net of refunds';
  @override
  String get financeTendersTitle => 'Collected by payment method';
  @override
  String get financeOnAccountNote =>
      'On account is money owed, not collected, so it is not in the chart.';
  @override
  String get financeNothingCollected => 'Nothing was collected in this period.';
  @override
  String get financeGross => 'Gross sales';
  @override
  String get financeDiscounts => 'Discounts';
  @override
  String get financeRefunds => 'Refunds';
  @override
  String get financeNet => 'Net sales';
  @override
  String get financeOrders => 'Sales';
  @override
  String get financeAverage => 'Average sale';
  @override
  String get financeDate => 'Business date';
  @override
  String get financeTotal => 'Total';
  @override
  String get financeRefundsNote =>
      'A refund counts on the day it was given, not the day of the sale.';
  @override
  String get financeMethod => 'Method';
  @override
  String get financeAmount => 'Amount';
  @override
  String get financeLedgerTitle => 'Payments, newest first';
  @override
  String get financeInvoice => 'Invoice';
  @override
  String get financeTime => 'Time';
  @override
  String get financeLedgerTotal => 'Total of the payments listed';
  @override
  String financeLedgerTruncated(int count) =>
      'Only the newest $count payments are listed. The totals by method cover '
      'the whole period.';
  @override
  String get financeNoPayments => 'No payments were taken in this period.';
  @override
  String get financeTaxName => 'Tax';
  @override
  String get financeTaxRate => 'Rate';
  @override
  String get financeTaxBase => 'Taxable sales';
  @override
  String get financeTaxCharged => 'Charged';
  @override
  String get financeTaxRefunded => 'Refunded';
  @override
  String get financeTaxNet => 'Net';
  @override
  String get financeTaxUnattributed =>
      'Tax refunded on sales with no recorded rate';
  @override
  String get financeTaxNote =>
      'Tax charged counts on the day of the sale. Tax refunded counts on the '
      'day of the refund. Taxable sales are before refunds.';
  @override
  String get financeNoTaxes =>
      'No tax was charged or refunded in this period.';
  @override
  String get financeUnavailable =>
      'The figures could not be read from the branch database.';
  @override
  String get financeNoFigures =>
      'This till has no branch database yet, so there are no figures.';
  @override
  String get financeExpenses => 'Expenses';
  @override
  String get financeExpensesBlurb =>
      'Money paid out of the drawers, and paid to suppliers.';
  @override
  String get financeDrawers => 'Treasury';
  @override
  String get financeDrawersBlurb =>
      'The cash each open drawer should hold right now.';
  @override
  String get financeBills => 'Bills due';
  @override
  String get financeBillsBlurb =>
      'What is owed to suppliers, by when it falls due.';
  @override
  String get financeTransactions => 'Transactions';
  @override
  String get financeTransactionsBlurb =>
      'Sales, pay-outs, supplier invoices and supplier payments, newest '
      'first.';
  @override
  String get financeKpiExpenses => 'Expenses';
  @override
  String get financeExpensesWithSuppliers =>
      'Drawer pay-outs plus supplier payments that were not voided.';
  @override
  String get financeExpensesPayOutsOnly => 'Drawer pay-outs only.';
  @override
  String get financeSuppliersOnPlatform =>
      'Supplier payments are on the XOrder dashboard, so they are not counted '
      'here.';
  @override
  String get financeSuppliersNotPermitted =>
      'Supplier payments are not included. You need the purchasing permission '
      'to see them.';
  @override
  String get financeCountedOnce =>
      'A supplier paid from the drawer is counted once, as a supplier payment.';
  @override
  String get financePayOuts => 'Drawer pay-outs';
  @override
  String get financeSupplierPayments => 'Supplier payments';
  @override
  String get financeNoExpenses => 'Nothing was paid out in this period.';
  @override
  String get financeRecentExpenses => 'Recent expenses';
  @override
  String get financeViewAll => 'View all';
  @override
  String get financeType => 'Type';
  @override
  String get financeDetails => 'Details';
  @override
  String get financeKpiDrawers => 'Cash expected in open drawers';
  @override
  String financeOpenDrawerCount(int count) =>
      count == 1 ? '1 drawer open' : '$count drawers open';
  @override
  String get financeNoOpenDrawers => 'No drawer is open at this branch.';
  @override
  String get financeOpenedBy => 'Opened by';
  @override
  String get financeOpenedAt => 'Opened';
  @override
  String get financeFloat => 'Float';
  @override
  String get financeCashTaken => 'Cash taken';
  @override
  String get financePaidIn => 'Paid in';
  @override
  String get financePaidOut => 'Paid out';
  @override
  String get financeExpected => 'Expected';
  @override
  String get financeDrawersNote =>
      'Expected is the starting cash, plus cash sales and cash in, minus cash '
      'out. Bank and wallet balances are not shown here.';
  @override
  String get shiftsBlurb =>
      'Every shift at this branch, open ones first. A row opens its Z report.';
  @override
  String get settlementsBlurb =>
      'What was counted in each drawer at the end of its shift, and what was '
      'expected. View only.';
  @override
  String get shiftsAllTills => 'All tills';
  @override
  String get shiftsAllCashiers => 'All cashiers';
  @override
  String get shiftsAllStatuses => 'All statuses';
  @override
  String get shiftStatusOpen => 'Open';
  @override
  String get shiftStatusClosed => 'Closed';
  @override
  String get shiftStatusForceClosed => 'Force-closed';
  @override
  String get shiftsCashier => 'Cashier';
  @override
  String get shiftsOpenedClosed => 'Opened / closed';
  @override
  String get shiftsOverShort => 'Over / short';
  @override
  String get shiftsClosedAt => 'Closed';
  @override
  String get settlementsCountedBy => 'Counted by';
  @override
  String get settlementsNoteApproval => 'Note / approval';
  @override
  String settlementsApprovedBy(String name) => 'Approved by $name';
  @override
  String get settlementsKpiCount => 'Cash-ups';
  @override
  String get settlementsKpiOver => 'Total over';
  @override
  String get settlementsKpiShort => 'Total short';
  @override
  String get settlementsKpiNet => 'Net over / short';
  @override
  String get shiftsNone =>
      'No shift was opened at this branch in these dates.';
  @override
  String get settlementsNone =>
      'No drawer was counted at this branch in these dates.';
  @override
  String get shiftsNeedReports =>
      'You need the reports permission to see shifts.';
  @override
  String shiftsCut(int limit) =>
      'Showing the newest $limit. Narrow the dates or the filters to see the '
      'rest.';
  @override
  String shiftStillOpenTitle(String reference) => '$reference, still open';
  @override
  String shiftReportSubtitle(String till, String openedBy) =>
      '$till · opened by $openedBy';
  @override
  String shiftReportCountedBy(String name) => 'Counted by $name';
  @override
  String shiftReportNote(String note) => 'Note: $note';
  @override
  String get shiftsVarianceHidden =>
      "Over and short are shown only to those who may see a drawer's "
      'difference.';
  @override
  String get shiftsExpectedNote =>
      'Expected is the starting cash, plus cash sales and cash in, minus cash '
      'out. Force-closed means someone else counted the drawer, with a '
      "manager's approval.";
  @override
  String get waiterShiftsBlurb =>
      'When each waiter started and ended a shift on their phone. View only.';
  @override
  String get waiterShiftsWaiter => 'Waiter';
  @override
  String get waiterShiftsStarted => 'Started';
  @override
  String get waiterShiftsFinished => 'Finished';
  @override
  String get waiterShiftsLength => 'Length';
  @override
  String get waiterShiftsHandheld => 'Handheld';
  @override
  String get waiterShiftsOnShift => 'On shift';
  @override
  String get waiterShiftsTotals => 'Hours per waiter';
  @override
  String get waiterShiftsCount => 'Shifts';
  @override
  String get waiterShiftsHours => 'Hours';
  @override
  String get waiterShiftsNone =>
      'No waiter shifts at this branch on these dates.';
  @override
  String get waiterShiftsNeedReports =>
      'You need the reports permission to see waiter shifts.';
  @override
  String get waiterShiftsNote =>
      'Times are in hours and minutes. An open shift is counted up to when '
      'you opened this page. A shift that goes past your dates is counted in '
      'full.';
  @override
  String get financeAsOf => 'As of business date';
  @override
  String get financeBucketOverdue => 'Overdue';
  @override
  String get financeBucketToday => 'Due today';
  @override
  String get financeBucketWeek => 'Due in the next 7 days';
  @override
  String get financeBucketLater => 'Due later';
  @override
  String get financeTotalOwed => 'Total owed';
  @override
  String get financeSupplier => 'Supplier';
  @override
  String get financeDueDate => 'Due';
  @override
  String get financePaid => 'Paid';
  @override
  String get financeOutstanding => 'Outstanding';
  @override
  String get financeNoBills => 'Nothing is owed to suppliers.';
  @override
  String get financeBillsNote =>
      'Unpaid invoices, grouped by due date. Money paid on account is not '
      'taken off here, because it is not for a specific invoice.';
  @override
  String get financeRecentTransactions => 'Recent transactions';
  @override
  String get financeReference => 'Reference';
  @override
  String get financeStatus => 'Status';
  @override
  String get financeKindSale => 'Sale';
  @override
  String get financeKindPayOut => 'Pay-out';
  @override
  String get financeKindSupplierInvoice => 'Supplier invoice';
  @override
  String get financeKindSupplierPayment => 'Supplier payment';
  @override
  String get financeStatusPaid => 'Paid';
  @override
  String get financeStatusPartlyPaid => 'Part paid';
  @override
  String get financeStatusUnpaid => 'Unpaid';
  @override
  String get financeStatusPartlyRefunded => 'Part refunded';
  @override
  String get financeStatusRefunded => 'Refunded';
  @override
  String get financeStatusOpen => 'Open';
  @override
  String get financeStatusVoided => 'Void';
  @override
  String get financeStatusRecorded => 'Recorded';
  @override
  String get financeNoTransactions => 'Nothing moved in this period.';
  @override
  String financeTransactionsTruncated(int count) =>
      'Only the newest $count are listed. Choose a shorter period to see '
      'older ones.';
  @override
  String get financeTransactionsNote =>
      'A supplier invoice and its payment are two separate rows. Sales are '
      'the same as on the Sales tab.';
  @override
  String get settingsGeneral => 'General';
  @override
  String get settingsAppearance => 'Language & appearance';
  @override
  String get paneAppearanceBlurb => 'Language and theme of this till';
  @override
  String get appearanceThisTerminal =>
      'For this till only. Other tills keep their own language and theme.';
  @override
  String get appearanceLanguage => 'Language';
  @override
  String get appearanceTheme => 'Theme';
  @override
  String get themeSystem => 'Automatic';
  @override
  String get themeLight => 'Light';
  @override
  String get themeDark => 'Dark';
  @override
  String get themeSystemHint =>
      'Automatic follows this computer\'s own light or dark setting.';
  @override
  String get backupLastCopy => 'Last copy';
  @override
  String get backupNowNeedsPermission =>
      'Taking a copy on demand needs the backup permission.';
  @override
  String get manage => 'Manage';
  @override
  String get backToTill => 'Back to the till';
  @override
  String get paneStaff => 'Employees';
  @override
  String get paneStaffBlurb => 'Who works here, and what they may do';
  @override
  String get paneSalesBlurb =>
      'Every sale this branch has rung up, with its receipt and refunds';
  @override
  String get paneReportsBlurb =>
      'What this branch sold over a period, and how it compares with the one '
      'before';
  @override
  String get reportPeriodToday => 'Today';
  @override
  String get reportPeriodWeek => 'This week';
  @override
  String get reportPeriodMonth => 'This month';
  @override
  String get reportPeriodCustom => 'Custom range';
  @override
  String get reportVsPrevious => 'vs the previous period of the same length';
  @override
  String get reportNoComparison =>
      'Nothing in the previous period to compare with';
  @override
  String get reportKpiRefunds => 'Refunds';
  @override
  String reportRefundCount(int count) =>
      count == 1 ? '1 refund' : '$count refunds';
  @override
  String get reportTrend => 'Sales by business day';
  @override
  String get reportTopProducts => 'Top products';
  @override
  String get reportTopProductsNote =>
      'Units sold after refunds and voids, before discounts';
  @override
  String get reportRankQuantity => 'By quantity';
  @override
  String get reportRankAmount => 'By amount';
  @override
  String get reportColumnQuantity => 'Qty';
  @override
  String get reportColumnAmount => 'Amount';
  @override
  String get reportNoProducts => 'Nothing was sold in this period.';
  @override
  String get profitTitle =>
      'Profit';
  @override
  String get profitColumnCost =>
      'Cost';
  @override
  String get profitColumnAmountNet =>
      'Amount, no tax';
  @override
  String get profitColumnProfit =>
      'Profit';
  @override
  String get profitColumnMargin =>
      'Margin';
  @override
  String get profitKpiProfit =>
      'Gross profit, costed items';
  @override
  String get profitKpiCoverage =>
      'Revenue with a cost';
  @override
  String get profitUncostedRevenue =>
      'Revenue with no cost';
  @override
  String get profitNoCostTag =>
      'no cost';
  @override
  String get profitNothingCosted =>
      'No item sold in this period has a cost. Receive stock for an item to '
      'see its profit.';
  @override
  String get profitNote =>
      'Profit covers only items with a cost, at their average cost when sold. '
      'Dishes and combos show revenue only. A refund still counts the cost, '
      'because the food was used.';
  @override
  String get profitTaxNote =>
      'Your prices include tax, so it is taken off the revenue here. For '
      'orders with more than one tax rate, this is an estimate.';
  @override
  String get profitCoverageNote => 'of all revenue';
  @override
  String get reportPayments => 'Payment methods';
  @override
  String get reportOnAccount => 'On account (owed, not collected)';
  @override
  String get reportNoPayments => 'Nothing was collected in this period.';
  @override
  String get reportTerminals => 'By till';
  @override
  String get reportBranchTotal => 'Branch total';
  @override
  String get reportUnregistered => 'Not registered to this branch';
  @override
  String get reportInsights => 'Key insights';
  @override
  String get reportInsightBestDay => 'Best day';
  @override
  String get reportInsightTopTerminal => 'Busiest till';
  @override
  String get reportInsightGrowth => 'Net sales vs the previous period';
  @override
  String get reportInsightsNone =>
      'Not enough sales in this period to point anything out.';
  @override
  String get reportUnavailable =>
      'The report could not be read from the database.';
  @override
  String get reportNoDatabase =>
      'This till is not connected to the branch database, so there are no '
      'reports.';
  @override
  String get exportExcel => 'Export to Excel';
  @override
  String get exportExcelDialogTitle => 'Save the Excel file';
  @override
  String exportExcelSaved(String path) => 'Saved to $path';
  @override
  String exportExcelFailed(String reason) =>
      'The Excel file could not be written: $reason';
  @override
  String get exportSheetSummary => 'Summary';
  @override
  String get exportPeriodFrom => 'From';
  @override
  String get exportPeriodTo => 'To';
  @override
  String get exportColumnFigure => 'Figure';
  @override
  String get exportColumnValue => 'Value';
  @override
  String get exportColumnNote => 'Note';
  @override
  String get exportColumnDate => 'Date';
  @override
  String get exportColumnOccurredAt => 'Date and time';
  @override
  String get exportColumnShare => 'Share';
  @override
  String get exportColumnRank => 'Rank';
  @override
  String get exportColumnProduct => 'Product';
  @override
  String get paneMenu => 'Products';
  @override
  String get paneMenuBlurb => 'Categories, items and what they cost';
  @override
  String get panePurchasing => 'Purchasing';
  @override
  String get panePurchasingBlurb =>
      'Who you buy from, what you have ordered, and booking in what arrives.';
  @override
  String get paneRoles => 'Roles';
  @override
  String get paneRolesBlurb => 'The permissions behind each job title';
  @override
  String get paneActivity => 'Activity';
  @override
  String get paneActivityBlurb => 'What was changed, by whom';
  // ── Backup and restore ────────────────────────────────────────────
  @override
  String get paneBackup => 'Backup';
  @override
  String get paneBackupBlurb => 'Take a copy of your data, or restore one';
  @override
  String get backupSameDiskWarning =>
      'Backups are only on this computer. If it breaks or is stolen, they are '
      'lost. Copy the latest one to a USB drive and keep it somewhere else.';
  @override
  String get backupToolsMissing =>
      "Backup and restore can't run, because the PostgreSQL tools are not on "
      'this computer.';
  @override
  String get backupToolsMissingHelp =>
      'Install pg_dump and pg_restore from postgresql.org, then open this '
      'screen again.';
  @override
  String get backupSearchedIn => 'Looked in';
  @override
  String get backupDestination => 'Where copies go';
  @override
  String get backupDestinationHint =>
      'A folder on this computer. It is created if it is not there.';
  @override
  String get backupTakeNow => 'Back up now';
  @override
  String get backupTaking => 'Backing up…';
  @override
  String get backupAutomatic => 'Back up when the day is closed';
  @override
  String get backupAutomaticHint =>
      'Keep this on, so you always have a recent backup.';
  @override
  String get backupHistory => 'Copies taken';
  @override
  String get backupNoneYet => 'No backup has been taken yet.';
  @override
  String get backupNoVerifiedCopy =>
      "No backup has been checked, so you don't have one you can rely on.";
  @override
  String backupLastVerified(String when) => 'Last verified copy: $when';
  @override
  String backupStale(int days) => days == 1
      ? 'Your last checked backup is 1 day old.'
      : 'Your last checked backup is $days days old.';
  @override
  String get backupOutcomeVerified => 'Verified';
  @override
  String get backupOutcomeUnverified => 'Not a backup';
  @override
  String get backupOutcomeFailed => 'Failed';
  @override
  String get backupTriggerManual => 'By hand';
  @override
  String get backupTriggerDayClose => 'Day close';
  @override
  String get backupFailureToolsMissing =>
      'pg_dump is not installed on this computer.';
  @override
  String get backupFailureDestinationUnwritable =>
      'Could not save to this folder. Check it, or choose another.';
  @override
  String get backupFailureDumpRefused =>
      'PostgreSQL refused to produce the copy.';
  @override
  String get backupFailureArchiveUnreadable =>
      "The backup was saved but can't be read. Take another one.";
  @override
  String get backupFailureArchiveIncomplete =>
      'The backup is missing important data. Take another one.';
  @override
  String backupTablesFound(int count) =>
      count == 1 ? '1 table' : '$count tables';
  @override
  String get backupRestoreAction => 'Restore…';
  @override
  String backupRestoreTitle(String when) =>
      'Replace your current data with the backup from $when?';
  @override
  String get backupRestoreBlocked =>
      "You can't restore while a till is still in use.";
  @override
  String restoreBlockerOpenShifts(int count) => count == 1
      ? '1 till still has a shift open'
      : '$count tills still have shifts open';
  @override
  String restoreBlockerOpenDay(int count) => 'The business day is still open';
  @override
  String restoreBlockerPendingSync(int count) => count == 1
      ? '1 record has not been sent to XOrder. Keep this till online until it is sent.'
      : '$count records have not been sent to XOrder. Keep this till online until they are sent.';
  @override
  String backupRestorePendingSyncWarning(int count) => count == 1
      ? '1 record was never sent to XOrder and will be lost too.'
      : '$count records were never sent to XOrder and will be lost too.';
  @override
  String backupRestoreHeldSyncWarning(int count) => count == 1
      ? '1 record refused by XOrder still needs checking. It will be lost too, and only the copy taken first will have it.'
      : '$count records refused by XOrder still need checking. They will be lost too, and only the copy taken first will have them.';
  @override
  String backupRestoreOrdersLost(int count, String value) => count == 1
      ? '1 order taken since then, worth $value, will be lost.'
      : '$count orders taken since then, worth $value, will be lost.';
  @override
  String get backupRestoreEverythingElseLost =>
      'Shifts, cash in and out, staff changes and the activity log since then '
      'will be lost too.';
  @override
  String get backupRestoreNoWayBack =>
      "You can't undo this. A copy of the current database is saved in the "
      'backup folder first. To go back, restore that copy.';
  @override
  String get backupRestoreConfirm => 'Replace the database';
  @override
  String get backupRestoreKeep => 'Keep this database';
  @override
  String get backupRestoreDone =>
      'The backup is restored. Close the app and open it again.';
  @override
  String backupRestoreFailed(String detail) =>
      'The restore did not complete and nothing was changed. $detail';
  @override
  String backupRestoreSafetyCopyKept(String folder) =>
      'The database from before the restore is saved in $folder. Its file '
      'name starts with pre-restore-. To go back, use Restore from a file…';
  @override
  String backupRestoreSnapshotFailed(String reason) =>
      'Nothing was changed. The current database must be copied before a '
      'restore, and that copy failed. $reason';
  @override
  String get backupAccount => 'Backup account';
  @override
  String get backupAccountHint =>
      'Backups use a read-only PostgreSQL account called pos_backup. Enter '
      'its password once. It is saved on this computer, so the backup at day '
      'close runs on its own.';
  @override
  String get backupAccountStored => 'A password is saved on this computer.';
  @override
  String get backupAccountMissing =>
      'No password is saved on this computer yet.';
  @override
  String get backupAccountSaved =>
      'Saved. The next backup signs in with it.';
  @override
  String get backupCopyAction => 'Copy to…';
  @override
  String backupCopyDone(String path) =>
      'Copied to $path and checked against the original.';
  @override
  String backupCopyFailed(String detail) => 'The copy was not made. $detail';
  @override
  String get backupRestoreFromFile => 'Restore from a file…';
  @override
  String get backupFileGone =>
      'Deleted from this computer. Only the newest 14 backups are kept.';
  @override
  String get backupOpenPane => 'Open Backup';
  @override
  String get backupDayCloseWorking => 'Closing the day and taking a backup…';
  @override
  String get backupDayCloseFailed =>
      'The day is closed, but the backup failed. Open Management, then '
      'Backup, to see why.';
  @override
  String get actBackupTaken => 'Took a backup';
  @override
  String get actBackupRestored => 'Restored the database from a backup';
  @override
  String get actAdminEntered => 'Opened Admin Mode';
  @override
  String get actAdminExited => 'Left Admin Mode';
  @override
  String get actAdminTimedOut => 'Admin Mode locked itself for inactivity';
  @override
  String get actAdminLockedOut =>
      'Admin Mode was locked after too many wrong attempts for this username';
  @override
  String get actSyncRecordReleased => 'Sent a held sync record again';
  @override
  String get actLanEncryptionChanged =>
      'Changed how this till encrypts its database connection';
  @override
  String get actAdminRefused => 'Was refused Admin Mode';
  @override
  String adminTitle(String pane) => pane;
  @override
  String get exitAdminMode => 'Exit Admin Mode';
  @override
  String get logOut => 'Log out';
  @override
  String get adminSignInTitle => 'Back office';
  @override
  String adminSignInHelp(int minutes) =>
      'Your username and password. Admin Mode locks after $minutes minutes without use.';
  @override
  String get yourPin => 'Your PIN';
  @override
  String get openAdminMode => 'Open Admin Mode';
  @override
  String get adminSignInRefused =>
      'That username and password cannot open Admin Mode.';
  @override
  String adminSignInAttemptsLeft(int attempts) => attempts == 1
      ? '$adminSignInRefused One attempt left.'
      : '$adminSignInRefused $attempts attempts left.';
  @override
  String adminSignInLockedOut(int seconds) =>
      'Too many wrong attempts. Try Admin Mode again in ${seconds < 60 ? (seconds == 1 ? '1 second' : '$seconds seconds') : ((seconds + 59) ~/ 60 == 1 ? '1 minute' : '${(seconds + 59) ~/ 60} minutes')}.';
  @override
  String get adminDatabasePasswordNeeded =>
      'The first time on this till, Admin Mode also needs the back-office '
      'database password. It is then saved on this computer.';
  @override
  String get adminDatabasePasswordRefused =>
      'The back-office database password is wrong.';
  @override
  String get adminPasswordLabel => 'Your password';
  @override
  String get adminPasswordFirstTime =>
      'First time in Admin Mode? Enter your PIN here, then choose a password.';
  @override
  String get adminSetPasswordTitle => 'Choose your Admin Mode password';
  @override
  String adminSetPasswordHelp(int minLength) =>
      'From now on, Admin Mode asks for this password, not your PIN. Use at '
      'least $minLength characters. Your PIN still works everywhere else on '
      'the till.';
  @override
  String get adminNewPassword => 'New password';
  @override
  String get adminConfirmPassword => 'The same password again';
  @override
  String get adminSavePassword => 'Save and open Admin Mode';
  @override
  String get adminPasswordStepExpired =>
      'That took too long. Sign in again with your PIN.';
  @override
  String get passwordSameAsPin => "Your password can't be your PIN.";
  @override
  String passwordTooShort(int minLength) =>
      'A password needs at least $minLength characters.';
  @override
  String passwordTooLong(int maxLength) =>
      'A password can be at most $maxLength characters.';
  @override
  String get passwordSameAsUsername => 'A password cannot be your username.';
  @override
  String get passwordsDoNotMatch => 'The two passwords are not the same.';
  @override
  String get technicianResetLink => 'Forgotten password? Technician reset';
  @override
  String get technicianResetTitle => 'Technician reset';
  @override
  String get technicianResetHelp =>
      "Clears one person's Admin Mode password, even the owner's. Enter the "
      'back-office database password here. That person then signs in once '
      'with their PIN and chooses a new password.';
  @override
  String get technicianResetAction => 'Clear the password';
  @override
  String technicianResetDone(String name) =>
      "$name's password is cleared. They can sign in to Admin Mode with their "
      'PIN and choose a new one.';
  @override
  String get technicianResetNobody =>
      'Nobody active with that username has a password to clear.';
  @override
  String get clearPasswordAction => 'Clear password';
  @override
  String clearPasswordTitle(String name) =>
      "Clear $name's Admin Mode password?";
  @override
  String get clearPasswordConsequence =>
      'Next time, they sign in to Admin Mode with their PIN and choose a new '
      'password.';
  @override
  String get keepPassword => 'Keep password';
  @override
  String get passwordSetLabel => 'Admin Mode password set';
  @override
  String get refusalOwnerPasswordIsTheirs =>
      "Only a technician can clear the owner's password. They do it from the "
      'Admin Mode sign-in, with the back-office database password.';
  @override
  String get actStaffPasswordSet => 'Chose their Admin Mode password';
  @override
  String get actStaffPasswordCleared => 'Cleared an Admin Mode password';
  @override
  String adminLockedAfter(int minutes) =>
      'Admin Mode locked after ${minutes == 1 ? '1 minute' : '$minutes minutes'} without use. Sign in again to continue.';
  @override
  String get adminModeSettingsHint =>
      'How people open Admin Mode on this till. The shortcut only opens the '
      'sign-in. A username and password are always needed.';
  @override
  String get adminLockAfter => 'Lock after';
  @override
  String adminMinutes(int minutes) => '$minutes min';
  @override
  String get adminShortcut => 'Shortcut';
  // ── end of the backup block ────────────────────────────────────
  @override
  String get backOfficePassword => 'Back office password';
  @override
  String get backOfficeUnreachable =>
      "The database did not answer, so Management can't open. You can still "
      'sell.';
  @override
  String get backOfficeRefused =>
      'The database refused the connection for Management.';
  @override
  String get checking => 'Checking…';

  @override
  String get addSomebody => 'Add somebody';
  @override
  String staffCount(int active, int total) =>
      '$active active · $total in total';
  @override
  String staffCountLicensed(int active, int total, int licensed) =>
      '$active of $licensed licensed · $total in all';
  @override
  String get notSaved => 'Not saved';
  @override
  String get close => 'Close';
  @override
  String get settingsOrders => 'Order history';
  @override
  String get settingsPrinter => 'Printer & cash drawer…';
  @override
  String get settingsWaiterDevices => 'Waiter devices…';
  @override
  String get waiterDevicesTitle => 'Waiter devices';
  @override
  String get waiterDevicesIntro =>
      'Waiters sign in to this till from a phone or tablet to take table '
      "orders. They can't take payment.";
  @override
  String get waiterDevicesUnavailable =>
      'Waiter phones connect to the main till of this branch.';
  @override
  String get waiterLinkOn => 'Serving waiter devices';
  @override
  String get waiterLinkOff => 'Not serving waiter devices';
  @override
  String get waiterLinkTurnOn => 'Turn on';
  @override
  String get waiterLinkTurnOff => 'Turn off';
  @override
  String get waiterLinkAddress => 'Till address';
  @override
  String get waiterSignInHelp =>
      "On the phone, enter this address, then the waiter's name and PIN. "
      'Remove any phone you do not recognise.';
  @override
  String get waiterDevicesNone => 'No devices have signed in yet.';
  @override
  String get waiterCertificateTitle => 'Link certificate';
  @override
  String get waiterCertificateHelp =>
      'The phone shows this fingerprint the first time it signs in. Confirm '
      'it only if both match. If not, another machine is answering.';
  @override
  String get waiterDeviceRevoke => 'Revoke';
  @override
  String get waiterDeviceRevoked => 'Revoked';
  @override
  String waiterDeviceLastSeen(String when) => 'Last seen $when';
  @override
  String waiterLinkFailed(String error) =>
      "Waiter phones can't connect to this till: $error";
  @override
  String get settingsAbout => 'About XOrder POS';
  @override
  String get printerSettingsTitle => 'Printer & cash drawer';
  @override
  String get printerNoneChosen =>
      'No printer chosen. Find the printers on this network, then pick one.';
  @override
  String get aboutBusiness => 'Restaurant';
  @override
  String get ownerRoleName => 'Owner';
  @override
  String get poweredBy => 'Powered by';
  @override
  String get aboutBranch => 'Branch';
  @override
  String get aboutDevice => 'POS device';
  @override
  String aboutVersionLine(String version) => 'Version $version';
  @override
  String get aboutTechnical => 'Technical Details';
  @override
  String get aboutDeviceId => 'Device ID';
  @override
  String get aboutDatabaseHost => 'Database host';
  @override
  String get aboutCopyDeviceId => 'Copy device ID';
  @override
  String get aboutCopied => 'Copied';
  @override
  String aboutCopyright(int year) => '© $year XOrder. All rights reserved.';
  @override
  String get aboutDatabase => 'Database';
  @override
  String get paneSync => 'Sync';
  @override
  String get paneSyncBlurb =>
      'Where this till sends its sales, and if they arrived';
  @override
  String get syncOfflineTill =>
      'This till does not send anything to the cloud. Sales are kept only on '
      'the branch server below, so take backups.';
  @override
  String get syncBranchServer => 'Branch server';
  @override
  String get heldSyncTitle => 'Records not sent';
  @override
  String get heldSyncBlurb =>
      'These records were not sent to XOrder. They are saved here and never '
      'deleted. Fix the problem, then press Retry.';
  @override
  String get heldSyncNone => 'No records here.';
  @override
  String get heldSyncRetry => 'Retry';
  @override
  String get heldSyncReleased => 'It will be sent on the next sync.';
  @override
  String get heldSyncNotYours => 'Ask a manager to retry these records.';
  @override
  String get heldSyncAttempts => 'Attempts';
  @override
  String get heldSyncRetryFailed => 'Nothing changed. Try again.';
  @override
  String get heldKindSale => 'Sale';
  @override
  String get heldKindShiftOpen => 'Shift opened';
  @override
  String get heldKindShiftClose => 'Shift closed';
  @override
  String get heldKindCashMovement => 'Cash movement';
  @override
  String get heldKindRefund => 'Refund';
  @override
  String get heldKindCustomer => 'Customer';
  @override
  String get heldKindOther => 'Other record';
  @override
  String get quarantineValidationFailed =>
      'XOrder found a problem in this record';
  @override
  String get quarantineIdempotencyPayloadMismatch =>
      'XOrder already has a different version of this record';
  @override
  String get quarantineMenuItemNotFound =>
      'An item in it is no longer on XOrder';
  @override
  String get quarantineBranchNotInTenant =>
      'XOrder does not link this branch to this business';
  @override
  String get quarantineCustomerNotFound => 'Its customer is not on XOrder';
  @override
  String get quarantineRefundExceedsSold =>
      'This refund is more than what was sold';
  @override
  String get quarantineSaleNeverQueued => 'The sale it belongs to was not sent';
  @override
  String get quarantineRefundHasNoLines =>
      'XOrder does not accept refunds by amount yet. It is sent again on '
      'every sync';
  @override
  String get quarantineTenderNotFromPlatform =>
      'Paid with a method that is not set up on XOrder';
  @override
  String get quarantineLocalSourceMissing =>
      'The record it was made from is missing on this till';
  @override
  String get quarantineFreeBillSettleHeld =>
      'XOrder does not accept free bills yet. It is sent again on every sync';
  @override
  String get quarantineFreeBillCheckChanged =>
      'A free bill whose table changed later. A manager must decide what is '
      'owed';
  @override
  String get quarantineUnknown =>
      'Held for a reason this version does not recognise';
  @override
  String get printerNotYours =>
      'Only someone who can manage tills can change the printer.';
  @override
  String get printerSaved =>
      'Saved. This till prints here now, and after a restart.';
  @override
  String get paneUser => 'User';
  @override
  String get paneUserBlurb => 'Who is in Admin Mode now';
  @override
  String get userNameLabel => 'Name';
  @override
  String get userRole => 'Role';
  @override
  String get userNoRole => 'No role, only direct permissions';
  @override
  String get userPermissions => 'Permissions held';
  @override
  String get userSeeRoles => 'See Roles';
  @override
  String get userExitHint => 'Closes Management and goes back to the till.';
  @override
  String get paneReturns => 'Returns';
  @override
  String get paneShifts => 'Shifts';
  @override
  String get paneWaiterShifts => 'Waiter shifts';
  @override
  String get paneSettlements => 'Settlements';
  @override
  String get panePrinterBlurb => "This till's receipt printer and cash drawer";
  @override
  String get paneAbout => 'About XOrder';
  @override
  String get paneAboutBlurb => 'Version, till and database details';
  @override
  String get receiptPreviewAction => 'Preview';
  @override
  String get receiptPreviewNote =>
      'Preview only. Nothing is printed or recorded.';
  @override
  String get paneUnits => 'Units';
  @override
  String get paneUnitsBlurb => 'What stock is counted and bought in';
  @override
  String get purchasingComesFromPlatform =>
      'Purchasing, suppliers, units and stock are on the XOrder dashboard at '
      'xorder.io. Order, receive and pay suppliers there.';
  @override
  String get purchasingOnPlatformEntry => 'Purchasing & stock on xorder.io…';
  @override
  String get unitNew => 'Add a unit';
  @override
  String get unitEdit => 'Edit unit';
  @override
  String get unitNameEn => 'Name';
  @override
  String get unitNameAr => 'Name in Arabic';
  @override
  String get unitCode => 'Code';
  @override
  String get unitCodeHelp =>
      "Short, and can't be changed after saving. Lowercase English letters "
      'and digits, such as kg, tray or box6.';
  @override
  String get unitEtaCode => 'Tax authority unit code';
  @override
  String get unitEtaCodeHelp =>
      'What e-receipts say the item was sold in: EA each, KGM kilogram, '
      'LTR litre.';
  @override
  String get unitAllowsFraction => 'Can be part of one';
  @override
  String get unitAllowsFractionHelp =>
      'Turn on for units like kilos (12.5 kg). Leave off for units like boxes.';
  @override
  String get unitFractionChip => 'fractions';
  @override
  String get unitActive => 'In use';
  @override
  String get unitRetired => 'Not in use';
  @override
  String get actUnitSaved => 'Saved a unit';
  @override
  String get paneItems => 'Stock items';
  @override
  String get paneItemsBlurb =>
      'Everything you buy and count, on the menu or not';
  @override
  String get itemNew => 'Add an item';
  @override
  String get itemEdit => 'Edit item';
  @override
  String get itemName => 'Name';
  @override
  String get itemNameAr => 'Name in Arabic';
  @override
  String get itemUnit => 'Counted in';
  @override
  String get itemOnMenu => 'On the menu';
  @override
  String get itemOnMenuHint =>
      'Change its name and price in Menu. Here you set only its unit.';
  @override
  String get itemsEmpty =>
      'No stock items yet. Add what you buy, such as chicken, oil or gas.';
  @override
  String get fieldTrackStock => 'Track stock';
  @override
  String get fieldTrackStockHint => 'Turn on to see how much is left.';
  @override
  String get actStockItemSaved => 'Saved a stock item';
  @override
  String get paneStock => 'Stock on hand';
  @override
  String get paneStockBlurb =>
      'How much of each item this branch has, and its value';
  @override
  String get stockColumnItem => 'Item';
  @override
  String get stockColumnOnHand => 'On hand';
  @override
  String get stockColumnAvgCost => 'Average cost';
  @override
  String get stockColumnValue => 'Value';
  @override
  String get stockNoCostNote =>
      'Items marked "no cost" are left out of Profit. Receive stock for them, '
      'or set their cost here.';
  @override
  String stockExcludesUncosted(int count) => count == 1
      ? 'Not included: 1 item in stock with no cost.'
      : 'Not included: $count items in stock with no cost.';
  @override
  String get stockSetCost =>
      'Set cost';
  @override
  String get paneCustomers =>
      'Customers';
  @override
  String get paneCustomersBlurb =>
      'Everyone on file, and what they have bought at this branch.';
  @override
  String get customersSearchHint =>
      'Search by name or phone';
  @override
  String get customersNone =>
      'No customers yet. Add one at the till when you take their order.';
  @override
  String get customersNoMatch =>
      'No customer matches that.';
  @override
  String get customersColumnCustomer =>
      'Customer';
  @override
  String get customersColumnOrders =>
      'Orders';
  @override
  String get customersColumnSpent =>
      'Spent';
  @override
  String get customersColumnLast =>
      'Last order';
  @override
  String get customersNever =>
      'Never';
  @override
  String get customersDetailAverage =>
      'Average order';
  @override
  String get customersDetailRefunded =>
      'Refunded';
  @override
  String get customersDetailRecent =>
      'Recent orders';
  @override
  String get customersNoOrders =>
      'No orders at this branch yet.';
  @override
  String get customersPhone =>
      'Phone';
  @override
  String get customersEmail =>
      'Email';
  @override
  String get customersAddress =>
      'Address';
  @override
  String get customersNote =>
      'Note';
  @override
  String get customersBranchOnly =>
      'Orders and spending are this branch\'s only, and net of refunds.';
  @override
  String get financeProfitLoss =>
      'Profit & loss';
  @override
  String get financeProfitLossBlurb =>
      'Revenue, cost of goods and expenses for the period. Same figures as '
      'Reports and Finance.';
  @override
  String get plSales =>
      'Sales, after discounts and refunds';
  @override
  String get plTax =>
      'Tax collected, net of refunds';
  @override
  String get plRevenue =>
      'Revenue';
  @override
  String get plCostOfGoods =>
      'Cost of goods sold';
  @override
  String get plGrossProfit =>
      'Gross profit';
  @override
  String get plGrossProfitPartial =>
      'Gross profit, before items with no cost';
  @override
  String get plExpenses =>
      'Expenses paid from the drawers';
  @override
  String get plOperatingResult =>
      'Operating result';
  @override
  String get plOperatingResultPartial =>
      'Operating result, before items with no cost';
  @override
  String get plLeavesOut =>
      'Not in this statement';
  @override
  String get plCaveatNoCost =>
      'Some items have no cost, so the real gross profit is lower than shown.';
  @override
  String get plCaveatSupplier =>
      'Supplier payments are not taken off here. Goods are counted as a cost '
      'when they are sold. Packaging, gas and similar purchases are not '
      'counted either.';
  @override
  String get plCaveatRent =>
      "Rent, salaries and other running costs are not included. You can't "
      'record them here yet.';
  @override
  String get plCaveatService => 'Sales include any service charge.';
  @override
  String get plPaidToSuppliers =>
      'Paid to suppliers in the period, for reference';
  @override
  String get plSuppliersUnread =>
      "Supplier payments can't be seen on this till.";
  @override
  String plMargin(String share) => 'Margin $share';
  @override
  String plCostedShare(String share) => '$share of sales have a cost';
  @override
  String get stockOpeningCostField =>
      'Cost per unit';
  @override
  String get stockOpeningCostHint =>
      'Enter the cost of one unit. New sales will then count in Profit. Past '
      'sales and the quantity do not change.';
  @override
  String get refusalOpeningCostNotPositive =>
      'The cost must be more than zero.';
  @override
  String get refusalOpeningCostAlreadyCosted =>
      "This item already has a cost. You can't change it here.";
  @override
  String get refusalOpeningCostItemUnknown =>
      "This item is not tracked in stock, so it can't have a cost.";
  @override
  String get actStockCostSet =>
      'Set an item\'s first cost';
  @override
  String stockOpeningCostTitle(String item) => 'Cost of $item';
  @override
  String stockTotalValue(String amount) => 'Stock value: $amount';
  @override
  String get stockEmpty =>
      'Nothing is counted yet. Add what you buy in Stock items, then receive '
      'a delivery.';
  @override
  String get purchaseUnit => 'Unit';
  @override
  String purchaseAddAsItem(String name) => 'Add “$name” as a new item';
  @override
  String get you => 'you';
  @override
  String extraCapabilities(int count) => '+$count extra';
  @override
  String get resetPin => 'Reset PIN';
  @override
  String newPinFor(String name) => 'New PIN for $name';
  @override
  String get disable => 'Disable';
  @override
  String get enable => 'Enable';
  @override
  String get noRole => 'no role';
  @override
  String get fieldName => 'Name';
  @override
  String get fieldUsername => 'Username';
  @override
  String get fieldPin => 'PIN';
  @override
  String get fieldRole => 'Role';
  @override
  String get usersKpiStaff => 'Staff';
  @override
  String get usersKpiActive => 'Active';
  @override
  String usersActiveShare(int percent) => '$percent% of all accounts';
  @override
  String get usersKpiShifts => 'Current shifts';
  @override
  String get usersKpiShiftsNote => "Open drawers on this branch's tills";
  @override
  String get usersKpiRoles => 'Roles';
  @override
  String get staffStatusAll => 'All';
  @override
  String get staffStatusActive => 'Active';
  @override
  String get staffStatusDisabled => 'Disabled';
  @override
  String get usersAllRoles => 'All roles';
  @override
  String get usersSearchHint => 'Name or username';
  @override
  String get usersColumnStatus => 'Status';
  @override
  String get usersColumnLastShift => 'Last shift';
  @override
  String get usersOnShiftNow => 'On shift now';
  @override
  String get usersNeverOnShift => 'Never';
  @override
  String get usersNoneMatch =>
      'Nobody matches these filters. Clear the search or pick another role.';
  @override
  String get manageRoles => 'Manage roles';
  @override
  String get roleMatrixTitle => 'What each role may do';
  @override
  String get roleMatrixNote =>
      "What each role allows. To see a person's own exceptions, open their "
      'Permissions.';
  @override
  String get add => 'Add';
  @override
  String get setPin => 'Set PIN';
  @override
  String get nameAndUsernameRequired => 'Enter both a name and a username.';
  @override

  @override
  String get noRolesYet =>
      'No roles on this branch server yet. Run bin/pos_migrate.dart to create '
      'them.';
  @override
  String permissionCount(int held, int total) => '$held of $total permissions';
  @override
  String get createdByInstaller => ' · created by the installer';
  @override
  String get discard => 'Discard';
  @override
  String get save => 'Save';

  @override
  String get nothingRecordedYet =>
      'Nothing recorded yet. Changes to staff, roles, prices and settings '
      'appear here.';
  @override
  String approvedByLine(String actor, String approver) =>
      '$actor, approved by $approver';

  @override
  String get supervisorApproval => 'Supervisor approval';
  @override
  String get notPermittedTitle => 'Not permitted';
  @override
  String notPermittedBody(String capability) =>
      'You need the "$capability" permission. A supervisor can\'t approve this '
      'here. A manager can add it in Management → Staff.';

  @override
  String get menuComesFromPlatform =>
      'The menu on this till comes from XOrder.';
  @override
  String menuSummary(int categories, int items) =>
      '$categories categories · $items items';
  @override
  String get noCategoriesYet =>
      'No categories yet. Add one, then add what goes in it.';
  @override
  String get nothingInCategoryYet => 'Nothing in this category yet.';
  @override
  String sectionItemCount(int count) => count == 1 ? '1 item' : '$count items';
  @override
  String get paneSectionsBlurb =>
      'Add, rename or remove menu sections. Add items on the Menu page.';
  @override
  String get addCategory => 'Add category';
  @override
  String get addItem => 'Add item';
  @override
  String get rename => 'Rename';
  @override
  String get takeOffTheRail => 'Take off the rail';
  @override
  String get putBackOnTheRail => 'Put back on the rail';
  @override
  String deleteSectionTitle(String name) => 'Delete the section "$name"?';
  @override
  String get edit => 'Edit';
  @override
  String get offSale => 'Off sale';
  @override
  String get backOnSale => 'Back on';
  @override
  String get newCategory => 'New category';
  @override
  String get renameCategory => 'Rename category';
  @override
  String get newItem => 'New item';
  @override
  String get editItem => 'Edit item';
  @override
  String get fieldNameArabic => 'Name in Arabic';
  @override
  String get fieldPrice => 'Price';
  @override
  String get fieldSku => 'SKU';
  @override
  String optionalField(String label) => '$label · optional';
  @override
  String get fieldOfferPrice => 'Offer price';
  @override
  String get rateIsNotANumber => 'A rate must be a number, and not below zero.';
  @override
  String get priceIsNotANumber => 'The price is not a number.';
  @override
  String get offerPriceIsNotANumber => 'The offer price is not a number.';

  @override
  String get extrasTitle => 'Extras library';
  @override
  String get extrasSubtitle =>
      'Groups of options you can use on any item. A change here applies to '
      'every item that uses the group.';
  @override
  String get extrasNew => 'Add extra';
  @override
  String get extrasEdit => 'Edit extra';
  @override
  String get extrasNone =>
      'No shared extras yet. Create one to reuse across items.';
  @override
  String extrasUsedBy(int n) => '$n item(s)';
  @override
  String get extrasNotUsed => 'Not used yet';
  @override
  String extrasDeleteWarning(int n) => n == 1
      ? 'Delete this extra? It will be removed from the 1 item that uses it.'
      : 'Delete this extra? It will be removed from the $n items that use it.';
  @override
  String extrasOptionsSummary(int n) => '$n option(s)';
  @override
  String get extrasApplyTo => 'Applies to';
  @override
  String get extrasScopeItems => 'Specific items';
  @override
  String get extrasScopeItemsHint =>
      'Attach it to items from each item’s page.';
  @override
  String get extrasScopeCategories => 'Categories';
  @override
  String get extrasScopeAll => 'All items';
  @override
  String get extrasPickCategories => 'Choose categories';
  @override
  String extrasAppliesCategories(int n) => '$n categor(y/ies)';
  @override
  String get extrasLibraryNameEn => 'Name in your list (English)';
  @override
  String get extrasLibraryNameAr => 'Name in your list (Arabic)';
  @override
  String get extrasLibraryNameHint =>
      'How you find this group here. Only you see it.';
  @override
  String get extrasMenuNameEn => 'Menu heading (English)';
  @override
  String get extrasMenuNameAr => 'Menu heading (Arabic)';
  @override
  String get extrasLibraryName => 'Name in your list';
  @override
  String get extrasMenuName => 'Menu heading';
  @override
  String get extrasMenuNamePlaceholder => 'e.g. Choose your size';
  @override
  String get extrasMenuNameHint =>
      'What customers see above the choices. Leave empty to use the name '
      'above.';
  @override
  String extrasShownAs(String name) => 'On the menu: $name';
  @override
  String get itemOptions => 'Options & add-ons';
  @override
  String get itemNoOptions =>
      'No option groups. Add one for sizes, add-ons, or "without…".';
  @override
  String get itemAddGroup => 'Add group';
  @override
  String get itemGroupNameEn => 'Group name (e.g. Size)';
  // Arabic in both languages: a placeholder is written in the language of
  // the field it sits in, which is the cloud's choice too.
  @override
  String get itemGroupNameAr => 'اسم المجموعة';
  @override
  String get itemRequired => 'Required';
  @override
  String get itemVariant => 'Size / variant';
  @override
  String get itemVariantHint =>
      'Each option sets the price, such as small, medium and large. The '
      'customer must choose one. The first is the default.';
  @override
  String get itemPricedBySize =>
      'The price comes from the sizes below. To change the price above, edit '
      'the first size.';
  @override
  String get itemDefaultSize => 'Default';
  @override
  String get itemOptionDiscount => 'Sale';
  @override
  String get itemOptionDiscountHint =>
      'Optional sale price for this size. It must be lower than the price. '
      'Customers see the old price crossed out.';
  @override
  String get itemMaxSelect => 'Max select';
  @override
  String get itemOptionEn => 'Option (English)';
  @override
  String get itemOptionAr => 'الخيار';
  @override
  String get itemAddOption => 'Add option';
  @override
  String get itemAddFromLibrary => 'Add from library';
  @override
  String get itemFromLibrary => 'From library';
  @override
  String get itemLibraryEmpty =>
      'No shared extras yet. Create them under Extras.';
  @override
  String get itemManageLibrary => 'Manage extras';
  @override
  String get deleteLabel => 'Delete';
  @override
  String get deleteConfirmGeneric => 'Are you sure you want to delete this?';
  @override
  String get savingLabel => 'Saving…';

  @override
  String get combosTitle =>
      'Combos';
  @override
  String get combosSubtitle =>
      'Meals sold at one price, made from items on your menu.';
  @override
  String get combosNew =>
      'New combo';
  @override
  String get combosEdit =>
      'Edit combo';
  @override
  String get combosNone =>
      'No combos yet.';
  @override
  String get comboName =>
      'Name';
  @override
  String get comboPrice =>
      'Price';
  @override
  String get comboCategory =>
      'Category';
  @override
  String get comboSku =>
      'SKU';
  @override
  String get comboAvailable => 'Offered on the till';
  @override
  String get comboAvailableHint =>
      'Turn off to stop selling it. Past sales do not change.';
  @override
  String get comboChoices =>
      'Choices';
  @override
  String get comboAddGroup =>
      '+ Add choice';
  @override
  String get comboGroupName =>
      'Choice name, e.g. Choose a drink';
  @override
  String get comboMinSelect =>
      'Min';
  @override
  String get comboMaxSelect =>
      'Max';
  @override
  String get comboAddOption =>
      '+ Add item';
  @override
  String get comboOptionProduct =>
      'Item';
  @override
  String get comboOptionDelta =>
      'Upgrade';
  @override
  String get comboRemove =>
      'Remove';
  @override
  String get comboRetired =>
      'Retired';
  @override
  String get refusalComboNameMissing =>
      'Give the combo a name. The kitchen sees it on the order.';
  @override
  String get refusalComboCategoryMissing => 'Choose a category for the combo.';
  @override
  String get refusalComboPriceNegative =>
      'A combo price cannot be below zero.';
  @override
  String get refusalComboNoGroups => 'Add at least one choice to the combo.';
  @override
  String get refusalComboGroupNameMissing =>
      'Give every choice a name, so the cashier knows what to ask.';
  @override
  String get refusalComboGroupEmpty => 'Add at least one item to every choice.';
  @override
  String get refusalComboSelectionRange =>
      "Min can't be higher than max, and max must be at least 1.";
  @override
  String get refusalComboMinAboveOptions =>
      'A choice asks for more items than it offers.';
  @override
  String get refusalComboDuplicateOption =>
      'The same item appears twice in one choice.';
  @override
  String get refusalComboDeltaNegative =>
      'An upgrade cannot be below zero.';
  @override
  String get refusalComboCategoryUnknown =>
      'That category no longer exists. Pick another.';
  @override
  String get refusalComboTaxGroupUnknown =>
      'That tax rate no longer exists.';
  @override
  String get refusalComboProductUnknown =>
      'An item in this combo no longer exists on the menu.';
  @override
  String get refusalComboSkuTaken =>
      'Another combo already uses that SKU.';
  @override
  String comboGroupsSummary(int groups, int options) => '$groups choice(s) · $options item(s)';

  @override
  String get refusalGroupNameMissing => 'Give the option group a name.';
  @override
  String get refusalGroupScopeNeedsLibrary =>
      'Only a library group can apply to whole categories or to every item.';
  @override
  String get refusalGroupCategoriesMissing =>
      'A group for chosen categories needs at least one category.';
  @override
  String refusalGroupChoicesOutOfRange(int max) =>
      'A group allows between 1 and $max choices.';
  @override
  String get refusalGroupNegativeCounts =>
      "The minimum and the free options can't be below zero.";
  @override
  String get refusalGroupNeedsMoreThanAllows =>
      'A group cannot need more choices than it allows.';
  @override
  String refusalGroupTooManyOptions(int max) =>
      'A group holds at most $max options.';
  @override
  String get refusalGroupRequiredButEmpty =>
      'A required group needs at least one option. Without one, the item '
      "can't be sold.";
  @override
  String get refusalOptionNameMissing => 'Every option needs a name.';
  @override
  String get refusalOptionTwice => 'The same option is in this group twice.';
  @override
  String get refusalOptionNegativePrice =>
      "An option's price can't be below zero.";
  @override
  String get refusalOptionSaleNotBelowPrice =>
      "A sale price has to be below the size's normal price.";
  @override
  String get refusalGroupTwice => 'The same group is on this item twice.';
  @override
  String get refusalGroupTypedOnAnotherItem =>
      'This group belongs to another item. Add it to the library to use it on '
      'more than one.';
  @override
  String refusalGroupNotInLibrary(String name) =>
      '"$name" belongs to one item. Add it to the library to use it on more '
      'than one.';
  @override
  String refusalGroupAlreadyReaches(String name) =>
      '"$name" is already on this item automatically.';
  @override
  String refusalGroupSecondSizes(int count, String names) =>
      'An item can have only one set of sizes. This one would have $count: '
      '$names. Keep one.';
  @override
  String refusalGroupWouldGiveSecondSizes(String item) =>
      '"$item" already has sizes, and an item can have only one set. Remove '
      'the current sizes first.';
  @override
  String get refusalGroupBelongsToOneItem =>
      'That group belongs to one item. Change it on the item.';
  @override
  String get refusalGroupBelongsToLibrary =>
      'This group is in the library. Change it there. Every item that uses it '
      'will change too.';
  @override
  String get refusalGroupForeignOption =>
      'One of those options belongs to another group.';
  @override
  String get refusalGroupForeignCategory =>
      'One of those categories is not on this menu.';

  @override
  String get refusalItemNameMissing => 'An item needs a name.';
  @override
  String get refusalOfferAbovePrice =>
      'The offer price is higher than the normal price.';
  @override
  String get refusalCategoryNameMissing => 'A category needs a name.';
  @override
  String get refusalSkuTaken => 'Another item already uses this SKU.';
  @override
  String get refusalCategoryUnavailable =>
      'Pick an active category. This one is archived or no longer exists.';
  @override
  String get refusalCategoryHasItems =>
      'This section has items, so it cannot be deleted. Turn it off instead.';
  @override
  String get refusalSaveFailed =>
      'Could not save this item. Check it and try again.';
}

/// Arabic.
///
/// Translated for a cashier standing at a till, not for a manual: short
/// imperatives, the vocabulary businesses in the region actually use
/// (وردية, درج, تيك أواي), and no transliterated English where a normal Arabic
/// word exists. Product and staff names are never translated — they arrive from
/// the catalogue with their own `name_ar`.
final class ArStrings extends AppStrings {
  const ArStrings();

  @override
  String get languageCode => 'ar';
  @override
  TextDirection get direction => TextDirection.rtl;
  @override
  String get languageName => 'العربية';

  @override
  String get reasonRequiredBadge => 'السبب مطلوب';
  @override
  String get reasonOptionalBadge => 'السبب اختياري';
  @override
  String get reasonNote => 'ملاحظة';
  @override
  String get reasonNoteHint => 'أي تفصيل يستحق التسجيل';
  @override
  String get reasonRequiredHelp => 'سيُسجَّل السبب.';
  @override
  String get reasonOptionalHelp => 'اختياري. سيُحفظ ما تكتبه.';
  @override
  String get reasonNeedsNoteHelp => 'هذا السبب يحتاج إلى ملاحظة.';
  @override
  String get cannotBeUndone => 'لا يمكن التراجع عنه';
  @override
  String get amountMicroLabel => 'المبلغ';
  @override
  String get destructiveKeyHint => 'اضغط Esc للرجوع';
  @override
  String get approvalRequired => 'يلزم اعتماد';
  @override
  String get approvalAction => 'الإجراء';
  @override
  String get approvalRequestedBy => 'بطلب من';
  @override
  String get approvalPin => 'الرقم السري للمدير';
  @override
  String get approvalAboveLimit => 'أعلى من الحد المسموح';
  @override
  String get approvalDone => 'تم';
  @override
  String wrongPinAttemptsLeft(int attempts) =>
      'الرقم السري خطأ. '
      '${switch (attempts) {
        1 => 'بقيت محاولة واحدة',
        2 => 'بقيت محاولتان',
        <= 10 => 'بقيت $attempts محاولات',
        _ => 'بقيت $attempts محاولة',
      }}.';
  @override
  String approvalRecorded(String approver, String requester) =>
      'وافق $approver على طلب $requester. الاسمان مسجَّلان.';
  @override
  String get discountTitle => 'خصم';
  @override
  String get discountWholeOrder => 'الطلب كاملًا';
  @override
  String get discountThisLine => 'هذا السطر';
  @override
  String get discountPresets => 'المتاح هنا';
  @override
  String get discountCustom => 'أو اكتب خصمًا';
  @override
  String get discountPercent => 'نسبة';
  @override
  String get discountAmount => 'مبلغ';
  @override
  String get discountNoneOffered => 'لا توجد خصومات معدّة. يمكنك كتابة خصم.';
  @override
  String get discountRemove => 'إزالة الخصم';
  @override
  String get discountApplyAction => 'تطبيق الخصم';
  @override
  String get discountNewTotal => 'الإجمالي الجديد';
  @override
  String get discountNotApplicable => 'هذا الخصم غير متاح على هذا الطلب الآن.';
  @override
  String get discountNeedsCustomer => 'هذا الخصم يحتاج إلى عميل على الطلب.';
  @override
  String get discountAlreadyOn => 'يوجد خصم هنا بالفعل. أزِله أولًا.';
  @override
  String get discountNothingToDiscount => 'لا يوجد ما يمكن خصمه.';
  @override
  String discountAboveLimitNote(String limit, String requested) =>
      'حد الخصم اليدوي هنا $limit. وهذا الخصم $requested.';
  @override
  String discountApprovalAct(String amount) => 'خصم $amount';
  @override
  String approvedByShort(String approver) => 'باعتماد $approver';
  @override
  String get cancelLineAction => 'حذف السطر';
  @override
  String get voidLineAction => 'إلغاء السطر';
  @override
  String get keepLineAction => 'الإبقاء عليه';
  @override
  String get lineVoidedChip => 'ملغى';
  @override
  String get cancelLineNothingMade => 'لم يُحضَّر شيء بعد. سيُحذف الصنف فقط.';
  @override
  String cancelLineTitle(String item) => 'حذف $item؟';
  @override
  String voidLineTitle(String item) => 'إلغاء $item؟';
  @override
  String voidLineConsequenceRemoved(String amount) =>
      'يخرج السطر من الفاتورة ولن يُحتسب $amount.';
  @override
  String get voidLineConsequenceKitchen =>
      'المطبخ حضّر هذا الصنف. سيُسجَّل كهدر.';
  @override
  String get voidLineConsequenceIrreversible =>
      'لا يمكن التراجع. يبقى الصنف على الحساب وعليه علامة ملغى.';
  @override
  String get voidOrderAction => 'إلغاء الطلب';
  @override
  String get keepOrderAction => 'الإبقاء على الطلب';
  @override
  String get clearTicketTitle => 'إلغاء هذا الطلب؟';
  @override
  String get clearTicketNothingSent =>
      'لم يُرسَل شيء إلى المطبخ. لن يُحفظ أي سجل.';
  @override
  String voidLosesPayment(String paid) =>
      'على هذا الحساب \u2068$paid\u2069، وربما خُصمت بالفعل. الإلغاء لا يعيدها. أعدها من '
      'ماكينة البنك أو تطبيق الدفع.';
  @override
  String voidOrderTitle(String reference) => 'إلغاء $reference؟';
  @override
  String voidOrderConsequenceBill(String amount) =>
      'يُلغى الحساب كله بمبلغ $amount.';
  @override
  String get voidOrderConsequenceKitchen =>
      'كل ما أُرسل إلى المطبخ سيُسجَّل كهدر.';
  @override
  String get voidOrderConsequenceRecorded =>
      'لا يمكن التراجع. سيُسجَّل اسمك والسبب.';
  @override
  String voidOrderRecorded(String invoice) => 'أُلغي وسُجِّل باسم $invoice';
  @override
  String get voidCouldNotBeRecorded =>
      'لم يتم الإلغاء. الطلب ما زال هنا. حاول مرة أخرى.';

  @override
  String get orderHistoryTitle => 'الطلبات';
  @override
  String get orderHistoryToday => 'اليوم';
  @override
  String get orderHistoryLast7Days => 'آخر 7 أيام';
  @override
  String get orderHistoryLast30Days => 'آخر 30 يومًا';
  @override
  String get orderHistorySearchHint => 'رقم الفاتورة أو الطاولة أو العميل';
  @override
  String get orderHistoryEveryone => 'الجميع';
  @override
  String orderHistoryCount(int count) =>
      count == 1 ? 'طلب واحد' : '$count طلبات';
  @override
  String get orderSummaryTotal => 'إجمالي المبيعات';
  @override
  String get orderSummaryTotalNote => 'دون الملغاة والمستردة بالكامل';
  @override
  String get orderSummaryCount => 'الفواتير';
  @override
  String orderSummaryCountDead(int count) => 'منها $count ملغاة أو مستردة';
  @override
  String get orderSummaryPaid => 'المدفوع';
  @override
  String get orderSummaryPaidNote => 'المحصَّل قبل المرتجعات';
  @override
  String get orderSummaryOutstanding => 'المتبقي';
  @override
  String get orderSummaryOutstandingNote =>
      'المستحق على المبيعات غير المدفوعة أو المدفوعة جزئيًا';
  @override
  String get orderPagerShowing => 'عرض';
  @override
  String get orderPagerOf => 'من';
  @override
  String get orderPagerPrevious => 'السابق';
  @override
  String get orderPagerNext => 'التالي';
  @override
  String get orderHistoryEmpty => 'لا توجد طلبات في هذه الفترة.';
  @override
  String get orderHistoryEmptyFiltered => 'لا توجد طلبات تطابق هذه المرشحات.';
  @override
  String get orderHistoryClearFilters => 'مسح المرشحات';
  @override
  String get orderHistoryPickAnOrder => 'اختر طلبًا لعرضه.';
  @override
  String get orderHistoryUnavailable => 'تعذّر تحميل الطلبات. حاول مرة أخرى.';
  @override
  String get orderHistoryNotPermitted => 'ليس لديك صلاحية للاطلاع على طلبات الفرع.';
  @override
  String get orderColumnInvoice => 'الفاتورة';
  @override
  String get orderColumnTime => 'الوقت';
  @override
  String get orderColumnType => 'النوع';
  @override
  String get orderColumnWhere => 'الطاولة';
  @override
  String get orderColumnStaff => 'الموظف';
  @override
  String get orderColumnTotal => 'الإجمالي';
  @override
  String get orderColumnStatus => 'الحالة';
  @override
  String get orderDetailLines => 'الأصناف';
  @override
  String get orderDetailPayments => 'طريقة الدفع';
  @override
  String get orderDetailDiscounts => 'الخصومات';
  @override
  String get orderDetailNoPayments => 'لم يُحصَّل أي مبلغ.';
  @override
  String get orderDetailSubtotal => 'المجموع الفرعي';
  @override
  String get orderDetailDiscount => 'الخصم';
  @override
  String get orderDetailService => 'الخدمة';
  @override
  String get orderDetailVat => 'ضريبة القيمة المضافة';
  @override
  String get orderDetailTotal => 'الإجمالي';
  @override
  String get orderDetailServedBy => 'قدّمه';
  @override
  String get orderDetailServedByUnknown => 'غير مسجَّل';
  @override
  String orderDetailVoidedBy(String name) => 'ألغاه $name';
  @override
  String get orderDetailVoidedLine => 'ملغى';
  @override
  String orderDetailGuests(int count) => count == 1 ? 'ضيف واحد' : '$count ضيوف';
  @override
  String orderDetailApprovedBy(String name) => 'اعتمده $name';
  @override
  String get orderColumnPayment => 'الدفع';
  @override
  String get orderColumnMethod => 'طريقة الدفع';
  @override
  String get orderColumnTerminal => 'نقطة البيع';
  @override
  String get orderHistoryEveryMethod => 'كل طرق الدفع';
  @override
  String get orderHistoryEveryTerminal => 'كل نقاط البيع';
  @override
  String get orderHistoryOwnSalesOnly => 'مبيعاتك فقط';
  @override
  String orderHistoryAttributionCaveat(String reliableFrom) =>
      'أسماء الكاشير موثوقة ابتداءً من \u2066$reliableFrom\u2069 فقط. قبل ذلك، من اشتركوا '
      'في رقم سري واحد سُجّلت مبيعاتهم باسم واحد.';
  @override
  String get returnsSearchHint => 'رقم المرتجع أو الفاتورة';
  @override
  String returnsCount(int count) =>
      count == 1 ? 'مرتجع واحد' : '$count مرتجعات';
  @override
  String get returnsSummaryCount => 'المرتجعات';
  @override
  String get returnsSummaryTotal => 'إجمالي المسترد';
  @override
  String get returnsSummaryTotalNote => 'ما أُعيد للعملاء بكل طرق الدفع';
  @override
  String get returnsEmpty => 'لا توجد مرتجعات في هذه الفترة.';
  @override
  String get returnsEmptyFiltered => 'لا توجد مرتجعات تطابق هذا البحث.';
  @override
  String get returnsUnavailable => 'تعذّر تحميل المرتجعات. حاول مرة أخرى.';
  @override
  String get returnsPickARefund => 'اختر مرتجعًا لعرضه.';
  @override
  String get returnColumnRefund => 'المرتجع';
  @override
  String get returnColumnInvoice => 'الفاتورة الأصلية';
  @override
  String get returnColumnCashier => 'بواسطة';
  @override
  String get returnColumnReason => 'السبب';
  @override
  String get returnColumnLines => 'الأصناف';
  @override
  String get returnColumnAmount => 'المبلغ';
  @override
  String get returnDetailOpenSale => 'فتح الطلب الأصلي';
  @override
  String get returnDetailAmountOnly =>
      'مبلغ مُسترجع من الحساب كله، وليس من أصناف محددة.';
  @override
  String get returnDetailReturnedTo => 'أُعيد إلى';
  @override
  String get refundKindFull => 'استرداد كامل';
  @override
  String get refundKindPartial => 'استرداد جزئي';
  @override
  String get orderColumnVoidReason => 'سبب الإلغاء';
  @override
  String get orderColumnVoidedBy => 'ألغاه';
  @override
  String get orderColumnVoidedAt => 'وقت الإلغاء';
  @override
  String get voidedSummaryCount => 'الطلبات الملغاة';
  @override
  String get voidedSummaryTotal => 'إجمالي الملغى';
  @override
  String get voidedSummaryTotalNote => 'لم يُحصَّل، ولا يدخل في المبيعات';
  @override
  String get voidedOrdersEmpty => 'لا توجد طلبات ملغاة في هذه الفترة.';
  @override
  String get orderDetailBusinessDay => 'يوم العمل';
  @override
  String get orderDetailTerminal => 'الجهاز';
  @override
  String get orderDetailActivity => 'السجل';
  @override
  String get saleEventPrinted => 'طُبعت الفاتورة';
  @override
  String get saleEventPrintPending => 'الفاتورة بانتظار الطابعة';
  @override
  String get saleEventReprinted => 'طُبعت نسخة';
  @override
  String get saleEventReprintPending => 'النسخة بانتظار الطابعة';
  @override
  String get saleEventReprintRequested => 'طُلبت نسخة';
  @override
  String get saleEventVoided => 'أُلغي الطلب';
  @override
  String get saleEventRefunded => 'استُرجع مبلغ';
  @override
  String get paymentStatusUnpaid => 'غير مدفوع';
  @override
  String get paymentStatusPartiallyPaid => 'مدفوع جزئيًا';
  @override
  String get paymentStatusPaid => 'مدفوع';
  @override
  String get paymentStatusPartiallyRefunded => 'مسترد جزئيًا';
  @override
  String get paymentStatusRefunded => 'مسترد بالكامل';
  @override
  String get orderStatusDraft => 'مسودة';
  @override
  String get orderStatusOpen => 'مفتوح';
  @override
  String get orderStatusSentToKitchen => 'في المطبخ';
  @override
  String get orderStatusReady => 'جاهز';
  @override
  String get orderStatusPaid => 'مدفوع';
  @override
  String get orderStatusClosed => 'مغلق';
  @override
  String get orderStatusVoided => 'ملغى';
  @override
  String get orderStatusCancelled => 'مُلغى قبل الإرسال';
  @override
  String get orderStatusRefunded => 'مسترجع';
  @override
  String get orderStatusPartiallyRefunded => 'مسترجع جزئيًا';

  @override
  String get refundAction => 'استرجاع';
  @override
  String refundTitle(String invoice) => 'استرجاع $invoice';
  @override
  String get refundRemaining => 'المتبقي للاسترجاع';
  @override
  String get refundByItems => 'حسب الصنف';
  @override
  String get refundByAmount => 'حسب المبلغ';
  @override
  String get refundAmountLabel => 'المبلغ المُعاد';
  @override
  String get refundReturnTo => 'يُعاد إلى';
  @override
  String get refundSubtotal => 'المجموع الفرعي';
  @override
  String get refundDiscount => 'الخصم';
  @override
  String get refundService => 'الخدمة';
  @override
  String get refundVat => 'ضريبة القيمة المضافة';
  @override
  String get refundTotal => 'الاسترجاع';
  @override
  String refundConfirm(String amount) => 'استرجاع $amount';
  @override
  String get refundNothingSelected => 'اختر ما سيُعاد أولًا.';
  @override
  String get refundAlreadyRefunded => 'مسترجع بالفعل';
  @override
  String refundIssued(String amount) => 'تم استرجاع $amount';
  @override
  String get refundCouldNotBeIssued =>
      'لم يُسجَّل الاسترجاع. لم يخرج أي مبلغ. حاول مرة أخرى.';
  @override
  String get refundNeedsApproval => 'يجب أن يعتمد مشرف هذا المبلغ.';
  @override
  String get refundItemsRemaining => 'متبقٍ';
  @override
  String get refundDisabled => 'الاسترجاع موقوف في هذه المنشأة.';
  @override
  String refundOutsideWindow(String window) =>
      'هذه الفاتورة خارج مدة الاسترجاع ($window).';
  @override
  String get refundNothingLeft => 'لا يوجد ما يُسترجع في هذا الطلب.';
  @override
  String refundMoreThanRemains(int asked, int remaining) =>
      'طلبت $asked، والمتبقي $remaining.';
  @override
  String refundAboveLimit(String limit) =>
      'أكبر من حد الاسترجاع $limit. لا يمكن اعتماده من هذا الجهاز.';
  @override
  String refundAboveRemaining(String remaining) =>
      'المتبقي في هذا الطلب هو $remaining فقط.';
  @override
  String get refundReasonNeeded => 'اذكر سبب الاسترجاع.';
  @override
  String get refundTenderNeeded => 'حدّد كيف يُعاد المبلغ.';
  @override
  String get refundReceiptRequiredNote =>
      'تطلب هذه المنشأة الفاتورة الأصلية.';
  @override
  String get refundWindowSameShift => 'نفس الوردية';
  @override
  String get refundWindowSameDay => 'نفس اليوم';
  @override
  String get refundWindow7Days => '7 أيام';
  @override
  String get refundWindow30Days => '30 يومًا';
  @override
  String get refundWindowUnlimited => 'بلا حد';
  @override
  String get refundsAlreadyGiven => 'مسترجع';
  @override
  String refundGivenBy(String name) => 'بواسطة $name';

  @override
  String get priceOverrideAction => 'تغيير السعر';
  @override
  String get priceOverrideChip => 'سعر';
  @override
  String priceOverrideTitle(String item) => 'تغيير سعر $item';
  @override
  String get priceOverrideMenuPrice => 'سعر المنيو';
  @override
  String get priceOverrideNewPrice => 'السعر الجديد للوحدة';
  @override
  String get priceOverrideLineTotal => 'إجمالي البند';
  @override
  String get priceOverrideRestore => 'العودة إلى سعر المنيو';
  @override
  String get priceOverrideNothingSelected => 'اختر صنفًا من الطلب أولًا.';
  @override
  String get priceOverrideUnchanged => 'هذا هو السعر الحالي بالفعل.';
  @override
  String get priceOverrideBelowZero => 'لا يمكن أن يقل السعر عن صفر.';
  @override
  String priceOverrideAboveLimit(String reduction, String limit) =>
      'هذا يخصم $reduction. حدّك $limit. يمكن لمشرف اعتماده.';
  @override
  String priceOverrideApplied(String price) => 'تم تغيير السعر إلى $price';

  @override
  String get receiptReprintMark => 'إعادة طباعة، ليست الأصل';
  @override
  String receiptRefundedMark(String amount) => 'مسترجع $amount';
  @override
  String get receiptReprintAction => 'إعادة طباعة الفاتورة';
  @override
  String receiptReprintTitle(String invoice) => 'إعادة طباعة $invoice';
  @override
  String get receiptReprintExplain =>
      'ستُطبع وعليها علامة إعادة طباعة. سيُسجَّل اسمك.';
  @override
  String get receiptReprintConfirm => 'طباعة';
  @override
  String get reprintCouldNotBeRecorded =>
      'لم تتم الطباعة. تعذّر تسجيل إعادة الطباعة. حاول مرة أخرى.';
  @override
  String lineNoteTitle(String item) => 'ملاحظة على $item';
  @override
  String get lineNoteHint => 'بدون بصل، جيد الاستواء، على جانب…';
  @override
  String get comboBadge => 'وجبة';
  @override
  String comboChoose(String group) => 'اختر $group';
  @override
  String get comboAddToTicket => 'إضافة الوجبة';
  @override
  String comboPickMore(int count) =>
      count == 1 ? 'اختر واحدًا آخر' : 'اختر $count أخرى';
  @override
  String get comboIncluded => 'مشمول';
  @override
  String get paneEta => 'الإيصالات الإلكترونية';
  @override
  String get paneEtaBlurb => 'إيصالات إلكترونية لم تقبلها مصلحة الضرائب بعد';
  @override
  String get etaQueueClear => 'تم إرسال كل شيء.';
  @override
  String etaQueueOutstanding(int count) =>
      count == 1 ? 'إيصال واحد في الانتظار' : '$count إيصالات في الانتظار';
  @override
  String etaQueueLate(int count) =>
      count == 1 ? 'واحد تجاوز موعده' : '$count تجاوزت موعدها';
  @override
  String etaQueueRejected(int count) =>
      count == 1 ? 'واحد مرفوض' : '$count مرفوضة';
  @override
  String get etaQueueOldest => 'الأقدم';
  @override
  String get etaQueueExplain =>
      'يجب إرسال كل إيصال خلال 24 ساعة. الإيصال المرفوض يحتاج إلى إصلاح، ولن '
      'يُقبل وحده.';
  @override
  String get etaColumnReceipt => 'الإيصال';
  @override
  String get etaColumnAge => 'المدة';
  @override
  String get etaColumnStatus => 'الحالة';
  @override
  String etaAgeHours(int hours) => hours < 1 ? 'أقل من ساعة' : '$hours س';
  @override
  String etaStatusLabel(String status) => switch (status) {
    'pending' => 'لم يُختم',
    'signed' => 'جاهز للإرسال',
    'submitted' => 'أُرسل، في انتظار الرد',
    'accepted' => 'مُقدَّم',
    'rejected' => 'مرفوض',
    'cancelled' => 'أُغلق يدويًا',
    _ => status,
  };
  @override
  String get etaDueSoon => 'يقترب موعده';
  @override
  String get etaLate => 'متأخر';
  @override
  String etaProblemProfile(int count) => count == 1
      ? 'لا تُرسل الإيصالات الإلكترونية. أصلح أمرًا واحدًا في بيانات الفاتورة.'
      : 'لا تُرسل الإيصالات الإلكترونية. أصلح ${_arCount(count, 'أمرًا واحدًا', 'أمرين', 'أمور', 'أمرًا')} في بيانات الفاتورة.';
  @override
  String etaProblemFailed(String detail) =>
      'لم تُرسل الإيصالات الإلكترونية. $detail';
  @override
  String get etaReconcileNow => 'أرسل الإيصالات الناقصة الآن';
  @override
  String etaReconcileDone(int sales, int refunds, int waiting) {
    if (sales + refunds + waiting == 0) return 'لم يكن هناك شيء ناقص.';
    final parts = [
      if (sales > 0) 'إيصالات بيع: $sales',
      if (refunds > 0) 'إيصالات مرتجع: $refunds',
    ];
    final queued = parts.isEmpty ? '' : 'أُضيفت ${parts.join(' · ')}.';
    final waits = waiting == 0
        ? ''
        : ' مرتجعات تنتظر إرسال فاتورة البيع أولاً: $waiting.';
    return '$queued$waits'.trim();
  }
  @override
  String get etaOpenPane => 'افتح الإيصالات الإلكترونية';

  @override
  String get paneReceiptBlurb =>
      'بيانات المنشأة على الفواتير والإيصالات الإلكترونية';
  @override
  String get receiptProfileExplain =>
      'تظهر هذه البيانات على كل فاتورة مطبوعة وكل إيصال إلكتروني.';
  @override
  String get receiptProfileComesFromPlatform =>
      'بيانات الفاتورة تأتي من XOrder. عدّلها من لوحة التحكم، في الإعدادات ← '
      'نقطة البيع ← بيانات الإيصال. تصل إلى هنا مع المزامنة التالية.';
  @override
  String get receiptProfileOnThePaper => 'على الورق';
  @override
  String get receiptProfileForTheAuthority => 'لمصلحة الضرائب';
  @override
  String get receiptProfileSave => 'حفظ';
  @override
  String get receiptProfileSaved => 'تم الحفظ.';
  @override
  String get receiptProfileNoDatabase =>
      'لا توجد قاعدة بيانات على هذا الجهاز، فلا يمكن حفظ بيانات الفاتورة.';
  @override
  String get receiptEtaReady =>
      'مكتملة. إيصالات هذا الفرع فيها كل ما تطلبه مصلحة الضرائب.';
  @override
  String get receiptEtaIncomplete =>
      'غير مكتملة. الفواتير تُطبع، لكن الإيصالات الإلكترونية لا تُرسل حتى '
      'تصحّح الحقول المعلَّمة أدناه.';
  @override
  String get receiptEtaNotSetUp =>
      'لم تُضبط بعد. أكملها قبل إرسال أول إيصال إلكتروني.';
  @override
  String get receiptTradeName => 'الاسم التجاري';
  @override
  String get receiptPhone => 'الهاتف';
  @override
  String get receiptHeaderNote => 'ملاحظة أعلى الأصناف';
  @override
  String get receiptFooterNote => 'ملاحظة في الأسفل';
  @override
  String get receiptRegistrationNumber => 'رقم التسجيل الضريبي';
  @override
  String get receiptActivityCode => 'كود النشاط';
  @override
  String get receiptBranchCode => 'كود الفرع';
  @override
  String get receiptBranchAddress => 'عنوان الفرع';
  @override
  String get receiptCountry => 'الدولة';
  @override
  String get receiptGovernorate => 'المحافظة';
  @override
  String get receiptCity => 'المدينة';
  @override
  String get receiptStreet => 'الشارع';
  @override
  String get receiptBuildingNumber => 'رقم المبنى';
  @override
  String get receiptPostalCode => 'الرمز البريدي';
  @override
  String get receiptFloor => 'الطابق';
  @override
  String get receiptRoom => 'الغرفة';
  @override
  String get receiptLandmark => 'علامة مميزة';

  @override
  String get menuImportAction => 'استيراد من ملف';
  @override
  String get menuImportTitle => 'استيراد المنيو';
  @override
  String get menuImportExplain =>
      'ملف CSV أو Excel، كل صف فيه قسم واسم وسعر.';
  @override
  String get menuImportChooseFile => 'اختر ملفًا';
  @override
  String get menuImportReading => 'جارٍ قراءة الملف…';
  @override
  String menuImportWillCreate(int count) =>
      count == 1 ? 'يضيف صنفًا واحدًا' : 'يضيف $count أصناف';
  @override
  String menuImportWillUpdate(int count) =>
      count == 1 ? 'يعدّل صنفًا واحدًا' : 'يعدّل $count أصناف';
  @override
  String menuImportUnchanged(int count) =>
      count == 1 ? 'صف واحد مطابق بالفعل' : '$count صفوف مطابقة بالفعل';
  @override
  String menuImportNewCategories(String names) => 'أقسام جديدة: $names';
  @override
  String get menuImportNothingToDo =>
      'كل الصفوف مطابقة للمنيو. لا يوجد ما يُنفَّذ.';
  @override
  String get menuImportProblemsTitle => 'صحّح هذه ثم أعد المحاولة';

  @override
  String menuImportLine(int lineNumber) => 'سطر $lineNumber';
  @override
  String menuImportProblemsCount(int count) =>
      count == 1 ? 'مشكلة واحدة' : '$count مشاكل';
  @override
  String get menuImportNeverDeletes =>
      'لا يُحذف شيء. الأصناف غير الموجودة في الملف تبقى كما هي.';
  @override
  String menuImportApply(int count) =>
      count == 1 ? 'استيراد صنف واحد' : 'استيراد $count أصناف';
  @override
  String menuImportDone(int created, int updated) =>
      'تم الاستيراد. أُضيف $created وعُدِّل $updated.';

  @override
  String get zSubtotal => 'المجموع الفرعي';
  @override
  String get zDiscounts => 'الخصومات الممنوحة';
  @override
  String get zService => 'الخدمة';
  @override
  String get zVat => 'ضريبة القيمة المضافة';
  @override
  String get zRefunds => 'المسترجع';
  @override
  String get zVoids => 'الملغى';
  @override
  String get zNet => 'صافي المحصَّل';
  @override
  String get zCashIn => 'نقد داخل';
  @override
  String get zCashOut => 'نقد خارج';
  @override
  String get zDrawerOpens => 'فتح الدرج دون بيع';
  @override
  String get zVariance => 'الفرق';
  @override
  String get zHiddenUntilCounted => 'مخفي حتى تُتم الجرد';
  @override
  String get zShownToSupervisor => 'هذا الرقم لدى المشرف';
  @override
  String get closedCountRecorded =>
      'تم حفظ العدّ. سيخبرك المشرف إن كان مطابقًا.';
  @override
  String get payInTitle => 'إدخال نقد';
  @override
  String get payOutTitle => 'إخراج نقد';
  @override
  String get payInAction => 'تسجيل إدخال نقد';
  @override
  String get payOutAction => 'تسجيل إخراج نقد';
  @override
  String get cashAmountLabel => 'المبلغ';
  @override
  String get cashNothingEntered => 'أدخل مبلغًا أكبر من صفر.';
  @override
  String cashAboveCeiling(String ceiling) =>
      'هذا يتجاوز حد $ceiling للدفعة الواحدة.';
  @override
  String get cashRecorded => 'تم التسجيل';
  @override
  String get cashCouldNotBeRecorded =>
      'لم يتم الحفظ. لم يتغير شيء. حاول مرة أخرى.';
  @override
  String get cashNoOpenShift => 'افتح وردية قبل تحريك النقد.';
  @override
  String get drawerOpenTitle => 'فتح الدرج؟';
  @override
  String get drawerOpenExplain => 'سيُسجَّل اسمك والوقت.';
  @override
  String get drawerOpenAction => 'فتح الدرج';
  @override
  String get drawerOpened => 'فُتح الدرج وسُجِّل';
  @override
  String get drawerCouldNotOpen =>
      'لم يُفتح الدرج. افحص اتصال طابعة الإيصال.';
  @override
  String get dayCloseTitle => 'إقفال اليوم';
  @override
  String dayCloseFor(String date) => 'يوم العمل $date';
  @override
  String get dayCloseNothingOpen => 'لا يوجد يوم عمل مفتوح في هذا الفرع.';
  @override
  String get dayCloseClear => 'كل شيء مكتمل. يمكنك إقفال اليوم.';
  @override
  String get dayCloseBlockersTitle => 'ما زال مفتوحًا';
  @override
  String dayBlockerOpenShifts(int count) => count == 1
      ? 'جهاز واحد ما زال درجه مفتوحًا'
      : 'أجهزة ما زالت أدراجها مفتوحة: $count';
  @override
  String dayBlockerParkedTickets(int count) => switch (count) {
    1 => 'طلب واحد ما زال معلَّقًا',
    2 => 'طلبان ما زالا معلَّقين',
    <= 10 => '$count طلبات ما زالت معلَّقة',
    _ => '$count طلبًا ما زالت معلَّقة',
  };
  @override
  String dayBlockerUnpaidOrders(int count) =>
      count == 1 ? 'طلب واحد لم يُدفع' : '$count طلبات لم تُدفع';
  @override
  String get dayCloseAction => 'إقفال اليوم';
  @override
  String get dayForceCloseAction => 'إقفال رغم ذلك';
  @override
  String get dayForceReasonLabel => 'لماذا تُقفل رغم ما هو مفتوح؟';
  @override
  String dayClosed(String gross) => 'أُقفل اليوم. الإجمالي $gross';
  @override
  String dayStillOpenFrom(String date) =>
      'يوم $date ما زال مفتوحًا. أقفله من الشاشة الرئيسية عند انتهاء العمل.';
  @override
  String dayStillOpenShort(String date) => 'يوم العمل $date ما زال مفتوحاً';
  @override
  String dayClosedTodayShort(String date) => 'يوم العمل $date مُقفل بالفعل';
  @override
  String dayClosedTodayNotice(String date) =>
      'يوم $date مُقفل بالفعل. المبيعات الجديدة لا تُحسب ضمن أي يوم.';
  @override
  String get dayCouldNotBeClosed => 'لم يُقفل اليوم. حاول مرة أخرى.';
  @override
  String get dayGross => 'الإجمالي';

  @override
  String get cancel => 'إلغاء';
  @override
  String get done => 'تم';
  @override
  String get back => 'رجوع';
  @override
  String get backArrow => '→ رجوع';
  @override
  String get continueLabel => 'متابعة';
  @override
  String get activate => 'تفعيل';
  @override
  String get none => 'لا يوجد';

  @override
  String get orderTypeDineIn => 'صالة';
  @override
  String get orderTypeTakeaway => 'تيك أواي';
  @override
  String get orderTypeDelivery => 'دليفري';
  @override
  String get orderTypeDriveThru => 'من السيارة';

  @override
  @override
  String outOfStock(String product) => '$product غير متاح.';
  @override
  String get nothingToCharge => 'لا يوجد ما يُحصَّل.';
  @override
  String get ticketVoided => 'تم إلغاء الطلب.';
  @override
  String get ticketStillOpen =>
      'يوجد طلب مفتوح على هذا الجهاز. حصّل قيمته أو ألغِه قبل تقفيل الوردية.';
  @override
  String get roundSentToKitchen => 'تم إرسال الجولة إلى المطبخ.';
  @override
  @override
  @override
  String get searchHint => 'امسح الباركود أو ابحث عن صنف';
  @override
  String get customAmount => 'مبلغ مخصص';
  @override
  String get openItemTitle => 'تحصيل مبلغ لصنف خارج المنيو';
  @override
  String get openItemName => 'ما هو؟';
  @override
  String get openItemNameHint => 'توصيل، فتح زجاجة، تورتة…';
  @override
  String get openItemPrice => 'السعر للوحدة';
  @override
  String get openItemAdd => 'إضافة إلى الطلب';
  @override
  String get openItemNeedsName => 'اكتب اسمًا. سيظهر في الفاتورة.';
  @override
  String get openItemNeedsPrice => 'أدخل سعرًا يساوي صفرًا أو أكثر.';
  @override
  String openItemAdded(String name) => 'تمت إضافة $name';
  @override
  String get shortcutStrip => 'F2 بحث   F4 تعليق   F9 دفع   ESC إغلاق';
  @override
  String matchCount(int count) => '$count نتيجة';
  @override
  String catalogCached(int items) => 'المنيو محفوظ · $items صنف';
  @override
  String get noItemsMatch => 'لا توجد أصناف مطابقة.';
  @override
  String get outOfStockBadge => 'منتهي';

  @override
  String get openDrawer => 'فتح الدرج';
  @override
  String get syncingWithPlatform => 'جارٍ المزامنة مع XOrder…';
  @override
  String get syncStatusUnavailable => '● تعذّرت معرفة حالة المزامنة';
  @override
  String syncOfflineQueued(int? queued) =>
      '● غير متصل · ${queued ?? '—'} في الانتظار';
  @override
  String get syncChecking => '● جارٍ التحقق من المزامنة…';
  @override
  String syncSyncedQueued(int queued) =>
      '● تمت المزامنة · $queued في الانتظار';
  @override
  String syncSettingsNotApplied(int queued) =>
      '● لم تُحدَّث الإعدادات · $queued في الانتظار';
  @override
  String syncHeldQueued(int held, int queued) =>
      '● $held لم تُرسل · $queued في الانتظار';
  @override
  String get syncOffline => '● غير متصل';
  @override
  String get syncSynced => '● تمت المزامنة';
  @override
  String get syncSettingsNotAppliedPlain => '● لم تُحدَّث الإعدادات';
  @override
  String get syncHeld => '● عمليات محتجزة';
  @override
  String get branchDatabaseReady => '● خادم الفرع';
  @override
  String get branchDatabaseChecking => '● جارٍ التحقق من خادم الفرع…';
  @override
  String get branchDatabaseUnreachable => '● تعذّر الوصول إلى خادم الفرع';
  @override
  String get lock => 'قفل';
  @override
  String get closeShift => 'تقفيل الوردية';
  @override
  String get noShift => 'لا توجد وردية';
  @override
  // Isolated, so the bidi algorithm keeps "#0001" one run after the word
  // rather than floating the hash to the other side of it.
  String shiftLabel(String number) => 'الوردية ${_bidi('#$number')}';

  @override
  String get categories => 'الأقسام';
  @override
  String get allItems => 'كل الأصناف';
  @override
  String get openTickets => 'الطلبات المفتوحة';
  @override
  String get tables => 'الطاولات';

  @override
  String get noTableYet => 'لم تُحدَّد طاولة';
  @override
  String get chooseTableFirst => 'اختر طاولة أولًا.';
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
  String get roundCheckFailed =>
      'تعذّر تسجيل التحقق. افحص الاتصال ثم حاول مرة أخرى.';
  @override
  String get tableNeedsCheck => 'تحقق';
  @override
  String seatedTable(String table, int? guests) =>
      guests == null ? table : '$table · $guests ضيف';
  @override
  String walkIn(String orderType) => '$orderType · بدون طاولة';
  @override
  String cartStatusLine(String cashier, bool online) =>
      'مفتوح · $cashier · ${online ? 'متصل' : 'غير متصل'}';
  @override
  String get changeTable => 'تغيير الطاولة';
  @override
  String tableTaken(String label) => 'الطاولة $label مشغولة. اختر طاولة فارغة.';
  @override
  String tableNotMovedOffline(String label) =>
      'لا يوجد اتصال. الطلب ما زال على الطاولة $label. حاول مرة أخرى عند عودة '
      'الاتصال.';
  @override
  String tableNotMoved(String label) =>
      'لم يُنقل الطلب. ما زال على الطاولة $label.';
  @override
  String tableMoveUnknown(String from, String to) =>
      'لم يصل رد. ربما نُقل الطلب وربما لا. راجع الطاولتين $from و$to قبل '
      'المتابعة.';
  @override
  String sentOrderNeedsTable(String label) =>
      'طلب الطاولة $label أُرسل. يجب أن يبقى على طاولة.';
  @override
  String tableChangedElsewhere(String? label) => label == null
      ? 'هذا الطلب لا يطابق المحفوظ. راجع الحساب ثم حاول مرة أخرى.'
      : 'الطاولة $label لا تطابق هذا الحساب. راجع الحساب ثم حاول مرة أخرى.';
  @override
  String paymentCheckChanged(String? label) => label == null
      ? 'لم يُسجَّل الدفع. هذا الطلب لا يطابق المحفوظ. ارجع وراجع الحساب.'
      : 'لم يُسجَّل الدفع. الطاولة $label لا تطابق هذا الحساب. ارجع وراجع '
            'الحساب.';
  @override
  String billUpdatedElsewhere(String? label, String changes) => label == null
      ? 'تغيّر هذا الطلب من جهاز آخر: $changes'
      : 'تغيّرت الطاولة $label من جهاز آخر: $changes';
  @override
  String billOutOfDate(String? label) => label == null
      ? 'تغيّر هذا الطلب من جهاز آخر. حدّث الحساب للمتابعة. الأصناف التي '
            'أضفتها ستبقى، وتعديلاتك الأخرى لن تبقى.'
      : 'تغيّرت الطاولة $label من جهاز آخر. حدّث الحساب للمتابعة. الأصناف '
            'التي أضفتها ستبقى، وتعديلاتك الأخرى لن تبقى.';
  @override
  String billClosedElsewhere(String? label) => label == null
      ? 'أُغلق هذا الطلب أو نُقل من جهاز آخر.'
      : 'أُغلقت الطاولة $label أو نُقلت من جهاز آخر.';
  @override
  String get updateBill => 'تحديث الحساب';
  @override
  String get clearBill => 'مسح الطلب';
  @override
  String paymentBillOutOfDate(String? label) => label == null
      ? 'تغيّر هذا الطلب من جهاز آخر. ارجع وراجع الحساب قبل الدفع.'
      : 'تغيّرت الطاولة $label من جهاز آخر. ارجع وراجع الحساب قبل الدفع.';
  @override
  String get cartEmptyHelp => 'اضغط على صنف، أو F2 للبحث.';
  @override
  String alreadySent(int lines) => 'أُرسل بالفعل · ${lineCount(lines)}';
  @override
  String get newRound => 'جولة جديدة';
  @override
  String get subtotal => 'المجموع';
  @override
  String servicePercent(String percent) => 'خدمة $percent٪';
  @override
  String vatPercent(String percent) => 'ضريبة $percent٪';
  @override
  String get totalCaps => 'الإجمالي';
  @override
  String get closeTableCta => 'إقفال الطاولة';
  @override
  String get chargeCta => 'تحصيل';
  @override
  String get sendRoundKey => 'إرسال الجولة  F4';
  @override
  String get parkKey => 'تعليق  F4';
  @override
  String get voidTicket => 'إلغاء الطلب';

  @override
  String get heldTickets => 'الطلبات المعلَّقة';
  @override
  String heldTicketsKey(int count) => 'المعلَّقة  $count';
  @override
  String get heldTicketsHelp => 'اضغط على طلب لفتحه. الطلب الحالي سيُعلَّق.';
  @override
  String get noHeldTickets => 'لا توجد طلبات معلَّقة.';
  @override
  String heldTicketSummary(String orderType, int items) =>
      '$orderType · ${lineCount(items)}';
  @override
  String get ticketParked => 'تم تعليق الطلب. تجده في «المعلَّقة».';

  @override
  String pickGroupFirst(String group) => 'اختر $group أولاً.';
  @override
  String get addToTicket => 'إضافة إلى الطلب';
  @override
  String get modifierRuleOne => 'اختر واحدًا';
  @override
  String modifierRuleUpTo(int max) => 'اختر حتى $max';
  @override
  String modifierRuleExactly(int count) => 'اختر $count';
  @override
  String modifierRuleRange(int min, int max) => 'اختر من $min إلى $max';
  @override
  String get modifierRequired => 'مطلوب';
  @override
  String get modifierOptional => 'اختياري';
  @override
  String modifierStillToChoose(List<String> groups) =>
      'لم يُختر بعد: ${groups.join('، ')}';

  @override
  String get tenderCash => 'نقدي';
  @override
  String get tenderCard => 'بطاقة';
  @override
  String get tenderWallet => 'محفظة · إنستاباي';
  @override
  String get tenderOnAccount => 'على الحساب';
  @override
  String get payment => 'الدفع';
  @override
  String get backToTicket => '→ رجوع إلى الطلب';
  @override
  String lineCount(int lines) =>
      _arCount(lines, 'صنف واحد', 'صنفان', 'أصناف', 'صنفًا');
  @override
  String get amountDue => 'المبلغ المستحق';
  @override
  String get remainingDue => 'المتبقي';
  @override
  String totalIs(String amount) => 'الإجمالي $amount';
  @override
  String paidOfTotal(String paid, String total, int tenders) =>
      // Isolated: "EGP" and the count after it swapped places otherwise.
      'دُفع \u2066$paid\u2069 من \u2066$total\u2069 · '
      '${_arCount(tenders, 'دفعة واحدة', 'دفعتان', 'دفعات', 'دفعة')}';
  @override
  String get tendersHeading => 'الدفعات';
  @override
  String get noTenderYet => 'اختر طريقة الدفع أو اكتب المبلغ.';
  @override
  String get amount => 'المبلغ';
  @override
  String get exact => 'بالضبط';
  @override
  String get clear => 'مسح';
  @override
  String get takePayment => 'تحصيل الدفعة';
  @override
  String get enterAmountAboveZero => 'أدخل مبلغاً أكبر من صفر.';
  @override
  String nonCashAboveDue(String due) =>
      'الباقي يُرد نقدًا فقط. حصّل بهذه الطريقة \u2066$due\u2069 كحد أقصى، أو حصّل الباقي '
      'نقدًا.';
  @override
  String paymentTablePendingOrders(int? count) => switch (count) {
    null || 1 =>
      'طلب من هذه الطاولة بانتظار القبول في لوحة التحكم. اقبله أو ارفضه '
          'هناك، ثم حصّل الحساب. الطاولة تبقى مفتوحة.',
    final n =>
      '\u2066$n\u2069 طلبات من هذه الطاولة بانتظار القبول في لوحة التحكم. '
          'اقبلها أو ارفضها هناك، ثم حصّل الحساب. الطاولة تبقى مفتوحة.',
  };
  @override
  String get closeWithNothingDue => 'إغلاق، لا يوجد مبلغ مستحق';
  @override
  String get freeBillTitle => 'فاتورة مجانية';
  @override
  String freeBillIntro(String value) =>
      'هذا الحساب مجاني. التنازل عن $value يحتاج السبب، ومن استلمه، والرقم '
      'السري لمشرف.';
  @override
  String get freeBillReasonHeading => 'السبب';
  @override
  String get freeBillRecipientHeading => 'المستلم';
  @override
  String get freeBillPickStaff => 'اختر الموظف الذي تناول الوجبة.';
  @override
  String get freeBillNoStaff =>
      'لا يوجد موظفون على هذا الجهاز. اختر سببًا آخر، أو أضف الموظف من '
      'الإدارة.';
  @override
  String get freeBillNoReasons =>
      'لا توجد أسباب للحساب المجاني. أضف سببًا من الإدارة، ثم أغلق الحساب.';
  @override
  String get freeBillContinue => 'متابعة إلى الموافقة';
  @override
  String get freeBillNeedsReason => 'اختر سبب كون هذه الفاتورة مجانية.';
  @override
  String get freeBillReasonWrongList => 'اختر سببًا من هذه القائمة.';
  @override
  String get freeBillNeedsNote => 'اكتب ما حدث.';
  @override
  String get freeBillNeedsStaff => 'اختر الموظف الذي تناول الوجبة.';
  @override
  String get freeBillNeedsName => 'اكتب اسم العميل.';
  @override
  String get freeBillNeedsPhone => 'اكتب رقم هاتف العميل.';
  @override
  String freeBillApproveAct(String value) => 'التنازل عن هذه الفاتورة · $value';
  @override
  String get freeBillApproveAction => 'الموافقة على الفاتورة المجانية';
  @override
  String get freeBillNotApproved =>
      'لم تتم الموافقة. الحساب ما زال مفتوحًا. يجب أن يُدخل مشرف رقمه السري.';
  @override
  String get freeBillLabel => 'فاتورة مجانية';
  @override
  String get freeBillReasonLabel => 'السبب';
  @override
  String get freeBillApprovedByLabel => 'وافق عليها';
  @override
  String get freeBillReceivedByLabel => 'المستلم';
  @override
  String get freeBillValueGiven => 'القيمة المتنازل عنها';
  @override
  String zFreeBills(int count) => 'فواتير مجانية × $count';
  @override
  String discountGrewAct(String name, String amount) =>
      'إبقاء $name بقيمة \u2066$amount\u2069';
  @override
  String discountGrewNote(String agreed, String now) =>
      'تمت الموافقة على \u2066$agreed\u2069. تغيّر الحساب فأصبح \u2066$now\u2069.';
  @override
  String get discountGrewAboveApprover =>
      'هذا الخصم أكبر من حد هذا المشرف. اطلب من شخص حدّه أعلى، أو خفّض الخصم.';
  @override
  String get paymentReferenceLabel => 'رقم التفويض / المرجع';
  @override
  String get paymentReferenceRequired => 'أدخل مرجع الدفع أولاً.';
  @override
  String get paymentMethodsLoading => 'جارٍ تحميل طرق الدفع…';
  @override
  String get paymentCouldNotBeRecorded =>
      'لم تُسجَّل الدفعة. افحص الاتصال ثم حاول مرة أخرى.';
  @override
  String get paymentNotSavedTitle => 'لم تُحفظ الدفعة بعد. لا تحصّلها مرة أخرى.';
  @override
  String get paymentNotSavedBody =>
      'ربما خُصمت هذه الدفعة بالفعل. راجع الاتصال ثم اضغط «حفظ الدفعة مرة '
      'أخرى». إذا لم تُحفظ، راجع ماكينة البنك أو تطبيق الدفع.';
  @override
  String get savePaymentAgain => 'حفظ الدفعة مرة أخرى';
  @override
  String paymentReferenceShown(String reference) =>
      'مرجع \u2066$reference\u2069';
  @override
  String get paymentMayBeChargedTitle => 'راجع الدفعة قبل التحصيل مرة أخرى';
  @override
  String paymentMayBeChargedBody(String paid) =>
      'ربما خُصم \u2068$paid\u2069 لكنه غير مسجل على الحساب. اكتبه عندك، '
      'وراجع ماكينة البنك أو تطبيق الدفع قبل التحصيل مرة أخرى.';
  @override
  String get tableAlreadyPaidTitle => 'هذا الحساب مدفوع بالفعل';
  @override
  String tableAlreadyPaidBody(String paid) =>
      'دُفع الحساب بالفعل \u2068$paid\u2069. لا يوجد مبلغ مستحق. إذا أخذت دفعة أخرى الآن، '
      'فأعدها للضيف.';
  @override
  String tableAlreadyPaidChanged(String paid) =>
      'دُفع \u2068$paid\u2069، ثم تغيّر الحساب. لا تحصّل أي مبلغ آخر. اطلب من المدير '
      'مراجعته من لوحة التحكم.';
  @override
  String get paymentOnAccountUnavailable =>
      'الدفع على الحساب غير متاح هنا بعد.';

  @override
  String taxRegistrationLine(String number) => 'TAX REG $number';
  @override
  String get provisionalInvoice => 'مبدئية';
  @override
  String get receiptSubtotal => 'المجموع الفرعي';
  @override
  String receiptService(String percent) => 'خدمة ($percent%)';
  @override
  String receiptVat(String percent) => 'ضريبة القيمة المضافة ($percent%)';
  @override
  String get receiptTotal => 'الإجمالي';
  @override
  String get receiptPaid => 'المدفوع';
  @override
  String get receiptChange => 'الباقي';
  @override
  String get receiptQueuedOffline => 'لم تُرسل إلى XOrder بعد';
  @override
  String get receiptSynced => 'أُرسلت إلى XOrder';
  @override
  String get receiptThanks => 'شكراً لزيارتكم';
  @override
  String get receiptTaxFromDevice => 'الضريبة من إعدادات الجهاز';
  @override
  String get receiptDate => 'التاريخ';
  @override
  String get receiptTime => 'الوقت';
  @override
  String get receiptOrderNumber => 'رقم الطلب';
  @override
  String get receiptDayOrderNumber => 'رقم الطلب اليومي';
  @override
  String get receiptCashier => 'الكاشير';
  @override
  String get receiptTerminal => 'الجهاز';
  @override
  String get receiptOrderType => 'نوع الطلب';
  @override
  String get receiptItem => 'الصنف';
  @override
  String get receiptQty => 'الكمية';
  @override
  String get receiptPrice => 'السعر';
  @override
  String receiptDiscount(String percent) => 'خصم ($percent%)';
  @override
  String get receiptPaymentMethod => 'طريقة الدفع';
  @override
  String get receiptLookForward => 'نتمنى أن نراكم دائماً';
  @override
  String get newSale => 'بيع جديد';
  @override
  String get printAndNew => 'طباعة وبيع جديد';
  @override
  String get changeDue => 'الباقي للعميل';
  @override
  String get receiptNoPrinter => 'لا توجد طابعة مضبوطة';
  @override
  String get receiptPrintedToast => 'تمت طباعة الفاتورة.';
  @override
  String get receiptQueuedToast =>
      'الطابعة لا تستجيب. ستُطبع الفاتورة في المحاولة التالية.';
  @override
  String get receiptNotPrintedToast =>
      'لم تُطبع الفاتورة. راجع الطابعة والاتصال.';
  @override
  String get receiptNoPrinterToast =>
      'لم تتم الطباعة. لا توجد طابعة معدَّة على هذا الجهاز.';
  @override
  String get printerPaperWidth => 'عرض الورق';
  @override
  String get printerPaper80 => 'رول 80 مم (576 نقطة)';
  @override
  String get printerPaper58 => 'رول 58 مم (384 نقطة)';
  @override
  String get printerPaperWidthHelp =>
      'قِس رول الورق، لا الطابعة. إذا كان العرض خطأ تُقص الفاتورة من الحافة.';

  @override
  String get printerPrintLogo => 'طباعة الشعار على الإيصالات';
  @override
  String get printerPrintLogoHint =>
      'عند وجود شعار للمنشأة. حوالي 15 مم من الورق لكل إيصال.';

  @override
  String get pickATable => 'اختر طاولة';
  @override
  String get pickATableHelp =>
      'اضغط على طاولة لفتح فاتورة جديدة أو للإضافة إلى فاتورة قائمة.';
  @override
  String get floorHasNoTables =>
      'لا توجد طاولات في هذا الفرع بعد. يضيفها المدير من الإدارة، قسم الصالة.';
  @override
  String get sellWithoutTable => 'بيع بدون طاولة';
  @override
  String legendFree(int count) => 'متاحة $count';
  @override
  String legendOccupied(int count) => 'مشغولة $count';
  @override
  String legendBillAsked(int count) => 'طلبت الحساب $count';
  @override
  String get tableFree => 'متاحة';
  @override
  String tableLineCount(int lines) => '$lines بند';
  @override
  String get tableBillAsked => 'طلبت الحساب';
  @override
  String tableSeats(int seats) => '$seats مقعد';
  @override
  String tableOpenWith(String total) => 'مشغولة · $total';
  @override
  String tableBillRequested(String total) => 'طلبت الحساب · $total';
  @override
  String get floorAllSections => 'الكل';
  @override
  String get floorMainRoom => 'الصالة الرئيسية';
  @override
  String floorSectionCount(int busy, int total) => '$busy/$total';
  @override
  String legendNeedsAttention(int count) => 'تحتاج انتباه $count';
  @override
  String get tableUnsentRound => 'لم تُرسل للمطبخ';
  @override
  String tableQuietFor(String elapsed) => 'هادئة $elapsed';
  @override
  String tableBillWaitingFor(String elapsed) => 'الحساب منتظر $elapsed';
  @override
  String tableGuests(int guests) => '$guests أفراد';
  @override
  String elapsedMinutes(int minutes) => '$minutes د';
  @override
  String elapsedHours(int hours, int minutes) => '$hours س $minutes د';
  @override
  String floorJumpHint(String typed) => 'انتقال إلى  $typed';
  @override
  String get floorJumpHelp =>
      'اكتب رقم الطاولة واضغط Enter لفتحها. Esc للمسح.';
  @override
  String get moveUp => 'تحريك لأعلى';
  @override
  String get moveDown => 'تحريك لأسفل';
  @override
  String get tableSection => 'القسم';
  @override
  String get tableSectionHelp =>
      'مثل التراس أو البار أو الدور العلوي. طاولات القسم الواحد تظهر في تبويب '
      'واحد. اتركه فارغًا للصالة الرئيسية.';

  @override
  String get terminalLocked => 'الجهاز مقفل';
  @override
  String get wrongPin => 'الرقم السري خطأ. حاول مرة أخرى.';
  @override
  String get lockPickYourName => 'من عاد إلى الجهاز؟';
  @override
  String signInLockedOut(int seconds) => seconds < 60
      ? 'محاولات خاطئة كثيرة. حاول مرة أخرى بعد '
            '${_arCount(seconds, 'ثانية واحدة', 'ثانيتين', 'ثوانٍ', 'ثانية')}.'
      : 'محاولات خاطئة كثيرة. حاول مرة أخرى بعد '
            '${_arCount((seconds + 59) ~/ 60, 'دقيقة واحدة', 'دقيقتين', 'دقائق', 'دقيقة')}.';
  @override
  String get lockedAfterInactivity =>
      'الجهاز مقفول. طلبك محفوظ. سجّل الدخول للمتابعة.';

  /// An Arabic count with its noun: the word itself for one and two, the
  /// plural from three to ten, the singular from eleven up. Digits stay Latin.
  static String _arCount(
    int n,
    String one,
    String two,
    String few,
    String many,
  ) => switch (n) {
    1 => one,
    2 => two,
    >= 3 && <= 10 => '$n $few',
    _ => '$n $many',
  };

  @override
  String get pointOfSale => 'نقطة بيع';
  @override
  String get renewLicence => 'تجديد الترخيص';
  @override
  String get manageLicence => 'إدارة الترخيص';
  @override
  String get licenceRequired => 'الترخيص مطلوب';
  @override
  String get startShift => 'بدء الوردية';
  @override
  String resumeShift(String reference) => 'متابعة $reference';
  @override
  String get cashUpStillAvailable =>
      'تقفيل الوردية السابقة وإعادة طباعة فواتيرها ما زالا متاحين.';
  @override
  String get startShiftHelp =>
      'سيُطلب منك رقمك السري والنقدية الموجودة في الدرج.';
  @override
  String resumeShiftHelp(String openedBy) => 'فتحها $openedBy ولم تُقفل بعد.';
  @override
  String get enterKeyCap => 'ENTER';
  @override
  String get tenantCell => 'المنشأة';
  @override
  String get branchCell => 'الفرع';
  @override
  String get terminalCell => 'الجهاز';
  @override
  String get catalogCell => 'المنيو';
  @override
  String get catalogSyncing => 'جارٍ التحميل…';
  @override
  String catalogCachedItems(int items) => 'محفوظ · $items صنف';

  @override
  String get signIn => 'تسجيل الدخول';
  @override
  String get switchUser => 'تبديل المستخدم';
  @override
  String get wrongUsernameOrPin =>
      'اسم المستخدم أو الرقم السري خطأ. حاول مرة أخرى.';
  @override
  String get usePasswordInstead => 'استخدم كلمة المرور';
  @override
  String get usePinInstead => 'استخدم الرقم السري';
  @override
  String get wrongUsernameOrPassword =>
      'اسم المستخدم أو كلمة المرور خطأ. حاول مرة أخرى.';
  @override
  String get passwordNeedsConnection =>
      'تعذّر الاتصال بـ XOrder. تحقق من الاتصال أو استخدم الرقم السري.';
  @override
  String get passwordTryAgainLater =>
      'محاولات كثيرة. انتظر دقيقة أو استخدم الرقم السري.';
  @override
  String get passwordAccountNotOnTill =>
      'حسابك ليس على هذا الجهاز بعد. حاول بعد قليل، أو اسأل المدير.';
  @override
  String get changeBusiness => 'تغيير المنشأة';
  @override
  String get changeBusinessHelp =>
      'ينقل هذا الجهاز إلى منشأة أخرى. يحذف المبيعات والإعدادات والترخيص من '
      'هذا الجهاز. لا يُحذف شيء على XOrder. يبقى الجهاز القديم في المنشأة '
      'القديمة حتى تحذفه من لوحة التحكم.';
  @override
  String get changeBusinessConfirm => 'احذف وغيّر المنشأة';
  @override
  String get changeBusinessPasswordHint => 'اكتب كلمة المرور مرة أخرى للتأكيد.';
  @override
  String get changeBusinessNotPermitted =>
      'تغيير المنشأة لمن يستطيع إدارة الأجهزة فقط.';
  @override
  String get changeBusinessNotAvailable =>
      'هذا التطبيق لا يستطيع تغيير المنشأة.';
  @override
  String get changeBusinessShiftOpen => 'أغلق الوردية المفتوحة أولًا.';
  @override
  String get changeBusinessUnsynced =>
      'بعض المبيعات لم تصل إلى XOrder بعد. اتصل بالإنترنت وانتظر حتى تُرسل '
      'أولًا.';
  @override
  String get changeBusinessWrongPassword => 'كلمة المرور غير صحيحة.';
  @override
  String get changeBusinessCannotCheck =>
      'لا يمكن التحقق من كلمة المرور دون اتصال. اتصل وحاول مرة أخرى.';
  @override
  String get changeBusinessThrottled =>
      'محاولات تسجيل دخول كثيرة من هذه الشبكة. انتظر دقيقة وحاول مرة أخرى.';
  @override
  String get openTheDrawer => 'افتح الدرج';
  @override
  String get signInHelp =>
      'اسمك ورقمك السري. ستُفتح الوردية باسمك.';
  @override
  String get signInOnlyHelp => 'اسمك ورقمك السري.';
  @override
  String signedInAs(String name) => 'مسجّل الدخول: $name';
  @override
  String get signOut => 'تسجيل الخروج';
  @override
  String get startShiftToSell => 'ابدأ وردية لتبدأ البيع.';
  @override
  String countTheDrawerHelp(String name) =>
      '$name · اعدّ ما في الدرج قبل أن تبدأ.';
  @override
  String notPermittedToOpenShift(String name) =>
      '$name غير مصرّح له ببدء وردية.';
  @override
  String get enterOpeningFloat =>
      'أدخل رصيد بداية الوردية، أو 0.00 إذا كان الدرج فارغاً.';
  @override
  String get openShift => 'فتح الوردية';
  @override
  String get openingFloat => 'رصيد البداية';
  @override
  String get emptyDrawer => 'فارغ';
  @override
  String get openingFloatHelp => 'عُدّ النقدية في الدرج واكتب المبلغ.';
  @override
  String closeShiftTitle(String reference) => 'تقفيل $reference';
  @override
  String closeShiftHelp(String openedBy) =>
      'فتحها $openedBy. اعدّ الدرج ثم أكّد.';
  @override
  String closeShiftOpenTickets(int count, String total) =>
      '${switch (count) {
        1 => 'يوجد طلب مفتوح بقيمة $total',
        2 => 'يوجد طلبان مفتوحان بإجمالي $total',
        <= 10 => 'توجد $count طلبات مفتوحة بإجمالي $total',
        _ => 'يوجد $count طلبًا مفتوحًا بإجمالي $total',
      }}. '
      'غير محسوب في هذا العدّ.';
  @override
  String get closeShiftHeldTicket => 'معلّقة';
  @override
  String closeShiftApproval(String reference) => 'تقفيل $reference وعدّ الدرج';
  @override
  String get countTheDrawer => 'اعدّ الدرج وأدخل الإجمالي.';
  @override
  String get signInBeforeClosing => 'سجّل دخولك قبل تقفيل الوردية.';
  @override
  String closeShiftNotYours(String openedBy) =>
      'تقفيل درج فتحه $openedBy';
  @override
  String get countedInDrawer => 'المعدود في الدرج';
  @override
  String get closeShiftNoteLabel => 'ملاحظة (اختياري)';
  @override
  String get closeShiftNoteHint => 'أي شيء يجدر معرفته عن هذا العدّ';
  @override
  String expectedInDrawerHelp(String expected, String float, String taken) =>
      'المتوقع $expected: $float بداية الوردية، و$taken محصّلة نقدًا.';
  @override
  String get varianceBalances => 'مطابق';
  @override
  String get varianceOver => 'زيادة';
  @override
  String get varianceShort => 'عجز';
  @override
  String shiftClosedTitle(String reference) => 'أُقفلت $reference';
  @override
  String get drawerBalances => 'الدرج مطابق.';
  @override
  String closedWithVariance(String variance) =>
      'أُقفلت الوردية بفرق $variance.';
  @override
  String get zSales => 'عدد الفواتير';
  @override
  String get zGrossTaken => 'إجمالي المحصَّل';
  @override
  String zTenderRow(String label, int count) => '  $label × $count';
  @override
  String get zOpeningFloat => 'رصيد البداية';
  @override
  String get zExpectedInDrawer => 'المتوقع في الدرج';
  @override
  String get zCounted => 'المعدود';

  @override
  String get licence => 'الترخيص';
  @override
  String get renewThisTerminal => 'تجديد ترخيص هذا الجهاز';
  @override
  String get licenceKeyHint => 'XORD-0000-0000-0000';
  @override
  String get activateKey => 'تفعيل بالمفتاح';
  @override
  String get checkForRenewal => 'التحقق من التجديد';
  @override
  String get cannotCheckForRenewal =>
      'لا يستطيع هذا الإصدار البحث عن تجديد عبر الإنترنت.';
  @override
  String get renewalOnlineHelp =>
      'التجديد يصل وحده. يتحقق هذا الجهاز عند تشغيله وقبل كل وردية. استخدم '
      'الأزرار أعلاه للتحقق الآن.';
  @override
  String get renewalOfflineHelp =>
      'لا يستطيع هذا الجهاز الوصول إلى XOrder، فلا يمكنه التجديد. صِله '
      'بالإنترنت ثم أعد التحقق.';
  @override
  String get licenceUpdated => 'تم تحديث الترخيص.';
  @override
  String get capabilityOpenShift => 'فتح وردية جديدة';
  @override
  String get capabilitySell => 'البيع في وردية مفتوحة';
  @override
  String get capabilityCashUp => 'التقفيل وتقارير X/Z';
  @override
  String get capabilityReprint => 'إعادة طباعة فاتورة';
  @override
  String get capabilityExport => 'تصدير البيانات';
  @override
  String get capabilityConfigure => 'تغيير الإعدادات';
  @override
  String daysRemaining(int days) => 'باقٍ $days يوم';
  @override
  String daysPastExpiry(int days) => 'مضى $days يوم على الانتهاء';
  @override
  String get licensedHeadline => 'مرخَّص';
  @override
  String get renewalDueHeadline => 'التجديد مستحق';
  @override
  String get expiredInGraceHeadline => 'انتهى، ويعمل مؤقتًا';
  @override
  String get expiredHeadline => 'منتهٍ';
  @override
  String get notLicensedHeadline => 'غير مرخَّص';
  @override
  String get licenceProblemHeadline => 'مشكلة في الترخيص';
  @override
  String get suspendedHeadline => 'موقوف';
  @override
  String get unconfirmedHeadline => 'غير مؤكَّد';

  @override
  String licenceExpiresInDays(int days) =>
      'ينتهي الترخيص خلال ${_arCount(days, 'يوم واحد', 'يومين', 'أيام', 'يومًا')}.';
  @override
  String licenceGraceRemaining(int days) =>
      'انتهى الترخيص. يمكنك البيع '
      '${_arCount(days, 'يومًا واحدًا', 'يومين', 'أيام', 'يومًا')}. '
      'جدّده الآن.';
  @override
  String get licenceExpiredNewShiftBlocked =>
      'انتهى الترخيص. يمكنك إنهاء الوردية المفتوحة وتقفيلها. جدّد الترخيص '
      'لبدء وردية جديدة.';
  @override
  String licenceTenantMismatch(String licenceTenant, String terminalTenant) =>
      'هذا الترخيص يخص $licenceTenant، وهذا الجهاز مُعدّ لـ «$terminalTenant».';
  @override
  String licenceModeNotCovered(String mode) =>
      'هذا الترخيص لا يغطي أجهزة «$mode».';
  @override
  String licenceForOtherApp(String app) =>
      'هذا الترخيص خاص بتطبيق $app. ثبّت ذلك التطبيق هنا، أو اطلب ترخيصًا '
      'لهذا التطبيق.';
  @override
  String get licenceCoversBothModes =>
      'هذا الترخيص يغطي الوضعين السحابي وغير المتصل معًا. اطلب من XOrder '
      'ترخيصًا جديدًا لأحدهما فقط.';
  @override
  String get wrongAppTitle => 'هذا الكمبيوتر يستخدم تطبيق XOrder POS الآخر';
  @override
  String wrongAppBody(String installedApp, String thisApp) =>
      'هذا الكمبيوتر مُعدّ على $installedApp. افتح ذلك التطبيق لمتابعة البيع. '
      'لاستخدام $thisApp بدلًا منه، أزل $installedApp واحذف إعداداته أولًا.';
  @override
  String databaseSetUpByOtherApp(String app) =>
      'قاعدة البيانات هذه تخص $app. استخدم ذلك التطبيق، أو أنشئ قاعدة بيانات '
      'جديدة لهذا التطبيق.';
  @override
  String get licenceOtherTerminal => 'هذا الترخيص مسجَّل لجهاز آخر.';
  @override
  String licenceNotYetValid(String date) =>
      'يبدأ هذا الترخيص في $date. راجع التاريخ والوقت على هذا الجهاز.';
  @override
  String licenceSuspended(String? reason) =>
      'هذا الترخيص موقوف${reason == null || reason.isEmpty ? '' : ': $reason'}. '
      'يمكنك إنهاء الوردية المفتوحة وتقفيلها، لكن لا يمكن بدء وردية جديدة. تواصل مع المورّد.';
  @override
  String licenceUnconfirmed(String date) =>
      'آخر تحقق من الترخيص كان في $date. يمكنك إنهاء الوردية المفتوحة '
      'وتقفيلها. اتصل بالإنترنت لبدء وردية جديدة.';
  @override
  String get licenceNotIssued =>
      'لا يوجد ترخيص لهذه المنشأة في XOrder. يمكنك إنهاء الوردية المفتوحة '
      'وتقفيلها، لكن لا يمكن بدء وردية جديدة. تواصل مع المورّد.';
  @override
  String licenceNotStarted(String date) =>
      'يبدأ هذا الترخيص في $date. يمكن بدء وردية جديدة من حينها.';
  @override
  String get licenceFileDamaged => 'ملف الترخيص هذا تالف.';
  @override
  String get noLicenceInstalled => 'لا يوجد ترخيص مثبَّت.';
  @override
  String get licenceUnverifiable =>
      'تعذّر التحقق من ملف الترخيص. اطلب ملفًا جديدًا من المورّد.';
  @override
  String licenceSignedWithOtherKey(String signedWith, String holds) =>
      'هذا الترخيص صادر لإصدار آخر من XOrder POS. اطلب من المورّد إصدار '
      'التطبيق المناسب، أو ترخيصًا صادرًا لهذا الإصدار. (مفتاح الترخيص '
      '«$signedWith»، ومفتاح التطبيق «$holds»)';
  @override
  String get noLicenceServer =>
      'لا يستطيع هذا الإصدار فحص المفتاح عبر الإنترنت. اطلب ملف ‎.xlic من '
      'المورّد، ثم استخدم «تفعيل من ملف».';
  @override
  String get notALicenceFile =>
      'هذا ليس ملف ترخيص. اختر ملف ‎.xlic الذي أرسله المورّد.';
  @override
  String get licenceKeyNotRecognised => 'مفتاح الترخيص هذا غير معروف.';
  @override
  String licenceKeyNotRecognisedBy(String address) =>
      'لا يعرف $address مفتاح الترخيص هذا. راجع المفتاح، وتأكد أن هذا هو '
      'العنوان الذي أصدره.';
  @override
  String licenceServerUnreachable(String address) =>
      'تعذّر الوصول إلى $address، فلم يُفحص المفتاح. راجع الاتصال، أو فعّل من '
      'ملف ‎.xlic، فهو لا يحتاج إلى الإنترنت.';
  @override
  String licenceServerRefused(String address, int status) =>
      'في $address مشكلة (خطأ $status). لم يُرفض مفتاحك. حاول مرة أخرى بعد '
      'قليل، أو فعّل من ملف ‎.xlic.';
  @override
  String get tooManyLicenceAttempts =>
      'محاولات كثيرة. انتظر دقيقة ثم حاول مرة أخرى. لم يُرفض المفتاح.';
  @override
  String get licenceRevokedByPlatform =>
      'تم سحب هذا الترخيص. تواصل مع المورّد.';
  @override
  String licenceSeatsFull(int? seats) => seats == null
      ? 'مفتاحك صحيح، لكن كل أجهزة هذا الترخيص مستخدمة. اطلب من المورّد تحرير جهاز قديم أو إضافة جهاز آخر.'
      : 'مفتاحك صحيح، لكن هذا الترخيص يغطي ${_arCount(seats, 'جهازًا واحدًا', 'جهازين', 'أجهزة', 'جهازًا')} ولا يوجد مكان لجهاز آخر. اطلب من المورّد تحرير جهاز قديم أو إضافة جهاز آخر.';

  @override
  String get productWordmark => 'XORDER POS';
  @override
  String get terminalSetup => 'إعداد الجهاز';
  @override
  String get terminalNotSetUp => 'لم يتم إعداد هذا الجهاز بعد.';
  @override
  String get switchToLight => 'التبديل إلى الوضع الفاتح';
  @override
  String get switchToDark => 'التبديل إلى الوضع الداكن';
  @override
  String stepOf(int step, int total) => 'خطوة $step من $total';
  @override
  String get openTheTill => 'افتح الكاشير';

  @override
  @override
  String get stepSetupType => 'نوع التشغيل';


  @override
  String get stepLanguage => 'اللغة';
  @override
  String get stepLanguageBlurb => 'اختر لغة هذا الجهاز.';
  @override
  String get stepConnection => 'الاتصال';
  @override
  String get stepConnectionBlurb => 'إلى أين يرسل هذا الجهاز مبيعاته؟';
  @override
  String get stepMainDevice => 'الجهاز الرئيسي';
  @override
  String get stepMainDeviceBlurb =>
      'يبيع هذا الجهاز اللوحي من خلال الجهاز الرئيسي للمنشأة.';
  @override
  String get stepChildAccountBlurb =>
      'اسم المستخدم والرقم السري لمدير، من الجهاز الرئيسي.';
  @override
  String get mainDeviceHelp =>
      'الترخيص والموظفون والمنيو تأتي من الجهاز الرئيسي. أدخل عنوانه وكلمة '
      'مرور قاعدة بيانات الجهاز المستخدمة عند إعداده.';
  @override
  String get mainDeviceAddress => 'عنوان الجهاز الرئيسي';
  @override
  String get mainDeviceAddressHelp =>
      'تجده في الإعدادات على الجهاز الرئيسي. احجز هذا العنوان على الراوتر حتى '
      'لا يتغيّر.';
  @override
  String get mainDeviceIsThisTablet =>
      'هذا عنوان الجهاز اللوحي نفسه. أدخل عنوان الجهاز الرئيسي، مثل '
      '192.168.1.20.';
  @override
  String get connectToMainDevice => 'الاتصال بالجهاز الرئيسي';
  @override
  String mainDeviceLinked(String tenant) =>
      'متصل بالجهاز الرئيسي لـ $tenant. يستخدم هذا الجهاز اللوحي ترخيصه.';
  @override
  String get mainDeviceHasNoLicence =>
      'لم يشارك الجهاز الرئيسي ترخيصه بعد. افتح XOrder POS عليه، وانتظر حتى '
      'تظهر شاشة البدء، ثم اتصل مرة أخرى.';
  @override
  String allTerminalsTaken(int max) =>
      'يغطي الترخيص ${_arCount(max, 'جهازًا واحدًا', 'جهازين', 'أجهزة', 'جهازًا')}، ولا يوجد مكان لجهاز آخر. أوقف جهازًا من الجهاز الرئيسي، أو اطلب ترخيصًا أكبر.';
  @override
  String get stepAccount => 'تسجيل الدخول';
  @override
  String get stepFirstAdministrator => 'أول مدير';
  @override
  String get stepFirstAdministratorBlurb =>
      'أنشئ الحساب الذي سيفتح هذا الجهاز.';
  @override
  String get stepAccountBlurb => 'منشأتك، ومن يقوم بإعداد هذا الجهاز.';
  @override
  String get stepLicence => 'الترخيص';
  @override
  String get stepLicenceBlurb => 'فعّل هذا الجهاز.';
  @override
  String get stepBranch => 'الفرع';
  @override
  String get stepBranchBlurb => 'في أي فرع هذا الجهاز؟';
  @override
  String get stepTerminal => 'الجهاز';
  @override
  String get stepTerminalBlurb => 'سمِّ هذا الجهاز لتجده في التقارير.';
  @override
  String get stepHardware => 'الأجهزة';
  @override
  String get stepHardwareBlurb => 'الطابعة ودرج النقدية وقارئ الباركود.';
  @override
  String get stepMoney => 'النقود';
  @override
  String get stepMoneyBlurb => 'أكّد العملة والضريبة ورسوم الخدمة.';
  @override
  String get stepCatalogue => 'المنيو';
  @override
  String get stepCatalogueBlurb => 'حمّل المنيو للعمل بدون إنترنت.';
  @override
  String get stepReady => 'جاهز';
  @override
  String get stepReadyBlurb => 'راجع كل شيء، ثم افتح الكاشير.';
  @override
  String get stepConnecting => 'جارٍ التجهيز';
  @override
  String get stepConnectingBlurb =>
      'نجلب إعداداتك من XOrder. لا يلزمك فعل شيء.';
  @override
  String get settingUpThisTill => 'جارٍ إعداد هذا الجهاز…';
  @override
  String get tillIsReady => 'تم إعداد هذا الجهاز.';
  @override
  String get connectingPaneHelp =>
      'المنيو ومخطط الصالة والضرائب والموظفون تأتي من حسابك على XOrder. لا '
      'تحتاج إلى كتابة شيء هنا.';
  @override
  String printerDetected(String printer) => 'تم العثور على طابعة: $printer.';
  @override
  String get tryAgain => 'حاول مرة أخرى';
  @override
  String get dbUnavailableTitle => 'لا يستطيع هذا الجهاز فتح قاعدة بياناته';
  @override
  String dbUnavailableMissing(String database) =>
      'قاعدة البيانات «$database» غير موجودة على هذا الكمبيوتر. ربما حُذفت. '
      'يستطيع الفني استعادة نسخة احتياطية أو إعداد هذا الجهاز من جديد.';
  @override
  String get dbUnavailableUnreachable =>
      'لا يستطيع هذا الجهاز الوصول إلى قاعدة بياناته. تأكد أن الكمبيوتر الذي '
      'يحملها يعمل وعلى الشبكة نفسها، ثم حاول مرة أخرى.';
  @override
  String get dbUnavailableSignIn =>
      'رفضت قاعدة البيانات دخول هذا الجهاز. اطلب من الفني مراجعة حساب قاعدة '
      'البيانات الخاص به.';
  @override
  String get dbUnavailableGeneric =>
      'حدث خطأ أثناء فتح الجهاز. حاول مرة أخرى. إذا تكرر ذلك فاتصل بالفني.';
  @override
  String get dbUnavailableDetails => 'تفاصيل للدعم الفني';
  @override
  String get schemaTillBehindTitle => 'حدِّث هذا الجهاز';
  @override
  String get schemaTillBehindBody =>
      'قاعدة البيانات على إصدار أحدث من XOrder POS. ثبّت الإصدار نفسه هنا قبل '
      'البيع. الأجهزة الأخرى ما زالت تعمل.';
  @override
  String get schemaDatabaseBehindTitle => 'حدِّث قاعدة البيانات أولاً';
  @override
  String get schemaDatabaseBehindBody =>
      'هذا الجهاز أحدث من قاعدة بياناته، ولا يمكنه البيع بعد. شغّل الإصدار '
      'نفسه من برنامج التثبيت على الكمبيوتر الذي يحمل قاعدة البيانات، ثم اضغط '
      '«تحقّق مرة أخرى». فتح وضع المسؤول هنا يحاول تحديثها أيضًا.';
  @override
  String get schemaCheckAgain => 'تحقّق مرة أخرى';
  @override
  String schemaVersions(int database, int till) =>
      'قاعدة البيانات $database · هذا الجهاز $till';
  @override
  String get noInstalledDatabase => 'لم يُعثر على قاعدة بيانات مثبّتة';
  @override
  String get noInstalledDatabaseHelp =>
      'لم نجد قاعدة بيانات XOrder على هذا الكمبيوتر. أدخل عنوان PostgreSQL، '
      'وحساب الجهاز، وحساب مدير يستطيع إنشاء قاعدة البيانات.';
  @override
  String get useThisDatabase => 'استخدم قاعدة البيانات هذه';

  @override
  String get englishBlurb => 'تخطيط من اليسار إلى اليمين.';
  @override
  String get arabicBlurb =>
      'تخطيط من اليمين إلى اليسار، ويقبل الأرقام العربية.';
  @override
  String get languagePaneHelp => 'يغيّر هذا لغة الجهاز فقط، ولا يغيّر المنيو.';

  @override
  String get modeCloud => 'سحابي';
  @override
  String get modeOffline => 'بدون إنترنت';
  @override
  String get modeNotLicensed => 'غير مشمول بهذا الترخيص.';
  @override
  String get syncAutomatic => 'تلقائي';
  @override
  String get syncAutomaticBlurb => 'أرسل المبيعات فور توفر الاتصال.';
  @override
  String get syncManual => 'يدوي';
  @override
  String get syncManualBlurb => 'أرسل المبيعات عندما يختار الموظفون.';
  @override
  String get platformAddress => 'عنوان XOrder';
  @override
  String get platformCaps => 'خادم XOrder';
  @override
  String get platformAddressHelp =>
      'المكان الذي يرسل إليه هذا الجهاز مبيعاته. يمكنك البيع بدون إنترنت، '
      'فالمبيعات تُحفظ هنا أولًا.';
  @override
  String get theDatabase => 'قاعدة البيانات';
  @override
  String get databaseHost => 'عنوان قاعدة البيانات';
  @override
  String get databaseHostHelp =>
      'الكمبيوتر الذي يحمل قاعدة بيانات كل الأجهزة على هذه الشبكة.';
  @override
  String get databaseName => 'اسم قاعدة البيانات';
  @override
  String get databasePort => 'المنفذ';
  @override
  String get databaseUser => 'مستخدم قاعدة البيانات';
  @override
  String get databaseUserHelp => 'استخدم حساب الجهاز المحدود، وليس حساب مدير.';
  @override
  String get databasePassword => 'كلمة مرور قاعدة البيانات';
  @override
  String get databasePasswordHelp =>
      'تُحفظ على هذا الكمبيوتر فقط. ستحتاج إليها مرة أخرى إذا أعدت تثبيت '
      'الجهاز.';
  @override
  String get keystoreUnavailable => 'لا يستطيع هذا الكمبيوتر حفظ كلمة المرور';
  @override
  String get keystoreUnavailableHelp =>
      'لم يستطع هذا الكمبيوتر حفظ كلمة المرور. يمكنك إكمال الإعداد، لكنها '
      'ستضيع عند إعادة التشغيل وسيُفتح الإعداد من جديد. على macOS افتح قفل '
      'سلسلة المفاتيح. على Windows سجّل الدخول بحساب Windows الخاص بهذا '
      'الجهاز. إذا تكرر ذلك فاتصل بالفني.';
  @override
  String get noDatabaseYet => 'لا توجد قاعدة بيانات على هذا الجهاز بعد';
  @override
  String get adminDatabaseUser => 'دور المدير';
  @override
  String get walkInCustomer => 'عميل عابر';
  @override
  String get selectCustomer => 'اختيار عميل';
  @override
  String get searchNameOrPhone => 'الاسم، أو أي جزء من الرقم';
  @override
  String get addCustomer => 'إضافة عميل';
  @override
  String get customerName => 'الاسم';
  @override
  String get customerPhone => 'رقم الهاتف';
  @override
  String get customerAddress => 'العنوان (للتوصيل)';
  @override
  String get noCustomerFound => 'لم يتم العثور على عميل.';
  @override
  String get removeCustomer => 'إزالة';
  @override
  String get customerNeedsNameAndPhone => 'اكتب الاسم ورقم الهاتف.';
  @override
  String customerPhoneTaken(String name) =>
      'هذا الرقم مسجَّل بالفعل باسم $name.';
  @override
  String useExistingCustomer(String name) => 'اختيار $name';
  @override
  String get backOfficeIsOnTheCloud => 'الإدارة من لوحة التحكم';
  @override
  String get backOfficeIsOnTheCloudHelp =>
      'عدّل المنيو والموظفين والطاولات والضريبة من لوحة تحكم XOrder. البيع '
      'والورديات والدرج من هذا الجهاز.';
  @override
  String get dashboardAddress => 'عنوان لوحة التحكم';
  @override
  String get copyAddress => 'انسخ العنوان';
  @override
  String get addressCopied => 'نُسخ العنوان.';
  @override
  String get adminDatabaseUserHelp =>
      'حساب مدير PostgreSQL الذي يُنشئ قاعدة البيانات، وليس حساب الجهاز. '
      'برنامج تثبيت XOrder يُنشئ «pos_admin». غير ذلك يكون غالبًا «postgres»، '
      'أو اسم حسابك على أجهزة Mac.';
  @override
  String adminPasswordFor(String user) => 'كلمة مرور $user';
  @override
  String get adminPasswordHelp =>
      'حساب PostgreSQL المسموح له بإنشاء قواعد البيانات — وليس حساب '
      'الكاشير. يُستخدم مرة واحدة هنا، ولا يُكتب على هذا الجهاز.';
  @override
  String get adminPasswordKeptHelp =>
      'تُستخدم لإنشاء قاعدة البيانات، ثم تُحفظ على هذا الكمبيوتر حتى لا '
      'يطلبها وضع المسؤول.';
  @override
  String get ownerDbAccessTitle => 'الوصول إلى قاعدة البيانات';
  @override
  String get ownerDbAccessHelp =>
      'كلمة مرور مدير PostgreSQL. تُستخدم مرة واحدة ولا تُحفظ. اسأل من ثبّت '
      'PostgreSQL هنا. وإذا لم تكن له كلمة مرور فاتركها فارغة.';
  @override
  String adminAccountIs(String user) => 'الحساب: $user';
  @override
  String get ownerAccountTitle => 'إنشاء حساب المالك';
  @override
  String get ownerAccountHelp =>
      'يسجّل المالك الدخول على الجهاز باسم المستخدم والرقم السري هذين.';
  @override
  String get ownerNameLabel => 'اسم المالك';
  @override
  String get usernameLabel => 'اسم المستخدم';
  @override
  String get signInPinLabel => 'الرقم السري لتسجيل الدخول';
  @override
  String get confirmPinLabel => 'تأكيد الرقم السري';
  @override
  String pinExactHelp(int length) =>
      '$length أرقام بالضبط. لا يمكنك رؤيته لاحقًا، بل تغييره فقط.';
  @override
  String get pinsDoNotMatch => 'الرقمان السريان غير متطابقين.';
  @override
  String get showSecret => 'إظهار';
  @override
  String get hideSecret => 'إخفاء';
  @override
  String get createDatabaseAndContinue => 'أنشئ قاعدة البيانات وتابع';
  @override
  String get databaseCreated => 'تم إنشاء قاعدة البيانات.';

  @override
  String get installLicenceFirst =>
      'ثبّت الترخيص أولًا. فهو يحدد المنشأة صاحبة قاعدة البيانات.';
  @override
  String get firstPersonIncomplete =>
      'أدخل اسم المالك واسم المستخدم ورقمًا سريًا من 4 أرقام. بدونها لن '
      'يستطيع أحد تسجيل الدخول.';
  @override
  String pinIsExactlyDigits(int length) =>
      'الرقم السري يجب أن يكون $length أرقام.';
  @override
  String exactlyDigits(int length) => '$length أرقام بالضبط.';
  @override
  String databaseNameInvalid(String name) =>
      '«$name» لا يصلح اسمًا لقاعدة بيانات. ابدأ بحرف، واستخدم الحروف الإنجليزية والأرقام والشرطة السفلية فقط. جرّب «${name.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_')}».';
  @override
  String permissionDenied(String user, String database) =>
      'كلمة المرور صحيحة، لكن «$user» لا يستطيع إنشاء جداول في «$database». '
      'اطلب من مالك قاعدة البيانات السماح بذلك، أو اترك الإعداد ينشئ قاعدة '
      'جديدة.';
  @override
  String createdDatabase(String database) => 'أُنشئت $database.';
  @override
  String databaseAlreadyThere(String database) => '$database كانت موجودة.';
  @override
  String get schemaAlreadyCurrent => 'البنية كانت محدّثة بالفعل.';
  @override
  String migrationsApplied(int count) => 'طُبّقت $count ترحيلة.';
  @override
  String schemaUpgradeFailed(String error) =>
      'قاعدة البيانات أقدم من هذا الإصدار من XOrder POS وتعذّر تحديثها. قد لا '
      'تعمل بعض الشاشات. خذ نسخة احتياطية واتصل بالدعم. رسالة قاعدة البيانات: '
      '$error';
  @override
  String businessSeeded(String business) =>
      '$business وفرعها الأول على هذا الكمبيوتر.';
  @override
  String get rolesAlreadyThere => 'الأدوار كانت موجودة.';
  @override
  String rolesCreated(int count) => 'أُنشئ $count دور من أدوار النظام.';
  @override
  String ownerCreated(String name) => 'أُنشئ $name كمالك.';
  @override
  String ownerAlreadyHere(String username) =>
      '$username موجود بالفعل. لم يتغير الرقم السري.';
  @override
  String ownerAlreadyExists(String name, String username) =>
      '$name هو المالك بالفعل، وللمنشأة مالك واحد فقط. للمتابعة باسم $name، '
      'اكتب اسم المستخدم $username وأنشئ قاعدة البيانات مرة أخرى. يبقى الرقم '
      'السري كما هو. إذا تغيّر المالك فعطّل $name أولًا من الإدارة على جهاز '
      'يعمل.';
  @override
  String grantsApplied(String tillRole, String adminRole) =>
      'تم ضبط صلاحيات $tillRole و$adminRole.';
  @override
  String bootstrapAuthFailed(String user) =>
      'رفض PostgreSQL المستخدم «$user» أو كلمة مروره. أدخل هنا حساب المدير، '
      'وليس حساب الجهاز.';
  @override
  String bootstrapAdminRoleMissing(String role) =>
      'لا يوجد في PostgreSQL حساب باسم «$role». أدخل حسابًا موجودًا. يكون '
      'غالبًا «postgres»، أو اسم حسابك على أجهزة Mac.';
  @override
  String tillRoleCreated(String role) => 'أُنشئ حساب «$role» لهذا الجهاز.';
  @override
  String tillRoleRefused(String role, String admin) =>
      'يحتاج الجهاز إلى الحساب «$role»، ولا يستطيع «$admin» إنشاءه. استخدم حساب مدير يستطيع ذلك، وهو غالبًا «postgres»، أو أنشئه بنفسك:\n CREATE ROLE "$role" LOGIN PASSWORD \'كلمة المرور المكتوبة أعلاه\';';
  @override
  String catalogueAuthFailed(String user) =>
      'رفض PostgreSQL المستخدم «$user» أو كلمة مروره. هذا حساب الجهاز، وليس '
      'حساب المدير. راجع كلمة مرور قاعدة البيانات أعلاه وأنشئ قاعدة البيانات '
      'مرة أخرى.';
  @override
  String bootstrapUnreachable(String host, int port) =>
      'لا يوجد رد من $host:$port. تأكد أن PostgreSQL يعمل على هذا الكمبيوتر.';
  @override
  String bootstrapRefused(Object raw) =>
      'تم الاتصال، لكن قاعدة البيانات رفضت. $raw';
  @override
  String bootstrapDatabaseMissing(String database, String user) =>
      'لا توجد قاعدة بيانات باسم «$database»، ولا يستطيع «$user» إنشاءها. '
      'امنح هذا الحساب صلاحية CREATEDB، أو اختر قاعدة بيانات موجودة.';
  @override
  String setupIncomplete(String missing) =>
      'ينقص الإعداد $missing. ارجع إلى خطوة «الجهاز» وسجّل هذا الجهاز، ثم '
      'حاول مرة أخرى.';
  @override
  String get missingTerminalName => 'اسم الجهاز';
  @override
  String get missingBusinessIdentity => 'هوية المنشأة';
  @override
  String get missingBranch => 'الفرع';
  @override
  String get missingBranchPrefix => 'بادئة أرقام فواتير الفرع';
  @override
  String get missingTerminalId => 'رقم الجهاز';
  @override
  String couldNotSaveSetup(Object error) =>
      'تعذّر حفظ إعداد هذا الجهاز: $error';
  @override
  String get platformAddressRequired =>
      'أدخل عنوان XOrder أولًا، أو اختر «بدون إنترنت» لتبقى المبيعات داخل '
      'المبنى فقط.';
  @override
  String get databasePasswordRequired =>
      'أدخل كلمة مرور قاعدة البيانات أولًا. إذا لم تكن لـ PostgreSQL كلمة '
      'مرور على هذا الكمبيوتر فاكتب أي شيء.';
  @override
  String couldNotReach(String address) =>
      'تعذّر الوصول إلى $address. راجع العنوان، وتأكد أن الخادم يعمل وعلى هذه '
      'الشبكة.';
  @override
  String get noPlatformAddressInForce =>
      'لا يوجد عنوان XOrder. ارجع إلى خطوة الاتصال وأدخله.';
  @override
  String get terminalNotRegisteredYet =>
      'لم يُسجَّل هذا الجهاز بعد، فلا يمكنه تنزيل المنيو.';
  @override
  String get setupResumed =>
      'استُكمل الإعداد من حيث توقف. هذا الجهاز مرتبط بالفعل، فلم نحتج إلى كود.';

  @override
  String get refusalPairingCodeInvalid =>
      'كود الإعداد هذا خطأ. راجعه مع من أضاف هذا الجهاز في لوحة التحكم.';
  @override
  String get refusalPairingCodeSpent =>
      'كود الإعداد هذا مستخدم بالفعل. أصدر واحداً جديداً من لوحة التحكم.';
  @override
  String get refusalPairingCodeExpired =>
      'انتهت صلاحية كود الإعداد هذا. أصدر واحداً جديداً من لوحة التحكم.';
  @override
  String get refusalCredentialsRejected =>
      'اسم المستخدم أو كلمة المرور خطأ. راجعهما مع مدير، أو استخدم كود إعداد.';
  @override
  String get refusalNoBranches =>
      'لا توجد فروع لهذه المنشأة بعد. أضف فرعاً من لوحة التحكم أولاً.';
  @override
  String get refusalBranchUnknown =>
      'هذا الفرع لم يعد على هذا الخادم. اختر فرعاً آخر.';
  @override
  String refusalTenantUnknown(String tenant) =>
      'لا توجد منشأة باسم «$tenant» على هذا الخادم. راجع الاسم المختصر في '
      'الخطوة السابقة.';
  @override
  String refusalWrongPlatform(String platform) =>
      '$platform ليس خادم XOrder. راجع عنوان XOrder في خطوة الاتصال.';
  @override
  String refusalPlatformUnreachable(String platform) =>
      'تعذّر الوصول إلى $platform. راجع عنوان XOrder في خطوة الاتصال ثم حاول '
      'مرة أخرى.';
  @override
  String get refusalClaimUnreadable =>
      'لم يستطع هذا الجهاز قراءة رد XOrder. حدّث التطبيق، أو استخدم كودًا من '
      'لوحة التحكم.';
  @override
  String get refusalNoPlatformConfigured =>
      'لا يوجد عنوان XOrder على هذا الجهاز بعد. ارجع إلى خطوة الاتصال وأدخله.';
  @override
  String get refusalNoDatabaseReachable =>
      'لا يستطيع هذا الجهاز الوصول إلى قاعدة بيانات الفرع بعد. ارجع إلى خطوة '
      'الاتصال واختبرها.';
  @override
  String get refusalAdoptUnsupported =>
      'لا توجد على هذا الخادم أجهزة أُنشئت مسبقًا. سمِّ هذا الجهاز وسجّله.';
  @override
  String get refusalValidationFailed =>
      'أدخل اسم المستخدم وكلمة المرور لشخص يستطيع إضافة جهاز.';
  @override
  String get refusalTerminalSeatLimit =>
      'لا يوجد في باقتك مكان لجهاز آخر. احذف من لوحة التحكم جهازًا لم تعد '
      'تستخدمه، أو رقِّ الباقة، ثم حاول مرة أخرى.';
  @override
  String get claimOverTerminalCount =>
      'تم تسجيل هذا الجهاز، لكن عدد الأجهزة أصبح أكبر من المسموح في الباقة. '
      'اطلب من المالك حذف جهاز أو ترقية الباقة.';
  @override
  String get catalogueArrivesAtFirstSync =>
      'لم يصل المنيو بعد. سيصل مع أول مزامنة.';
  @override
  String menuDownloadRefused(String address, String answer) =>
      'تعذّر تنزيل المنيو. ردّ $address: $answer. راجع عنوان XOrder وحاول مرة '
      'أخرى.';
  @override
  String get menuDownloadSilence => 'صمت';
  @override
  String menuDownloadHttp(int? status) => 'HTTP $status';
  @override
  String menuShapeNotUnderstood(String address) =>
      'لم يستطع هذا الجهاز قراءة المنيو من $address. حدّث التطبيق وحاول مرة '
      'أخرى.';
  @override
  String get testConnection => 'اختبار الاتصال';
  @override
  String get singleMachineHelp =>
      'هذا الترخيص لجهاز واحد، فتبقى قاعدة البيانات على هذا الكمبيوتر. هي '
      'النسخة الوحيدة، فخذ نسخًا احتياطية.';
  @override
  String sharedDatabaseHelp(int terminals) =>
      'هذا الترخيص يغطي ${_arCount(terminals, 'جهازًا واحدًا', 'جهازين', 'أجهزة', 'جهازًا')}. كمبيوتر واحد يحمل قاعدة البيانات والباقي يستخدمها عبر الشبكة. أدخل عنوانه، أو عنوان هذا الكمبيوتر إذا كانت القاعدة هنا.';
  @override
  String get sendingSales => 'إرسال المبيعات';
  @override
  String get sendingSalesHelp =>
      'الجهاز يبيع بدون إنترنت في الحالتين. هذا يحدد متى تُرسل المبيعات.';

  @override
  String unreachable(String address) =>
      'تعذّر الوصول إلى $address. راجع العنوان، وتأكد أن الخادم يعمل وعلى هذه '
      'الشبكة.';
  @override
  String dnsFailure() =>
      'لم نجد هذا الاسم على الشبكة. استخدم عنوان IP بدلًا منه.';
  @override
  String tcpFailure(int port) =>
      'لا يوجد رد على المنفذ $port. تأكد أن PostgreSQL يعمل، وأن '
      'listen_addresses يشمل هذه الشبكة، وأن جدار الحماية يسمح بالاتصال.';
  @override
  String authFailure(String user) =>
      'رفض PostgreSQL اسم المستخدم أو كلمة المرور. تأكد أن الحساب «$user» '
      'موجود وأن كلمة المرور صحيحة.';
  @override
  String tlsFailure() =>
      'فشل الاتصال الآمن بقاعدة البيانات، فلم يتصل هذا الجهاز. تأكد أن الخادم '
      'يعمل، ثم حاول مرة أخرى.';
  @override
  String get tlsUntrusted =>
      'لم يتصل هذا الجهاز بخادم قاعدة البيانات هذا من قبل. قارن البصمة أدناه '
      'بالبصمة على الجهاز الرئيسي قبل أن تثق به.';
  @override
  String get tlsCertificateChanged =>
      'تغيّرت بصمة خادم قاعدة البيانات. إذا أُعيد إعداد الجهاز الرئيسي فقارن '
      'البصمة الجديدة وأكّدها. وإن لم يحدث ذلك فتوقف واتصل بالفني. قد يكون '
      'هناك من يعترض الشبكة.';
  @override
  String tlsNameMismatch(String host) =>
      'يثق هذا الجهاز بهذا الخادم، لكن ليس على العنوان «$host». استخدم اسم '
      'كمبيوتر الجهاز الرئيسي أو عنوانه وقت الإعداد، أو أعد تشغيل إعداده.';
  @override
  String get tlsNotOffered =>
      'خادم قاعدة البيانات لا يوفّر اتصالًا آمنًا. أعد تشغيل الإعداد على '
      'الجهاز الرئيسي وفعّل «السماح لأجهزة الكاشير الأخرى على هذه الشبكة '
      'باستخدام قاعدة البيانات».';
  @override
  String get serverCertificateTitle => 'شهادة خادم قاعدة البيانات';
  @override
  String get serverCertificateCompare =>
      'قارن هذه البصمة بالبصمة على الجهاز الرئيسي في الإدارة › الأجهزة. لا '
      'تؤكّد إلا إذا تطابق كل حرف.';
  @override
  String get serverCertificateConfirm => 'متطابقتان. ثِق بهذا الخادم';
  @override
  String get serverCertificatePaired =>
      'تم الإقران. لا يقبل هذا الجهاز إلا الشهادة التي لها هذه البصمة.';
  @override
  String get certificateValidUntil => 'صالحة حتى';
  @override
  String get copyFingerprint => 'انسخ البصمة';
  @override
  String get fingerprintCopied => 'نُسخت البصمة';
  @override
  String get dbUnavailableSecureConnection =>
      'لم يستطع هذا الجهاز التأكد من أن هذا هو خادم قاعدة بياناتك، فلم يتصل. '
      'اتصل بالفني. لا تغيّر أي إعدادات للشبكة.';
  @override
  String get insecureLanWarning =>
      'اتصال هذا الجهاز بقاعدة البيانات غير مشفّر. تم إيقاف التشفير من '
      'الإدارة › الأجهزة.';
  @override
  String get lanEncryptionTitle => 'تشفير الشبكة';
  @override
  String get serverCertificateThisMachine =>
      'تستخدم الأجهزة الأخرى هذه البصمة للتأكد من أنها تتصل بهذا الكمبيوتر. '
      'اقرأها لمن يُعِدّ جهازًا.';
  @override
  String get serverCertificateNone =>
      'لا تستطيع الأجهزة الأخرى الاتصال بهذا الكمبيوتر. لم يُسمح بذلك عند '
      'إعداده.';
  @override
  String get lanEncryptedPinned =>
      'مشفّر. لا يثق هذا الجهاز إلا بشهادة خادم قاعدة البيانات التي لها هذه '
      'البصمة.';
  @override
  String get lanEncryptedVerified =>
      'مشفّر، ومُتحقَّق منه عبر جهات إصدار الشهادات الموثوقة على هذا '
      'الكمبيوتر.';
  @override
  String get lanEncryptionTurnOff => 'أوقف التشفير';
  @override
  String get lanEncryptionTurnOffTitle => 'إرسال بيانات قاعدة البيانات بلا تشفير؟';
  @override
  String get lanEncryptionTurnOffBody =>
      'سيتمكن أي شخص على هذه الشبكة من قراءة مبيعاتك وكلمة مرور قاعدة بيانات '
      'هذا الجهاز. لا تفعل ذلك إلا إذا كان الخادم لا يدعم التشفير. يعمل هذا '
      'على الشبكة المحلية فقط، ويجب أن يسمح به الخادم. يُسجَّل هذا الإجراء، '
      'وستعرض شاشة البدء تحذيرًا.';
  @override
  String get lanEncryptionTurnOn => 'أعد تشغيل التشفير';
  @override
  String get lanEncryptionTurnOnBody =>
      'هذه بصمة خادم قاعدة البيانات. قارنها بالبصمة على الجهاز الرئيسي. لا '
      'تؤكّد إلا إذا تطابق كل حرف.';
  @override
  String get lanEncryptionNotRecorded =>
      'لم يتغير شيء، لأنه تعذّر تسجيله في سجل النشاط.';
  @override
  String get lanEncryptionNotSaved =>
      'لم يتغير شيء، لأن هذا الجهاز لم يستطع الحفظ. تأكد من وجود مساحة على '
      'القرص ثم حاول مرة أخرى.';
  @override
  String get lanEncryptionNoCertificate =>
      'ما زال التشفير موقوفًا، لأن خادم قاعدة البيانات لم يرسل بصمة. تأكد أنه '
      'يعمل وأن إعداده فعّل التشفير.';
  @override
  String queryFailure(String database) =>
      'تم الاتصال، لكن قاعدة البيانات لم ترد كما هو متوقع. تأكد أن «$database» '
      'هي قاعدة البيانات الصحيحة.';
  @override
  String connectionOk(String database) =>
      'تم الاتصال بـ«$database». يستطيع هذا الجهاز استخدامها.';
  @override
  String missingDatabase(String database) =>
      'الدخول يعمل، لكن لا توجد قاعدة بيانات باسم «$database» بعد. هذا طبيعي '
      'في أول تثبيت. تابع، والخطوة التالية تنشئها.';
  @override
  String roleMissing(String role) =>
      'لا يوجد في PostgreSQL حساب باسم «$role». أنشئه في PostgreSQL، أو أدخل '
      'حسابًا موجودًا أعلاه.';

  @override
  String get licenceKey => 'مفتاح الترخيص';
  @override
  String get licenceServer => 'خادم الترخيص';
  @override
  String get licenceServerHelp =>
      'المكان الذي يُفحص فيه المفتاح. غيّره فقط إذا صدر ترخيصك من خادم آخر. '
      'اتركه فارغًا لاستخدام العنوان المعتاد.';
  @override
  String get activateOnline => 'تفعيل عبر الإنترنت';
  @override
  String get licenceOnlineHelp =>
      'يفحص XOrder المفتاح عبر الإنترنت ويرسل الترخيص إلى هذا الجهاز.';
  @override
  String get licenceOfflineHelp =>
      'لا يستطيع هذا الإصدار تفعيل مفتاح عبر الإنترنت. اطلب من المورّد '
      'إصدارًا يستطيع ذلك.';
  @override
  String licenceCoverage(String tenant, String? plan, int terminals) =>
      '${_bidi(tenant)}${plan == null ? '' : ' · ${_bidi(plan)}'} · ${_arCount(terminals, 'جهاز واحد', 'جهازان', 'أجهزة', 'جهازًا')}';
  @override
  String get cashUpNeverGated =>
      'يمكنك دائمًا تقفيل الوردية وإعادة الطباعة وتصدير بياناتك، حتى بدون '
      'ترخيص.';

  @override
  String get business => 'المنشأة';
  @override
  String get businessAddress => 'عنوان المنشأة';
  @override
  String get businessAddressHelp =>
      'عنوان لوحة التحكم، مثل cafe-nile.xorder.io. يمكنك لصق الرابط كاملًا.';
  @override
  String get ownerSignInHelp =>
      'مالك المنشأة فقط يستطيع إعداد جهاز. تُستخدم كلمة المرور مرة واحدة ولا '
      'تُحفظ هنا أبدًا.';
  @override
  String get stepOwnerSignInBlurb =>
      'سجّل الدخول بحساب مالك المنشأة في لوحة التحكم.';
  @override
  String get cloudLicenceMissing =>
      'لا يوجد لدى XOrder ترخيص لهذه المنشأة، فلا يمكن لهذا الجهاز البيع بعد. '
      'اطلب من XOrder ترخيصًا سحابيًا، ثم اضغط «حاول مرة أخرى».';
  @override
  String get refusalNotOwner =>
      'يمكن لمالك المنشأة فقط إعداد جهاز البيع. سجّل الدخول بحساب المالك في '
      'لوحة التحكم.';
  @override
  String get createdDataFile => 'تم إنشاء ملف البيانات المشفّر لهذا الجهاز.';
  @override
  String get dataFileAlreadyThere => 'ملف بيانات هذا الجهاز موجود بالفعل.';
  @override
  String get dataFileRefused =>
      'تعذّر فتح ملف بيانات هذا الجهاز، فلا يمكنه البيع بعد. اضغط «حاول مرة '
      'أخرى». إذا استمر الخطأ فاستخدم إعادة الضبط الكاملة لهذا الجهاز.';
  @override
  String get eachTillAlone =>
      'طاولات هذا الجهاز وطلباته المفتوحة ودرجه لا تظهر على الأجهزة الأخرى.';
  @override
  String get tablesShared => 'الطاولات مشتركة مع الويتر والأجهزة الأخرى.';
  @override
  String get tablesOffline =>
      'لا يوجد اتصال. قد تكون الطاولات غير محدثة. ستُرسل تعديلاتك لاحقًا.';
  @override
  String tablesWaiting(int n) =>
      n == 1 ? 'تعديل واحد بانتظار الإرسال' : '$n تعديلات بانتظار الإرسال';
  @override
  String tablesConflicts(int n) => switch (n) {
    1 => 'لم يُحفظ تعديل واحد. تغيّرت الطاولة من جهاز آخر.',
    2 => 'لم يُحفظ تعديلان. تغيّرت الطاولات من جهاز آخر.',
    <= 10 => 'لم تُحفظ $n تعديلات. تغيّرت الطاولات من جهاز آخر.',
    _ => 'لم يُحفظ $n تعديلًا. تغيّرت الطاولات من جهاز آخر.',
  };
  @override
  String tablesConflictsAt(String tables) => 'راجع $tables وأضف ما ينقص.';
  @override
  String get tablesDismiss => 'إغلاق';
  @override
  String get username => 'اسم المستخدم';
  @override
  String get pinTypeHint => 'اضغط Enter أو Tab ثم اكتب الرقم السري';
  @override
  String get password => 'كلمة المرور';
  @override
  String get managerPassword => 'كلمة مرور المدير';
  @override
  String get manualCredentialsWarning =>
      'لا تستخدم حساب المالك هنا. استخدم حسابًا يستطيع إضافة جهاز فقط، لأن '
      'كلمة المرور هذه تفتح لوحة التحكم أيضًا.';
  @override
  String connectedTo(String tenant) => 'متصل بـ $tenant';
  @override
  String branchesRetrieved(int branches) =>
      '${_arCount(branches, 'فرع واحد', 'فرعان', 'فروع', 'فرعًا')}. لم يُسجَّل شيء بعد.';
  @override
  String get connectAndPullConfiguration => 'اتصل واجلب الإعدادات';

  @override
  String get noOrderTypesConfigured => 'لا توجد أنواع طلبات مُعدّة';
  @override
  String get branchPaneHelp =>
      'يحدد الفرع أنواع الطلبات على هذا الجهاز وبداية أرقام فواتيره.';
  @override
  String get terminalName => 'اسم الجهاز';
  @override
  String get terminalNameProvisionedHelp =>
      'حُدِّد هذا الاسم من لوحة التحكم. غيّره من هناك.';
  @override
  String get terminalNameManualHelp =>
      'يظهر على الفواتير وتقارير الورديات. استخدم الاسم الذي يعرفه الموظفون.';
  @override
  String get registered => 'مسجَّل';
  @override
  String get registerThisTerminal => 'تسجيل هذا الجهاز';
  @override
  String get registerHelp =>
      'يضيف هذا الجهاز إلى المنشأة ويعطيه بادئة للفواتير.';
  @override
  String get whichTillIsThis => 'أي جهاز هذا؟';
  @override
  String get tillAwaitingDevice => 'أُنشئ في لوحة التحكم وينتظر جهازاً.';
  @override
  String get aNewTill => 'جهاز جديد';
  @override
  String get aNewTillBlurb =>
      'غير موجود في لوحة التحكم بعد. يستهلك مكانًا واحدًا في باقتك.';
  @override
  String get terminalNameHint => 'كاشير ١';
  @override
  String get alreadySetUp => 'تم الإعداد';
  @override
  String get useThisTill => 'استخدم هذا الجهاز';
  @override
  String get replaceExistingTill => 'أو استبدل جهازًا مستخدمًا';
  @override
  String tillInServiceSeen(String when) =>
      'مستخدم على كمبيوتر آخر · آخر ظهور $when';
  @override
  String get tillInServiceNeverSeen => 'يعمل على جهاز آخر';
  @override
  String get tillBlockedShiftOpen =>
      'ورديته ما زالت مفتوحة. أغلقها على ذلك الجهاز أولًا، أو أغلقها إجباريًا '
      'من لوحة التحكم.';
  @override
  String tillBlockedUnsent(int count) =>
      '${switch (count) {
        1 => 'عملية بيع واحدة لم تُرسل',
        2 => 'عمليتا بيع لم تُرسلا',
        _ when count <= 10 => '$count عمليات بيع لم تُرسل',
        _ => '$count عملية بيع لم تُرسل',
      }} بعد. انتظر حتى يُرسلها ذلك الجهاز أولًا.';
  @override
  String get replaceThisTill => 'استبدل هذا الجهاز';
  @override
  String get replaceTillHelp =>
      'ينقل ذلك الجهاز باسمه وسجله إلى هذا الكمبيوتر. يُسجَّل خروج الكمبيوتر '
      'الآخر. لا يستهلك ذلك مكانًا آخر في باقتك.';
  @override
  String replaceTillTitle(String name) => 'استبدال «$name»؟';
  @override
  String replaceTillBody(String name, String? lastSeen) =>
      'يصبح هذا الكمبيوتر «$name» ويحتفظ باسمه وسجله. الكمبيوتر القديم${lastSeen == null ? '' : ' (آخر ظهور $lastSeen)'} سيُسجَّل خروجه ويتوقف عن العمل. المبيعات التي لم يرسلها إلى XOrder تبقى عليه.';
  @override
  String get refusalTerminalShiftOpen =>
      'ما زالت هناك وردية مفتوحة على ذلك الجهاز. أغلقها عليه، أو أغلقها '
      'إجباريًا من لوحة التحكم، ثم حاول مرة أخرى.';
  @override
  String get adoptTerminalHelp =>
      'يستخدم جهازًا أُنشئ من قبل في لوحة التحكم، باسمه وفرعه. لا يستهلك ذلك '
      'مكانًا آخر في باقتك.';
  @override
  String get registerCloudHelp =>
      'التسجيل يربط هذا الجهاز بحسابك على XOrder وينزّل المنيو. لا يمكن تخطي '
      'هذه الخطوة.';
  @override
  String get terminalId => 'رقم الجهاز';
  @override
  String get terminalIdHelp =>
      'يُنشأ مرة واحدة لهذا الكمبيوتر ولا يتغير. إعادة التثبيت تُبقيه. '
      'الكمبيوتر الجديد يأخذ رقمًا جديدًا.';
  @override
  String get findPrinters => 'البحث عن طابعات';
  @override
  String get lookingForPrinters => 'جارٍ البحث…';
  @override
  String get testPrint => 'طباعة تجريبية';
  @override
  String get testReceiptSent => 'أُرسلت الفاتورة التجريبية.';
  @override
  String get nothingPrinted => 'لم تتم الطباعة. راجع الطابعة.';
  @override
  String get cashDrawerAttached => 'درج نقدية موصول';
  @override
  String get cashDrawerAttachedBlurb => 'يفتحه منفذ الطابعة.';
  @override
  String get scannerAttached => 'قارئ باركود موصول';
  @override
  String get scannerAttachedBlurb => 'قارئات لوحة المفاتيح لا تحتاج أي إعداد.';
  @override
  String get hardwareHelp => 'كلها اختيارية. يمكن البيع بدون طابعة.';

  @override
  String get currency => 'العملة';
  @override
  String currencyValue(String code, int decimals) =>
      '$code · $decimals خانة عشرية';
  @override
  String get serviceCharge => 'رسوم الخدمة';
  @override
  String get serviceChargeValue => '12٪ · للصالة فقط';
  @override
  String get vat => 'ضريبة القيمة المضافة';
  @override
  String get vatValue => '14٪ · على المجموع زائد الخدمة';
  @override
  String get rounding => 'التقريب';
  @override
  String get roundingValue => 'لأعلى عند النصف، مرة واحدة عند سطر الضريبة';
  @override
  String get moneyRules => 'المال';
  @override
  String get moneyComesFromPlatform => 'الضرائب على هذا الجهاز تأتي من XOrder.';
  @override
  String get serviceDineInOnly => 'للصالة فقط';
  @override
  String get ratesFromThisTerminal =>
      'تُطبَّق هذه النسب على كل طلب جديد على هذا الجهاز. تغييرها يغيّر ما '
      'يدفعه العميل.';
  @override
  String get ratesNotSetYet =>
      'لم تُضبط أي نسب، فيستخدم هذا الجهاز نسبه الافتراضية ويذكر ذلك على '
      'الفواتير. اضبط نسبك. الصفر مسموح.';
  @override
  String get saveRates => 'حفظ النسب';
  @override
  String get ratesSaved => 'تم الحفظ. الطلبات الجديدة تستخدم هذه النسب.';
  @override
  String get floorPlanHint => 'الطاولات التي يجلس عليها الضيوف';
  @override
  String get paneDining => 'الصالات والطاولات';
  @override
  String get tabAccount => 'الحساب';
  @override
  String get floorComesFromPlatform =>
      'مخطط الصالة على هذا الجهاز يأتي من XOrder.';
  @override
  String get addTable => 'إضافة طاولة';
  @override
  String get addSeveralTables => 'إضافة عدة طاولات';
  @override
  String get bulkTablesTitle => 'إضافة عدة طاولات';
  @override
  String get bulkTablePrefix => 'الاسم';
  @override
  String get bulkTableStart => 'الرقم الأول';
  @override
  String get bulkTableQuantity => 'العدد';
  @override
  String get bulkTableDefaultPrefix => 'طاولة';
  @override
  String bulkTablePreview(String first, String last, int count) =>
      '$count طاولة: من $first إلى $last';
  @override
  String bulkTablesCreated(int count) => 'تمت إضافة $count طاولة';
  @override
  String bulkTablesCreate(int count) => 'إضافة $count طاولة';
  @override
  String bulkTableQuantityInvalid(int max) => 'أدخل رقمًا من 1 إلى $max.';
  @override
  String get bulkTableStartInvalid =>
      'أدخل رقمًا أول من 1، على ألا يتجاوز آخر طاولة 9999.';
  @override
  String get bulkTableSeatsInvalid => 'تتسع الطاولة لشخص واحد على الأقل.';
  @override
  String get bulkTablePrefixInvalid => 'الاسم طويل جدًا.';
  @override
  String bulkTableClashes(String names) =>
      'هذه الأسماء موجودة بالفعل في هذا الفرع: $names. غيّر الاسم أو الرقم الأول.';
  @override
  String get tableLabel => 'الاسم';
  @override
  String get tableSeatsLabel => 'المقاعد';
  @override
  String get tableArea => 'المنطقة';
  @override
  String get takeOutOfService => 'خارج الخدمة';
  @override
  String get noTablesYet => 'لا توجد طاولات بعد. أضف أول طاولة.';
  @override
  String tableSummary(int tables) => '$tables طاولة';
  @override
  String get fromDeviceConfiguration => 'من إعدادات الجهاز';
  @override
  String get deviceTaxHelp =>
      'هذه النسب محفوظة على هذا الجهاز، ويظهر ذلك على الفواتير.';
  @override
  String get downloadMenu => 'تحميل المنيو';
  @override
  String get downloadAgain => 'تحميل مرة أخرى';
  @override
  String itemsCached(int items) =>
      'حُفظ على هذا الجهاز ${_arCount(items, 'صنف واحد', 'صنفان', 'أصناف', 'صنفًا')}.';
  @override
  String get menuEmpty => 'لا يوجد منيو على هذا الجهاز';
  @override
  String get menuEmptyHelp =>
      'لا توجد أصناف في المنيو بعد. يمكنك إنهاء الإعداد، لكن أضف الأصناف قبل '
      'البيع. ستصل إلى هنا وحدها.';
  @override
  String get menuEmptyHelpOffline =>
      'لا توجد أصناف بعد. أكمل الإعداد، ثم أضف المنيو من الإدارة قبل البيع.';
  @override
  String get cataloguePaneHelp =>
      'يُحفظ المنيو على هذا الجهاز، فيمكنك البيع بدون إنترنت. ويتحدّث وحده.';
  @override
  String get readMenu => 'فحص المنيو';
  @override
  String get readMenuAgain => 'إعادة الفحص';
  @override
  String get cataloguePaneHelpOffline =>
      'يقرأ هذا المنيو الموجود على هذا الكمبيوتر. المنيو يكون فارغًا على '
      'الجهاز الجديد. أضفه من الإدارة بعد الإعداد.';
  @override
  String catalogueDownloadFailed(Object error) => 'تعذّر تنزيل المنيو: $error';
  @override
  String get summaryLanguage => 'اللغة';
  @override
  String get summaryConnection => 'الاتصال';
  @override
  String get summaryThisMachine => 'هذا الكمبيوتر';
  @override
  String get summaryUpstream => 'الخادم الأعلى';
  @override
  String get summaryBusiness => 'المنشأة';
  @override
  String get summaryBranch => 'الفرع';
  @override
  String get summaryTerminal => 'الجهاز';
  @override
  String get summaryPrinter => 'الطابعة';
  @override
  String get summaryNoPrinter => 'لا توجد طابعة. ستنتظر الفواتير';
  @override
  String get summaryCashDrawer => 'درج النقدية';
  @override
  String get summaryScanner => 'قارئ الباركود';
  @override
  String get summaryAttached => 'موصول';
  @override
  String get summaryMenu => 'المنيو';
  @override
  String get summaryLicence => 'الترخيص';
  @override
  String get summaryHelp =>
      'يمكنك تغيير كل هذا لاحقًا من الإعدادات، عدا رقم الجهاز.';
  @override
  String get notSet => '—';
  @override
  String get resetTerminal => 'إعادة ضبط الجهاز';
  @override
  String get resetTerminalTitle => 'إعادة ضبط هذا الجهاز؟';
  @override
  String get resetTerminalBody =>
      'ستعيد إعداد الفرع واسم الجهاز وقاعدة البيانات. تبقى مبيعاتك في قاعدة '
      'البيانات. ولا يتغير رقم الجهاز ولا الترخيص.';
  @override
  String get resetTerminalShiftOpen =>
      'أغلق الوردية المفتوحة قبل إعادة الضبط، فدرجها لم يُجرد بعد.';
  @override
  String get resetTerminalShiftUnknown =>
      'تعذّر التحقق من وجود وردية مفتوحة. راجع اتصال قاعدة البيانات وحاول مرة '
      'أخرى.';
  @override
  String get resetTerminalConfirm => 'إعادة الضبط وبدء الإعداد';
  @override
  String get resetTerminalHint =>
      'استخدمه لنقل الجهاز إلى خادم فرع آخر، أو إذا ضاعت كلمة مرور قاعدة '
      'البيانات. تبقى مبيعاتك في قاعدة البيانات. أغلق الوردية أولًا.';
  @override
  String get paneTerminal => 'الجهاز';
  @override
  String get paneTerminalBlurb => 'إعداد هذا الجهاز من جديد';

  @override
  String get moneySettingsWaiting =>
      'إعدادات الضرائب والرسوم الجديدة تبدأ من الوردية القادمة. حسابات '
      'الطاولات تستخدمها من الآن.';
  @override
  String get terminalRejectedTitle => 'هذا الجهاز لم يعد مرتبطًا بـ XOrder';
  @override
  String get terminalRejectedBody =>
      'هذا الجهاز لم يعد مرتبطًا بـ XOrder. يمكنك الاستمرار في البيع. '
      'المبيعات محفوظة هنا وستُرسل بعد إعادة إعداده.';
  @override
  String get terminalRejectedQueued =>
      '{count} عملية بيع محفوظة هنا. ستُرسل بعد إعادة إعداد هذا الجهاز.';

  @override
  String get hardResetButton => 'إعادة ضبط كاملة لهذا الجهاز';
  @override
  String get hardResetTitle => 'مسح هذا الجهاز والبدء من جديد؟';
  @override
  String get hardResetBody =>
      'يمسح هذا إعداد الجهاز وكلمات المرور المحفوظة والترخيص. ستحتاج إلى '
      'مفتاح الترخيص للبدء من جديد. لا يحذف أي قاعدة بيانات أو مبيعات أو نسخة '
      'احتياطية، ولا أي شيء على XOrder.';
  @override
  String get hardResetConfirm => 'امسح وابدأ من جديد';
  @override
  String hardResetFailed(String error) => 'تعذّر مسح كل شيء: $error';
  @override
  String get forceResetTitle => 'حذف هذا الجهاز وإعادة إعداده؟';
  @override
  String get forceResetBody =>
      'يحذف هذا إعداد المنشأة والفرع والجهاز من هذا الكمبيوتر. يمكنك بعدها '
      'ربطه بحساب آخر. لا يُحذف شيء على XOrder.';
  @override
  String get forceResetShiftOpen =>
      '{ref} ما زالت مفتوحة. لن تُقفل، ولن يُجرد نقدها أبدًا.';
  @override
  String get forceResetQueued =>
      'مبيعات لم تُرسل إلى XOrder: {count}. ستبقى على هذا الكمبيوتر، لكنها لن '
      'تُرسل أبدًا بعد إعادة الضبط.';
  @override
  String get forceResetConfirm => 'حذف وإعادة الإعداد';
  @override
  String get forceResetAlsoHard =>
      'إعادة ضبط كاملة: امسح أيضًا الترخيص وكلمات المرور المحفوظة وهوية هذا '
      'الجهاز';
  @override
  String get forceResetHardNeedsPin =>
      'غير متاح، لأنه تعذّر التحقق من أي رقم سري. استخدم إعادة الضبط العادية.';
  @override
  String get forceResetHardShiftOpen =>
      'غير متاح أثناء وجود وردية مفتوحة. أغلق الوردية أولًا، أو استخدم إعادة '
      'الضبط العادية.';
  @override
  String get forceResetHardUnsent =>
      'غير متاح ما دامت هناك مبيعات لم تُرسل إلى XOrder. انتظر حتى تُرسل، أو '
      'استخدم إعادة الضبط العادية.';
  @override
  String get forceResetHardUnknown =>
      'غير متاح. لا يستطيع هذا الجهاز معرفة ما إذا كانت هناك وردية مفتوحة أو '
      'مبيعات لم تُرسل. استخدم إعادة الضبط العادية.';
  @override
  String get forceResetHardHeld =>
      'غير متاح. إعادة الضبط الأخيرة لم تتحقق من وجود وردية مفتوحة أو مبيعات '
      'لم تُرسل. أكمل الإعداد ليتحقق الجهاز، ثم أعد الضبط.';
  @override
  String get forceResetSignInTitle => 'من يعيد ضبط هذا الجهاز؟';
  @override
  String get forceResetSignInHelp =>
      'أدخل اسم المستخدم والرقم السري لشخص يستطيع إدارة الأجهزة.';
  @override
  String get forceResetSignInRefused =>
      'هذا الحساب لا يستطيع إعادة ضبط الجهاز، أو البيانات خطأ.';

  @override
  String get settings => 'الإعدادات';
  @override
  String get syncNow => 'مزامنة الآن';
  @override
  String get management => 'الإدارة';
  @override
  String get windowMenu => 'النافذة';

  @override
  String get capOperate => 'البيع على الكاشير';
  @override
  String get capCatalogView => 'عرض المنيو';
  @override
  String get capCatalogManage => 'إضافة وتعديل أصناف المنيو والأسعار';
  @override
  String get capPurchaseManage =>
      'طلب المخزون وتسجيل التوريدات وسداد المورّدين';
  @override
  String get capStaffManage =>
      'إضافة موظفين وتحديد الأدوار وإعادة ضبط الأرقام السرية';
  @override
  String get capTerminalManage => 'تسجيل الأجهزة وإعادة ضبطها';
  @override
  String get capSettingsManage => 'تغيير إعدادات المنشأة والضريبة';
  @override
  String get capDiscountApply => 'عمل خصم';
  @override
  String get capPriceOverride => 'تعديل السعر';
  @override
  String get capOrderVoid => 'إلغاء طلب أو بند مُرسل';
  @override
  String get capOrderItemCancel => 'حذف صنف قبل أن يراه المطبخ';
  @override
  String get capOrderItemVoid => 'حذف صنف سبق أن أعدّه المطبخ';
  @override
  String get capOrderViewAll => 'الاطلاع على كل طلبات هذا الفرع';
  @override
  String get capCashOpenWithoutSale => 'فتح الدرج دون عملية بيع';
  @override
  String get capShiftViewExpectedCash =>
      'الاطلاع على الرصيد المتوقع في الدرج قبل الجرد';
  @override
  String get capCashVarianceView => 'الاطلاع على الفرق بعد الجرد';
  @override
  String get capDayClose => 'إقفال يوم العمل';
  @override
  String get capDayForceClose => 'إقفال اليوم رغم وجود طاولات أو طلبات مفتوحة';
  @override
  String get capOrderRefund => 'استرجاع مبيعة';
  @override
  String get capReceiptReprint => 'إعادة طباعة الإيصال';
  @override
  String get capShiftOpen => 'بدء وردية';
  @override
  String get capShiftClose => 'تقفيل وردية وعدّ الدرج';
  @override
  String get capCashMovement => 'إيداع وسحب نقدي ومصروفات نثرية';
  @override
  String get capReportsView => 'عرض التقارير';
  @override
  String get capBackupManage => 'أخذ نسخة احتياطية واستعادتها';
  @override
  String get capAdminEnter => 'فتح وضع المسؤول';
  @override
  String get capPaymentRemove => 'حذف دفعة من فاتورة لم تُسدَّد بعد';

  @override
  String get capCustomersCreate => 'إضافة عميل من الطلب';

  @override
  String get capOrderTypesManage => 'اختيار أنواع الطلبات المتاحة';

  @override
  String get capBrandingManage => 'تغيير شعار المنشأة';
  @override
  String get capFinanceAccounts =>
      'إدارة الحسابات المالية';
  @override
  String get actFinancialAccountSaved =>
      'تعديل حساب مالي';
  @override
  String get actTenderAccountDefaultSaved =>
      'تغيير الحساب الذي تُودَع فيه وسيلة دفع';
  @override
  String get actTenderAccountLinksSaved =>
      'تغيير الحسابات التي تستخدمها وسيلة دفع';
  @override
  String get refusalAccountNameMissing =>
      'يحتاج الحساب إلى اسم.';
  @override
  String get refusalAccountNameTaken =>
      'لديك حساب بهذا الاسم بالفعل.';
  @override
  String get refusalAccountReference =>
      'اكتب وصفًا قصيرًا مثل آخر أربعة أرقام، وليس رقم الحساب كاملًا.';

  @override
  String get refusalAccountNameNumber =>
      'لا تستخدم رقم الحساب اسمًا. اكتب اسمًا قصيرًا، وضع آخر الأرقام في خانة '
      'المرجع.';
  @override
  String get refusalAccountBranchUnknown =>
      'اختر فرعًا من فروعك.';
  @override
  String get refusalAccountMethodUnknown =>
      'اختر وسيلة دفع من وسائلك.';
  @override
  String get refusalAccountUnavailable =>
      'اختر حسابًا مفعّلًا.';
  @override
  String get refusalAccountOtherBranch =>
      'هذا الحساب يخص فرعًا آخر.';
  @override
  String get refusalAccountKindMismatch =>
      'هذا الحساب لا يناسب وسيلة الدفع. النقدي يحتاج إلى حساب نقدي، والبطاقة '
      'إلى حساب بنكي، والمحفظة إلى حساب محفظة.';
  @override
  String get accountsNotMatching => 'لا يناسب وسيلة الدفع';
  @override
  String accountsNoMatchingKind(String kind) =>
      'لا يوجد حساب $kind بعد. أضف واحدًا أعلاه.';
  @override
  String get refusalAccountIsDefault =>
      'هذا الحساب هو الافتراضي لوسيلة دفع. اختر حسابًا آخر لها أولًا.';
  @override
  String get refusalAccountIsLinked =>
      'ما زالت وسيلة دفع تودِع في هذا الحساب. احذفه من وسيلة الدفع أولًا.';
  @override
  String get refusalAccountLinkIsDefault =>
      'هذا الحساب هو الافتراضي لوسيلة الدفع هذه. اختر حسابًا افتراضيًا آخر أولًا.';
  @override
  String get paneFinanceAccounts =>
      'الحسابات';
  @override
  String get financeAccountsBlurb =>
      'أين تحتفظ بأموالك، وأي حساب تستخدمه كل وسيلة دفع. لا يُسجَّل أي مبلغ '
      'في الحسابات بعد، فلا تتغير المبيعات أو الورديات أو التقارير.';
  @override
  String get accountsAdd =>
      'إضافة حساب';
  @override
  String get accountsEdit =>
      'تعديل الحساب';
  @override
  String get accountsNone =>
      'لا توجد حسابات بعد';
  @override
  String get accountsNoneHint =>
      'أضف خزينة نقدية أو حسابًا بنكيًا أو محفظة، ثم اختر حسابًا لكل وسيلة '
      'دفع.';
  @override
  String get accountKindCash =>
      'نقدي';
  @override
  String get accountKindBank =>
      'بنكي';
  @override
  String get accountKindWallet =>
      'محفظة';
  @override
  String get accountName =>
      'اسم الحساب';
  @override
  String get accountType =>
      'النوع';
  @override
  String get accountBranch =>
      'الفرع';
  @override
  String get accountAllBranches =>
      'كل الفروع';
  @override
  String get accountBranchHint =>
      'اختر «كل الفروع» إذا كانت المنشأة كلها تستخدم هذا الحساب.';
  @override
  String get accountReferenceLabel =>
      'مرجع (اختياري)';
  @override
  String get accountReferenceHint =>
      'وصف قصير، مثل آخر أربعة أرقام. لا تكتب رقم الحساب كاملًا أبدًا.';
  @override
  String get accountSwitchOn =>
      'تفعيل';
  @override
  String get accountsComeFromPlatform =>
      'الحسابات تأتي من XOrder. عدّلها من لوحة التحكم. تصل إلى هنا مع '
      'المزامنة التالية.';
  @override
  String get accountsDefaultsTitle =>
      'أين تُودَع كل وسيلة دفع';
  @override
  String get accountsDefaultsHint =>
      'أضف الحسابات التي تستخدمها كل وسيلة، ثم اختر الحساب الافتراضي. '
      'يمكن لكل فرع أن يستخدم حسابه الخاص.';
  @override
  String get accountsNoMethods =>
      'أضف وسيلة دفع أولًا.';
  @override
  String get accountsPaysIntoAll =>
      'كل الفروع';
  @override
  String get accountsPaysInto =>
      'تُودَع في';
  @override
  String get accountsSameAsAll =>
      'مثل كل الفروع';
  @override
  String get accountsNoAccount =>
      'بدون حساب';
  @override
  String get accountsLinked => 'الحسابات';
  @override
  String get accountsNoneLinked => 'لا يوجد حساب بعد';
  @override
  String get accountsLinkAdd => 'أضف حسابًا';
  @override
  String get accountsLinkFirst =>
      'أضف حسابًا لهذه الوسيلة أولًا.';
  @override
  String accountsUnlink(String name) => 'حذف $name';
  @override
  String get accountsIsDefault => 'الافتراضي';

  @override
  String get actBusinessLogoSaved => 'تغيير شعار المنشأة';

  @override
  String get actBusinessLogoRemoved => 'حذف شعار المنشأة';

  @override
  String get logoRefusedEmpty => 'الملف فارغ.';

  @override
  String get logoRefusedTooLarge =>
      'الصورة كبيرة جدًا. استخدم صورة أقل من 2 ميجابايت.';

  @override
  String get logoRefusedUnsupported => 'استخدم صورة بصيغة PNG أو JPG.';

  @override
  String get logoRefusedUnreadable =>
      'تعذّرت قراءة الصورة. جرّب حفظها مرة أخرى بصيغة PNG أو JPG.';

  @override
  String get logoRefusedTooSmall =>
      'الصورة صغيرة جدًا. استخدم صورة لا تقل عن 64 × 64 بكسل.';

  @override
  String get logoRefusedTooBig =>
      'الصورة كبيرة جدًا. استخدم صورة لا تتجاوز 4096 × 4096 بكسل.';

  @override
  String get businessLogoTitle => 'شعار المنشأة';

  @override
  String get businessLogoHint =>
      'يظهر في شاشة البدء على هذا الجهاز. صورة PNG أو JPG حتى 2 ميجابايت.';

  @override
  String get businessLogoNone =>
      'لا يوجد شعار بعد. يظهر شعار XOrder إلى أن تضيف شعارك.';

  @override
  String get businessLogoChoose => 'اختيار صورة…';

  @override
  String get businessLogoReplace => 'استبدال الصورة';

  @override
  String get businessLogoRemove => 'حذف الشعار';

  @override
  String get businessLogoFromPlatform =>
      'هذا الشعار يأتي من XOrder. غيّره من لوحة التحكم. يصل إلى هنا مع '
      'المزامنة التالية.';

  @override
  String get businessLogoNeedPermission =>
      'تغيير الشعار يحتاج إلى صلاحية «تغيير شعار المنشأة».';

  @override
  String get businessLogoReadFailed => 'تعذّر فتح الملف.';

  @override
  String get businessLogoSavedNote => 'تم حفظ الشعار.';

  @override
  String get businessLogoRemovedNote => 'تم حذف الشعار.';

  @override
  String get orderTypesNeedPermission =>
      'اختيار أنواع الطلبات المتاحة يحتاج صلاحية. اطلب من المالك.';

  @override
  String get contentLanguagesTitle => 'لغات المنيو';

  @override
  String get contentLanguagesHint =>
      'اللغة التي تكتب بها المنيو. الأسماء المكتوبة باللغة الأخرى تبقى '
      'محفوظة. لا يغيّر هذا لغة الجهاز نفسه.';

  @override
  String get contentLanguagesArabic => 'العربية فقط';

  @override
  String get contentLanguagesEnglish => 'الإنجليزية فقط';

  @override
  String get contentLanguagesFromPlatform =>
      'لغات المنيو تأتي من XOrder. غيّرها من لوحة التحكم.';

  @override
  String get contentLanguagesNeedPermission =>
      'تغيير لغات المنيو يحتاج صلاحية. اطلب من المالك.';

  @override
  String get actContentLanguagesSaved => 'تغيير لغات المنيو';

  @override
  String get customerCreateNotAllowed =>
      'لا يمكنك إضافة عملاء. اطلب من المدير، أو اختر عميلًا مسجّلًا.';
  @override
  String get capReportExport => 'تصدير التقارير والمبيعات إلى Excel';
  @override
  String removePaymentTitle(String what) => 'حذف $what من هذه الفاتورة';
  @override
  String get removePaymentAction => 'احذفها';
  @override
  String get removePaymentRefused => 'يجب أن يوافق مشرف على حذف هذه الدفعة.';

  @override
  String get capGroupSelling => 'البيع';
  @override
  String get capGroupMoney => 'النقود والتصحيحات';
  @override
  String get capGroupDrawer => 'الدرج';
  @override
  String get capGroupBackOffice => 'الإدارة';

  @override
  String get listAnd => ' و';
  @override
  String get listSeparator => '، ';

  @override
  String refusalNotPermitted(String capability) => 'تحتاج صلاحية $capability.';
  @override
  String refusalRoleStillHeld(String names) =>
      'ما زال هذا الدور مُسنداً إلى $names. انقلهم إلى دور آخر أولاً.';
  @override
  String get refusalRoleIsSystemDefined =>
      'هذا الدور جاء مع XOrder POS. يمكنك تغيير اسمه وصلاحياته، لكن لا يمكنك '
      'حذفه.';
  @override
  String refusalUserSeatsExhausted(int maxUsers) =>
      'يسمح ترخيصك بـ${_arCount(maxUsers, 'مستخدم واحد', 'مستخدمين اثنين', 'مستخدمين', 'مستخدمًا')}، ولا يوجد مكان لآخر. عطّل من ترك العمل، أو اطلب من المورّد ترخيصًا أكبر.';
  @override
  String refusalUsernameTaken(String username) =>
      '«$username» مستخدم بالفعل. اختر اسم مستخدم آخر.';
  @override
  String get refusalWouldLockEveryoneOut =>
      'هذا آخر حساب يستطيع إدارة الموظفين. امنح هذه الصلاحية لشخص آخر أولًا.';
  @override
  String get refusalEditedElsewhere =>
      'غيّر شخص هذا من جهاز آخر أثناء تعديلك. أغلقه وافتحه مرة أخرى.';
  @override
  String get refusalAdministratorCredentialRequired =>
      'تحتاج الإدارة إلى كلمة مرور قاعدة بيانات الإدارة. أغلق هذه الشاشة '
      'وافتح الإدارة مرة أخرى لإدخالها.';
  @override
  String get refusalNoDatabaseConfigured =>
      'لا توجد قاعدة بيانات فرع على هذا الجهاز بعد. أكمل الإعداد أولًا.';
  @override
  String get refusalOwnerMustKeepEverything =>
      'المالك يملك كل الصلاحيات دائمًا. لا يمكنك سحب أي منها.';
  @override
  String refusalCashiersAreNotAdministrators(String capabilities) =>
      'لا يمكن منح الكاشير هذه الصلاحية: $capabilities. استخدم دور مشرف أو '
      'مدير.';

  @override
  String refusalCannotGrantWhatYouLack(String capabilities) =>
      'لا يمكنك منح $capabilities لأنك لا تملكها. اطلب ذلك ممن يملكها.';

  @override
  String refusalManagedByPlatform(String what) => switch (what) {
    'staff' => 'الموظفون يأتون من XOrder. عدّلهم من لوحة التحكم.',
    'catalogue' => 'المنيو يأتي من XOrder. عدّله من لوحة التحكم.',
    'floor' => 'مخطط الصالة يأتي من XOrder. عدّله من لوحة التحكم.',
    'money' => 'الضرائب والرسوم تأتي من XOrder. عدّلها من لوحة التحكم.',
    _ => 'هذا يأتي من XOrder. عدّله من لوحة التحكم.',
  };

  @override
  String refusalOwnerAlreadyExists(String ownerName) =>
      '$ownerName هو المالك بالفعل، وللمنشأة مالك واحد فقط. لتغيير المالك، '
      'عطّل $ownerName أولًا، ثم اختر دور المالك للشخص الجديد.';
  @override
  String get refusalOwnerIsFixed =>
      'لا يمكن تغيير دور المالك ولا صلاحياته. لتغيير المالك، عطّله أولًا، ثم '
      'اختر دور المالك لشخص آخر.';
  @override
  String get refusalOwnerPinIsTheirs =>
      'لا يغيّر الرقم السري للمالك إلا المالك نفسه. يغيّره من هنا، من السطر '
      'الخاص به.';
  @override
  String get refusalOwnerIsNotAnExtraRole =>
      'لا يمكن أن يكون المالك دورًا إضافيًا. اختره دورًا أساسيًا للشخص.';

  @override
  String get refusalPurchaseAlreadySent =>
      'أُرسل هذا الطلب إلى المورّد بالفعل. لا يمكنك تعديله أو إرساله مرة أخرى.';
  @override
  String get refusalPurchaseGoodsArrived =>
      'لا يمكنك تعديل هذا الطلب، لأن جزءًا من البضاعة وصل بالفعل.';
  @override
  String get refusalPurchaseCancelled =>
      'أُلغي هذا الطلب ولا يمكن إعادة فتحه. أنشئ طلبًا جديدًا.';
  @override
  String get refusalPurchaseHasNoLines =>
      'هذا الطلب فارغ. أضف الأصناف قبل إرساله.';
  @override
  String get refusalPurchaseQuantityNotPositive =>
      'كل سطر يحتاج كمية أكبر من صفر.';
  @override
  String get refusalPurchaseCannotCancelArrived =>
      'لا يمكنك إلغاء هذا الطلب، لأن جزءًا من البضاعة وصل بالفعل. يبقى '
      'مفتوحًا للباقي.';
  @override
  String get refusalPurchaseAllArrived =>
      'وصل كل ما في هذا الطلب، فلا يمكن إلغاؤه.';
  @override
  String get refusalPurchaseFollowsTheGoods =>
      'لتسجيل هذا الطلب مستلَمًا، استلم البضاعة.';
  @override
  String refusalInvoiceHasPayments(String paid) =>
      'سُدِّد $paid من هذه الفاتورة. اعكس المدفوعات أولاً.';
  @override
  String get refusalInvoicePaidInFull => 'هذه الفاتورة مسدَّدة بالكامل.';
  @override
  String refusalStockHeldInAnotherUnit(
    String item,
    String quantity,
    String heldUnit,
    String askedUnit,
  ) =>
      'في المخزن $quantity $heldUnit من $item. المخزون لا يُحوَّل من وحدة إلى '
      'أخرى، فما دام منه شيء فلا يُعدّ ولا يُستلم إلا بوحدة $heldUnit، لا '
      'بوحدة $askedUnit.';


  @override
  String get riskLow => 'منخفض';
  @override
  String get riskMedium => 'متوسط';
  @override
  String get riskHigh => 'مرتفع';
  @override
  String get riskCritical => 'حرج';
  @override
  String get roleCannotGrant => 'لا تملكها';
  @override
  String get roleNew => 'دور جديد';
  @override
  String get roleTemplateExplain => 'ابدأ من أحد هذه، ثم عدّله كما تريد.';
  @override
  String roleTemplateCount(int count) =>
      count == 1 ? 'صلاحية واحدة' : '$count صلاحيات';

  @override
  String grantsFor(String name) => 'صلاحيات $name';
  @override
  String get grantsExplain =>
      'تغييرات لهذا الشخص وحده. اضغط على صلاحية لمنحها أو سحبها.';
  @override
  String get grantsExtraRoles => 'يشغل أيضًا';
  @override
  String get grantsCeilings => 'الحدود';
  @override
  String get grantsDiscountCeiling => 'أقصى خصم';
  @override
  String get grantsNoCeiling => 'بلا حد';
  @override
  String get grantsExceptions => 'الصلاحيات';
  @override
  String get grantsFromRole => 'من دوره';
  @override
  String get grantsAllowed => 'ممنوحة';
  @override
  String get grantsDenied => 'مسحوبة';
  @override
  String get grantsAction => 'الصلاحيات';

  @override
  String get tenderTypes => 'طرق الدفع';
  @override
  String get tenderTypesHint =>
      'طرق الدفع المتاحة على هذا الجهاز، وأيها يدخل الدرج.';
  @override
  String get tenderTypesComeFromPlatform =>
      'طرق الدفع تأتي من XOrder. عدّلها من لوحة التحكم. تصل إلى هنا مع '
      'المزامنة التالية.';
  @override
  String get tenderNew => 'طريقة دفع جديدة';
  @override
  String get tenderEdit => 'طريقة الدفع';
  @override
  String get tenderNameEn => 'الاسم';
  @override
  String get tenderNameAr => 'الاسم بالعربية';
  @override
  String get tenderCode => 'الكود';
  @override
  String get tenderKind => 'النوع';
  @override
  String tenderKindName(String wire) => switch (wire) {
    'cash' => 'نقدي',
    'card' => 'بطاقة',
    'wallet' => 'محفظة',
    'account' => 'على الحساب',
    'voucher' => 'قسيمة',
    _ => 'أخرى',
  };
  @override
  String get tenderCountsAsCash => 'يُحتسب نقدًا';
  @override
  String get tenderCountsAsCashHint => 'يُحسب ضمن الدرج عند تقفيل الوردية.';
  @override
  String get tenderOpensDrawer => 'يفتح الدرج';
  @override
  String get tenderOpensDrawerHint => 'فعّله للقسائم التي تحفظها في الدرج.';
  @override
  String get tenderRequiresReference => 'يتطلب رقمًا مرجعيًا';
  @override
  String get tenderRefundAllowed => 'يمكن ردّ المال بهذه الطريقة';
  @override
  String get tenderActive => 'متاحة على الجهاز';
  @override
  String get tenderActiveHint =>
      'أوقفها لعدم استخدامها. لا تتغير المبيعات السابقة.';
  @override
  String get tenderRetired => 'خارج الخدمة';

  @override
  String get serviceCharges => 'رسوم الخدمة';
  @override
  String get serviceChargesHint =>
      'الرسوم المضافة إلى الحساب، والطلبات التي تُطبَّق عليها.';
  @override
  String get serviceChargesFallback =>
      'لا توجد رسوم مضبوطة. تُستخدم نسبة رسوم الخدمة من صفحة الضريبة.';
  @override
  String get chargeNew => 'رسم جديد';
  @override
  String get chargeEdit => 'الرسم';
  @override
  String get chargeName => 'الاسم على الفاتورة';
  @override
  String get chargeHow => 'طريقة الاحتساب';
  @override
  String get chargePercentage => 'نسبة مئوية';
  @override
  String get chargeFixed => 'مبلغ ثابت';
  @override
  String get chargeAppliesTo => 'ينطبق على';
  @override
  String get chargeAppliesToHint =>
      'إذا لم تختر شيئًا، تُطبَّق على كل الطلبات.';
  @override
  String get chargeTaxable => 'تُحتسب عليه ضريبة القيمة المضافة';
  @override
  String get chargeTaxableHint => 'أوقفها إذا كنت تحصّل هذه الرسوم لجهة أخرى.';
  @override
  String get chargeAutomatic => 'يُضاف تلقائيًا';
  @override
  String get chargeOptional => 'يمكن للعميل رفضه';
  @override
  String get chargeOptionalHint =>
      'يمكن للموظفين عندها حذفها من الحساب بدون صلاحية.';
  @override
  String get chargeActive => 'قيد الاستخدام';
  @override
  String get currencyEgp => 'ج.م';

  @override
  String get suppliers => 'المورّدون';
  @override
  String get supplierNew => 'مورّد جديد';
  @override
  String get supplierEdit => 'المورّد';
  @override
  String get supplierName => 'الاسم';
  @override
  String get supplierContact => 'جهة الاتصال';
  @override
  String get supplierEmail => 'البريد الإلكتروني';
  @override
  String get supplierPaymentTerms => 'مدة السداد بالأيام';
  @override
  String get supplierTermsHint =>
      'عدد الأيام المتاحة لدفع الفاتورة. صفر يعني الدفع عند التسليم.';
  @override
  String get supplierCode => 'الرمز الذي تعرفه به';
  @override
  String get supplierNotes => 'ملاحظات';
  @override
  String get supplierActive => 'ما زلت تشتري منه';
  @override
  String get supplierActiveHint =>
      'أوقفه لإخفاء المورّد من الطلبات الجديدة. يبقى سجله محفوظًا.';
  @override
  String get supplierCashOnDelivery => 'دفع عند التسليم';
  @override
  String supplierTermDays(int days) => '$days يوم';
  @override
  String get purchaseOrders => 'أوامر الشراء';
  @override
  String get purchaseOrderNew => 'أمر جديد';
  @override
  String get purchaseOrderEdit => 'الأمر';
  @override
  String get purchaseNoOrdersYet => 'لم يُطلب شيء بعد.';
  @override
  String get purchaseNoSuppliersYet =>
      'لا يوجد مورّدون بعد. أضف واحدًا لتبدأ الطلب.';
  @override
  String get purchaseNeedsASupplier => 'أضف مورّدًا أولًا.';
  @override
  String get purchaseNeedsALine =>
      'أضف صنفًا واحدًا على الأقل، باسم وكمية وتكلفة وحدة.';
  @override
  String get purchaseItem => 'الصنف';
  @override
  String get purchaseQty => 'الكمية';
  @override
  String get purchaseUnitCost => 'سعر الوحدة';
  @override
  String get purchaseAddLine => 'أضف سطرًا';
  @override
  String purchaseLineCount(int count) => count == 1 ? 'سطر واحد' : '$count أسطر';
  @override
  String get purchaseSend => 'إرسال';
  @override
  String get purchaseReceive => 'استلام';
  @override
  String purchaseReceiveInto(String reference) => 'استلام على $reference';
  @override
  String get purchaseReceiveHint =>
      'كل خانة تعرض ما لم يصل بعد. عدّلها إذا استلمت أقل.';
  @override
  String get purchaseOrdered => 'المطلوب';
  @override
  String get purchaseOutstanding => 'المتبقي';
  @override
  String get purchaseArrived => 'الواصل';
  @override
  String purchaseBookIn(int lines) =>
      'استلام ${_arCount(lines, 'صنف واحد', 'صنفين', 'أصناف', 'صنفًا')}';
  @override
  String get statusDraft => 'مسودة';
  @override
  String get statusSent => 'مُرسل';
  @override
  String get statusPartReceived => 'استلام جزئي';
  @override
  String get statusReceived => 'مستلم';
  @override
  String get statusCancelled => 'ملغى';

  @override
  String get supplierInvoices => 'فواتير الشراء';
  @override
  String get invoiceNew => 'إدخال فاتورة';
  @override
  String get invoiceEdit => 'الفاتورة';
  @override
  String get invoiceHint =>
      'أدخل الإجمالي والضريبة كما في الفاتورة. يُحسب الصافي تلقائيًا.';
  @override
  String get invoiceNumber => 'رقم فاتورتهم';
  @override
  String get invoiceTotal => 'إجمالي الفاتورة';
  @override
  String get invoiceTax => 'منها ضريبة القيمة المضافة';
  @override
  String get invoiceTaxFromRate => 'أو استخرجها بنسبة';
  @override
  String get invoiceIssued => 'تاريخ الفاتورة';
  @override
  String get invoiceDue => 'الاستحقاق';
  @override
  String invoiceDueOnTerms(int days) =>
      "days == 0 ? 'الاستحقاق · عند التسليم' : 'الاستحقاق · بعد "
      "${_arCount(days, 'يوم واحد', 'يومين', 'أيام', 'يومًا')} من تاريخ "
      "الفاتورة'";
  @override
  String get invoiceAgainstOrder => 'على أي أمر شراء';
  @override
  String get invoiceNoOrder => 'بدون أمر';
  @override
  String get invoiceAgreesWithDelivery => 'مطابقة لما وصل.';
  @override
  String get invoiceBilledMore => 'أكثر مما وصل. راجع المورّد قبل الدفع.';
  @override
  String get invoiceBilledLess => 'أقل مما وصل. قد يأتي الباقي في فاتورة أخرى.';
  @override
  String invoiceDaysLate(int days) =>
      days == 1 ? 'متأخرة يومًا' : 'متأخرة $days يوم';
  @override
  String get invoiceNoneOutstanding => 'لا مديونية. كل الفواتير مسدَّدة.';
  @override
  String get invoiceVoid => 'إلغاء';
  @override
  String get invoiceVoidWhy => 'ما سبب إلغاء هذه الفاتورة؟';
  @override
  String get invoicePay => 'سداد';
  @override
  String get notes => 'ملاحظات';
  @override
  String paymentTo(String supplier) => 'سداد إلى $supplier';
  @override
  String get paymentDoesNotTouchTheDrawer =>
      'لا توجد وردية مفتوحة هنا، فلن يتغير الدرج. يُسجَّل المبلغ مدفوعًا من '
      'المكتب.';
  @override
  String get paymentFromTheDrawer => 'خذ المبلغ من الدرج';
  @override
  String get paymentFromTheDrawerHint =>
      'فعّله إذا أخذت المبلغ من الدرج. اتركه مغلقًا إذا كان من المكتب.';
  @override
  String get paymentAgainst => 'مقابل';
  @override
  String get paymentAmount => 'المبلغ';
  @override
  String get paymentMethod => 'طريقة السداد';
  @override
  String get methodCash => 'نقدًا';
  @override
  String get methodTransfer => 'تحويل';
  @override
  String get methodCheque => 'شيك';
  @override
  String get methodCard => 'بطاقة';
  @override
  String get methodOther => 'أخرى';
  @override
  String get paymentReference => 'المرجع';
  @override
  String get paymentOnAccount => 'على الحساب';
  @override
  String get paymentOnAccountHint =>
      'يُخصم مما عليك لهذا المورّد، وليس من فاتورة محددة.';
  @override
  String get paymentPay => 'تسجيل السداد';
  @override
  String get paymentNeedsAnAmount => 'كم المبلغ المسدَّد؟';
  @override
  String paymentMoreThanTheBill(String room) =>
      'المتبقي على تلك الفاتورة $room فقط. ضع الباقي على الحساب.';
  @override
  String get paymentsList => 'المدفوعات';
  @override
  String get paymentNonePaidYet => 'لم يُسدَّد شيء بعد.';
  @override
  String get paymentVoid => 'عكس';
  @override
  String get paymentVoidWhy => 'ما سبب عكس هذه الدفعة؟';
  @override
  String get reasonListEmpty =>
      'لا توجد أسباب مضبوطة لهذا. أضفها من الإعدادات أولًا.';

  @override
  String get actStaffCreated => 'إضافة موظف';
  @override
  String get actStaffUpdated => 'تعديل بيانات موظف';
  @override
  String get actStaffDisabled => 'إيقاف موظف';
  @override
  String get actStaffReactivated => 'إعادة تنشيط موظف';
  @override
  String get actStaffPinReset => 'إعادة ضبط الرقم السري';
  @override
  String get actStaffRoleChanged => 'تغيير دور موظف';
  @override
  String get actStaffGrantsChanged => 'تغيير صلاحيات موظف';
  @override
  String get actRoleCreated => 'إنشاء دور';
  @override
  String get actRoleUpdated => 'تعديل دور';
  @override
  String get actRoleDeleted => 'حذف دور';
  @override
  String get actPermissionOverridden => 'اعتماد إجراء لموظف';
  @override
  String get actShiftOpened => 'بدء وردية';
  @override
  String get actShiftClosed => 'إغلاق وردية';
  @override
  String get actReceiptReprinted => 'إعادة طباعة فاتورة';
  @override
  String get actCategoryCreated => 'إضافة تصنيف';
  @override
  String get actCategoryUpdated => 'تعديل تصنيف';
  @override
  String get actCategoryArchived => 'أرشفة تصنيف';
  @override
  String get actCategoryRestored => 'استعادة تصنيف';
  @override
  String get actCategoryDeleted => 'حذف تصنيف';
  @override
  String get actProductCreated => 'إضافة صنف';
  @override
  String get actProductUpdated => 'تعديل صنف';
  @override
  String get actProductArchived => 'أرشفة صنف';
  @override
  String get actProductRestored => 'استعادة صنف';
  @override
  String get actProductRepriced => 'تغيير سعر';
  @override
  String get actMoneyConfigChanged => 'تعديل قواعد الضريبة والتقريب';
  @override
  String get actReceiptProfileChanged => 'تعديل بيانات الفاتورة';
  @override
  String get actTableCreated => 'إضافة طاولة';
  @override
  String get actTableUpdated => 'تعديل طاولة';
  @override
  String get actTableArchived => 'أرشفة طاولة';
  @override
  String get actTableRestored => 'استعادة طاولة';
  @override
  String get actPurchaseOrderStatusChanged => 'تحديث حالة أمر شراء';
  @override
  String get actStockReceived => 'تسجيل توريد';
  @override
  String get actSupplierSaved => 'إضافة أو تعديل مورّد';
  @override
  String get actSupplierInvoiceSaved => 'إدخال فاتورة مورّد';
  @override
  String get actSupplierInvoiceVoided => 'إلغاء فاتورة مورّد';
  @override
  String get actSupplierPaid => 'سداد لمورّد';
  @override
  String get actSupplierPaymentVoided => 'عكس سداد لمورّد';
  @override
  String get actServiceChargeSaved => 'تعديل رسم خدمة';
  @override
  String get actTenderTypeSaved => 'تعديل طريقة سداد';
  @override
  String get actOrderTypeSaved => 'تعديل نوع طلب';
  @override
  String get actTaxGroupSaved => 'تعديل نسبة ضريبة';
  @override
  String get actComboSaved => 'حفظ كومبو';
  @override
  String get actProductOptionsChanged => 'تعديل أحجام أو إضافات صنف';
  @override
  String get actOptionGroupSaved => 'تعديل مجموعة أحجام أو إضافات';
  @override
  String get actOptionGroupRepriced => 'تغيير سعر حجم أو إضافة';
  @override
  String get actOptionGroupDeleted => 'حذف مجموعة أحجام أو إضافات';
  @override
  String get fieldYes => 'نعم';
  @override
  String get fieldNo => 'لا';
  @override
  String get unitEach => 'قطعة';
  @override
  String get unitKilogram => 'كجم';
  @override
  String get unitGram => 'جم';
  @override
  String get unitLitre => 'لتر';
  @override
  String get unitMillilitre => 'مل';
  @override
  String get unitBox => 'صندوق';
  @override
  String get unitPack => 'عبوة';
  @override
  String get supplierOwes => 'مستحق';
  @override
  String get supplierOverdue => 'متأخر';

  @override
  String get fieldTaxGroup => 'نسبة الضريبة';
  @override
  String get fieldTaxGroupHint =>
      'اترك الافتراضية إلا إذا كانت لهذا الصنف نسبة ضريبة مختلفة.';
  @override
  String get fieldTaxGroupDefault => 'الافتراضية';
  @override
  String get taxGroups => 'النسب المسمّاة';
  @override
  String get taxGroupsHint =>
      'حدّد نسبة لكل نوع من الأصناف. الأصناف بدون مجموعة تستخدم النسبة '
      'الافتراضية.';
  @override
  String get taxGroupsFallback =>
      'لا توجد مجموعات ضريبية. تُطبَّق النسبة أعلاه على كل الأصناف، حتى ما '
      'نسبته صفر.';
  @override
  String get taxGroupNew => 'نسبة جديدة';
  @override
  String get taxGroupEdit => 'النسبة';
  @override
  String get taxGroupHint =>
      'النسبة صفر والإعفاء كلاهما 0%، لكنهما مختلفان في الإقرار الضريبي. وضّح '
      'أيهما في الاسم.';
  @override
  String get taxGroupName => 'الاسم كما يعرفه محاسبك';
  @override
  String get taxGroupNeedsAName => 'النسبة تحتاج اسمًا.';
  @override
  String get taxGroupRate => 'النسبة';
  @override
  String get taxGroupRateNotValid => 'النسبة رقم بين ٠ و ١٠٠.';
  @override
  String get taxGroupDefault => 'النسبة الافتراضية';
  @override
  String get taxGroupDefaultHint =>
      'تُستخدم للأصناف التي ليس لها نسبة خاصة. مجموعة واحدة فقط تكون '
      'الافتراضية، فهذه تحل محل الحالية.';
  @override
  String get taxGroupIsDefault => 'الافتراضية';
  @override
  String get taxGroupActive => 'قيد الاستخدام';
  @override
  String get taxGroupActiveHint =>
      'إذا أوقفتها تستخدم أصنافها النسبة الافتراضية. راجع أولًا الأصناف التي '
      'تستخدمها.';
  @override
  String get orderTypes => 'أنواع الطلبات';
  @override
  String get orderTypesHint => 'ما يحتاجه كل نوع من الطلبات قبل الدفع.';
  @override
  String get orderTypesComeFromPlatform =>
      'أنواع الطلبات تأتي من XOrder. يمكنك عرضها هنا فقط.';
  @override
  String get orderTypeName => 'الاسم الذي تستخدمه';
  @override
  String get orderTypeNeedsAName => 'نوع الطلب يحتاج اسمًا.';
  @override
  String get orderTypeRequiresTable => 'له طاولة';
  @override
  String get orderTypeRequiresTableHint =>
      'يفعّل مخطط الصالة، ليختار الموظف طاولة لهذا النوع من الطلبات.';
  @override
  String get orderTypeRequiresCustomer => 'يحتاج عميلًا';
  @override
  String get orderTypeRequiresCustomerHint =>
      'يُحفظ هذا الاختيار، لكن الجهاز لا يطلب عميلًا بعد.';
  @override
  String get orderTypeRequiresAddress => 'يحتاج عنوانًا';
  @override
  String get orderTypeRequiresAddressHint => 'للدليفري، وللدليفري وحده.';
  @override
  String get orderTypeOffered => 'متاح هنا';
  @override
  String get orderTypeOfferedHint =>
      'أوقفه لإخفائه من الجهاز. لا تتغير الطلبات السابقة.';
  @override
  String get orderTypeNotOffered => 'غير متاح';
  @override
  String get orderTypeChipTable => 'طاولة';
  @override
  String get orderTypeChipCustomer => 'عميل';
  @override
  String get orderTypeChipAddress => 'عنوان';
  @override
  String get paneTaxes => 'الضريبة';
  @override
  String get paneTaxesHint => 'نسب الضريبة التي تحصّلها.';
  @override
  String get backOffice => 'الإدارة';
  @override
  String get tabHome => 'لوحة التحكم';
  @override
  String get tabSales => 'المبيعات';
  @override
  String get tabReports => 'التقارير';
  @override
  String get tabMenu => 'قائمة الطعام';
  @override
  String get tabInventory => 'المخزون';
  @override
  String get tabPurchasing => 'المشتريات';
  @override
  String get tabFinance => 'المالية';
  @override
  String get tabSystem => 'الإدارة';
  @override
  String get tabSettings => 'الإعدادات';
  @override
  String get tabPeople => 'المستخدمون والعملاء';
  @override
  String get reportsSummary => 'ملخص الأعمال';
  @override
  String get reportsSales => 'المبيعات';
  @override
  String get reportsItems => 'الأصناف';
  @override
  String get reportsPaymentMethods => 'طرق الدفع';
  @override
  String get reportsBranches => 'الفروع والأجهزة';
  @override
  String get reportsEmployees => 'الموظفون';
  @override
  String get reportsSalesBlurb =>
      'كل يوم عمل في الفترة: الطلبات والإجمالي والخصومات والمرتجعات والصافي';
  @override
  String get reportsItemsBlurb => 'كل صنف بِيع في الفترة، حسب الكمية أو القيمة';
  @override
  String get reportsPaymentMethodsBlurb =>
      'ما حُصِّل حسب طريقة الدفع، ونسبة كل طريقة منه';
  @override
  String get reportsBranchesBlurb =>
      'مبيعات كل جهاز في هذا الفرع، وإجمالي الفرع';
  @override
  String get reportsEmployeesBlurb =>
      'المبيعات والمرتجعات والإلغاءات، حسب من قام بها';
  @override
  String get reportColumnPayments => 'عدد الدفعات';
  @override
  String get reportColumnSeller => 'البائع';
  @override
  String get reportColumnVoids => 'الإلغاءات';
  @override
  String get reportAllItems => 'كل الأصناف';
  @override
  String get reportItemsNote =>
      'الوحدات المباعة بعد المرتجعات والإلغاء، قبل خصومات الطلبات ورسوم '
      'الخدمة. يُخصم المرتجع من يوم البيع، لذلك لن يطابق هذا صافي المبيعات.';
  @override
  String get reportSellerNotRecorded => 'بلا بائع مسجَّل';
  @override
  String get reportStaffNote => 'كل بيع أو مرتجع أو إلغاء يُحتسب لمن قام به.';
  @override
  String get reportNoStaffSales =>
      'لم يُسجِّل أحد بيعاً أو مرتجعاً أو إلغاءً في هذه الفترة.';
  @override
  String reportBranchesNote(String? branch) =>
      'تظهر هنا أجهزة ${branch == null ? 'هذا الفرع' : 'فرع $branch'} فقط.';
  @override
  String get rolesAndPermissions => 'الأدوار والصلاحيات';
  @override
  String get paneDevices => 'الأجهزة';
  @override
  String get settingsOrdersInvoices => 'إعدادات الطلبات والفواتير';
  @override
  String get settingsLanguage => 'اللغة';
  @override
  String get settingsLook => 'المظهر';
  @override
  String get paneHomeBlurb => 'سير اليوم';
  @override
  String homeWelcome(String name) => 'أهلاً، $name';
  @override
  String get homeCardLastBackup => 'آخر نسخة احتياطية';
  @override
  String get homeNotSet => 'غير محدد';
  @override
  String get homeNever => 'لم يحدث بعد';
  @override
  String get homeToday => 'اليوم';
  @override
  String homeDayOpen(String date, String time) =>
      'يوم العمل $date · مفتوح منذ $time';
  @override
  String homeDayClosed(String date) =>
      'لا يوجد يوم عمل مفتوح. هذه أرقام يوم $date، آخر يوم أُغلق.';
  @override
  String get homeNoDayYet => 'لم يُفتح أي يوم عمل بعد، فلا توجد مبيعات لعرضها.';
  @override
  String get homeSalesUnavailable => 'تعذّرت قراءة أرقام اليوم من قاعدة البيانات.';
  @override
  String get homeKpiNetSales => 'صافي المبيعات';
  @override
  String get homeKpiOrders => 'الطلبات';
  @override
  String get homeKpiAverage => 'متوسط الطلب';
  @override
  String get homeVsPreviousDay => 'مقارنة باليوم السابق، بنفس المدة منذ الفتح';
  @override
  String get homeNoComparison => 'لا يوجد يوم سابق للمقارنة';
  @override
  String get financeOverview => 'نظرة عامة';
  @override
  String get financeOverviewBlurb =>
      'المبالغ المحصَّلة في هذه الفترة، حسب طريقة الدفع.';
  @override
  String get financeRevenue => 'الإيرادات';
  @override
  String get financeRevenueBlurb =>
      'المبيعات والخصومات والمرتجعات لكل يوم عمل. نفس أرقام التقارير.';
  @override
  String get financeTaxes => 'الضرائب';
  @override
  String get financeTaxesBlurb =>
      'الضريبة المحصَّلة لكل نسبة، مخصوماً منها ما رُدّ مع المرتجعات.';
  @override
  String get financePeriodToday => 'اليوم';
  @override
  String get financePeriodThisWeek => 'هذا الأسبوع';
  @override
  String get financePeriodThisMonth => 'هذا الشهر';
  @override
  String get financePeriodLastMonth => 'الشهر الماضي';
  @override
  String get financeBusinessDates => 'أيام العمل';
  @override
  String get financeKpiRevenue => 'الإيرادات (صافي المبيعات)';
  @override
  String get financeKpiCollected => 'المحصَّل';
  @override
  String get financeKpiOnAccount => 'على الحساب';
  @override
  String get financeKpiTax => 'الضريبة بعد المرتجعات';
  @override
  String get financeTendersTitle => 'المحصَّل حسب طريقة الدفع';
  @override
  String get financeOnAccountNote =>
      'المبلغ على الحساب مستحق ولم يُحصَّل، فلا يظهر في الرسم.';
  @override
  String get financeNothingCollected => 'لم يُحصَّل شيء في هذه الفترة.';
  @override
  String get financeGross => 'إجمالي المبيعات';
  @override
  String get financeDiscounts => 'الخصومات';
  @override
  String get financeRefunds => 'المرتجعات';
  @override
  String get financeNet => 'صافي المبيعات';
  @override
  String get financeOrders => 'عدد المبيعات';
  @override
  String get financeAverage => 'متوسط البيع';
  @override
  String get financeDate => 'يوم العمل';
  @override
  String get financeTotal => 'الإجمالي';
  @override
  String get financeRefundsNote =>
      'يُحتسب المرتجع في يوم ردّه، وليس في يوم البيع.';
  @override
  String get financeMethod => 'الطريقة';
  @override
  String get financeAmount => 'المبلغ';
  @override
  String get financeLedgerTitle => 'الدفعات، الأحدث أولاً';
  @override
  String get financeInvoice => 'الفاتورة';
  @override
  String get financeTime => 'الوقت';
  @override
  String get financeLedgerTotal => 'إجمالي الدفعات المعروضة';
  @override
  String financeLedgerTruncated(int count) =>
      'تُعرض أحدث $count دفعة فقط، أما الإجماليات حسب الطريقة فتشمل الفترة '
      'كلها.';
  @override
  String get financeNoPayments => 'لم تُسجَّل دفعات في هذه الفترة.';
  @override
  String get financeTaxName => 'الضريبة';
  @override
  String get financeTaxRate => 'النسبة';
  @override
  String get financeTaxBase => 'المبيعات الخاضعة';
  @override
  String get financeTaxCharged => 'المحصَّلة';
  @override
  String get financeTaxRefunded => 'المردودة';
  @override
  String get financeTaxNet => 'الصافي';
  @override
  String get financeTaxUnattributed =>
      'ضريبة مردودة على مبيعات بلا نسبة مسجّلة';
  @override
  String get financeTaxNote =>
      'الضريبة المحصَّلة تُحتسب في يوم البيع. الضريبة المردودة تُحتسب في يوم '
      'الرد. المبيعات الخاضعة للضريبة قبل المرتجعات.';
  @override
  String get financeNoTaxes => 'لم تُحصَّل أو تُردّ أي ضريبة في هذه الفترة.';
  @override
  String get financeUnavailable => 'تعذّرت قراءة الأرقام من قاعدة بيانات الفرع.';
  @override
  String get financeNoFigures =>
      'لا توجد قاعدة بيانات فرع لهذا الجهاز بعد، فلا توجد أرقام.';
  @override
  String get financeExpenses => 'المصروفات';
  @override
  String get financeExpensesBlurb =>
      'ما خرج من الأدراج نقداً، وما دُفع للموردين.';
  @override
  String get financeDrawers => 'الخزينة';
  @override
  String get financeDrawersBlurb =>
      'النقد الذي يجب أن يكون في كل درج مفتوح الآن.';
  @override
  String get financeBills => 'الفواتير المستحقة';
  @override
  String get financeBillsBlurb => 'ما على المنشأة للموردين، حسب موعد استحقاقه.';
  @override
  String get financeTransactions => 'الحركات';
  @override
  String get financeTransactionsBlurb =>
      'المبيعات وإخراج النقد وفواتير الموردين ومدفوعاتهم، الأحدث أولاً.';
  @override
  String get financeKpiExpenses => 'المصروفات';
  @override
  String get financeExpensesWithSuppliers =>
      'النقد الخارج من الأدراج، مضافاً إليه مدفوعات الموردين غير الملغاة.';
  @override
  String get financeExpensesPayOutsOnly => 'النقد الخارج من الأدراج فقط.';
  @override
  String get financeSuppliersOnPlatform =>
      'مدفوعات الموردين في لوحة تحكم XOrder، فلا تُحتسب هنا.';
  @override
  String get financeSuppliersNotPermitted =>
      'مدفوعات الموردين غير محتسبة. تحتاج إلى صلاحية المشتريات لرؤيتها.';
  @override
  String get financeCountedOnce =>
      'المورد المدفوع له من الدرج يُحتسب مرة واحدة، كدفعة مورد.';
  @override
  String get financePayOuts => 'النقد الخارج من الأدراج';
  @override
  String get financeSupplierPayments => 'مدفوعات الموردين';
  @override
  String get financeNoExpenses => 'لم يُصرف شيء في هذه الفترة.';
  @override
  String get financeRecentExpenses => 'أحدث المصروفات';
  @override
  String get financeViewAll => 'عرض الكل';
  @override
  String get financeType => 'النوع';
  @override
  String get financeDetails => 'التفاصيل';
  @override
  String get financeKpiDrawers => 'النقد المتوقع في الأدراج المفتوحة';
  @override
  String financeOpenDrawerCount(int count) => 'الأدراج المفتوحة: $count';
  @override
  String get financeNoOpenDrawers => 'لا يوجد درج مفتوح في هذا الفرع.';
  @override
  String get financeOpenedBy => 'فتحه';
  @override
  String get financeOpenedAt => 'وقت الفتح';
  @override
  String get financeFloat => 'رصيد البداية';
  @override
  String get financeCashTaken => 'المحصَّل نقداً';
  @override
  String get financePaidIn => 'نقد داخل';
  @override
  String get financePaidOut => 'نقد خارج';
  @override
  String get financeExpected => 'المتوقع في الدرج';
  @override
  String get financeDrawersNote =>
      'المتوقع هو نقدية البداية، زائد المبيعات النقدية والنقد الداخل، ناقص '
      'النقد الخارج. أرصدة البنوك والمحافظ لا تظهر هنا.';
  @override
  String get shiftsBlurb =>
      'كل ورديات هذا الفرع، والمفتوحة منها أولاً. اضغط على أي صف لعرض تقرير '
      'Z الخاص بها.';
  @override
  String get settlementsBlurb =>
      'ما جُرد في كل درج في نهاية ورديته، وما كان متوقعًا. للعرض فقط.';
  @override
  String get shiftsAllTills => 'كل الأجهزة';
  @override
  String get shiftsAllCashiers => 'كل الكاشيرات';
  @override
  String get shiftsAllStatuses => 'كل الحالات';
  @override
  String get shiftStatusOpen => 'مفتوحة';
  @override
  String get shiftStatusClosed => 'مُقفلة';
  @override
  String get shiftStatusForceClosed => 'أُقفلت إجبارياً';
  @override
  String get shiftsCashier => 'الكاشير';
  @override
  String get shiftsOpenedClosed => 'الفتح / الإقفال';
  @override
  String get shiftsOverShort => 'زيادة / عجز';
  @override
  String get shiftsClosedAt => 'وقت الإقفال';
  @override
  String get settlementsCountedBy => 'جرده';
  @override
  String get settlementsNoteApproval => 'ملاحظة / موافقة';
  @override
  String settlementsApprovedBy(String name) => 'بموافقة $name';
  @override
  String get settlementsKpiCount => 'عمليات الجرد';
  @override
  String get settlementsKpiOver => 'إجمالي الزيادة';
  @override
  String get settlementsKpiShort => 'إجمالي العجز';
  @override
  String get settlementsKpiNet => 'صافي الزيادة / العجز';
  @override
  String get shiftsNone => 'لم تُفتح أي وردية في هذا الفرع خلال هذه التواريخ.';
  @override
  String get settlementsNone =>
      'لم يُجرد أي درج في هذا الفرع خلال هذه التواريخ.';
  @override
  String get shiftsNeedReports => 'تحتاج إلى صلاحية التقارير لرؤية الورديات.';
  @override
  String shiftsCut(int limit) =>
      'يُعرض أحدث $limit فقط. ضيّق التواريخ أو عوامل التصفية لرؤية الباقي.';
  @override
  String shiftStillOpenTitle(String reference) => '$reference، ما زالت مفتوحة';
  @override
  String shiftReportSubtitle(String till, String openedBy) =>
      '$till · فتحها $openedBy';
  @override
  String shiftReportCountedBy(String name) => 'جرده $name';
  @override
  String shiftReportNote(String note) => 'ملاحظة: $note';
  @override
  String get shiftsVarianceHidden =>
      'الزيادة والعجز يظهران فقط لمن يحق له رؤية فرق الدرج.';
  @override
  String get shiftsExpectedNote =>
      'المتوقع هو نقدية البداية، زائد المبيعات النقدية والنقد الداخل، ناقص '
      'النقد الخارج. «أُقفلت إجبارياً» تعني أن شخصًا آخر جرد الدرج، بموافقة '
      'مدير.';
  @override
  String get waiterShiftsBlurb =>
      'متى بدأ كل ويتر ورديته ومتى أنهاها على هاتفه. للعرض فقط.';
  @override
  String get waiterShiftsWaiter => 'الويتر';
  @override
  String get waiterShiftsStarted => 'البداية';
  @override
  String get waiterShiftsFinished => 'النهاية';
  @override
  String get waiterShiftsLength => 'المدة';
  @override
  String get waiterShiftsHandheld => 'الجهاز المحمول';
  @override
  String get waiterShiftsOnShift => 'في الوردية';
  @override
  String get waiterShiftsTotals => 'الساعات لكل ويتر';
  @override
  String get waiterShiftsCount => 'الورديات';
  @override
  String get waiterShiftsHours => 'الساعات';
  @override
  String get waiterShiftsNone =>
      'لا توجد ورديات ويتر في هذا الفرع خلال هذه التواريخ.';
  @override
  String get waiterShiftsNeedReports =>
      'تحتاج إلى صلاحية التقارير لرؤية ورديات الويتر.';
  @override
  String get waiterShiftsNote =>
      'المدة بالساعات والدقائق. الوردية المفتوحة تُحسب حتى وقت فتح هذه '
      'الصفحة. الوردية التي تتجاوز التواريخ تُحسب كاملة.';
  @override
  String get financeAsOf => 'حتى يوم العمل';
  @override
  String get financeBucketOverdue => 'متأخرة';
  @override
  String get financeBucketToday => 'مستحقة اليوم';
  @override
  String get financeBucketWeek => 'مستحقة خلال 7 أيام';
  @override
  String get financeBucketLater => 'مستحقة لاحقاً';
  @override
  String get financeTotalOwed => 'إجمالي المستحق';
  @override
  String get financeSupplier => 'المورد';
  @override
  String get financeDueDate => 'الاستحقاق';
  @override
  String get financePaid => 'المدفوع';
  @override
  String get financeOutstanding => 'المتبقي';
  @override
  String get financeNoBills => 'لا شيء مستحق للموردين.';
  @override
  String get financeBillsNote =>
      'الفواتير غير المدفوعة، مرتبة حسب تاريخ الاستحقاق. المدفوع على الحساب '
      'لا يُخصم هنا، لأنه ليس لفاتورة محددة.';
  @override
  String get financeRecentTransactions => 'أحدث الحركات';
  @override
  String get financeReference => 'المرجع';
  @override
  String get financeStatus => 'الحالة';
  @override
  String get financeKindSale => 'بيع';
  @override
  String get financeKindPayOut => 'إخراج نقد';
  @override
  String get financeKindSupplierInvoice => 'فاتورة مورد';
  @override
  String get financeKindSupplierPayment => 'دفعة مورد';
  @override
  String get financeStatusPaid => 'مدفوع';
  @override
  String get financeStatusPartlyPaid => 'مدفوع جزئياً';
  @override
  String get financeStatusUnpaid => 'غير مدفوع';
  @override
  String get financeStatusPartlyRefunded => 'مسترد جزئياً';
  @override
  String get financeStatusRefunded => 'مسترد';
  @override
  String get financeStatusOpen => 'مفتوح';
  @override
  String get financeStatusVoided => 'ملغى';
  @override
  String get financeStatusRecorded => 'مسجَّل';
  @override
  String get financeNoTransactions => 'لم تتحرك أموال في هذه الفترة.';
  @override
  String financeTransactionsTruncated(int count) =>
      'تُعرض أحدث $count حركة فقط. اختر فترة أقصر لرؤية الأقدم.';
  @override
  String get financeTransactionsNote =>
      'فاتورة المورد ودفعها سطران منفصلان. المبيعات هي نفسها في تبويب '
      'المبيعات.';
  @override
  String get settingsGeneral => 'عام';
  @override
  String get settingsAppearance => 'اللغة والمظهر';
  @override
  String get paneAppearanceBlurb => 'لغة هذا الجهاز ومظهره';
  @override
  String get appearanceThisTerminal =>
      'لهذا الجهاز فقط. الأجهزة الأخرى تحتفظ بلغتها ومظهرها.';
  @override
  String get appearanceLanguage => 'اللغة';
  @override
  String get appearanceTheme => 'المظهر';
  @override
  String get themeSystem => 'تلقائي';
  @override
  String get themeLight => 'فاتح';
  @override
  String get themeDark => 'داكن';
  @override
  String get themeSystemHint =>
      'التلقائي يتبع إعداد الفاتح أو الداكن في هذا الجهاز نفسه.';
  @override
  String get backupLastCopy => 'آخر نسخة';
  @override
  String get backupNowNeedsPermission =>
      'أخذ نسخة عند الطلب يحتاج صلاحية النسخ الاحتياطي.';
  @override
  String get manage => 'الإدارة';
  @override
  String get backToTill => 'رجوع إلى الكاشير';
  @override
  String get paneStaff => 'المستخدمون';
  @override
  String get paneStaffBlurb => 'من يعمل هنا، وما المسموح له به';
  @override
  String get paneSalesBlurb => 'كل بيع سجّله هذا الفرع، بإيصاله ومرتجعاته';
  @override
  String get paneReportsBlurb =>
      'ما باعه هذا الفرع خلال فترة، ومقارنته بالفترة التي قبلها';
  @override
  String get reportPeriodToday => 'اليوم';
  @override
  String get reportPeriodWeek => 'هذا الأسبوع';
  @override
  String get reportPeriodMonth => 'هذا الشهر';
  @override
  String get reportPeriodCustom => 'فترة مخصصة';
  @override
  String get reportVsPrevious => 'مقارنة بالفترة السابقة بنفس الطول';
  @override
  String get reportNoComparison => 'لا شيء في الفترة السابقة للمقارنة';
  @override
  String get reportKpiRefunds => 'المرتجعات';
  @override
  String reportRefundCount(int count) => 'عدد المرتجعات: $count';
  @override
  String get reportTrend => 'المبيعات حسب يوم العمل';
  @override
  String get reportTopProducts => 'الأصناف الأكثر مبيعاً';
  @override
  String get reportTopProductsNote =>
      'الوحدات المباعة بعد المرتجعات والإلغاء، قبل الخصومات';
  @override
  String get reportRankQuantity => 'حسب الكمية';
  @override
  String get reportRankAmount => 'حسب القيمة';
  @override
  String get reportColumnQuantity => 'الكمية';
  @override
  String get reportColumnAmount => 'القيمة';
  @override
  String get reportNoProducts => 'لم يُبع أي صنف في هذه الفترة.';
  @override
  String get profitTitle =>
      'الربح';
  @override
  String get profitColumnCost =>
      'التكلفة';
  @override
  String get profitColumnAmountNet =>
      'القيمة بدون ضريبة';
  @override
  String get profitColumnProfit =>
      'الربح';
  @override
  String get profitColumnMargin =>
      'الهامش';
  @override
  String get profitKpiProfit =>
      'إجمالي الربح للأصناف المكلّفة';
  @override
  String get profitKpiCoverage =>
      'إيراد له تكلفة';
  @override
  String get profitUncostedRevenue =>
      'إيراد بلا تكلفة';
  @override
  String get profitNoCostTag =>
      'بلا تكلفة';
  @override
  String get profitNothingCosted =>
      'لا يوجد صنف مباع في هذه الفترة له تكلفة. استلم مخزونًا للصنف لترى ربحه.';
  @override
  String get profitNote =>
      'الربح للأصناف التي لها تكلفة فقط، بمتوسط التكلفة وقت البيع. الأطباق '
      'والكومبو تظهر بإيرادها فقط. المرتجع يحتفظ بتكلفته لأن الطعام استُهلك.';
  @override
  String get profitTaxNote =>
      'أسعارك شاملة الضريبة، فتُخصم من الإيراد هنا. في الطلبات التي فيها أكثر '
      'من نسبة ضريبة، هذا الرقم تقديري.';
  @override
  String get profitCoverageNote => 'من إجمالي الإيراد';
  @override
  String get reportPayments => 'طرق الدفع';
  @override
  String get reportOnAccount => 'على الحساب (مستحق ولم يُحصَّل)';
  @override
  String get reportNoPayments => 'لم يُحصَّل أي مبلغ في هذه الفترة.';
  @override
  String get reportTerminals => 'حسب نقطة البيع';
  @override
  String get reportBranchTotal => 'إجمالي الفرع';
  @override
  String get reportUnregistered => 'غير مسجّلة في هذا الفرع';
  @override
  String get reportInsights => 'أبرز الملاحظات';
  @override
  String get reportInsightBestDay => 'أفضل يوم';
  @override
  String get reportInsightTopTerminal => 'نقطة البيع الأعلى مبيعاً';
  @override
  String get reportInsightGrowth => 'صافي المبيعات مقارنة بالفترة السابقة';
  @override
  String get reportInsightsNone =>
      'لا توجد مبيعات كافية في هذه الفترة لاستخلاص ملاحظات.';
  @override
  String get reportUnavailable => 'تعذّرت قراءة التقرير من قاعدة البيانات.';
  @override
  String get reportNoDatabase =>
      'هذا الجهاز غير متصل بقاعدة بيانات الفرع، فلا توجد تقارير.';
  @override
  String get exportExcel => 'تصدير إلى Excel';
  @override
  String get exportExcelDialogTitle => 'حفظ ملف Excel';
  @override
  String exportExcelSaved(String path) => 'حُفظ الملف في $path';
  @override
  String exportExcelFailed(String reason) => 'تعذّرت كتابة ملف Excel: $reason';
  @override
  String get exportSheetSummary => 'الملخص';
  @override
  String get exportPeriodFrom => 'من';
  @override
  String get exportPeriodTo => 'إلى';
  @override
  String get exportColumnFigure => 'البند';
  @override
  String get exportColumnValue => 'القيمة';
  @override
  String get exportColumnNote => 'ملاحظة';
  @override
  String get exportColumnDate => 'التاريخ';
  @override
  String get exportColumnOccurredAt => 'التاريخ والوقت';
  @override
  String get exportColumnShare => 'النسبة';
  @override
  String get exportColumnRank => 'الترتيب';
  @override
  String get exportColumnProduct => 'الصنف';
  @override
  String get paneMenu => 'المنتجات';
  @override
  String get paneMenuBlurb => 'الأقسام والأصناف وأسعارها';
  @override
  String get panePurchasing => 'المشتريات';
  @override
  String get panePurchasingBlurb =>
      'من تشتري منهم، وما طلبته، وتسجيل ما يصل.';
  @override
  String get paneRoles => 'الأدوار';
  @override
  String get paneRolesBlurb => 'الصلاحيات وراء كل مسمى وظيفي';
  @override
  String get paneActivity => 'السجل';
  @override
  String get paneActivityBlurb => 'ما الذي تغيّر، وعلى يد من';
  // ── Backup and restore ────────────────────────────────────────────
  @override
  String get paneBackup => 'النسخ الاحتياطي';
  @override
  String get paneBackupBlurb => 'خذ نسخة من بياناتك، أو استعد نسخة سابقة';
  @override
  String get backupSameDiskWarning =>
      'النسخ الاحتياطية على هذا الجهاز فقط. إذا تعطل أو سُرق ستضيع. انسخ أحدث '
      'نسخة على USB واحفظها في مكان آخر.';
  @override
  String get backupToolsMissing =>
      'لا يمكن النسخ الاحتياطي ولا الاستعادة، لأن أدوات PostgreSQL غير موجودة '
      'على هذا الكمبيوتر.';
  @override
  String get backupToolsMissingHelp =>
      'ثبّت pg_dump و pg_restore من postgresql.org ثم افتح هذه الشاشة مرة '
      'أخرى.';
  @override
  String get backupSearchedIn => 'تم البحث في';
  @override
  String get backupDestination => 'مكان حفظ النسخ';
  @override
  String get backupDestinationHint =>
      'مجلد على هذا الكمبيوتر. يُنشأ تلقائيًا إن لم يكن موجودًا.';
  @override
  String get backupTakeNow => 'خذ نسخة الآن';
  @override
  String get backupTaking => 'جارٍ أخذ النسخة…';
  @override
  String get backupAutomatic => 'خذ نسخة احتياطية عند تقفيل اليوم';
  @override
  String get backupAutomaticHint =>
      'اتركه مفعّلًا لتكون لديك دائمًا نسخة حديثة.';
  @override
  String get backupHistory => 'النسخ المأخوذة';
  @override
  String get backupNoneYet => 'لم تُؤخذ أي نسخة احتياطية بعد.';
  @override
  String get backupNoVerifiedCopy =>
      'لم يتم التحقق من أي نسخة، فليست لديك نسخة يمكن الاعتماد عليها.';
  @override
  String backupLastVerified(String when) => 'آخر نسخة موثّقة: $when';
  @override
  String backupStale(int days) =>
      'مضى على آخر نسخة تم التحقق منها ${_arCount(days, 'يوم واحد', 'يومان', 'أيام', 'يومًا')}.';
  @override
  String get backupOutcomeVerified => 'موثّقة';
  @override
  String get backupOutcomeUnverified => 'ليست نسخة احتياطية';
  @override
  String get backupOutcomeFailed => 'فشلت';
  @override
  String get backupTriggerManual => 'يدوي';
  @override
  String get backupTriggerDayClose => 'إقفال اليوم';
  @override
  String get backupFailureToolsMissing =>
      'أداة pg_dump غير مثبّتة على هذا الكمبيوتر.';
  @override
  String get backupFailureDestinationUnwritable =>
      'تعذّر الحفظ في هذا المجلد. راجعه أو اختر مجلدًا آخر.';
  @override
  String get backupFailureDumpRefused => 'رفضت PostgreSQL إنتاج النسخة.';
  @override
  String get backupFailureArchiveUnreadable =>
      'حُفظت النسخة لكن لا يمكن قراءتها. خذ نسخة أخرى.';
  @override
  String get backupFailureArchiveIncomplete =>
      'تنقص النسخة بيانات مهمة. خذ نسخة أخرى.';
  @override
  String backupTablesFound(int count) =>
      count == 1 ? 'جدول واحد' : '$count جدولاً';
  @override
  String get backupRestoreAction => 'استعادة…';
  @override
  String backupRestoreTitle(String when) =>
      'استبدال بياناتك الحالية بنسخة $when؟';
  @override
  String get backupRestoreBlocked =>
      'لا يمكن الاستعادة ما دام أي جهاز مستخدمًا.';
  @override
  String restoreBlockerOpenShifts(int count) => count == 1
      ? 'جهاز واحد ما زالت ورديته مفتوحة'
      : 'أجهزة ما زالت وردياتها مفتوحة: $count';
  @override
  String restoreBlockerOpenDay(int count) => 'يوم العمل ما زال مفتوحًا';
  @override
  String restoreBlockerPendingSync(int count) => count == 1
      ? 'سجل واحد لم يُرسل إلى XOrder. اترك هذا الجهاز متصلًا بالإنترنت حتى يُرسل.'
      : 'سجلات لم تُرسل إلى XOrder: $count. اترك هذا الجهاز متصلًا بالإنترنت حتى تُرسل.';
  @override
  String backupRestorePendingSyncWarning(int count) => count == 1
      ? 'سجل واحد لم يُرسل إلى XOrder، وسيضيع أيضًا.'
      : 'سجلات لم تُرسل إلى XOrder وستضيع أيضًا: $count.';
  @override
  String backupRestoreHeldSyncWarning(int count) => count == 1
      ? 'سجل واحد رفضه XOrder ويحتاج إلى مراجعة. سيضيع أيضًا، ولن يبقى إلا في النسخة المأخوذة أولًا.'
      : 'سجلات رفضها XOrder وتحتاج إلى مراجعة: $count. ستضيع أيضًا، ولن تبقى إلا في النسخة المأخوذة أولًا.';
  @override
  String backupRestoreOrdersLost(int count, String value) =>
      'سيضيع ${_arCount(count, 'طلب واحد', 'طلبان', 'طلبات', 'طلبًا')} بعد ذلك الوقت، بقيمة $value.';
  @override
  String get backupRestoreEverythingElseLost =>
      'ستضيع أيضًا الورديات وحركات النقدية وتغييرات الموظفين وسجل النشاط بعد '
      'ذلك الوقت.';
  @override
  String get backupRestoreNoWayBack =>
      'لا يمكن التراجع عن هذا. تُحفظ أولًا نسخة من قاعدة البيانات الحالية في '
      'مجلد النسخ الاحتياطية. للرجوع، استعد تلك النسخة.';
  @override
  String get backupRestoreConfirm => 'استبدل قاعدة البيانات';
  @override
  String get backupRestoreKeep => 'أبقِ قاعدة البيانات';
  @override
  String get backupRestoreDone =>
      'تمت استعادة النسخة. أغلق التطبيق وافتحه مرة أخرى.';
  @override
  String backupRestoreFailed(String detail) =>
      'لم تكتمل الاستعادة ولم يتغيّر شيء. $detail';
  @override
  String backupRestoreSafetyCopyKept(String folder) =>
      'قاعدة البيانات قبل الاستعادة محفوظة في $folder. يبدأ اسم الملف بـ '
      'pre-restore-. للرجوع، استخدم «استعادة من ملف…».';
  @override
  String backupRestoreSnapshotFailed(String reason) =>
      'لم يتغير شيء. يجب نسخ قاعدة البيانات الحالية قبل الاستعادة، وفشل هذا '
      'النسخ. $reason';
  @override
  String get backupAccount => 'حساب النسخ الاحتياطي';
  @override
  String get backupAccountHint =>
      'يستخدم النسخ الاحتياطي حساب PostgreSQL للقراءة فقط اسمه pos_backup. '
      'أدخل كلمة مروره مرة واحدة. تُحفظ على هذا الكمبيوتر، فتعمل نسخة تقفيل '
      'اليوم وحدها.';
  @override
  String get backupAccountStored => 'كلمة المرور محفوظة على هذا الكمبيوتر.';
  @override
  String get backupAccountMissing =>
      'لم تُحفظ كلمة مرور على هذا الكمبيوتر بعد.';
  @override
  String get backupAccountSaved => 'تم الحفظ. ستستخدمها النسخة القادمة.';
  @override
  String get backupCopyAction => 'انسخ إلى…';
  @override
  String backupCopyDone(String path) =>
      'نُسخت إلى $path وتمت مطابقتها مع الأصل.';
  @override
  String backupCopyFailed(String detail) => 'لم تتم النسخ. $detail';
  @override
  String get backupRestoreFromFile => 'استعادة من ملف…';
  @override
  String get backupFileGone =>
      'حُذفت من هذا الكمبيوتر. يُحتفظ بأحدث 14 نسخة فقط.';
  @override
  String get backupOpenPane => 'افتح النسخ الاحتياطي';
  @override
  String get backupDayCloseWorking => 'جارٍ إقفال اليوم وأخذ نسخة احتياطية…';
  @override
  String get backupDayCloseFailed =>
      'تم إقفال اليوم، لكن النسخ الاحتياطي فشل. افتح الإدارة ثم النسخ '
      'الاحتياطي لمعرفة السبب.';
  @override
  String get actBackupTaken => 'أخذ نسخة احتياطية';
  @override
  String get actBackupRestored => 'استعاد قاعدة البيانات من نسخة احتياطية';
  @override
  String get actAdminEntered => 'فتح وضع المسؤول';
  @override
  String get actAdminExited => 'خرج من وضع المسؤول';
  @override
  String get actAdminTimedOut => 'أُقفل وضع المسؤول لعدم النشاط';
  @override
  String get actAdminLockedOut =>
      'أُقفل وضع المسؤول بعد محاولات خاطئة كثيرة لاسم المستخدم هذا';
  @override
  String get actSyncRecordReleased => 'أعاد إرسال سجل مزامنة محتجز';
  @override
  String get actLanEncryptionChanged =>
      'غيّر طريقة تشفير اتصال هذا الجهاز بقاعدة البيانات';
  @override
  String get actAdminRefused => 'رُفض دخوله وضع المسؤول';
  @override
  String adminTitle(String pane) => pane;
  @override
  String get exitAdminMode => 'الخروج من وضع المسؤول';
  @override
  String get logOut => 'تسجيل الخروج';
  @override
  String get adminSignInTitle => 'لوحة الإدارة';
  @override
  String adminSignInHelp(int minutes) =>
      'اسم المستخدم وكلمة المرور الخاصة بك. يُقفل وضع المسؤول بعد ${_arCount(minutes, 'دقيقة واحدة', 'دقيقتين', 'دقائق', 'دقيقة')} دون استخدام.';
  @override
  String get yourPin => 'رقمك السري';
  @override
  String get openAdminMode => 'فتح وضع المسؤول';
  @override
  String get adminSignInRefused =>
      'اسم المستخدم وكلمة المرور هذان لا يفتحان وضع المسؤول.';
  @override
  String adminSignInAttemptsLeft(int attempts) => attempts == 1
      ? '$adminSignInRefused بقيت محاولة واحدة.'
      : '$adminSignInRefused بقيت $attempts محاولات.';
  @override
  String adminSignInLockedOut(int seconds) =>
      'محاولات خاطئة كثيرة. حاول فتح وضع المسؤول مرة أخرى بعد ${seconds < 60 ? _arCount(seconds, 'ثانية واحدة', 'ثانيتين', 'ثوانٍ', 'ثانية') : _arCount((seconds + 59) ~/ 60, 'دقيقة واحدة', 'دقيقتين', 'دقائق', 'دقيقة')}.';
  @override
  String get adminDatabasePasswordNeeded =>
      'في المرة الأولى على هذا الجهاز، يحتاج وضع المسؤول أيضًا إلى كلمة مرور '
      'قاعدة بيانات الإدارة. ثم تُحفظ على هذا الكمبيوتر.';
  @override
  String get adminDatabasePasswordRefused =>
      'كلمة مرور قاعدة بيانات الإدارة خطأ.';
  @override
  String get adminPasswordLabel => 'كلمة المرور الخاصة بك';
  @override
  String get adminPasswordFirstTime =>
      'أول مرة في وضع المسؤول؟ أدخل رقمك السري هنا، ثم اختر كلمة مرور.';
  @override
  String get adminSetPasswordTitle => 'اختر كلمة مرور وضع المسؤول';
  @override
  String adminSetPasswordHelp(int minLength) =>
      'من الآن يطلب وضع المسؤول كلمة المرور هذه، وليس رقمك السري. استخدم '
      '$minLength أحرف على الأقل. يبقى رقمك السري صالحًا في باقي الجهاز.';
  @override
  String get adminNewPassword => 'كلمة المرور الجديدة';
  @override
  String get adminConfirmPassword => 'كلمة المرور نفسها مرة أخرى';
  @override
  String get adminSavePassword => 'حفظ وفتح وضع المسؤول';
  @override
  String get adminPasswordStepExpired =>
      'انتهت المهلة. سجّل الدخول مرة أخرى برقمك السري.';
  @override
  String get passwordSameAsPin => 'لا يمكن أن تكون كلمة المرور هي رقمك السري.';
  @override
  String passwordTooShort(int minLength) =>
      'يجب أن تتكون كلمة المرور من $minLength أحرف على الأقل.';
  @override
  String passwordTooLong(int maxLength) =>
      'لا يمكن أن تزيد كلمة المرور على $maxLength حرفاً.';
  @override
  String get passwordSameAsUsername =>
      'لا يمكن أن تكون كلمة المرور هي اسم المستخدم.';
  @override
  String get passwordsDoNotMatch => 'كلمتا المرور غير متطابقتين.';
  @override
  String get technicianResetLink => 'نسيت كلمة المرور؟ إعادة تعيين بواسطة الفني';
  @override
  String get technicianResetTitle => 'إعادة تعيين بواسطة الفني';
  @override
  String get technicianResetHelp =>
      'يمسح كلمة مرور وضع المسؤول لشخص واحد، حتى المالك. أدخل هنا كلمة مرور '
      'قاعدة بيانات الإدارة. بعدها يدخل الشخص مرة واحدة برقمه السري ويختار '
      'كلمة مرور جديدة.';
  @override
  String get technicianResetAction => 'مسح كلمة المرور';
  @override
  String technicianResetDone(String name) =>
      'تم مسح كلمة مرور $name. يمكن الآن الدخول إلى وضع المسؤول بالرقم السري '
      'واختيار كلمة مرور جديدة.';
  @override
  String get technicianResetNobody =>
      'لا يوجد شخص نشط بهذا الاسم لديه كلمة مرور لمسحها.';
  @override
  String get clearPasswordAction => 'مسح كلمة المرور';
  @override
  String clearPasswordTitle(String name) =>
      'مسح كلمة مرور وضع المسؤول الخاصة بـ $name؟';
  @override
  String get clearPasswordConsequence =>
      'في المرة القادمة يكون الدخول إلى وضع المسؤول بالرقم السري، ثم اختيار '
      'كلمة مرور جديدة.';
  @override
  String get keepPassword => 'الإبقاء على كلمة المرور';
  @override
  String get passwordSetLabel => 'لديه كلمة مرور لوضع المسؤول';
  @override
  String get refusalOwnerPasswordIsTheirs =>
      'لا يمسح كلمة مرور المالك إلا الفني، من شاشة الدخول إلى وضع المسؤول، '
      'وبكلمة مرور قاعدة بيانات الإدارة.';
  @override
  String get actStaffPasswordSet => 'اختار كلمة مرور وضع المسؤول';
  @override
  String get actStaffPasswordCleared => 'مسح كلمة مرور وضع المسؤول';
  @override
  String adminLockedAfter(int minutes) =>
      'أُقفل وضع المسؤول بعد ${_arCount(minutes, 'دقيقة واحدة', 'دقيقتين', 'دقائق', 'دقيقة')} دون استخدام. سجّل الدخول مرة أخرى للمتابعة.';
  @override
  String get adminModeSettingsHint =>
      'كيف يُفتح وضع المسؤول على هذا الجهاز. الاختصار يفتح شاشة الدخول فقط. '
      'اسم المستخدم وكلمة المرور مطلوبان دائمًا.';
  @override
  String get adminLockAfter => 'الإقفال بعد';
  @override
  String adminMinutes(int minutes) => '$minutes دقيقة';
  @override
  String get adminShortcut => 'الاختصار';
  // ── end of the backup block ────────────────────────────────────
  @override
  String get backOfficePassword => 'كلمة مرور الإدارة';
  @override
  String get backOfficeUnreachable =>
      'لم تردّ قاعدة البيانات، فلا يمكن فتح الإدارة. ما زال البيع ممكنًا.';
  @override
  String get backOfficeRefused => 'رفضت قاعدة البيانات اتصال الإدارة.';
  @override
  String get checking => 'جارٍ التحقق…';

  @override
  String get addSomebody => 'إضافة شخص';
  @override
  String staffCount(int active, int total) => '$active نشط · $total في المجموع';
  @override
  String staffCountLicensed(int active, int total, int licensed) =>
      '$active من $licensed مرخّصة · $total في المجموع';
  @override
  String get notSaved => 'لم يُحفظ';
  @override
  String get close => 'إغلاق';
  @override
  String get settingsOrders => 'سجل الطلبات';
  @override
  String get settingsPrinter => 'الطابعة ودرج النقدية…';
  @override
  String get settingsWaiterDevices => 'أجهزة الويتر…';
  @override
  String get waiterDevicesTitle => 'أجهزة الويتر';
  @override
  String get waiterDevicesIntro =>
      'يسجّل الويتر الدخول إلى هذا الجهاز من هاتف أو تابلت لأخذ طلبات '
      'الطاولات. لا يمكنه تحصيل الدفع.';
  @override
  String get waiterDevicesUnavailable =>
      'أجهزة الويتر تتصل بالجهاز الرئيسي لهذا الفرع.';
  @override
  String get waiterLinkOn => 'يخدم أجهزة الويتر';
  @override
  String get waiterLinkOff => 'لا يخدم أجهزة الويتر';
  @override
  String get waiterLinkTurnOn => 'تشغيل';
  @override
  String get waiterLinkTurnOff => 'إيقاف';
  @override
  String get waiterLinkAddress => 'عنوان الجهاز';
  @override
  String get waiterSignInHelp =>
      'على الهاتف أدخل هذا العنوان، ثم اسم الويتر ورقمه السري. احذف أي هاتف '
      'لا تعرفه.';
  @override
  String get waiterDevicesNone => 'لم يسجّل أي جهاز الدخول بعد.';
  @override
  String get waiterCertificateTitle => 'شهادة الاتصال';
  @override
  String get waiterCertificateHelp =>
      'يعرض الهاتف هذه البصمة عند أول تسجيل دخول. أكّدها فقط إذا تطابقت. إن '
      'اختلفت فجهاز آخر هو الذي يجيب.';
  @override
  String get waiterDeviceRevoke => 'إلغاء';
  @override
  String get waiterDeviceRevoked => 'ملغى';
  @override
  String waiterDeviceLastSeen(String when) => 'آخر ظهور $when';
  @override
  String waiterLinkFailed(String error) =>
      'لا يمكن لأجهزة الويتر الاتصال بهذا الجهاز: $error';
  @override
  String get settingsAbout => 'حول XOrder POS';
  @override
  String get printerSettingsTitle => 'الطابعة ودرج النقدية';
  @override
  String get printerNoneChosen =>
      'لم تُختر طابعة. ابحث عن الطابعات على هذه الشبكة ثم اختر واحدة.';
  @override
  String get aboutBusiness => 'المنشأة';
  @override
  String get ownerRoleName => 'المالك';
  @override
  String get poweredBy => 'مدعوم من';
  @override
  String get aboutBranch => 'الفرع';
  @override
  String get aboutDevice => 'الجهاز';
  @override
  String aboutVersionLine(String version) => 'الإصدار $version';
  @override
  String get aboutTechnical => 'التفاصيل التقنية';
  @override
  String get aboutDeviceId => 'معرّف الجهاز';
  @override
  String get aboutDatabaseHost => 'خادم قاعدة البيانات';
  @override
  String get aboutCopyDeviceId => 'نسخ معرّف الجهاز';
  @override
  String get aboutCopied => 'تم النسخ';
  @override
  // The Latin run isolated (U+2066…U+2069) so the RTL line keeps it whole.
  String aboutCopyright(int year) =>
      '\u2066© $year XOrder\u2069. جميع الحقوق محفوظة.';
  @override
  String get aboutDatabase => 'قاعدة البيانات';
  @override
  String get paneSync => 'المزامنة';
  @override
  String get paneSyncBlurb => 'أين يرسل هذا الجهاز مبيعاته، وهل وصلت';
  @override
  String get syncOfflineTill =>
      'هذا الجهاز لا يرسل شيئًا إلى السحابة. المبيعات محفوظة فقط على خادم '
      'الفرع أدناه، فخذ نسخًا احتياطية.';
  @override
  String get syncBranchServer => 'خادم الفرع';
  @override
  String get heldSyncTitle => 'سجلات لم تُرسل';
  @override
  String get heldSyncBlurb =>
      'لم تُرسل هذه السجلات إلى XOrder. هي محفوظة هنا ولا تُحذف. أصلح المشكلة '
      'ثم اضغط «إعادة المحاولة».';
  @override
  String get heldSyncNone => 'لا توجد سجلات هنا.';
  @override
  String get heldSyncRetry => 'إعادة المحاولة';
  @override
  String get heldSyncReleased => 'سيُرسل في المزامنة التالية.';
  @override
  String get heldSyncNotYours => 'اطلب من المدير إعادة إرسال هذه السجلات.';
  @override
  String get heldSyncAttempts => 'المحاولات';
  @override
  String get heldSyncRetryFailed => 'لم يتغير شيء. حاول مرة أخرى.';
  @override
  String get heldKindSale => 'عملية بيع';
  @override
  String get heldKindShiftOpen => 'فتح وردية';
  @override
  String get heldKindShiftClose => 'إغلاق وردية';
  @override
  String get heldKindCashMovement => 'حركة نقدية';
  @override
  String get heldKindRefund => 'استرداد';
  @override
  String get heldKindCustomer => 'عميل';
  @override
  String get heldKindOther => 'سجل آخر';
  @override
  String get quarantineValidationFailed => 'وجد XOrder مشكلة في هذا السجل';
  @override
  String get quarantineIdempotencyPayloadMismatch =>
      'لدى XOrder نسخة مختلفة من هذا السجل';
  @override
  String get quarantineMenuItemNotFound =>
      'أحد الأصناف فيه لم يعد موجودًا على XOrder';
  @override
  String get quarantineBranchNotInTenant =>
      'هذا الفرع غير مرتبط بهذه المنشأة على XOrder';
  @override
  String get quarantineCustomerNotFound =>
      'العميل المذكور فيه غير موجود على XOrder';
  @override
  String get quarantineRefundExceedsSold => 'هذا الاسترجاع أكبر مما بيع';
  @override
  String get quarantineSaleNeverQueued => 'عملية البيع التي يتبعها لم تُرسل';
  @override
  String get quarantineRefundHasNoLines =>
      'لا يقبل XOrder الاسترجاع بمبلغ بعد. يُعاد إرساله مع كل مزامنة';
  @override
  String get quarantineTenderNotFromPlatform =>
      'مدفوع بطريقة دفع غير معدّة على XOrder';
  @override
  String get quarantineLocalSourceMissing =>
      'السجل الذي أُنشئ منه مفقود على هذا الجهاز';
  @override
  String get quarantineFreeBillSettleHeld =>
      'لا يقبل XOrder الحسابات المجانية بعد. يُعاد إرسالها مع كل مزامنة';
  @override
  String get quarantineFreeBillCheckChanged =>
      'حساب مجاني تغيّرت طاولته بعد ذلك. يقرر المدير المبلغ المستحق';
  @override
  String get quarantineUnknown => 'محتجز لسبب لا يعرفه هذا الإصدار';
  @override
  String get printerNotYours => 'تغيير الطابعة لمن يستطيع إدارة الأجهزة فقط.';
  @override
  String get printerSaved =>
      'تم الحفظ. يطبع هذا الجهاز هنا الآن وبعد إعادة التشغيل.';
  @override
  String get paneUser => 'المستخدم';
  @override
  String get paneUserBlurb => 'من في وضع المسؤول الآن';
  @override
  String get userNameLabel => 'الاسم';
  @override
  String get userRole => 'الدور';
  @override
  String get userNoRole => 'بلا دور، صلاحيات مباشرة فقط';
  @override
  String get userPermissions => 'الصلاحيات الممنوحة';
  @override
  String get userSeeRoles => 'عرض الأدوار';
  @override
  String get userExitHint => 'يغلق الإدارة ويعود إلى شاشة البيع.';
  @override
  String get paneReturns => 'المرتجعات';
  @override
  String get paneShifts => 'الورديات';
  @override
  String get paneWaiterShifts => 'ورديات النُدُل';
  @override
  String get paneSettlements => 'التسويات';
  @override
  String get panePrinterBlurb => 'طابعة الإيصالات ودرج النقدية في هذا الجهاز';
  @override
  String get paneAbout => 'حول XOrder';
  @override
  String get paneAboutBlurb => 'الإصدار وبيانات الجهاز وقاعدة البيانات';
  @override
  String get receiptPreviewAction => 'معاينة';
  @override
  String get receiptPreviewNote => 'معاينة فقط. لا يُطبع ولا يُسجَّل شيء.';
  @override
  String get paneUnits => 'الوحدات';
  @override
  String get paneUnitsBlurb => 'الوحدات التي يُعدّ ويُشترى بها المخزون';
  @override
  String get purchasingComesFromPlatform =>
      'المشتريات والموردون والوحدات والمخزون في لوحة تحكم XOrder على '
      'xorder.io. اطلب واستلم وادفع للموردين من هناك.';
  @override
  String get purchasingOnPlatformEntry => 'المشتريات والمخزون على xorder.io…';
  @override
  String get unitNew => 'إضافة وحدة';
  @override
  String get unitEdit => 'تعديل الوحدة';
  @override
  String get unitNameEn => 'الاسم';
  @override
  String get unitNameAr => 'الاسم بالعربية';
  @override
  String get unitCode => 'الرمز';
  @override
  String get unitCodeHelp =>
      'قصير، ولا يمكن تغييره بعد الحفظ. حروف إنجليزية صغيرة وأرقام، مثل kg أو '
      'tray أو box6.';
  @override
  String get unitEtaCode => 'رمز الوحدة لدى مصلحة الضرائب';
  @override
  String get unitEtaCodeHelp =>
      'ما تذكره الإيصالات الإلكترونية كوحدة بيع: EA قطعة، KGM كيلوجرام، '
      'LTR لتر.';
  @override
  String get unitAllowsFraction => 'تقبل الكسور';
  @override
  String get unitAllowsFractionHelp =>
      'فعّله لوحدات مثل الكيلو (12.5 كجم). اتركه مغلقًا لوحدات مثل العلبة.';
  @override
  String get unitFractionChip => 'كسور';
  @override
  String get unitActive => 'مستخدمة';
  @override
  String get unitRetired => 'غير مستخدمة';
  @override
  String get actUnitSaved => 'حفظ وحدة';
  @override
  String get paneItems => 'أصناف المخزون';
  @override
  String get paneItemsBlurb => 'كل ما تشتريه وتعدّه، على المنيو أو خارجه';
  @override
  String get itemNew => 'إضافة صنف';
  @override
  String get itemEdit => 'تعديل الصنف';
  @override
  String get itemName => 'الاسم';
  @override
  String get itemNameAr => 'الاسم بالعربية';
  @override
  String get itemUnit => 'يُعدّ بـ';
  @override
  String get itemOnMenu => 'على المنيو';
  @override
  String get itemOnMenuHint => 'غيّر اسمه وسعره من المنيو. هنا تحدد وحدته فقط.';
  @override
  String get itemsEmpty =>
      'لا توجد أصناف مخزون بعد. أضف ما تشتريه، مثل الفراخ أو الزيت أو الغاز.';
  @override
  String get fieldTrackStock => 'تتبّع المخزون';
  @override
  String get fieldTrackStockHint => 'فعّله لترى الكمية المتبقية.';
  @override
  String get actStockItemSaved => 'حفظ صنف مخزون';
  @override
  String get paneStock => 'المخزون المتاح';
  @override
  String get paneStockBlurb => 'كمية كل صنف في هذا الفرع، وقيمتها';
  @override
  String get stockColumnItem => 'الصنف';
  @override
  String get stockColumnOnHand => 'المتاح';
  @override
  String get stockColumnAvgCost => 'متوسط التكلفة';
  @override
  String get stockColumnValue => 'القيمة';
  @override
  String get stockNoCostNote =>
      'الأصناف المعلَّمة «بلا تكلفة» لا تدخل في الربح. استلم مخزونًا لها، أو '
      'حدّد تكلفتها هنا.';
  @override
  String stockExcludesUncosted(int count) =>
      'غير محسوب: ${_arCount(count, 'صنف واحد', 'صنفان', 'أصناف', 'صنفًا')} في المخزون بلا تكلفة.';
  @override
  String get stockSetCost =>
      'تحديد التكلفة';
  @override
  String get paneCustomers =>
      'العملاء';
  @override
  String get paneCustomersBlurb =>
      'كل من في السجل، وما اشتروه من هذا الفرع.';
  @override
  String get customersSearchHint =>
      'ابحث بالاسم أو الهاتف';
  @override
  String get customersNone =>
      'لا يوجد عملاء بعد. أضف العميل من شاشة البيع عند تسجيل طلبه.';
  @override
  String get customersNoMatch =>
      'لا يوجد عميل مطابق.';
  @override
  String get customersColumnCustomer =>
      'العميل';
  @override
  String get customersColumnOrders =>
      'الطلبات';
  @override
  String get customersColumnSpent =>
      'المنفق';
  @override
  String get customersColumnLast =>
      'آخر طلب';
  @override
  String get customersNever =>
      'لم يطلب';
  @override
  String get customersDetailAverage =>
      'متوسط الطلب';
  @override
  String get customersDetailRefunded =>
      'المسترد';
  @override
  String get customersDetailRecent =>
      'آخر الطلبات';
  @override
  String get customersNoOrders =>
      'لا طلبات من هذا الفرع بعد.';
  @override
  String get customersPhone =>
      'الهاتف';
  @override
  String get customersEmail =>
      'البريد الإلكتروني';
  @override
  String get customersAddress =>
      'العنوان';
  @override
  String get customersNote =>
      'ملاحظة';
  @override
  String get customersBranchOnly =>
      'الطلبات والمنفق لهذا الفرع فقط، وبعد خصم المسترد.';
  @override
  String get financeProfitLoss =>
      'الأرباح والخسائر';
  @override
  String get financeProfitLossBlurb =>
      'الإيراد وتكلفة البضاعة والمصروفات للفترة. نفس أرقام التقارير والمالية.';
  @override
  String get plSales =>
      'المبيعات بعد الخصومات والمرتجعات';
  @override
  String get plTax =>
      'الضريبة المحصّلة بعد المرتجعات';
  @override
  String get plRevenue =>
      'الإيراد';
  @override
  String get plCostOfGoods =>
      'تكلفة البضاعة المباعة';
  @override
  String get plGrossProfit =>
      'مجمل الربح';
  @override
  String get plGrossProfitPartial =>
      'مجمل الربح، قبل الأصناف بلا تكلفة';
  @override
  String get plExpenses =>
      'مصروفات مدفوعة من الدرج';
  @override
  String get plOperatingResult =>
      'نتيجة التشغيل';
  @override
  String get plOperatingResultPartial =>
      'نتيجة التشغيل، قبل الأصناف بلا تكلفة';
  @override
  String get plLeavesOut =>
      'غير مشمول في هذا الكشف';
  @override
  String get plCaveatNoCost =>
      'بعض الأصناف بلا تكلفة، فمجمل الربح الحقيقي أقل من المعروض.';
  @override
  String get plCaveatSupplier =>
      'مدفوعات الموردين لا تُخصم هنا. البضاعة تُحتسب تكلفة عند بيعها. '
      'والتغليف والغاز وما شابههما لا تُحتسب أيضًا.';
  @override
  String get plCaveatRent =>
      'الإيجار والرواتب وتكاليف التشغيل الأخرى غير محتسبة. لا يمكن تسجيلها '
      'هنا بعد.';
  @override
  String get plCaveatService => 'المبيعات تشمل أي رسوم خدمة.';
  @override
  String get plPaidToSuppliers =>
      'المدفوع للمورّدين في الفترة، للاطلاع';
  @override
  String get plSuppliersUnread =>
      'لا يمكن عرض مدفوعات المورّدين على هذا الجهاز.';
  @override
  String plMargin(String share) => 'الهامش $share';
  @override
  String plCostedShare(String share) => '$share من المبيعات لها تكلفة';
  @override
  String get stockOpeningCostField =>
      'التكلفة للوحدة';
  @override
  String get stockOpeningCostHint =>
      'أدخل تكلفة الوحدة. ستدخل المبيعات الجديدة في الربح. لا تتغير المبيعات '
      'السابقة ولا الكمية.';
  @override
  String get refusalOpeningCostNotPositive =>
      'يجب أن تكون التكلفة أكبر من صفر.';
  @override
  String get refusalOpeningCostAlreadyCosted =>
      'هذا الصنف له تكلفة بالفعل. لا يمكنك تغييرها هنا.';
  @override
  String get refusalOpeningCostItemUnknown =>
      'هذا الصنف لا يُتابَع في المخزون، فلا يمكن تحديد تكلفته.';
  @override
  String get actStockCostSet =>
      'تحديد أول تكلفة لصنف';
  @override
  String stockOpeningCostTitle(String item) => 'تكلفة $item';
  @override
  String stockTotalValue(String amount) => 'قيمة المخزون: $amount';
  @override
  String get stockEmpty =>
      'لا شيء يُعدّ بعد. أضف ما تشتريه في أصناف المخزون، ثم استلم توريدة.';
  @override
  String get purchaseUnit => 'الوحدة';
  @override
  String purchaseAddAsItem(String name) => 'إضافة «$name» كصنف جديد';
  @override
  String get you => 'أنت';
  @override
  String extraCapabilities(int count) => '+$count إضافية';
  @override
  String get resetPin => 'إعادة ضبط الرقم السري';
  @override
  String newPinFor(String name) => 'رقم سري جديد لـ $name';
  @override
  String get disable => 'إيقاف';
  @override
  String get enable => 'تفعيل';
  @override
  String get noRole => 'بلا دور';
  @override
  String get fieldName => 'الاسم';
  @override
  String get fieldUsername => 'اسم المستخدم';
  @override
  String get fieldPin => 'الرقم السري';
  @override
  String get fieldRole => 'الدور';
  @override
  String get usersKpiStaff => 'المستخدمون';
  @override
  String get usersKpiActive => 'النشطون';
  @override
  String usersActiveShare(int percent) => '$percent% من كل الحسابات';
  @override
  String get usersKpiShifts => 'الورديات الحالية';
  @override
  String get usersKpiShiftsNote => 'أدراج مفتوحة على أجهزة هذا الفرع';
  @override
  String get usersKpiRoles => 'الأدوار';
  @override
  String get staffStatusAll => 'الكل';
  @override
  String get staffStatusActive => 'نشط';
  @override
  String get staffStatusDisabled => 'موقوف';
  @override
  String get usersAllRoles => 'كل الأدوار';
  @override
  String get usersSearchHint => 'الاسم أو اسم المستخدم';
  @override
  String get usersColumnStatus => 'الحالة';
  @override
  String get usersColumnLastShift => 'آخر وردية';
  @override
  String get usersOnShiftNow => 'في وردية الآن';
  @override
  String get usersNeverOnShift => 'لم يفتح وردية';
  @override
  String get usersNoneMatch =>
      'لا أحد يطابق هذه التصفية. امسح البحث أو اختر دوراً آخر.';
  @override
  String get manageRoles => 'إدارة الأدوار';
  @override
  String get roleMatrixTitle => 'ما يسمح به كل دور';
  @override
  String get roleMatrixNote =>
      'ما يسمح به كل دور. لرؤية استثناءات شخص، افتح صلاحياته.';
  @override
  String get add => 'إضافة';
  @override
  String get setPin => 'تعيين الرقم السري';
  @override
  String get nameAndUsernameRequired => 'أدخل الاسم واسم المستخدم معًا.';
  @override

  @override
  String get noRolesYet =>
      'لا توجد أدوار على خادم هذا الفرع بعد. شغّل bin/pos_migrate.dart '
      'لإنشائها.';
  @override
  String permissionCount(int held, int total) => '$held من $total صلاحية';
  @override
  String get createdByInstaller => ' · أنشأه المُثبِّت';
  @override
  String get discard => 'تجاهل';
  @override
  String get save => 'حفظ';

  @override
  String get nothingRecordedYet =>
      'لم يُسجَّل شيء بعد. تظهر هنا تغييرات الموظفين والأدوار والأسعار '
      'والإعدادات.';
  @override
  String approvedByLine(String actor, String approver) =>
      '$actor، بموافقة $approver';

  @override
  String get supervisorApproval => 'موافقة مشرف';
  @override
  String get notPermittedTitle => 'غير مسموح';
  @override
  String notPermittedBody(String capability) =>
      'تحتاج صلاحية «$capability». لا يمكن لمشرف الموافقة عليها هنا. يضيفها '
      'المدير من الإدارة ← المستخدمون.';

  @override
  String get menuComesFromPlatform => 'المنيو على هذا الجهاز يأتي من XOrder.';
  @override
  String menuSummary(int categories, int items) =>
      '$categories قسم · $items صنف';
  @override
  String get noCategoriesYet => 'لا توجد أقسام بعد. أضف قسماً ثم أضف ما فيه.';
  @override
  String get nothingInCategoryYet => 'لا شيء في هذا القسم بعد.';
  @override
  String sectionItemCount(int count) => '$count صنف';
  @override
  String get paneSectionsBlurb =>
      'أضف أقسام المنيو أو غيّر أسماءها أو أزلها. أضف الأصناف من صفحة المنيو.';
  @override
  String get addCategory => 'إضافة قسم';
  @override
  String get addItem => 'إضافة صنف';
  @override
  String get rename => 'إعادة تسمية';
  @override
  String get takeOffTheRail => 'إخفاء من الشريط';
  @override
  String get putBackOnTheRail => 'إظهار في الشريط';
  @override
  String deleteSectionTitle(String name) => 'حذف القسم «$name»؟';
  @override
  String get edit => 'تعديل';
  @override
  String get offSale => 'إيقاف البيع';
  @override
  String get backOnSale => 'إعادة للبيع';
  @override
  String get newCategory => 'قسم جديد';
  @override
  String get renameCategory => 'إعادة تسمية القسم';
  @override
  String get newItem => 'صنف جديد';
  @override
  String get editItem => 'تعديل الصنف';
  @override
  String get fieldNameArabic => 'الاسم بالعربية';
  @override
  String get fieldPrice => 'السعر';
  @override
  String get fieldSku => 'رمز الصنف';
  @override
  String optionalField(String label) => '$label · اختياري';
  @override
  String get fieldOfferPrice => 'سعر العرض';
  @override
  String get rateIsNotANumber => 'يجب أن تكون النسبة رقمًا وليست أقل من صفر.';
  @override
  String get priceIsNotANumber => 'السعر ليس رقماً.';
  @override
  String get offerPriceIsNotANumber => 'سعر العرض ليس رقماً.';

  @override
  String get extrasTitle => 'مكتبة الإضافات';
  @override
  String get extrasSubtitle =>
      'مجموعات خيارات تستخدمها على أي صنف. أي تغيير هنا يسري على كل صنف '
      'يستخدم المجموعة.';
  @override
  String get extrasNew => 'إضافة';
  @override
  String get extrasEdit => 'تعديل الإضافة';
  @override
  String get extrasNone =>
      'لا توجد إضافات مشتركة بعد. أنشئ واحدة لإعادة استخدامها عبر الأصناف.';
  @override
  String extrasUsedBy(int n) => '$n صنف';
  @override
  String get extrasNotUsed => 'غير مستخدمة بعد';
  @override
  String extrasDeleteWarning(int n) =>
      'حذف هذه الإضافة؟ ستُزال من ${_arCount(n, 'صنف واحد', 'صنفين', 'أصناف', 'صنفًا')}.';
  @override
  String extrasOptionsSummary(int n) => '$n خيار';
  @override
  String get extrasApplyTo => 'تنطبق على';
  @override
  String get extrasScopeItems => 'أصناف محددة';
  @override
  String get extrasScopeItemsHint => 'اربطها بالأصناف من صفحة كل صنف.';
  @override
  String get extrasScopeCategories => 'تصنيفات';
  @override
  String get extrasScopeAll => 'كل الأصناف';
  @override
  String get extrasPickCategories => 'اختر التصنيفات';
  @override
  String extrasAppliesCategories(int n) => '$n تصنيف';
  @override
  String get extrasLibraryNameEn => 'الاسم في قائمتك (إنجليزي)';
  @override
  String get extrasLibraryNameAr => 'الاسم في قائمتك (عربي)';
  @override
  String get extrasLibraryNameHint =>
      'به تجد هذه المجموعة هنا. لا يراه إلا أنت.';
  @override
  String get extrasMenuNameEn => 'عنوان المنيو (إنجليزي)';
  @override
  String get extrasMenuNameAr => 'عنوان المنيو (عربي)';
  @override
  String get extrasLibraryName => 'الاسم في قائمتك';
  @override
  String get extrasMenuName => 'عنوان المنيو';
  @override
  String get extrasMenuNamePlaceholder => 'مثال: اختر الحجم';
  @override
  String get extrasMenuNameHint =>
      'ما يراه العميل فوق الاختيارات. اتركه فارغًا لاستخدام الاسم أعلاه.';
  @override
  String extrasShownAs(String name) => 'في المنيو: $name';
  @override
  String get itemOptions => 'الخيارات والإضافات';
  @override
  String get itemNoOptions =>
      'لا توجد مجموعات خيارات. أضف واحدة للأحجام أو الإضافات أو "بدون…".';
  @override
  String get itemAddGroup => 'إضافة مجموعة';
  @override
  String get itemGroupNameEn => 'اسم المجموعة (مثال: الحجم)';
  @override
  String get itemGroupNameAr => 'اسم المجموعة';
  @override
  String get itemRequired => 'مطلوب';
  @override
  String get itemVariant => 'الحجم / النوع';
  @override
  String get itemVariantHint =>
      'كل خيار يحدد السعر، مثل صغير ووسط وكبير. يجب على العميل اختيار واحد. '
      'الأول هو الافتراضي.';
  @override
  String get itemPricedBySize =>
      'السعر يأتي من الأحجام أدناه. لتغيير السعر أعلاه، عدّل أول حجم.';
  @override
  String get itemDefaultSize => 'افتراضي';
  @override
  String get itemOptionDiscount => 'عرض';
  @override
  String get itemOptionDiscountHint =>
      'سعر عرض اختياري لهذا الحجم. يجب أن يكون أقل من السعر. يرى العميل السعر '
      'القديم مشطوبًا.';
  @override
  String get itemMaxSelect => 'أقصى اختيار';
  @override
  String get itemOptionEn => 'الخيار (إنجليزي)';
  @override
  String get itemOptionAr => 'الخيار';
  @override
  String get itemAddOption => 'إضافة خيار';
  @override
  String get itemAddFromLibrary => 'إضافة من المكتبة';
  @override
  String get itemFromLibrary => 'من المكتبة';
  @override
  String get itemLibraryEmpty =>
      'لا توجد إضافات مشتركة بعد. أنشئها من صفحة الإضافات.';
  @override
  String get itemManageLibrary => 'إدارة الإضافات';
  @override
  String get deleteLabel => 'حذف';
  @override
  String get deleteConfirmGeneric => 'هل أنت متأكد من الحذف؟';
  @override
  String get savingLabel => 'جارٍ الحفظ…';

  @override
  String get combosTitle =>
      'الكومبو';
  @override
  String get combosSubtitle => 'وجبات بسعر واحد من أصناف المنيو.';
  @override
  String get combosNew =>
      'كومبو جديد';
  @override
  String get combosEdit =>
      'تعديل الكومبو';
  @override
  String get combosNone =>
      'لا توجد كومبوهات بعد.';
  @override
  String get comboName =>
      'الاسم';
  @override
  String get comboPrice =>
      'السعر';
  @override
  String get comboCategory =>
      'القسم';
  @override
  String get comboSku =>
      'الرمز (SKU)';
  @override
  String get comboAvailable => 'متاح على الجهاز';
  @override
  String get comboAvailableHint =>
      'أوقفه لعدم بيعه. لا تتغير المبيعات السابقة.';
  @override
  String get comboChoices =>
      'الاختيارات';
  @override
  String get comboAddGroup =>
      '+ إضافة اختيار';
  @override
  String get comboGroupName =>
      'اسم الاختيار، مثال: اختر مشروبًا';
  @override
  String get comboMinSelect =>
      'الأدنى';
  @override
  String get comboMaxSelect =>
      'الأقصى';
  @override
  String get comboAddOption =>
      '+ إضافة صنف';
  @override
  String get comboOptionProduct =>
      'الصنف';
  @override
  String get comboOptionDelta =>
      'الزيادة';
  @override
  String get comboRemove =>
      'حذف';
  @override
  String get comboRetired =>
      'متوقف';
  @override
  String get refusalComboNameMissing =>
      'اكتب اسمًا للكومبو. يراه المطبخ على الطلب.';
  @override
  String get refusalComboCategoryMissing => 'اختر قسمًا للكومبو.';
  @override
  String get refusalComboPriceNegative =>
      'سعر الكومبو لا يمكن أن يكون أقل من صفر.';
  @override
  String get refusalComboNoGroups =>
      'أضف اختيارًا واحدًا على الأقل إلى الكومبو.';
  @override
  String get refusalComboGroupNameMissing =>
      'اكتب اسمًا لكل اختيار، ليعرف الكاشير ما يسأل عنه.';
  @override
  String get refusalComboGroupEmpty =>
      'أضف صنفًا واحدًا على الأقل إلى كل اختيار.';
  @override
  String get refusalComboSelectionRange =>
      'لا يمكن أن يكون الأدنى أكبر من الأقصى، ويجب أن يكون الأقصى 1 على الأقل.';
  @override
  String get refusalComboMinAboveOptions =>
      'الاختيار يطلب أصنافًا أكثر مما يعرضه.';
  @override
  String get refusalComboDuplicateOption =>
      'الصنف نفسه مكرر في اختيار واحد.';
  @override
  String get refusalComboDeltaNegative =>
      'الزيادة لا يمكن أن تكون أقل من صفر.';
  @override
  String get refusalComboCategoryUnknown =>
      'هذا القسم لم يعد موجودًا. اختر قسمًا آخر.';
  @override
  String get refusalComboTaxGroupUnknown =>
      'نسبة الضريبة هذه لم تعد موجودة.';
  @override
  String get refusalComboProductUnknown =>
      'أحد أصناف الكومبو لم يعد موجودًا في المنيو.';
  @override
  String get refusalComboSkuTaken =>
      'كومبو آخر يستخدم هذا الرمز بالفعل.';
  @override
  String comboGroupsSummary(int groups, int options) => '$groups اختيار · $options صنف';

  @override
  String get refusalGroupNameMissing => 'اكتب اسمًا لمجموعة الخيارات.';
  @override
  String get refusalGroupScopeNeedsLibrary =>
      'مجموعات المكتبة وحدها يمكن أن تنطبق على تصنيفات كاملة أو على كل '
      'الأصناف.';
  @override
  String get refusalGroupCategoriesMissing =>
      'المجموعة المخصصة لتصنيفات محددة تحتاج إلى تصنيف واحد على الأقل.';
  @override
  String refusalGroupChoicesOutOfRange(int max) =>
      'تسمح المجموعة بعدد اختيارات من 1 إلى $max.';
  @override
  String get refusalGroupNegativeCounts =>
      'لا يمكن أن يقل الحد الأدنى أو عدد الخيارات المجانية عن صفر.';
  @override
  String get refusalGroupNeedsMoreThanAllows =>
      'لا يمكن أن تطلب المجموعة اختيارات أكثر مما تسمح به.';
  @override
  String refusalGroupTooManyOptions(int max) =>
      'تتسع المجموعة لـ $max خياراً على الأكثر.';
  @override
  String get refusalGroupRequiredButEmpty =>
      'المجموعة المطلوبة تحتاج إلى خيار واحد على الأقل. بدونه لا يمكن بيع '
      'الصنف.';
  @override
  String get refusalOptionNameMissing => 'كل خيار يحتاج إلى اسم.';
  @override
  String get refusalOptionTwice => 'الخيار نفسه موجود في هذه المجموعة مرتين.';
  @override
  String get refusalOptionNegativePrice =>
      'لا يمكن أن يكون سعر الخيار أقل من صفر.';
  @override
  String get refusalOptionSaleNotBelowPrice =>
      'سعر العرض يجب أن يكون أقل من السعر العادي للحجم.';
  @override
  String get refusalGroupTwice => 'المجموعة نفسها موجودة على هذا الصنف مرتين.';
  @override
  String get refusalGroupTypedOnAnotherItem =>
      'هذه المجموعة تخص صنفًا آخر. أضفها إلى المكتبة لاستخدامها على أكثر من '
      'صنف.';
  @override
  String refusalGroupNotInLibrary(String name) =>
      '«$name» تخص صنفًا واحدًا. أضفها إلى المكتبة لاستخدامها على أكثر من صنف.';
  @override
  String refusalGroupAlreadyReaches(String name) =>
      '«$name» موجودة على هذا الصنف تلقائيًا بالفعل.';
  @override
  String refusalGroupSecondSizes(int count, String names) =>
      'للصنف مجموعة أحجام واحدة فقط. هذا الصنف سيكون له $count: $names. أبقِ '
      'واحدة.';
  @override
  String refusalGroupWouldGiveSecondSizes(String item) =>
      '«$item» له أحجام بالفعل، وللصنف مجموعة أحجام واحدة فقط. أزل الأحجام '
      'الحالية أولًا.';
  @override
  String get refusalGroupBelongsToOneItem =>
      'هذه المجموعة تخص صنفاً واحداً. عدّلها من الصنف نفسه.';
  @override
  String get refusalGroupBelongsToLibrary =>
      'هذه المجموعة في المكتبة. عدّلها هناك. سيتغير كل صنف يستخدمها.';
  @override
  String get refusalGroupForeignOption => 'أحد هذه الخيارات يخص مجموعة أخرى.';
  @override
  String get refusalGroupForeignCategory =>
      'أحد هذه التصنيفات ليس في هذا المنيو.';

  @override
  String get refusalItemNameMissing => 'الصنف يحتاج إلى اسم.';
  @override
  String get refusalOfferAbovePrice => 'سعر العرض أعلى من السعر العادي.';
  @override
  String get refusalCategoryNameMissing => 'التصنيف يحتاج إلى اسم.';
  @override
  String get refusalSkuTaken => 'صنف آخر يستخدم رمز الصنف هذا بالفعل.';
  @override
  String get refusalCategoryUnavailable =>
      'اختر قسمًا نشطًا. هذا القسم مؤرشف أو لم يعد موجودًا.';
  @override
  String get refusalCategoryHasItems =>
      'في هذا القسم أصناف، لذلك لا يمكن حذفه. أوقفه بدلًا من ذلك.';
  @override
  String get refusalSaveFailed => 'تعذّر حفظ هذا الصنف. راجعه وحاول مرة أخرى.';
}

/// Makes [AppStrings] reachable from a [BuildContext], and tells Flutter which
/// locales the app actually has words for.
class AppLocalizations extends LocalizationsDelegate<AppStrings> {
  const AppLocalizations();

  static const supportedLocales = [Locale('en'), Locale('ar')];

  @override
  bool isSupported(Locale locale) =>
      supportedLocales.any((l) => l.languageCode == locale.languageCode);

  @override
  Future<AppStrings> load(Locale locale) async => AppStrings.of(locale);

  @override
  bool shouldReload(AppLocalizations old) => false;
}

extension AppStringsContext on BuildContext {
  /// The till's words, in the language it was set up in.
  ///
  /// Falls back to English rather than throwing when no delegate is above this
  /// context — a dialog pushed onto a bare test harness should still render.
  AppStrings get strings =>
      Localizations.of<AppStrings>(this, AppStrings) ?? const EnStrings();
}
