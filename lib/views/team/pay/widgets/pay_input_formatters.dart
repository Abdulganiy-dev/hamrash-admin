import 'package:flutter/services.dart';

/// Re-formats what was typed while keeping the caret next to the same
/// character it was beside. [significant] says which characters count as
/// content (digits, the decimal point); everything else is formatting that
/// [format] puts back.
TextEditingValue _reformatted(
  TextEditingValue value, {
  required bool Function(String char) significant,
  required String Function(String content) format,
}) {
  final text = value.text;
  final caret = value.selection.isValid
      ? value.selection.baseOffset.clamp(0, text.length)
      : text.length;
  final before = text.substring(0, caret).split('').where(significant).length;
  final formatted = format(text.split('').where(significant).join());

  var seen = 0;
  var position = formatted.length;
  if (before == 0) {
    position = 0;
  } else {
    for (var i = 0; i < formatted.length; i++) {
      if (significant(formatted[i])) seen++;
      if (seen == before) {
        position = i + 1;
        break;
      }
    }
  }
  return TextEditingValue(
    text: formatted,
    selection: TextSelection.collapsed(offset: position),
  );
}

/// A naira amount as it is typed: digits and one decimal point, thousands
/// separators (`185,000`), at most two decimals and nine whole digits (the
/// database refuses a billion or more).
class AmountInputFormatter extends TextInputFormatter {
  const AmountInputFormatter();

  static bool _significant(String char) =>
      char == '.' || RegExp('[0-9]').hasMatch(char);

  static String _format(String content) {
    final dot = content.indexOf('.');
    var whole = dot < 0 ? content : content.substring(0, dot);
    final decimals = dot < 0
        ? null
        : content.substring(dot + 1).replaceAll('.', '');
    whole = whole.replaceFirst(RegExp('^0+(?=[0-9])'), '');
    if (whole.length > 9) whole = whole.substring(0, 9);
    if (whole.isEmpty && decimals != null) whole = '0';
    final grouped = whole.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    if (decimals == null) return grouped;
    final kobo = decimals.length > 2 ? decimals.substring(0, 2) : decimals;
    return '$grouped.$kobo';
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => _reformatted(newValue, significant: _significant, format: _format);
}

/// A 10-digit account number as it is typed: digits only, grouped
/// `012 345 4821`.
class AccountNumberInputFormatter extends TextInputFormatter {
  const AccountNumberInputFormatter();

  static const length = 10;

  static bool _significant(String char) => RegExp('[0-9]').hasMatch(char);

  static String _format(String digits) {
    final capped = digits.length > length
        ? digits.substring(0, length)
        : digits;
    final groups = <String>[
      if (capped.isNotEmpty) capped.substring(0, capped.length.clamp(0, 3)),
      if (capped.length > 3) capped.substring(3, capped.length.clamp(3, 6)),
      if (capped.length > 6) capped.substring(6),
    ];
    return groups.join(' ');
  }

  /// Just the digits of what is in the field.
  static String digitsOf(String text) => text.replaceAll(RegExp('[^0-9]'), '');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => _reformatted(newValue, significant: _significant, format: _format);
}
