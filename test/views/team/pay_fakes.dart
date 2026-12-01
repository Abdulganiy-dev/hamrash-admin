import 'dart:convert';

import 'package:hamrash_admin/api/models/pay/payout_account.dart';
import 'package:hamrash_admin/api/models/pay/staff_pay.dart';
import 'package:hamrash_admin/api/models/pay/staff_salary.dart';
import 'package:hamrash_admin/api/services/bank_services/bank_service.dart';
import 'package:hamrash_admin/api/services/supabase_services/pay_service.dart';

/// A pay service that keeps one staff member's pay in memory and answers
/// like the database functions do: the first account is the primary, the
/// second the backup, a third is refused, removing the primary promotes the
/// backup. [failure] makes the next write throw (once).
class FakePayService implements PayService {
  FakePayService({StaffPay? pay}) : pay = pay ?? const StaffPay(canEdit: true);

  StaffPay pay;

  /// Thrown by the next write, then cleared.
  Object? failure;

  /// Thrown by every read while set.
  Object? readFailure;

  int reads = 0;
  final List<String> calls = [];
  ({double amount, DateTime from})? lastSalary;
  Map<String, Object?>? lastAccount;

  int _ids = 0;

  void _maybeFail() {
    final error = failure;
    if (error != null) {
      failure = null;
      throw error;
    }
  }

  void _put({
    StaffSalary? salary,
    StaffSalary? nextSalary,
    List<PayoutAccount>? accounts,
  }) {
    pay = StaffPay(
      canEdit: pay.canEdit,
      salary: salary ?? pay.salary,
      nextSalary: nextSalary ?? pay.nextSalary,
      salaryHistory: pay.salaryHistory,
      accounts: accounts ?? pay.accounts,
      pastAccounts: pay.pastAccounts,
    );
  }

  @override
  Future<StaffPay> getStaffPay(String staffId) async {
    reads++;
    if (readFailure case final error?) throw error;
    return pay;
  }

  @override
  Future<void> setSalary({
    required String staffId,
    required num monthlyGross,
    required DateTime effectiveFrom,
  }) async {
    calls.add('setSalary');
    _maybeFail();
    lastSalary = (amount: monthlyGross.toDouble(), from: effectiveFrom);
    final row = StaffSalary(
      id: 'sal-${_ids++}',
      monthlyGross: monthlyGross.toDouble(),
      effectiveFrom: effectiveFrom,
    );
    if (effectiveFrom.isAfter(DateTime.now())) {
      _put(nextSalary: row);
    } else {
      _put(salary: row);
    }
  }

  @override
  Future<void> addAccount({
    required String staffId,
    required String? bankCode,
    required String bankName,
    required String accountNumber,
    required String accountName,
  }) async {
    calls.add('addAccount');
    _maybeFail();
    lastAccount = {
      'bankCode': bankCode,
      'bankName': bankName,
      'accountNumber': accountNumber,
      'accountName': accountName,
    };
    if (pay.accounts.length >= 2) {
      throw StateError('a third account');
    }
    _put(
      accounts: [
        ...pay.accounts,
        PayoutAccount(
          id: 'acc-${_ids++}',
          isPrimary: pay.accounts.isEmpty,
          bankCode: bankCode,
          bankName: bankName,
          accountNumber: accountNumber,
          accountName: accountName,
        ),
      ],
    );
  }

  @override
  Future<String> updateAccount({
    required String accountId,
    required String? bankCode,
    required String bankName,
    required String accountNumber,
    required String accountName,
  }) async {
    calls.add('updateAccount');
    _maybeFail();
    lastAccount = {
      'accountId': accountId,
      'bankCode': bankCode,
      'bankName': bankName,
      'accountNumber': accountNumber,
      'accountName': accountName,
    };
    final newId = 'acc-${_ids++}';
    _put(
      accounts: [
        for (final account in pay.accounts)
          if (account.id == accountId)
            PayoutAccount(
              id: newId,
              isPrimary: account.isPrimary,
              bankCode: bankCode,
              bankName: bankName,
              accountNumber: accountNumber,
              accountName: accountName,
            )
          else
            account,
      ],
    );
    return newId;
  }

  @override
  Future<void> makePrimary(String accountId) async {
    calls.add('makePrimary');
    _maybeFail();
    final swapped = [
      for (final account in pay.accounts)
        PayoutAccount(
          id: account.id,
          isPrimary: account.id == accountId,
          bankCode: account.bankCode,
          bankName: account.bankName,
          accountNumber: account.accountNumber,
          accountName: account.accountName,
        ),
    ]..sort((a, b) => a.isPrimary == b.isPrimary ? 0 : (a.isPrimary ? -1 : 1));
    _put(accounts: swapped);
  }

  @override
  Future<String?> removeAccount(String accountId) async {
    calls.add('removeAccount');
    _maybeFail();
    final removed = pay.accounts.firstWhere((a) => a.id == accountId);
    final rest = [
      for (final account in pay.accounts)
        if (account.id != accountId) account,
    ];
    String? promoted;
    if (removed.isPrimary && rest.isNotEmpty) {
      final backup = rest.first;
      promoted = backup.id;
      rest[0] = PayoutAccount(
        id: backup.id,
        isPrimary: true,
        bankCode: backup.bankCode,
        bankName: backup.bankName,
        accountNumber: backup.accountNumber,
        accountName: backup.accountName,
      );
    }
    _put(accounts: rest);
    return promoted;
  }
}

/// A bank list service with a few banks, no network. The logo URLs are left
/// out so the tests show the initials.
BankService fakeBankService({bool fail = false}) => BankService(
  loadJson: () async {
    if (fail) throw StateError('offline');
    return jsonEncode({
      'banks': [
        {
          'name': 'Zenith Bank Plc',
          'aliases': ['Zenith'],
          'bankCode': '000015',
          'category': 'commercial_banks',
        },
        {
          'name': 'GTBank Plc',
          'aliases': ['GTB', 'Guaranty Trust Bank'],
          'bankCode': '000013',
          'category': 'commercial_banks',
        },
        {
          'name': 'OPay',
          'aliases': ['Opay Digital Services'],
          'bankCode': '100004',
          'category': 'mobile_money',
        },
        {
          'name': 'Access Bank Nigeria',
          'aliases': ['Access Bank'],
          'bankCode': '000014',
          'category': 'commercial_banks',
        },
        {
          'name': 'Tangerine Money',
          'aliases': [],
          'bankCode': null,
          'category': 'mobile_money',
        },
      ],
    });
  },
);

/// The pay of someone with a salary and both accounts, for the screens.
StaffPay samplePay({
  bool canEdit = true,
  bool salary = true,
  int accounts = 2,
  StaffSalary? next,
}) => StaffPay(
  canEdit: canEdit,
  salary: salary
      ? StaffSalary(
          id: 'sal-a',
          monthlyGross: 185000,
          effectiveFrom: DateTime(2026, 9, 1),
        )
      : null,
  nextSalary: next,
  accounts: [
    if (accounts >= 1)
      const PayoutAccount(
        id: 'acc-gt',
        isPrimary: true,
        bankCode: '000013',
        bankName: 'GTBank Plc',
        accountNumber: '0123454821',
        accountName: 'Ngozi Eze',
      ),
    if (accounts >= 2)
      const PayoutAccount(
        id: 'acc-op',
        isPrimary: false,
        bankCode: '100004',
        bankName: 'OPay',
        accountNumber: '8063450187',
        accountName: 'Ngozi Eze',
      ),
  ],
);
