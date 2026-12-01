import 'package:flutter/material.dart';
import 'package:hamrash_admin/core/bottomSheets/app_sheet.dart';
import 'package:hamrash_admin/core/constants/app_typography.dart';
import 'package:hamrash_admin/core/constants/spacing_constants.dart';
import 'package:hamrash_admin/core/utils/app_date_format.dart';
import 'package:hamrash_admin/core/utils/money_format.dart';
import 'package:hamrash_admin/core/widgets/app_sheet_error.dart';
import 'package:hamrash_admin/core/widgets/app_text_field.dart';
import 'package:hamrash_admin/core/widgets/button/app_button_variants.dart';
import 'package:hamrash_admin/core/widgets/pickers/app_date_fields.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_view_model.dart';
import 'package:hamrash_admin/views/team/pay/widgets/pay_input_formatters.dart';

/// 9.46 · Set salary: the monthly gross in naira and the day it starts. A
/// later day schedules the change (the current amount stays until then) and
/// the old amount stays in the pay history. Closes with `true` once saved.
class SetSalarySheet extends StatefulWidget {
  const SetSalarySheet({super.key, required this.model});

  final StaffPayViewModel model;

  static Future<bool?> show(
    BuildContext context, {
    required StaffPayViewModel model,
  }) => Navigator.of(context).push<bool>(
    AppSheetRoute<bool>(
      size: AppSheetSize.floating,
      child: SetSalarySheet(model: model),
    ),
  );

  /// The database refuses a start date more than a year ahead.
  static const maxDaysAhead = 366;

  @override
  State<SetSalarySheet> createState() => _SetSalarySheetState();
}

class _SetSalarySheetState extends State<SetSalarySheet> {
  late final TextEditingController _amount = TextEditingController(
    text: switch (widget.model.salary) {
      final current? => MoneyFormat.grouped(current.monthlyGross),
      null => '',
    },
  );
  late DateTime _from = AppDateFormat.dateOnly(DateTime.now());
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  double? get _value {
    final value = MoneyFormat.parse(_amount.text);
    if (value == null || value <= 0 || value >= 1000000000) return null;
    return value;
  }

  bool get _canSave => !_saving && _value != null;

  Future<void> _save() async {
    final value = _value;
    if (value == null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.model.setSalary(amount: value, from: _from);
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

  @override
  Widget build(BuildContext context) {
    final today = AppDateFormat.dateOnly(DateTime.now());
    return AppSheet(
      title: 'Set salary',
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
          AppTextField(
            key: const ValueKey('salary-amount'),
            label: 'Monthly salary',
            prefixText: '₦',
            hintText: '0',
            helperText: 'Gross pay, before tax and deductions.',
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [AmountInputFormatter()],
            textInputAction: TextInputAction.done,
            textStyle: AppTypography.heading(
              22,
              lineHeight: 28,
            ).copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.22),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 14,
            ),
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: AppSpacing.md),
          AppDateField(
            label: 'Starts from',
            value: _from,
            firstDate: DateTime(2000),
            lastDate: today.add(
              const Duration(days: SetSalarySheet.maxDaysAhead),
            ),
            valueFormatter: AppDateFormat.dayMonthYear,
            helperText:
                'Pick a later date to schedule a change; the current amount '
                'stays until then. Old amounts stay in their pay history.',
            onChanged: (date) => setState(() {
              _from = date;
              _error = null;
            }),
          ),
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
            child: const Text('Save salary'),
          ),
        ],
      ),
    );
  }
}
