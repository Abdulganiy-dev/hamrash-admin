import 'package:flutter/material.dart';
import 'package:hamrash_admin/core/constants/app_colors.dart';
import 'package:hamrash_admin/core/constants/app_typography.dart';
import 'package:hamrash_admin/core/constants/radius_containers.dart';
import 'package:hamrash_admin/core/constants/spacing_constants.dart';
import 'package:hamrash_admin/core/widgets/app_divider.dart';
import 'package:hamrash_admin/core/widgets/app_person_photo.dart';
import 'package:hamrash_admin/core/widgets/app_section_card.dart';
import 'package:hamrash_admin/core/widgets/app_text.dart';
import 'package:hamrash_admin/api/models/pay/staff_salary.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_history_view_model.dart';
import 'package:hamrash_admin/views/team/pay/widgets/bank_logo.dart';

TextStyle _text({
  required double size,
  required double height,
  required FontWeight weight,
  required Color color,
  double? letterSpacing,
}) => AppTypography.body.copyWith(
  fontSize: size,
  height: height / size,
  fontWeight: weight,
  color: color,
  letterSpacing: letterSpacing,
);

TextStyle get _meta => _text(
  size: 12,
  height: 16,
  weight: FontWeight.w500,
  color: LightColors.textMuted,
);

/// A small flat pill: Upcoming, Current, Changed.
class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.fill, required this.color});

  final String label;
  final Color fill;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(color: fill, borderRadius: AppRadius.brPill),
    child: AppText(
      label,
      style: _text(size: 12, height: 16, weight: FontWeight.w700, color: color),
    ),
  );
}

/// The person the history is about: a 44 avatar, their name and
/// "Job · staff number".
class PayHistoryPerson extends StatelessWidget {
  const PayHistoryPerson({super.key, required this.model});

