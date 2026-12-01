import 'package:flutter/material.dart';
import 'package:hamrash_admin/api/models/pay/payout_account.dart';
import 'package:hamrash_admin/core/bottomSheets/app_confirm_sheet.dart';
import 'package:hamrash_admin/core/constants/app_colors.dart';
import 'package:hamrash_admin/core/constants/app_typography.dart';
import 'package:hamrash_admin/core/constants/radius_containers.dart';
import 'package:hamrash_admin/core/constants/spacing_constants.dart';
import 'package:hamrash_admin/core/widgets/app_alert_dialog.dart';
import 'package:hamrash_admin/core/widgets/app_cards.dart';
import 'package:hamrash_admin/core/widgets/app_dashed_border.dart';
import 'package:hamrash_admin/core/widgets/app_divider.dart';
import 'package:hamrash_admin/core/widgets/app_icons.dart';
import 'package:hamrash_admin/core/widgets/app_section_card.dart';
import 'package:hamrash_admin/core/widgets/app_shimmer.dart';
import 'package:hamrash_admin/core/widgets/app_text.dart';
import 'package:hamrash_admin/core/widgets/app_toast.dart';
import 'package:hamrash_admin/core/widgets/button/bouncy_button.dart';
import 'package:hamrash_admin/core/widgets/load_error_view.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_history_screen.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_view_model.dart';
import 'package:hamrash_admin/views/team/pay/widgets/account_actions_sheet.dart';
import 'package:hamrash_admin/views/team/pay/widgets/account_sheet.dart';
import 'package:hamrash_admin/views/team/pay/widgets/bank_logo.dart';
import 'package:hamrash_admin/views/team/pay/widgets/remove_account_body.dart';
import 'package:hamrash_admin/views/team/pay/widgets/set_salary_sheet.dart';

/// 9.45 · The Pay card on a staff page: the monthly salary, then the payout
/// accounts (primary, and a backup if there is one). The owner and the
/// bursar see it; where [StaffPayViewModel.canEdit] is false (the bursar's
/// own pay) it is read-only, with no actions and no chevrons.
///
/// Tapping the salary opens Set salary; tapping an account opens its
/// actions; "Add a backup account" opens Add account. Each sheet closes
/// with `true` when it saved and the card refreshes behind it.
class StaffPaySection extends StatelessWidget {
  const StaffPaySection({super.key, required this.model});

  final StaffPayViewModel model;

  /// Space between the salary card, the accounts card and the note.
  static const double cardGap = AppSpacing.ms;

  /// Height of a salary or account row.
  static const double rowHeight = 68;

  @override
  Widget build(BuildContext context) => AppSection(
    title: 'Pay',
    trailing: _LockNote(model.lockNote),
    child: _body(context),
  );

