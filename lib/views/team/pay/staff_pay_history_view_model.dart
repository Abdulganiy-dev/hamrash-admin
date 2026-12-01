import 'package:hamrash_admin/api/models/pay/bank.dart';
import 'package:hamrash_admin/api/models/pay/payout_account.dart';
import 'package:hamrash_admin/api/models/pay/staff_pay.dart';
import 'package:hamrash_admin/api/models/pay/staff_salary.dart';
import 'package:hamrash_admin/api/services/bank_services/bank_service.dart';
import 'package:hamrash_admin/core/utils/app_date_format.dart';
import 'package:hamrash_admin/core/utils/money_format.dart';
import 'package:hamrash_admin/singleton_locator/locator.dart';
import 'package:hamrash_admin/viewModel/base_view_model.dart';

/// One salary on the timeline, worded.
class SalaryEntry {
  const SalaryEntry({
    required this.id,
    required this.status,
    required this.amount,
    required this.dateLine,
    required this.caption,
  });

  final String id;
  final SalaryStatus status;

  /// "₦185,000".
  final String amount;

  /// "From 1 Jan 2027", "1 Jan 2026 – 31 Aug 2026", with
  /// " · Starting salary" on the first one ever.
  final String dateLine;

  /// "Set by Amaka Okafor · 28 Aug 2026".
  final String caption;

  /// The chip's words: Upcoming, Current, Corrected; none for a past salary.
  String? get chip => switch (status) {
    SalaryStatus.upcoming => 'Upcoming',
    SalaryStatus.current => 'Current',
    SalaryStatus.superseded => 'Corrected',
    SalaryStatus.past => null,
  };
}

/// One removed or changed account, worded.
class PastAccountEntry {
  const PastAccountEntry({
    required this.account,
    required this.chip,
    required this.line,
    required this.caption,
  });

  final PayoutAccount account;

  /// "Changed" or "Removed".
  final String chip;

  /// "069 ••• 1123 · Ngozi Eze · was primary".
  final String line;

  /// "Changed by Amaka Okafor · 3 Mar 2026".
  final String caption;
}

/// 9.53 · A staff member's pay history: every salary they have had, and the
/// accounts that were changed or removed. It reads the [StaffPay] the Pay
/// card already loaded (no call of its own), so it shows what the card showed
/// when it was opened. The names and date ranges come from migration 42's
/// `get_staff_pay`; without them the rows say "Someone" and show start dates.
class StaffPayHistoryViewModel extends BaseViewModel {
  StaffPayHistoryViewModel({
    required this.pay,
    required this.staffName,
    this.staffMeta = '',
    this.staffPhotoUrl,
    List<Bank> banks = const [],
    BankService? bankService,
  }) : _banks = banks,
       _bankServiceOverride = bankService;

  final StaffPay pay;
  final String staffName;

  /// "Teacher · KCL/STF/0002".
  final String staffMeta;
  final String? staffPhotoUrl;

  final BankService? _bankServiceOverride;
  List<Bank> _banks;

  /// Shown when a name is missing (an old answer, or a deleted login).
  static const unknownPerson = 'Someone';

  /// "NE": first and last initial.
  String get initials {
    final parts = staffName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty);
    if (parts.isEmpty) return '';
    final first = parts.first[0];
    final last = parts.length > 1 ? parts.last[0] : '';
    return (first + last).toUpperCase();
  }

  late final List<SalaryEntry> salaries = _salaries();
  late final List<PastAccountEntry> pastAccounts = [
    for (final account in pay.pastAccounts) _pastAccount(account),
  ];

  bool get hasSalaries => salaries.isNotEmpty;
  bool get hasPastAccounts => pastAccounts.isNotEmpty;

  /// Nothing at all: no salary was ever set and no account ever left.
  bool get isEmpty => !hasSalaries && !hasPastAccounts;

  static String _who(String? name) {
    final trimmed = name?.trim();
    return trimmed == null || trimmed.isEmpty ? unknownPerson : trimmed;
  }

  List<SalaryEntry> _salaries() {
    final rows = pay.timeline;
    // The first salary ever is the oldest one that stood (a same-day
    // correction before it doesn't count).
    final first = rows.lastIndexWhere(
      (row) => row.status != SalaryStatus.superseded,
    );
    return [
      for (final (index, row) in rows.indexed)
        _salary(row, isStarting: index == first),
    ];
  }

  SalaryEntry _salary(StaffSalary row, {required bool isStarting}) {
    final from = AppDateFormat.dayMonthYear(row.effectiveFrom);
    final to = row.effectiveTo;
    final range = row.status == SalaryStatus.past && to != null
        ? '$from – ${AppDateFormat.dayMonthYear(to)}'
        : 'From $from';
    final created = row.createdAt;
    final parts = [
      'Set by ${_who(row.createdByName)}',
      if (created != null) AppDateFormat.dayMonthYear(created.toLocal()),
      if (row.status == SalaryStatus.superseded) 'corrected the same day',
    ];
    return SalaryEntry(
      id: row.id,
      status: row.status,
      amount: MoneyFormat.naira(row.monthlyGross),
      dateLine: isStarting ? '$range · Starting salary' : range,
      caption: parts.join(' · '),
    );
  }

  PastAccountEntry _pastAccount(PayoutAccount account) {
    final changed = account.endReason == AccountEndReason.changed;
    final verb = changed ? 'Changed' : 'Removed';
    final ended = account.endedAt;
    return PastAccountEntry(
      account: account,
      chip: verb,
      line:
          '${account.maskedNumber} · ${account.accountName} · '
          'was ${account.isPrimary ? 'primary' : 'backup'}',
      caption: [
        '$verb by ${_who(account.endedByName)}',
        if (ended != null) AppDateFormat.dayMonthYear(ended.toLocal()),
      ].join(' · '),
    );
  }

  BankService get _bankService =>
      _bankServiceOverride ?? locator<BankService>();

  /// The bank from the list, for its logo; initials until the list is here
  /// or when the bank isn't on it.
  Bank bankOf(PayoutAccount account) {
    final saved = Bank(name: account.bankName, code: account.bankCode);
    for (final bank in _banks) {
      if (bank.isSame(saved)) return bank;
    }
    return saved;
  }

  /// Reads the bank list for the logos when the Pay card hadn't yet. A
  /// failure leaves the initials.
  Future<void> loadBanks() async {
    if (_banks.isNotEmpty || pay.pastAccounts.isEmpty) return;
    try {
      final banks = await _bankService.banks();
      if (isDisposed) return;
      _banks = banks;
      notifyListeners();
    } catch (_) {}
  }
}
