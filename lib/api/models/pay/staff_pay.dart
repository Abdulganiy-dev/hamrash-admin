import 'package:hamrash_admin/api/models/pay/payout_account.dart';
import 'package:hamrash_admin/api/models/pay/staff_salary.dart';

/// One staff member's pay as `get_staff_pay` answers it: the salary in effect
/// today, the next one if a change is scheduled, the history, and the
/// accounts on file (primary first).
class StaffPay {
  const StaffPay({
    required this.canEdit,
    this.salary,
    this.nextSalary,
    this.salaryHistory = const [],
    this.accounts = const [],
    this.pastAccounts = const [],
  });

  /// The viewer is the owner, or the bursar looking at someone else's pay.
  /// False shows the card read-only.
  final bool canEdit;

  /// In effect today.
  final StaffSalary? salary;

  /// The earliest salary that starts after today.
  final StaffSalary? nextSalary;

  /// Every salary, latest start first.
  final List<StaffSalary> salaryHistory;

  /// On file, primary first: none, one or two.
  final List<PayoutAccount> accounts;

  /// Removed or changed accounts, newest first.
  final List<PayoutAccount> pastAccounts;

  /// The most accounts a staff member can have on file.
  static const maxAccounts = 2;

  PayoutAccount? get primary {
    for (final account in accounts) {
      if (account.isPrimary) return account;
    }
    return null;
  }

  PayoutAccount? get backup {
    for (final account in accounts) {
      if (!account.isPrimary) return account;
    }
    return null;
  }

  /// Every salary the staff member has had, latest start first: the history
  /// plus the current and scheduled ones if the history left them out.
  List<StaffSalary> get timeline {
    final rows = [...salaryHistory];
    final seen = {for (final row in rows) row.id};
    var added = false;
    for (final extra in [salary, nextSalary]) {
      if (extra != null && seen.add(extra.id)) {
        rows.add(extra);
        added = true;
      }
    }
    if (added) {
      // Stable sort: rows on the same day keep the database's order.
      final indexed = [for (final (i, row) in rows.indexed) (i, row)];
      indexed.sort((a, b) {
        final byDay = b.$2.effectiveFrom.compareTo(a.$2.effectiveFrom);
        return byDay != 0 ? byDay : a.$1.compareTo(b.$1);
      });
      return [for (final entry in indexed) entry.$2];
    }
    return rows;
  }

  /// The pay history has something to show: a salary or a past account.
  bool get hasHistory => timeline.isNotEmpty || pastAccounts.isNotEmpty;

  /// "4 salaries · 2 past accounts", leaving out whichever count is zero.
  String get historySummary => [
    if (timeline.isNotEmpty)
      '${timeline.length} ${timeline.length == 1 ? 'salary' : 'salaries'}',
    if (pastAccounts.isNotEmpty)
      '${pastAccounts.length} past '
          '${pastAccounts.length == 1 ? 'account' : 'accounts'}',
  ].join(' · ');

  /// A backup can still be added.
  bool get canAddAccount => accounts.length < maxAccounts;

  factory StaffPay.fromJson(Map<String, dynamic> json) {
    StaffSalary? salary(Object? value) => value == null
        ? null
        : StaffSalary.fromJson(Map<String, dynamic>.from(value as Map));
    List<T> list<T>(Object? value, T Function(Map<String, dynamic>) read) => [
      for (final row in (value as List? ?? const []))
        read(Map<String, dynamic>.from(row as Map)),
    ];

    return StaffPay(
      canEdit: json['can_edit'] as bool? ?? false,
      salary: salary(json['salary']),
      nextSalary: salary(json['next_salary']),
      salaryHistory: list(json['salary_history'], StaffSalary.fromJson),
      accounts: list(json['accounts'], PayoutAccount.fromJson),
      pastAccounts: list(json['past_accounts'], PayoutAccount.fromJson),
    );
  }
}
