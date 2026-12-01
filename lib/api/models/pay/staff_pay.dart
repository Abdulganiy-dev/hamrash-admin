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