  final StaffPayHistoryViewModel model;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: LightColors.categoryTealMute,
        shape: BoxShape.circle,
      ),
      child: AppText(
        model.initials,
        style: _text(
          size: 15,
          height: 20,
          weight: FontWeight.w800,
          color: LightColors.categoryTealText,
        ),
      ),
    );
    return Row(
      key: const ValueKey('history-person'),
      children: [
        AppPersonPhoto(url: model.staffPhotoUrl, size: 44, fallback: fallback),
        const SizedBox(width: AppSpacing.ms),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(
                model.staffName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _text(
                  size: 16,
                  height: 24,
                  weight: FontWeight.w700,
                  color: LightColors.textStrong,
                ),
              ),
              if (model.staffMeta.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                AppText(
                  model.staffMeta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _text(
                    size: 12,
                    height: 16,
                    weight: FontWeight.w600,
                    color: LightColors.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

TextStyle get _sectionMeta => _text(
  size: 12,
  height: 16,
  weight: FontWeight.w600,
  color: LightColors.textMuted,
);

/// "Salary · Monthly, before deductions", then every salary on a rail:
/// upcoming first, then current, then the past ones with their date ranges.
class SalaryTimelineSection extends StatelessWidget {
  const SalaryTimelineSection({super.key, required this.entries});

  final List<SalaryEntry> entries;

  @override
  Widget build(BuildContext context) => AppSectionCard(
    title: 'Salary',
    trailing: AppText('Monthly, before deductions', style: _sectionMeta),
    // padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    children: [
      Column(
        key: const ValueKey('history-salaries'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, entry) in entries.indexed)
            _SalaryRow(
              key: ValueKey('history-salary-${entry.id}'),
              entry: entry,
              isFirst: index == 0,
              isLast: index == entries.length - 1,
            ),
        ],
      ),
    ],
  );
}

class _SalaryRow extends StatelessWidget {
  const _SalaryRow({
    super.key,
    required this.entry,
    required this.isFirst,
    required this.isLast,
  });

  final SalaryEntry entry;
  final bool isFirst;
  final bool isLast;

  static const double _rail = 12;
  static const double _dot = 10;

  bool get _prominent =>
      entry.status == SalaryStatus.current ||
      entry.status == SalaryStatus.upcoming;

  Widget get _dotMark {
    final (fill, ring) = switch (entry.status) {
      SalaryStatus.upcoming => (
        AppPalette.white,
        LightColors.warningWarningDefault,
      ),
      SalaryStatus.current => (
        LightColors.successSuccessDefault,
        LightColors.successSuccessDefault,
      ),
      SalaryStatus.past => (AppPalette.stone300, AppPalette.stone300),
      SalaryStatus.superseded => (AppPalette.white, AppPalette.stone300),
    };
    final hollow = fill == AppPalette.white;
    return Container(
      key: ValueKey('history-dot-${entry.status.value}'),
      width: _dot,
      height: _dot,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: hollow ? Border.all(color: ring, width: 2) : null,
      ),
    );
  }

  Widget? get _chip => switch (entry.status) {
    SalaryStatus.upcoming => _Chip(
      label: entry.chip!,
      fill: LightColors.warningWarningMute,
      color: LightColors.warningWarningText,
    ),
    SalaryStatus.current => _Chip(
      label: entry.chip!,
      fill: LightColors.successSuccessMute,
      color: LightColors.successSuccessText,
    ),
    SalaryStatus.superseded => _Chip(
      label: entry.chip!,
      fill: AppPalette.stone100,
      color: AppPalette.stone600,
    ),
    SalaryStatus.past => null,
  };

  @override
  Widget build(BuildContext context) {
    final amountStyle = _prominent
        ? _text(
            size: 17,
            height: 24,
            weight: FontWeight.w800,
            color: LightColors.textStrong,
            letterSpacing: -0.17,
          )
        : _text(
            size: 16,
            height: 24,
            weight: FontWeight.w800,
            color: entry.status == SalaryStatus.superseded
                ? AppPalette.stone400
                : AppPalette.stone600,
            letterSpacing: -0.16,
          );
    final chip = _chip;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: _rail,
            child: Column(
              children: [
                isFirst
                    ? const SizedBox(height: 20)
                    : const _RailLine(height: 20),
                _dotMark,
                if (!isLast) const Expanded(child: _RailLine()),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!isFirst) const AppDivider(indent: 0, endIndent: 0),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: AppText(entry.amount, style: amountStyle),
                          ),
                          if (chip != null) ...[
                            const SizedBox(width: AppSpacing.sm),
                            chip,
                          ],
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      AppText(
                        entry.dateLine,
                        style: _text(
                          size: 13,
                          height: 18,
                          weight: FontWeight.w600,
                          color: LightColors.textBody,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      AppText(entry.caption, style: _meta),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RailLine extends StatelessWidget {
  const _RailLine({this.height});

  final double? height;

  @override
  Widget build(BuildContext context) =>
      Container(width: 2, height: height, color: AppPalette.stone200);
}

/// "Past accounts · Removed or changed": the faded bank logo, the bank, what
/// the account was, and who ended it.
class PastAccountsSection extends StatelessWidget {
  const PastAccountsSection({super.key, required this.model});

  final StaffPayHistoryViewModel model;

  @override
  Widget build(BuildContext context) => AppSectionCard(
    title: 'Past accounts',
    trailing: AppText('Removed or changed', style: _sectionMeta),
    children: [
      for (final entry in model.pastAccounts)
        _PastAccountRow(
          key: ValueKey('history-account-${entry.account.id}'),
          entry: entry,
          model: model,
        ),
    ],
  );
}

class _PastAccountRow extends StatelessWidget {
  const _PastAccountRow({super.key, required this.entry, required this.model});

  final PastAccountEntry entry;
  final StaffPayHistoryViewModel model;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Opacity(
          opacity: 0.6,
          child: BankLogo(bank: model.bankOf(entry.account)),
        ),
        const SizedBox(width: AppSpacing.ms),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AppText(
                      entry.account.bankName,
                      style: _text(
                        size: 15,
                        height: 20,
                        weight: FontWeight.w700,
                        color: AppPalette.stone600,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _Chip(
                    label: entry.chip,
                    fill: AppPalette.stone100,
                    color: AppPalette.stone600,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              AppText(
                entry.line,
                style: _text(
                  size: 13,
                  height: 18,
                  weight: FontWeight.w600,
                  color: AppPalette.stone500,
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              AppText(entry.caption, style: _meta),
            ],
          ),
        ),
      ],
    ),
  );
}
