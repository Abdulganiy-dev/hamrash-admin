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
  });

  final String id;
  final bool isPrimary;

  /// The CBN/NIP code from the bank list; null for the one bank without one.
  final String? bankCode;
  final String bankName;

  /// The 10-digit NUBAN, digits only.
  final String accountNumber;
  final String accountName;

  factory PayoutAccount.fromJson(Map<String, dynamic> json) => PayoutAccount(
    id: json['id'] as String,
    isPrimary: json['is_primary'] as bool,
    bankCode: json['bank_code'] as String?,
    bankName: json['bank_name'] as String,
    accountNumber: json['account_number'] as String,
    accountName: json['account_name'] as String,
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
