/// A bank, microfinance bank or wallet from the ng-bank-logos list
/// (`dist/banks_NGN.json`). The app stores its [code] and [name] on a payout
/// account; the logo is only for showing.
class Bank {
  const Bank({
    required this.name,
    this.code,
    this.aliases = const [],
    this.category,
    this.logoUrl,
  });

  final String name;

  /// The CBN/NIP code. Null for the rare entry that has none.
  final String? code;

  /// Other names people know it by ("GTB", "Guaranty Trust Bank").
  final List<String> aliases;
  final String? category;

  /// The PNG logo.
  final String? logoUrl;

  factory Bank.fromJson(Map<String, dynamic> json) {
    final logos = json['logos'];
    final code = (json['bankCode'] as String?)?.trim();
    return Bank(
      name: (json['name'] as String).trim(),
      code: code == null || code.isEmpty ? null : code,
      aliases: [
        for (final alias in (json['aliases'] as List? ?? const []))
          if (alias is String && alias.trim().isNotEmpty) alias.trim(),
      ],
      category: json['category'] as String?,
      logoUrl: logos is Map ? logos['png'] as String? : null,
    );
  }

  /// Whether [query] is part of the name or of any alias, ignoring case.
  bool matches(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return true;
    if (name.toLowerCase().contains(needle)) return true;
    return aliases.any((alias) => alias.toLowerCase().contains(needle));
  }

  /// The same bank: by code when both have one, otherwise by name.
  bool isSame(Bank other) => code != null && other.code != null
      ? code == other.code
      : name.toLowerCase() == other.name.toLowerCase();

  /// Up to two capitals for the logo's fallback ("Access Bank" → "AB").
  String get initials {
    final words = name
        .split(RegExp(r'[^A-Za-z0-9]+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return '';
    if (words.length == 1) return words.first[0].toUpperCase();
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  /// The list as the picker shows it: A–Z by name.
  static List<Bank> sorted(Iterable<Bank> banks) =>
      [...banks]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}
