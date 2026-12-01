/// One monthly gross salary (naira) a staff member has had, and the day it
/// starts. The pay history is a list of these; setting a salary always adds
/// one and never changes an old one.
class StaffSalary {
  const StaffSalary({
    required this.id,
    required this.monthlyGross,
    required this.effectiveFrom,
    this.createdAt,
    this.createdBy,
  });

  final String id;

  /// Naira, with kobo as decimals.
  final double monthlyGross;

  /// The day it starts, at midnight.
  final DateTime effectiveFrom;

  final DateTime? createdAt;

  /// The Clerk id of the owner or bursar who set it.
  final String? createdBy;

  factory StaffSalary.fromJson(Map<String, dynamic> json) => StaffSalary(
    id: json['id'] as String,
    monthlyGross: parseNumber(json['monthly_gross']),
    effectiveFrom: parseDay(json['effective_from'] as String),
    createdAt: json['created_at'] == null
        ? null
        : DateTime.tryParse(json['created_at'] as String),
    createdBy: json['created_by'] as String?,
  );

  /// A JSON number, or the string Postgres sometimes sends for `numeric`.
  static double parseNumber(Object? value) => switch (value) {
    final num number => number.toDouble(),
    final String text => double.parse(text),
    _ => throw FormatException('Not a number: $value'),
  };

  /// `yyyy-mm-dd` as a local date.
  static DateTime parseDay(String value) {
    final parsed = DateTime.parse(value);
    return DateTime(parsed.year, parsed.month, parsed.day);
  }
}
