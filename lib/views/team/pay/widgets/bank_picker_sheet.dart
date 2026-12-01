import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hamrash_admin/api/models/pay/bank.dart';
import 'package:hamrash_admin/core/bottomSheets/app_sheet.dart';
import 'package:hamrash_admin/core/constants/app_colors.dart';
import 'package:hamrash_admin/core/constants/app_typography.dart';
import 'package:hamrash_admin/core/constants/spacing_constants.dart';
import 'package:hamrash_admin/core/widgets/app_divider.dart';
import 'package:hamrash_admin/core/widgets/app_empty_state.dart';
import 'package:hamrash_admin/core/widgets/app_icons.dart';
import 'package:hamrash_admin/core/widgets/app_search_field.dart';
import 'package:hamrash_admin/core/widgets/app_spinner.dart';
import 'package:hamrash_admin/core/widgets/app_text.dart';
import 'package:hamrash_admin/core/widgets/button/bouncy_button.dart';
import 'package:hamrash_admin/core/widgets/load_error_view.dart';
import 'package:hamrash_admin/views/team/pay/widgets/bank_logo.dart';

/// 9.48 · Pick a bank: one A–Z list of banks, microfinance banks and
/// wallets, each with its logo, and a search that matches the name or any
/// other name it is known by. The picked bank has a tick. Closes with the
/// [Bank] that was tapped.
class BankPickerSheet extends StatefulWidget {
  const BankPickerSheet({super.key, required this.load, this.selected});

  /// Reads the bank list (kept by the service, so only the first open waits).
  final Future<List<Bank>> Function() load;
  final Bank? selected;

  static Future<Bank?> show(
    BuildContext context, {
    required Future<List<Bank>> Function() load,
    Bank? selected,
  }) => Navigator.of(context).push<Bank>(
    AppSheetRoute<Bank>(
      size: AppSheetSize.floating,
      child: BankPickerSheet(load: load, selected: selected),
    ),
  );

  @override
  State<BankPickerSheet> createState() => _BankPickerSheetState();
}

class _BankPickerSheetState extends State<BankPickerSheet> {
  static const _rowHeight = 56.0;
  static const _rowExtent = _rowHeight + 1;

  final _scroll = ScrollController();
  List<Bank>? _banks;
  Object? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    setState(() => _error = null);
    try {
      final banks = await widget.load();
      if (!mounted) return;
      setState(() => _banks = banks);
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealSelected());
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _revealSelected() {
    final selected = widget.selected;
    final banks = _banks;
    if (selected == null || banks == null || !_scroll.hasClients) return;
    final index = banks.indexWhere(selected.isSame);
    if (index < 0) return;
    _scroll.jumpTo(
      math.min(index * _rowExtent, _scroll.position.maxScrollExtent),
    );
  }

  List<Bank> get _visible {
    final banks = _banks ?? const <Bank>[];
    if (_query.trim().isEmpty) return banks;
    return [
      for (final bank in banks)
        if (bank.matches(_query)) bank,
    ];
  }

  void _search(String value) {
    setState(() => _query = value);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Nearly the whole screen, less the sheet's header and search.
    final listHeight = math.max(
      200.0,
      media.size.height - media.padding.top - media.viewInsets.bottom - 250,
    );

    return AppSheet(
      title: 'Pick a bank',
      subtitle: 'Banks, microfinance banks and wallets',
      scrollableBody: false,
      bodyPadding: const EdgeInsets.fromLTRB(
        AppSpacing.ml,
        AppSpacing.ms,
        AppSpacing.ml,
        AppSpacing.ml,
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSearchField(
            key: const ValueKey('bank-search'),
            hintText: 'Search by bank name',
            onChanged: _search,
          ),
          const SizedBox(height: AppSpacing.sm),
          Flexible(
            child: SizedBox(height: listHeight, child: _content()),
          ),
        ],
      ),
    );
  }

  Widget _content() {
    if (_error != null) {
      return Center(
        child: SingleChildScrollView(
          child: LoadErrorView(
            title: "Couldn't load the banks",
            message: 'Check your connection and try again.',
            onRetry: _read,
          ),
        ),
      );
    }
    final banks = _banks;
    if (banks == null) return const Center(child: AppSpinner());
    final visible = _visible;
    if (visible.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: AppEmptyState(
            compact: true,
            icon: AppIcons.search,
            title: 'No results for “${_query.trim()}”',
            subtitle: 'Check the spelling, or try a shorter name.',
            topPadding: AppSpacing.none,
          ),
        ),
      );
    }
    final selected = widget.selected;
    return ListView.separated(
      controller: _scroll,
      padding: EdgeInsets.zero,
      itemCount: visible.length,
      separatorBuilder: (_, _) => const AppDivider(indent: 0, endIndent: 0),
      itemBuilder: (context, index) {
        final bank = visible[index];
        return _BankRow(
          bank: bank,
          picked: selected != null && bank.isSame(selected),
          onTap: () => Navigator.of(context).pop(bank),
        );
      },
    );
  }
}

class _BankRow extends StatelessWidget {
  const _BankRow({
    required this.bank,
    required this.picked,
    required this.onTap,
  });

  final Bank bank;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: picked,
    label: bank.name,
    excludeSemantics: true,
    child: BouncyButton(
      onPressed: onTap,
      pressedScale: 0.98,
      child: Container(
        height: _BankPickerSheetState._rowHeight,
        color: Colors.transparent,
        child: Row(
          children: [
            BankLogo(bank: bank, size: 32),
            const SizedBox(width: AppSpacing.ms),
            Expanded(
              child: AppText(
                bank.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.body.copyWith(
                  fontSize: 15,
                  height: 20 / 15,
                  fontWeight: picked ? FontWeight.w700 : FontWeight.w600,
                  color: LightColors.textStrong,
                ),
              ),
            ),
            if (picked) ...[
              const SizedBox(width: AppSpacing.sm),
              const AppIcon(
                AppIcons.check,
                size: 20,
                color: LightColors.primaryPrimaryText,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
