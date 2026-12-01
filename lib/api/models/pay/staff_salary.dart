/// Where a salary sits against today, as `get_staff_pay` labels it.
/// [superseded] is a same-day correction: a salary that was replaced on the
/// day it was set, so it never paid anything.
enum SalaryStatus {
  upcoming('upcoming'),
  current('current'),
  past('past'),
  superseded('superseded');

  const SalaryStatus(this.value);

  final String value;

  /// A missing or unknown value reads as [past]: the quietest row, so an old
  /// answer without statuses still shows a sane timeline.
  static SalaryStatus fromJson(Object? value) => SalaryStatus.values.firstWhere(
    (status) => status.value == value,
    orElse: () => SalaryStatus.past,
  );
}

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
    this.effectiveTo,
    this.status = SalaryStatus.past,
    this.createdByName,
  });

  final String id;

  /// Naira, with kobo as decimals.
  final double monthlyGross;

  /// The day it starts, at midnight.
  final DateTime effectiveFrom;

  final DateTime? createdAt;

  /// The Clerk id of the owner or bursar who set it.
  final String? createdBy;

  /// The last day it applies (the day before the next salary starts), or
  /// null while nothing has replaced it. Needs migration 42.
  final DateTime? effectiveTo;

  /// Upcoming, current, past or superseded. Needs migration 42; reads as
  /// [SalaryStatus.past] without it.
  final SalaryStatus status;

  /// Who set it, by name. Null when the database couldn't say (or before
  /// migration 42).
  final String? createdByName;

  factory StaffSalary.fromJson(Map<String, dynamic> json) => StaffSalary(
    id: json['id'] as String,
    monthlyGross: parseNumber(json['monthly_gross']),
    effectiveFrom: parseDay(json['effective_from'] as String),
    createdAt: json['created_at'] == null
        ? null
        : DateTime.tryParse(json['created_at'] as String),
    createdBy: json['created_by'] as String?,
    effectiveTo: switch (json['effective_to']) {
      final String value => parseDay(value),
      _ => null,
    },
    status: SalaryStatus.fromJson(json['status']),
    createdByName: json['created_by_name'] as String?,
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
