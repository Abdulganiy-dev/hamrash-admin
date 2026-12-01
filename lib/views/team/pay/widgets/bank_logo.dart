import 'package:flutter/material.dart';
import 'package:hamrash_admin/api/models/pay/bank.dart';
import 'package:hamrash_admin/core/constants/app_colors.dart';
import 'package:hamrash_admin/core/constants/app_typography.dart';
import 'package:hamrash_admin/core/widgets/app_text.dart';
import 'package:hamrash_admin/core/widgets/image_view.dart';

/// A bank's logo as a round picture with a stone-200 border. Falls back to
/// the bank's initials while the logo loads, when it fails, and for a bank
/// without one.
class BankLogo extends StatelessWidget {
  const BankLogo({super.key, required this.bank, this.size = 36});

  final Bank bank;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = _Initials(initials: bank.initials, size: size);
    final url = bank.logoUrl;
    return Container(
      key: const ValueKey('bank-logo'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppPalette.white,
        border: Border.all(color: AppPalette.stone200),
      ),
      child: ClipOval(
        child: url == null || url.isEmpty
            ? fallback
            : CachedNetworkImageWidget(
                imageUrl: url,
                width: size,
                height: size,
                memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                placeholder: fallback,
                errorWidget: fallback,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
              ),
      ),
    );
  }
}

class _Initials extends StatelessWidget {
  const _Initials({required this.initials, required this.size});

  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    color: AppPalette.stone100,
    child: AppText(
      initials,
      style: AppTypography.caption.copyWith(
        fontSize: size * 0.36,
        height: 1,
        fontWeight: FontWeight.w800,
        color: AppPalette.stone600,
      ),
    ),
  );
}
