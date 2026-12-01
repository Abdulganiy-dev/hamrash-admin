import 'package:flutter/material.dart';
import 'package:hamrash_admin/core/constants/app_colors.dart';
import 'package:hamrash_admin/core/constants/app_typography.dart';
import 'package:hamrash_admin/core/constants/radius_containers.dart';
import 'package:hamrash_admin/core/constants/spacing_constants.dart';
import 'package:hamrash_admin/core/widgets/app_icons.dart';
import 'package:hamrash_admin/core/widgets/app_text.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_view_model.dart';

/// 9.50 / 9.50a · What removing an account changes, in a pale red box: a red
/// cross for what they lose, a tick for what stays.
class RemoveAccountBody extends StatelessWidget {
  const RemoveAccountBody({super.key, required this.effects});

  final List<PayEffect> effects;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: 14,
    ),
    decoration: BoxDecoration(
      color: LightColors.errorErrorMute,
      borderRadius: AppRadius.brLg,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, effect) in effects.indexed) ...[
          if (index > 0) const SizedBox(height: AppSpacing.ms),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon(
                effect.isLoss ? AppIcons.x : AppIcons.check,
                size: 18,
                color: effect.isLoss
                    ? LightColors.errorErrorText
                    : LightColors.primaryPrimaryDefault,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppText(
                  effect.text,
                  style: AppTypography.body.copyWith(
                    height: 20 / 14,
                    color: LightColors.textStrong,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}
