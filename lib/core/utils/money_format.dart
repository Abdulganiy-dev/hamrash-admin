import 'package:intl/intl.dart';

/// Naira amounts as the Pay card writes them: `₦185,000`, with kobo only
/// when there are any (`₦185,000.50`).
abstract final class MoneyFormat {
  MoneyFormat._();

  static final _whole = NumberFormat('#,##0', 'en_NG');
  static final _kobo = NumberFormat('#,##0.00', 'en_NG');

  /// `₦185,000` or `₦185,000.50`.
  static String naira(num amount) => '₦${grouped(amount)}';

  /// The amount with thousands separators and no symbol: `185,000`.
  static String grouped(num amount) {
    final whole = amount == amount.roundToDouble();
    return whole ? _whole.format(amount) : _kobo.format(amount);
  }

  /// Reads what someone typed in the amount field (`185,000`, `185000.5`).
  /// Null when it isn't a number.
  static double? parse(String input) {
    final cleaned = input.replaceAll(',', '').replaceAll(RegExp(r'\s'), '');
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }
}