  Widget _body(BuildContext context) {
    if (!model.ready) {
      return model.error != null
          ? LoadErrorView(
              key: const ValueKey('pay-error'),
              compact: true,
              title: "Couldn't load pay",
              topPadding: AppSpacing.none,
              onRetry: model.load,
            )
          : const _PayLoading(key: ValueKey('pay-loading'));
    }
    final canEdit = model.canEdit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SalaryCard(
          model: model,
          onTap: canEdit ? () => _setSalary(context) : null,
          onHistory: model.hasHistory ? _openHistory : null,
        ),
        const SizedBox(height: cardGap),
        if (model.accounts.isEmpty)
          _NoAccountCard(onAdd: canEdit ? () => _addAccount(context) : null)
        else
          _AccountsCard(
            model: model,
            onOpen: canEdit
                ? (account) => _openAccount(context, account)
                : null,
            onAddBackup: model.showAddBackup
                ? () => _addAccount(context)
                : null,
          ),
        if (model.showFootnote) ...[
          const SizedBox(height: cardGap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: AppText(
              StaffPayViewModel.footnote,
              style: AppTypography.body.copyWith(
                fontSize: 13,
                height: 18 / 13,
                fontWeight: FontWeight.w500,
                color: LightColors.textMuted,
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// 9.53 · Everyone who sees the card may read the history.
  void _openHistory() => StaffPayHistoryScreen.open(
    pay: model.data!,
    staffName: model.staffName,
    staffMeta: model.staffMeta,
    staffPhotoUrl: model.staffPhotoUrl,
    banks: model.banks,
  );

  Future<void> _setSalary(BuildContext context) async {
    final saved = await SetSalarySheet.show(context, model: model);
    if (saved == true) AppToast.show('Salary saved');
  }

  Future<void> _addAccount(BuildContext context) async {
    final first = model.accounts.isEmpty;
    final saved = await AccountSheet.show(context, model: model);
    if (saved == true) {
      AppToast.show(first ? 'Account added' : 'Backup account added');
    }
  }

  Future<void> _openAccount(BuildContext context, PayoutAccount account) async {
    final action = await AccountActionsSheet.show(
      context,
      model: model,
      account: account,
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case AccountAction.makePrimary:
        await _makePrimary(account);
      case AccountAction.change:
        final saved = await AccountSheet.show(
          context,
          model: model,
          account: account,
        );
        if (saved == true) AppToast.show('Account changed');
      case AccountAction.remove:
        await _remove(context, account);
    }
  }

  Future<void> _makePrimary(PayoutAccount account) async {
    final error = await model.makePrimary(account);
    if (error != null) {
      AppToast.show(error, type: AppToastType.error);
    } else {
      AppToast.show('${account.bankName} is now the primary account');
    }
  }

  /// 9.50 / 9.50a · Say what changes, then remove. Removing the primary
  /// makes the backup the primary.
  Future<void> _remove(BuildContext context, PayoutAccount account) async {
    final done = await AppConfirmSheet.show(
      context,
      icon: AppIcons.trash2,
      isDestructive: true,
      title: model.removeTitle(account),
      message: model.removeMessage(account),
      body: RemoveAccountBody(effects: model.removeEffects(account)),
      confirmLabel: 'Remove account',
      cancelLabel: 'Keep it',
      onConfirm: () async {
        final error = await model.removeAccount(account);
        if (error != null) throw AppAlertError(error);
      },
    );
    if (done == true) AppToast.show('Account removed');
  }
}

/// One tappable row of a Pay card: a 68 tall row that dips on press when it
/// has a [onTap], and is plain display when it hasn't.
class _PayRow extends StatelessWidget {
  const _PayRow({
    super.key,
    required this.child,
    required this.semanticLabel,
    this.onTap,
    this.height = StaffPaySection.rowHeight,
  });

  final Widget child;
  final String semanticLabel;
  final VoidCallback? onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    final row = SizedBox(height: height, child: child);
    if (onTap == null) {
      return Semantics(
        label: semanticLabel,
        excludeSemantics: true,
        child: row,
      );
    }
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: BouncyButton(
        onPressed: onTap,
        pressedScale: 0.98,
        child: ColoredBox(color: Colors.transparent, child: row),
      ),
    );
  }
}

const _chevron = AppIcon(
  AppIcons.chevronRight,
  size: 18,
  color: AppPalette.stone400,
);

TextStyle get _linkStyle => AppTypography.body.copyWith(
  fontSize: 13,
  height: 18 / 13,
  fontWeight: FontWeight.w700,
  color: LightColors.primaryPrimaryText,
);

/// The salary: its caption (with the start date), the amount, and a chevron
/// or "Set salary". A scheduled change shows under it.
class _SalaryCard extends StatelessWidget {
  const _SalaryCard({
    required this.model,
    required this.onTap,
    required this.onHistory,
  });

  final StaffPayViewModel model;
  final VoidCallback? onTap;

  /// Null when there is no history to open.
  final VoidCallback? onHistory;

  @override
  Widget build(BuildContext context) {
    final amount = model.salaryAmount;
    final next = model.nextSalaryNote;
    final label = amount == null
        ? 'Monthly salary, not set'
        : '${model.salaryCaption}, $amount';
    return AppCard(
      padding: AppSectionCard.cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PayRow(
            key: const ValueKey('pay-salary'),
            semanticLabel: onTap == null ? label : '$label. Change salary',
            onTap: onTap,
            child: Row(
              children: [
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: AppIcon(
                    AppIcons.banknote,
                    size: 18,
                    color: AppPalette.stone500,
                  ),
                ),
                const SizedBox(width: AppSpacing.ms),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        model.salaryCaption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption.copyWith(
                          fontWeight: FontWeight.w600,
                          color: LightColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      amount == null
                          ? AppText(
                              'Not set',
                              style: AppTypography.title.copyWith(
                                fontWeight: FontWeight.w700,
                                color: LightColors.textDisabled,
                              ),
                            )
                          : AppText(
                              amount,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.heading(18, lineHeight: 24)
                                  .copyWith(
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.18,
                                    color: LightColors.textStrong,
                                  ),
                            ),
                    ],
                  ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: AppSpacing.ms),
                  if (amount == null)
                    AppText('Set salary', style: _linkStyle)
                  else
                    _chevron,
                ],
              ],
            ),
          ),
          if (next != null) ...[
            const AppDivider(indent: 0, endIndent: 0),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.ms),
              child: Padding(
                padding: const EdgeInsets.only(left: 20 + AppSpacing.ms),
                child: AppText(
                  next,
                  key: const ValueKey('pay-next-salary'),
                  style: AppTypography.body.copyWith(
                    fontSize: 13,
                    height: 18 / 13,
                    fontWeight: FontWeight.w600,
                    color: LightColors.textBody,
                  ),
                ),
              ),
            ),
          ],
          if (onHistory != null) ...[
            const AppDivider(indent: 0, endIndent: 0),
            _PayRow(
              key: const ValueKey('pay-history'),
              height: 52,
              semanticLabel: 'Pay history, ${model.historySummary}',
              onTap: onHistory,
              child: Row(
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: AppIcon(
                      AppIcons.history,
                      size: 18,
                      color: AppPalette.stone500,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.ms),
                  AppText(
                    'Pay history',
                    style: AppTypography.body.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppPalette.stone600,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: AppText(
                      model.historySummary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: AppTypography.body.copyWith(
                        fontSize: 13,
                        height: 18 / 13,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.stone500,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _chevron,
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Nothing on file yet: a dashed bank tile and "Add account".
class _NoAccountCard extends StatelessWidget {
  const _NoAccountCard({required this.onAdd});

  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: AppSectionCard.cardPadding,
    child: _PayRow(
      key: const ValueKey('pay-no-account'),
      semanticLabel: onAdd == null
          ? 'No account yet. Where their salary is paid'
          : 'No account yet. Add account',
      onTap: onAdd,
      child: Row(
        children: [
          const AppDashedBorder(
            radius: 18,
            child: SizedBox.square(
              dimension: 36,
              child: AppIcon(
                AppIcons.landmark,
                size: 16,
                color: AppPalette.stone400,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.ms),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  'No account yet',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _accountTitle,
                ),
                const SizedBox(height: AppSpacing.xxs),
                AppText(
                  'Where their salary is paid',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _accountLine,
                ),
              ],
            ),
          ),
          if (onAdd != null) ...[
            const SizedBox(width: AppSpacing.ms),
            AppText('Add account', style: _linkStyle),
          ],
        ],
      ),
    ),
  );
}

TextStyle get _accountTitle => AppTypography.body.copyWith(
  fontSize: 15,
  height: 20 / 15,
  fontWeight: FontWeight.w700,
  color: LightColors.textStrong,
);

TextStyle get _accountLine => AppTypography.body.copyWith(
  fontSize: 13,
  height: 18 / 13,
  fontWeight: FontWeight.w600,
  color: LightColors.textMuted,
);

/// The accounts on file, primary first, and "Add a backup account" under a
/// lone primary.
class _AccountsCard extends StatelessWidget {
  const _AccountsCard({
    required this.model,
    required this.onOpen,
    required this.onAddBackup,
  });

  final StaffPayViewModel model;

  /// Null when the viewer can't change pay.
  final ValueChanged<PayoutAccount>? onOpen;
  final VoidCallback? onAddBackup;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: AppSectionCard.cardPadding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, account) in model.accounts.indexed) ...[
          if (index > 0) const AppDivider(indent: 0, endIndent: 0),
          _AccountRow(
            key: ValueKey('pay-account-${account.id}'),
            account: account,
            line: model.accountLine(account),
            model: model,
            onTap: onOpen == null ? null : () => onOpen!(account),
          ),
        ],
        if (onAddBackup != null) ...[
          const AppDivider(indent: 0, endIndent: 0),
          _PayRow(
            key: const ValueKey('pay-add-backup'),
            height: 60,
            semanticLabel: 'Add a backup account',
            onTap: onAddBackup,
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: LightColors.primaryPrimaryMute,
                    shape: BoxShape.circle,
                  ),
                  child: const AppIcon(
                    AppIcons.plus,
                    size: 16,
                    color: LightColors.primaryPrimaryText,
                  ),
                ),
                const SizedBox(width: AppSpacing.ms),
                Expanded(
                  child: AppText(
                    'Add a backup account',
                    style: _accountTitle.copyWith(
                      color: LightColors.primaryPrimaryText,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    super.key,
    required this.account,
    required this.line,
    required this.model,
    required this.onTap,
  });

  final PayoutAccount account;
  final String line;
  final StaffPayViewModel model;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => _PayRow(
    semanticLabel:
        '${account.bankName}, ${account.isPrimary ? 'primary' : 'backup'}. $line',
    onTap: onTap,
    child: Row(
      children: [
        BankLogo(bank: model.bankOf(account)),
        const SizedBox(width: AppSpacing.ms),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(
                account.bankName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _accountTitle,
              ),
              const SizedBox(height: AppSpacing.xxs),
              AppText(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _accountLine,
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        _RoleChip(primary: account.isPrimary),
        if (onTap != null) ...[const SizedBox(width: AppSpacing.sm), _chevron],
      ],
    ),
  );
}

/// "Primary" (aubergine tint) or "Backup" (stone tint): flat, no border.
class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.primary});

  final bool primary;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: primary ? LightColors.primaryPrimaryMute : AppPalette.stone100,
      borderRadius: AppRadius.brPill,
    ),
    child: AppText(
      primary ? 'Primary' : 'Backup',
      style: AppTypography.caption.copyWith(
        fontWeight: FontWeight.w700,
        color: primary ? LightColors.primaryPrimaryText : AppPalette.stone600,
      ),
    ),
  );
}

/// While the first read runs: one card of grey bars where the salary goes.
class _PayLoading extends StatelessWidget {
  const _PayLoading({super.key});

  @override
  Widget build(BuildContext context) => AppCard(
    padding: AppSectionCard.cardPadding,
    child: const SizedBox(
      height: StaffPaySection.rowHeight,
      child: AppShimmer(
        child: Row(
          children: [
            ShimmerBox(width: 20, height: 20, radius: 4),
            SizedBox(width: AppSpacing.ms),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ShimmerBox(width: 140, height: 12),
                  SizedBox(height: AppSpacing.sm),
                  ShimmerBox(width: 90, height: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The lock and "Only the owner and bursar see this" at the right of the
/// title. It shrinks (with an ellipsis) rather than overflow on a narrow
/// screen or a large text size.
class _LockNote extends StatelessWidget {
  const _LockNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.sizeOf(context).width * 0.7,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const AppIcon(AppIcons.lock, size: 13, color: LightColors.textMuted),
        const SizedBox(width: 5),
        Flexible(
          child: AppText(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.caption.copyWith(
              fontWeight: FontWeight.w600,
              color: LightColors.textMuted,
            ),
          ),
        ),
      ],
    ),
  );
}
