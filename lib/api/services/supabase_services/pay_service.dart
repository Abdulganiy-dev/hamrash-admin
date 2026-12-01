import 'package:hamrash_admin/api/models/pay/staff_pay.dart';
import 'package:hamrash_admin/api/services/supabase_services/supabase_refusal.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A staff member's salary and the bank accounts they are paid into. Only the
/// owner and the bursar read and change pay (the bursar can't change their
/// own); every change goes through a database function that checks that.
///
/// Refusals come back as [SupabaseRefusal] with the database's own message
/// ("The owner sets your own pay.", "Enter the 10-digit account number", …).
class PayService {
  PayService(this._supabase);

  final SupabaseClient _supabase;

  static const payRefused = "You can't see or change their pay.";

  /// The Pay card's data (`get_staff_pay`). Refused (`42501`) for anyone who
  /// isn't the owner or the bursar, so callers gate by role first.
  Future<StaffPay> getStaffPay(String staffId) => _run(
    'getStaffPay',
    () async => StaffPay.fromJson(
      Map<String, dynamic>.from(
        await _supabase.rpc('get_staff_pay', params: {'p_staff_id': staffId})
            as Map,
      ),
    ),
    log: (pay) => {
      'staff_id': staffId,
      'can_edit': pay.canEdit,
      'accounts': pay.accounts.length,
    },
  );

  /// Adds a salary to the history (`set_staff_salary`). [effectiveFrom] is
  /// the day it starts; a later day schedules the change.
  Future<void> setSalary({
    required String staffId,
    required num monthlyGross,
    required DateTime effectiveFrom,
  }) => _run(
    'setSalary',
    () => _supabase.rpc(
      'set_staff_salary',
      params: {
        'p_staff_id': staffId,
        'p_monthly_gross': monthlyGross,
        'p_effective_from': _dateOnly(effectiveFrom),
      },
    ),
    log: (_) => {'staff_id': staffId},
  );

  /// The first account becomes the primary and the second the backup
  /// (`add_staff_payout_account`).
  Future<void> addAccount({
    required String staffId,
    required String? bankCode,
    required String bankName,
    required String accountNumber,
    required String accountName,
  }) => _run(
    'addAccount',
    () => _supabase.rpc(
      'add_staff_payout_account',
      params: {
        'p_staff_id': staffId,
        'p_bank_code': bankCode,
        'p_bank_name': bankName,
        'p_account_number': accountNumber,
        'p_account_name': accountName,
      },
    ),
    log: (_) => {'staff_id': staffId},
  );

  /// Changes an account (`update_staff_payout_account`). The database ends
  /// the old row and adds a new one in its place, so this returns the NEW
  /// account's id.
  Future<String> updateAccount({
    required String accountId,
    required String? bankCode,
    required String bankName,
    required String accountNumber,
    required String accountName,
  }) => _run('updateAccount', () async {
    final row = await _supabase.rpc(
      'update_staff_payout_account',
      params: {
        'p_account_id': accountId,
        'p_bank_code': bankCode,
        'p_bank_name': bankName,
        'p_account_number': accountNumber,
        'p_account_name': accountName,
      },
    );
    return (row as Map)['id'] as String;
  }, log: (id) => {'account_id': id});

  /// Swaps primary and backup (`make_staff_payout_account_primary`).
  Future<void> makePrimary(String accountId) => _run(
    'makePrimary',
    () => _supabase.rpc(
      'make_staff_payout_account_primary',
      params: {'p_account_id': accountId},
    ),
    log: (_) => {'account_id': accountId},
  );

  /// Removes an account (`remove_staff_payout_account`). Removing the
  /// primary while a backup is on file promotes the backup; returns that
  /// account's id, or null when nothing was promoted.
  Future<String?> removeAccount(String accountId) => _run(
    'removeAccount',
    () async =>
        await _supabase.rpc(
              'remove_staff_payout_account',
              params: {'p_account_id': accountId},
            )
            as String?,
    log: (promoted) => {'account_id': accountId, 'promoted': promoted != null},
  );

  /// `yyyy-MM-dd`, what the functions take.
  static String _dateOnly(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  /// The pay functions write their refusals for people, for `42501` (not
  /// yours to change, "The owner sets your own pay.") and `22023` (a bad
  /// amount, date, bank or account) as well as `P0001` (a third account, a
  /// duplicate, one already removed), so all three reach the app as written.
  Future<T> _run<T>(
    String name,
    Future<T> Function() body, {
    required Map<String, Object?> Function(T result) log,
  }) => runRefusable(
    name,
    () async {
      try {
        return await body();
      } on PostgrestException catch (error) {
        if (error.code == '22023' || error.code == '42501') {
          throw SupabaseRefusal(error.message);
        }
        rethrow;
      }
    },
    log: log,
    forbidden: payRefused,
  );
}
