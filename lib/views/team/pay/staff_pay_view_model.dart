import 'package:hamrash_admin/api/models/organization_models/member_school.dart';
import 'package:hamrash_admin/api/models/pay/bank.dart';
import 'package:hamrash_admin/api/models/pay/payout_account.dart';
import 'package:hamrash_admin/api/models/pay/staff_pay.dart';
import 'package:hamrash_admin/api/models/pay/staff_salary.dart';
import 'package:hamrash_admin/api/services/bank_services/bank_service.dart';
import 'package:hamrash_admin/api/services/supabase_services/pay_service.dart';
import 'package:hamrash_admin/api/services/supabase_services/supabase_refusal.dart';
import 'package:hamrash_admin/core/utils/app_date_format.dart';
import 'package:hamrash_admin/core/utils/money_format.dart';
import 'package:hamrash_admin/singleton_locator/locator.dart';
import 'package:hamrash_admin/viewModel/base_view_model.dart';

/// One line of what removing an account changes: a loss (red cross) or
/// something that stays (tick).
class PayEffect {
  const PayEffect(this.text, {required this.isLoss});

  final String text;
  final bool isLoss;
}

/// 9.45 · One staff member's Pay card: the monthly salary and up to two
/// payout accounts, one primary and one backup. Only the owner and the
/// bursar get this at all ([MemberSchool.canSeePay]); whether they may
/// change it is the database's answer ([canEdit]), and it is no for the
/// bursar looking at their own pay.
///
/// Every save returns the reason it failed (the database's own words for a
/// refusal), or null when it worked, and refreshes the card.
class StaffPayViewModel extends BaseViewModel {
  StaffPayViewModel({
    required this.school,
    required this.staffId,
    this.staffName = '',
    PayService? pay,
    BankService? banks,
  }) : _payOverride = pay,
       _banksOverride = banks;

  final MemberSchool school;
  final String staffId;

  /// "Ngozi Eze", for the sheets and the confirm. Set by the page once the
  /// record has loaded.
  String staffName;

  /// "Teacher · KCL/STF/0002" and their photo, for the pay history's person
  /// row. Set by the page with [staffName].
  String staffMeta = '';
  String? staffPhotoUrl;

  final PayService? _payOverride;
  final BankService? _banksOverride;

  PayService get _pay => _payOverride ?? locator<PayService>();
  BankService get _bankService => _banksOverride ?? locator<BankService>();

  StaffPay? _data;
  Object? _error;
  bool _loading = true;
  List<Bank> _banks = const [];

  StaffPay? get data => _data;
  Object? get error => _error;

  /// The first read is running (or hasn't started).
  bool get loading => _loading;

  /// The card has something to show.
  bool get ready => _data != null;

  /// The viewer may change this person's pay.
  bool get canEdit => _data?.canEdit ?? false;

  StaffSalary? get salary => _data?.salary;
  StaffSalary? get nextSalary => _data?.nextSalary;
  List<PayoutAccount> get accounts => _data?.accounts ?? const [];

  /// The bank list once it has loaded (empty before), for logos.
  List<Bank> get banks => _banks;
  PayoutAccount? get primary => _data?.primary;
  PayoutAccount? get backup => _data?.backup;

  /// 9.29 / 9.53 · The "Pay history" row shows once there is a salary or a
  /// past account to read.
  bool get hasHistory => _data?.hasHistory ?? false;

  /// "4 salaries · 2 past accounts".
  String get historySummary => _data?.historySummary ?? '';

  /// "Add a backup account" shows only for someone who may change pay, once
  /// there is a primary and no backup yet. Two accounts is the most there
  /// can be.
  bool get showAddBackup => canEdit && accounts.length == 1;

  /// The small note under the cards, once there are two accounts.
  bool get showFootnote => accounts.length == StaffPay.maxAccounts;

  static const footnote =
      'Salary is paid into the primary account. The backup is kept on file.';

  /// The lock note beside the "Pay" title. The bursar's own page and the
  /// owner's say who else can see it.
  String get lockNote => school.canEditSchool
      ? 'Only the owner and bursar see this'
      : 'Only you and the owner see this';

  /// "Monthly salary · from 1 Sep 2026", or "Monthly salary" before one is
  /// set.
  String get salaryCaption {
    final current = salary;
    return current == null
        ? 'Monthly salary'
        : 'Monthly salary · from ${AppDateFormat.dayMonthYear(current.effectiveFrom)}';
  }

  /// "₦185,000", or null when no salary is in effect.
  String? get salaryAmount {
    final current = salary;
    return current == null ? null : MoneyFormat.naira(current.monthlyGross);
  }

  /// "Then ₦200,000 from 1 Jan 2027" when a change is scheduled.
  String? get nextSalaryNote {
    final next = nextSalary;
    return next == null
        ? null
        : 'Then ${MoneyFormat.naira(next.monthlyGross)} from '
              '${AppDateFormat.dayMonthYear(next.effectiveFrom)}';
  }

  /// 9.50 / 9.50a · "Remove the GTBank account?"
  String removeTitle(PayoutAccount account) =>
      'Remove the ${account.bankName} account?';

  /// 9.50 / 9.50a · What the confirm says under the title.
  String removeMessage(PayoutAccount account) => account.isPrimary
      ? '${account.spacedNumber} is their primary account. Their pay history '
            'keeps a record of it.'
      : "${account.spacedNumber} comes off $staffName's pay details. Their "
            'pay history keeps a record of it.';

