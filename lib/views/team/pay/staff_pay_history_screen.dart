import 'package:flutter/material.dart';
import 'package:hamrash_admin/api/models/pay/bank.dart';
import 'package:hamrash_admin/api/models/pay/staff_pay.dart';
import 'package:hamrash_admin/core/constants/app_colors.dart';
import 'package:hamrash_admin/core/constants/spacing_constants.dart';
import 'package:hamrash_admin/core/widgets/app_empty_state.dart';
import 'package:hamrash_admin/core/widgets/app_icons.dart';
import 'package:hamrash_admin/core/widgets/default_scaffold.dart';
import 'package:hamrash_admin/services/navigation_service.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_history_view_model.dart';
import 'package:hamrash_admin/views/team/pay/widgets/pay_history_sections.dart';
import 'package:stacked/stacked.dart';

/// 9.53 · Pay history: every salary the staff member has had (upcoming,
/// current, then past with their date ranges) and the accounts that were
/// changed or removed, each with who did it and when. Read-only, for
/// everyone who can see the Pay card. It shows the [pay] the card already
/// loaded, so it makes no call of its own.
class StaffPayHistoryScreen extends StatelessWidget {
  const StaffPayHistoryScreen({
    super.key,
    required this.pay,
    required this.staffName,
    this.staffMeta = '',
    this.staffPhotoUrl,
    this.banks = const [],
  });

  final StaffPay pay;
  final String staffName;

  /// "Teacher · KCL/STF/0002".
  final String staffMeta;
  final String? staffPhotoUrl;

  /// The bank list if the card already has it, for the logos.
  final List<Bank> banks;

  /// Opens the history on top of the staff page.
  static Future<void> open({
    required StaffPay pay,
    required String staffName,
    String staffMeta = '',
    String? staffPhotoUrl,
    List<Bank> banks = const [],
  }) => NavigationService.animatedNavigation<void>(
    screen: StaffPayHistoryScreen(
      pay: pay,
      staffName: staffName,
      staffMeta: staffMeta,
      staffPhotoUrl: staffPhotoUrl,
      banks: banks,
    ),
  );

  @override
  Widget build(BuildContext context) =>
      ViewModelBuilder<StaffPayHistoryViewModel>.reactive(
        viewModelBuilder: () => StaffPayHistoryViewModel(
          pay: pay,
          staffName: staffName,
          staffMeta: staffMeta,
          staffPhotoUrl: staffPhotoUrl,
          banks: banks,
        ),
        onViewModelReady: (model) => model.loadBanks(),
        builder: (context, model, _) => DefaultScaffold(
          title: 'Pay history',
          showBackButton: true,
          onBackPressed: NavigationService.popScreen,
          backgroundColor: AppPalette.linen,
          body: _Body(model: model),
        ),
      );
}

class _Body extends StatelessWidget {
  const _Body({required this.model});

  final StaffPayHistoryViewModel model;

  @override
  Widget build(BuildContext context) {
    final insets = ScaffoldInsets.of(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.screen,
        insets.bodyTopInset + AppSpacing.sm,
        AppSpacing.screen,
        insets.bodyBottomInset + AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PayHistoryPerson(model: model),
          if (model.isEmpty)
            const AppEmptyState(
              key: ValueKey('history-empty'),
              icon: AppIcons.history,
              title: 'No pay history yet',
              subtitle:
                  'Salaries and accounts that are changed or removed will '
                  'show up here.',
            )
          else ...[
            if (model.hasSalaries) ...[
              const SizedBox(height: AppSpacing.lg),
              SalaryTimelineSection(entries: model.salaries),
            ],
            if (model.hasPastAccounts) ...[
              const SizedBox(height: AppSpacing.lg),
              PastAccountsSection(model: model),
            ],
          ],
        ],
      ),
    );
  }
}
