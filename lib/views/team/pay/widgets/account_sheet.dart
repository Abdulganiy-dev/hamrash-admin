import 'package:flutter/material.dart';
import 'package:hamrash_admin/api/models/pay/bank.dart';
import 'package:hamrash_admin/api/models/pay/payout_account.dart';
import 'package:hamrash_admin/core/bottomSheets/app_sheet.dart';
import 'package:hamrash_admin/core/constants/app_colors.dart';
import 'package:hamrash_admin/core/constants/app_typography.dart';
import 'package:hamrash_admin/core/constants/radius_containers.dart';
import 'package:hamrash_admin/core/constants/spacing_constants.dart';
import 'package:hamrash_admin/core/widgets/app_icons.dart';
import 'package:hamrash_admin/core/widgets/app_sheet_error.dart';
import 'package:hamrash_admin/core/widgets/app_text.dart';
import 'package:hamrash_admin/core/widgets/app_text_field.dart';
import 'package:hamrash_admin/core/widgets/app_toast.dart';
import 'package:hamrash_admin/core/widgets/button/app_button_variants.dart';
import 'package:hamrash_admin/core/widgets/pickers/app_picker_field.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_view_model.dart';
import 'package:hamrash_admin/views/team/pay/widgets/bank_logo.dart';
import 'package:hamrash_admin/views/team/pay/widgets/bank_picker_sheet.dart';
import 'package:hamrash_admin/views/team/pay/widgets/pay_input_formatters.dart';

/// 9.47 · Add an account, or change one (the same sheet, filled in): the
/// bank (opens 9.48), the 10-digit account number and the account name,
/// typed by hand. The first account becomes the primary and the second the
/// backup. Closes with `true` once saved.
class AccountSheet extends StatefulWidget {
  const AccountSheet({super.key, required this.model, this.account});

  final StaffPayViewModel model;

  /// The account being changed; null when adding one.
  final PayoutAccount? account;

  static Future<bool?> show(
    BuildContext context, {
    required StaffPayViewModel model,
    PayoutAccount? account,
  }) => Navigator.of(context).push<bool>(
    AppSheetRoute<bool>(
      size: AppSheetSize.floating,
      child: AccountSheet(model: model, account: account),
    ),
  );

  @override
  State<AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<AccountSheet> {
  late final TextEditingController _number = TextEditingController(
    text: widget.account?.spacedNumber ?? '',
  );
  late final TextEditingController _name = TextEditingController(
    text: widget.account?.accountName ?? widget.model.staffName,
  );
  late Bank? _bank = widget.account == null
      ? null
      : widget.model.bankOf(widget.account!);
  bool _saving = false;
  String? _error;

  bool get _changing => widget.account != null;

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    super.dispose();
  }

  String get _digits => AccountNumberInputFormatter.digitsOf(_number.text);
  String get _accountName => _name.text.trim();

  /// Changing needs something to change.
  bool get _changed {
    final account = widget.account;
    if (account == null) return true;
    return _bank?.name != account.bankName ||
        _bank?.code != account.bankCode ||
        _digits != account.accountNumber ||
        _accountName != account.accountName;
  }

  bool get _canSave =>
      !_saving &&
      _bank != null &&
      _digits.length == AccountNumberInputFormatter.length &&
      _accountName.isNotEmpty &&
      _changed;

  Future<void> _pickBank() async {
    try {
      final picked = await BankPickerSheet.show(
        context,
        load: widget.model.loadBanks,
        selected: _bank,
      );
      if (picked != null && mounted) {
        setState(() {
          _bank = picked;
          _error = null;
        });
      }
    } catch (_) {
      AppToast.show("Couldn't open the bank list.", type: AppToastType.error);
    }
  }

  Future<void> _save() async {
    final bank = _bank;
    if (!_canSave || bank == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final account = widget.account;
    final error = account == null
        ? await widget.model.addAccount(
            bank: bank,
            accountNumber: _digits,
            accountName: _accountName,
          )
        : await widget.model.changeAccount(
            account,
            bank: bank,
            accountNumber: _digits,
            accountName: _accountName,
          );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  String get _title => _changing
      ? 'Change account'
      : (widget.model.accounts.isEmpty ? 'Add account' : 'Add backup account');

  @override
  Widget build(BuildContext context) {
    final bank = _bank;
    final first = !_changing && widget.model.accounts.isEmpty;
    return AppSheet(
      title: _title,
      subtitle: 'For ${widget.model.staffName}',
      bodyPadding: const EdgeInsets.fromLTRB(
        AppSpacing.ml,
        AppSpacing.ms,
        AppSpacing.ml,
        AppSpacing.md,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPickerField(
            key: const ValueKey('account-bank'),
            label: 'Bank',
            placeholder: 'Choose a bank',
            valueText: bank?.name,
            valueChild: bank == null
                ? null
                : Row(
                    children: [
                      BankLogo(bank: bank, size: 28),
                      const SizedBox(width: AppSpacing.ms),
                      Expanded(
                        child: AppText(
                          bank.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodyLarge.copyWith(
                            fontWeight: FontWeight.w500,
                            color: LightColors.textStrong,
                          ),
                        ),
                      ),
                    ],
                  ),
            onTap: _pickBank,
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            key: const ValueKey('account-number'),
            label: 'Account number',
            hintText: '012 345 6789',
            controller: _number,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            inputFormatters: const [AccountNumberInputFormatter()],
            textStyle: AppTypography.bodyLarge.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: 0.96,
            ),
            suffixIcon: AppText(
              '${_digits.length}/${AccountNumberInputFormatter.length}',
              style: AppTypography.caption.copyWith(
                fontWeight: FontWeight.w600,
                color: LightColors.textMuted,
              ),
            ),
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            key: const ValueKey('account-name'),
            label: 'Account name',
            hintText: 'As on the account',
            helperText:
                'Exactly as the bank shows it. Check it with them before '
                'saving.',
            controller: _name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() => _error = null),
          ),
          if (first) ...[
            const SizedBox(height: AppSpacing.md),
            const _FirstAccountNote(),
          ],
        ],
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error case final message?) AppSheetError(message),
          AppPrimaryButton(
            useGradient: true,
            height: 48,
            isLoading: _saving,
            loadingText: 'Saving…',
            isDisabled: !_canSave,
            onPressed: _save,
            child: Text(_changing ? 'Save changes' : 'Add account'),
          ),
        ],
      ),
    );
  }
}

/// "Their first account becomes the primary one. You can add one backup
/// after."
class _FirstAccountNote extends StatelessWidget {
  const _FirstAccountNote();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: LightColors.primaryPrimaryMute,
      borderRadius: AppRadius.brControl,
    ),
    child: Row(
      children: [
        const AppIcon(
          AppIcons.info,
          size: 18,
          color: LightColors.primaryPrimaryText,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: AppText(
            'Their first account becomes the primary one. You can add one '
            'backup after.',
            style: AppTypography.body.copyWith(
              fontSize: 13,
              height: 18 / 13,
              fontWeight: FontWeight.w600,
              color: LightColors.primaryPrimaryText,
            ),
          ),
        ),
      ],
    ),
  );
}