  /// 9.50 / 9.50a · What changes. Removing the backup leaves salary going to
  /// the primary; removing the primary promotes the backup, and with no
  /// backup there is nowhere to pay.
  List<PayEffect> removeEffects(PayoutAccount account) {
    final other = account.isPrimary ? backup : primary;
    if (!account.isPrimary) {
      return [
        PayEffect('$staffName no longer has a backup account', isLoss: true),
        if (other != null)
          PayEffect(
            'Salary keeps going to ${other.bankName}, the primary account',
            isLoss: false,
          ),
      ];
    }
    if (other == null) {
      return [
        PayEffect(
          '$staffName has no account for salary to go to',
          isLoss: true,
        ),
      ];
    }
    return [
      PayEffect('$staffName no longer has a backup account', isLoss: true),
      PayEffect(
        '${other.bankName} becomes the primary account and salary goes there',
        isLoss: false,
      ),
    ];
  }

  /// "012 ••• 4821 · Ngozi Eze".
  String accountLine(PayoutAccount account) =>
      '${account.maskedNumber} · ${account.accountName}';

  /// The bank from the list, for its logo. Null until the list has loaded
  /// or when the bank isn't on it.
  Bank? bankFor(PayoutAccount account) {
    final saved = Bank(name: account.bankName, code: account.bankCode);
    for (final bank in _banks) {
      if (bank.isSame(saved)) return bank;
    }
    return null;
  }

  /// The bank on [account] as a [Bank], from the list when it is there.
  Bank bankOf(PayoutAccount account) =>
      bankFor(account) ?? Bank(name: account.bankName, code: account.bankCode);

  /// The bank list, A–Z; reads it the first time. Throws when it can't be
  /// read, so the picker can say so.
  Future<List<Bank>> loadBanks() async {
    final banks = await _bankService.banks();
    if (!isDisposed && _banks.isEmpty) {
      _banks = banks;
      notifyListeners();
    }
    return banks;
  }

  Future<void> load() async {
    _error = null;
    _loading = true;
    notifyListeners();
    try {
      await _fetch();
    } catch (error, stackTrace) {
      _error = error;
      await handleError(
        error,
        stackTrace: stackTrace,
        context: 'StaffPay.load',
        showErrorModal: false,
      );
    }
    _loading = false;
    if (!isDisposed) notifyListeners();
  }

  /// Pull to refresh: keeps the card and doesn't throw (the page's own
  /// refresh reports failures).
  Future<void> refresh() async {
    try {
      await _fetch();
      _error = null;
    } catch (error, stackTrace) {
      await handleError(
        error,
        stackTrace: stackTrace,
        context: 'StaffPay.refresh',
        showErrorModal: false,
      );
    }
    if (!isDisposed) notifyListeners();
  }

  Future<void> _fetch() async {
    _data = await _pay.getStaffPay(staffId);
    // Logos for the accounts on file; the card shows initials until then.
    if ((_data!.accounts.isNotEmpty || _data!.pastAccounts.isNotEmpty) &&
        _banks.isEmpty) {
      loadBanks().then<void>((_) {}, onError: (Object _) {});
    }
  }

  /// Adds a salary (`set_staff_salary`).
  Future<String?> setSalary({required double amount, required DateTime from}) =>
      _save(
        () => _pay.setSalary(
          staffId: staffId,
          monthlyGross: amount,
          effectiveFrom: from,
        ),
        "Couldn't save the salary. Try again.",
        'StaffPay.setSalary',
      );

  /// Adds an account: the first becomes the primary, the second the backup.
  Future<String?> addAccount({
    required Bank bank,
    required String accountNumber,
    required String accountName,
  }) => _save(
    () => _pay.addAccount(
      staffId: staffId,
      bankCode: bank.code,
      bankName: bank.name,
      accountNumber: accountNumber,
      accountName: accountName,
    ),
    "Couldn't add the account. Try again.",
    'StaffPay.addAccount',
  );

  /// Changes an account. The database keeps the old one in the history and
  /// gives the new one a new id.
  Future<String?> changeAccount(
    PayoutAccount account, {
    required Bank bank,
    required String accountNumber,
    required String accountName,
  }) => _save(
    () => _pay.updateAccount(
      accountId: account.id,
      bankCode: bank.code,
      bankName: bank.name,
      accountNumber: accountNumber,
      accountName: accountName,
    ),
    "Couldn't change the account. Try again.",
    'StaffPay.changeAccount',
  );

  /// Makes the backup the primary (the primary becomes the backup).
  Future<String?> makePrimary(PayoutAccount account) => _save(
    () => _pay.makePrimary(account.id),
    "Couldn't change the primary account. Try again.",
    'StaffPay.makePrimary',
  );

  /// Removes an account. Removing the primary promotes the backup.
  Future<String?> removeAccount(PayoutAccount account) => _save(
    () => _pay.removeAccount(account.id),
    "Couldn't remove the account. Try again.",
    'StaffPay.removeAccount',
  );

  Future<String?> _save(
    Future<Object?> Function() action,
    String fallback,
    String context,
  ) async {
    try {
      await action();
      await _fetch().catchError((_) {});
      return null;
    } catch (error, stackTrace) {
      await handleError(
        error,
        stackTrace: stackTrace,
        context: context,
        showErrorModal: false,
      );
      // The refusal may mean the card is out of date ("already removed").
      await _fetch().catchError((_) {});
      return messageFor(error, fallback);
    } finally {
      if (!isDisposed) notifyListeners();
    }
  }

  static String messageFor(Object error, String fallback) =>
      error is SupabaseRefusal ? error.message : fallback;
}
