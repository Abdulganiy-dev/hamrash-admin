import 'package:flutter/material.dart';
import 'package:hamrash_admin/api/models/pay/payout_account.dart';
import 'package:hamrash_admin/core/bottomSheets/app_sheet.dart';
import 'package:hamrash_admin/core/constants/app_colors.dart';
import 'package:hamrash_admin/core/constants/app_typography.dart';
import 'package:hamrash_admin/core/constants/spacing_constants.dart';
import 'package:hamrash_admin/core/widgets/app_divider.dart';
import 'package:hamrash_admin/core/widgets/app_icons.dart';
import 'package:hamrash_admin/core/widgets/app_text.dart';
import 'package:hamrash_admin/core/widgets/button/bouncy_button.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_view_model.dart';

/// What the actions sheet can hand back.
enum AccountAction { makePrimary, change, remove }

/// 9.49 · An account's actions: its bank and role in the title, its full
/// number and name under it, then Make primary (the backup only), Change
/// account and Remove account. The sheet closes with the chosen
/// [AccountAction] and the page carries it out.
class AccountActionsSheet extends StatelessWidget {
  const AccountActionsSheet({
    super.key,
    required this.account,
    required this.makePrimaryCaption,
    required this.removeCaption,
  });

  final PayoutAccount account;

  /// "Salary goes here from now on. GTBank becomes the backup."
  final String makePrimaryCaption;

  /// "Salary keeps going to GTBank."
  final String removeCaption;

  static Future<AccountAction?> show(
    BuildContext context, {
    required StaffPayViewModel model,
    required PayoutAccount account,
  }) {
    final primary = model.primary;
    final backup = model.backup;
    final primaryName = primary?.bankName ?? 'The current primary';
    final String removeCaption;
    if (!account.isPrimary) {
      removeCaption = primary == null
          ? 'Their pay history keeps a record of it.'
          : 'Salary keeps going to ${primary.bankName}.';
    } else if (backup != null) {
      removeCaption = '${backup.bankName} becomes the primary account.';
    } else {
      removeCaption = 'Salary has nowhere to go until you add an account.';
    }
    return Navigator.of(context).push<AccountAction>(
      AppSheetRoute<AccountAction>(
        size: AppSheetSize.floating,
        child: AccountActionsSheet(
          account: account,
          makePrimaryCaption:
              'Salary goes here from now on. $primaryName becomes the backup.',
          removeCaption: removeCaption,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = <_ActionRow>[
      if (!account.isPrimary)
        _ActionRow(
          key: const ValueKey('account-make-primary'),
          icon: AppIcons.star,
          title: 'Make primary',
          caption: makePrimaryCaption,
          onTap: () => Navigator.of(context).pop(AccountAction.makePrimary),
        ),
      _ActionRow(
        key: const ValueKey('account-change'),
        icon: AppIcons.pencil,
        title: 'Change account',
        caption: 'Bank, account number or name.',
        onTap: () => Navigator.of(context).pop(AccountAction.change),
      ),
      _ActionRow(
        key: const ValueKey('account-remove'),
        icon: AppIcons.trash2,
        title: 'Remove account',
        caption: removeCaption,
        destructive: true,
        onTap: () => Navigator.of(context).pop(AccountAction.remove),
      ),
    ];

    return AppSheet(
      title:
          '${account.bankName} · ${account.isPrimary ? 'Primary' : 'Backup'}',
      subtitle: '${account.spacedNumber} · ${account.accountName}',
      bodyPadding: const EdgeInsets.fromLTRB(
        AppSpacing.ml,
        AppSpacing.ms,
        AppSpacing.ml,
        AppSpacing.sm,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) const AppDivider(indent: 0, endIndent: 0),
            row,
          ],
        ],
      ),
    );
  }
}

/// A row with a 20 icon slot, a 16 bold title and a quiet explanation.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.caption,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String caption;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$title. $caption',
    excludeSemantics: true,
    child: BouncyButton(
      onPressed: onTap,
      pressedScale: 0.98,
      child: Container(
        color: Colors.transparent,
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: AppIcon(
                icon,
                size: 18,
                color: destructive
                    ? LightColors.errorErrorDefault
                    : AppPalette.stone600,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppText(
                    title,
                    style: AppTypography.title.copyWith(
                      height: 22 / 16,
                      color: destructive
                          ? LightColors.errorErrorText
                          : LightColors.textStrong,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  AppText(
                    caption,
                    style: AppTypography.body.copyWith(
                      fontSize: 13,
                      height: 18 / 13,
                      fontWeight: FontWeight.w500,
                      color: LightColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
