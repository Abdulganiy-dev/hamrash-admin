/// Why an account is no longer on file.
enum AccountEndReason {
  removed('removed'),
  changed('changed');

  const AccountEndReason(this.value);

  final String value;

  static AccountEndReason? fromJson(Object? value) {
    for (final reason in values) {
      if (reason.value == value) return reason;
    }
    return null;
  }
}

/// A bank account a staff member is paid into. A staff member has at most two
/// on file: one primary and one backup. Salary goes to the primary; the
/// backup is only kept on file.
class PayoutAccount {
  const PayoutAccount({
    required this.id,
    required this.isPrimary,
    required this.bankName,
    required this.accountNumber,
    required this.accountName,
    this.bankCode,
    this.createdByName,
    this.endReason,
    this.endedAt,
    this.endedByName,
  });

  final String id;
  final bool isPrimary;

  /// The CBN/NIP code from the bank list; null for the one bank without one.
  final String? bankCode;
  final String bankName;

  /// The 10-digit NUBAN, digits only.
  final String accountNumber;
  final String accountName;

  /// Who added it, by name (migration 42). Null when unknown.
  final String? createdByName;

  /// Past accounts only: removed, or changed (replaced by a new one).
  final AccountEndReason? endReason;

  /// Past accounts only: when it came off the file.
  final DateTime? endedAt;

  /// Past accounts only: who took it off, by name (migration 42).
  final String? endedByName;

  factory PayoutAccount.fromJson(Map<String, dynamic> json) => PayoutAccount(
    id: json['id'] as String,
    isPrimary: json['is_primary'] as bool,
    bankCode: json['bank_code'] as String?,
    bankName: json['bank_name'] as String,
    accountNumber: json['account_number'] as String,
    accountName: json['account_name'] as String,
    createdByName: json['created_by_name'] as String?,
    endReason: AccountEndReason.fromJson(json['end_reason']),
    endedAt: json['ended_at'] == null
        ? null
        : DateTime.tryParse(json['ended_at'] as String),
    endedByName: json['ended_by_name'] as String?,
  );

  /// `012 ••• 4821`: the first three digits and the last four.
  String get maskedNumber {
    if (accountNumber.length != 10) return accountNumber;
    return '${accountNumber.substring(0, 3)} ••• ${accountNumber.substring(6)}';
  }

  /// `012 345 4821`.
  String get spacedNumber {
    if (accountNumber.length != 10) return accountNumber;
    return '${accountNumber.substring(0, 3)} ${accountNumber.substring(3, 6)} '
        '${accountNumber.substring(6)}';
  }
}
