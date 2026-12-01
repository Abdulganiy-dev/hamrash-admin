import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hamrash_admin/api/models/pay/payout_account.dart';
import 'package:hamrash_admin/api/models/pay/staff_pay.dart';
import 'package:hamrash_admin/api/models/pay/staff_salary.dart';
import 'package:hamrash_admin/core/constants/app_colors.dart';
import 'package:hamrash_admin/core/utils/view_util.dart';
import 'package:hamrash_admin/core/widgets/app_empty_state.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_history_screen.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_history_view_model.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_view_model.dart';
import 'package:hamrash_admin/views/team/pay/widgets/staff_pay_section.dart';
import 'package:hamrash_admin/api/models/organization_models/member_school.dart';
import 'package:hamrash_admin/api/models/organization_models/organization.dart';
import 'package:hamrash_admin/api/models/organization_models/organization_member.dart';

import 'pay_fakes.dart';

StaffSalary _salary(
  String id,
  double amount,
  DateTime from, {
  SalaryStatus status = SalaryStatus.past,
  DateTime? to,
  String? by = 'Amaka Okafor',
  DateTime? created,
}) => StaffSalary(
  id: id,
  monthlyGross: amount,
  effectiveFrom: from,
  effectiveTo: to,
  status: status,
  createdByName: by,
  createdAt: created ?? DateTime(2026, 8, 28, 12),
);

PayoutAccount _past(
  String id, {
  String bank = 'Access Bank Nigeria',
  String code = '000014',
  String number = '0691231123',
  bool primary = true,
  AccountEndReason? reason = AccountEndReason.changed,
  String? by = 'Amaka Okafor',
  DateTime? ended,
}) => PayoutAccount(
  id: id,
  isPrimary: primary,
  bankName: bank,
  bankCode: code,
  accountNumber: number,
  accountName: 'Ngozi Eze',
  endReason: reason,
  endedAt: ended ?? DateTime(2026, 3, 3, 12),
  endedByName: by,
);

/// Upcoming, current, past, past (the first ever): the Paper artboard.
StaffPay _fullPay() => StaffPay(
  canEdit: true,
  salary: _salary(
    's3',
    185000,
    DateTime(2026, 9),
    status: SalaryStatus.current,
  ),
  nextSalary: _salary(
    's4',
    200000,
    DateTime(2027),
    status: SalaryStatus.upcoming,
    by: 'Tunde Adeyemi',
    created: DateTime(2026, 11, 20, 12),
  ),
  salaryHistory: [
    _salary(
      's4',
      200000,
      DateTime(2027),
      status: SalaryStatus.upcoming,
      by: 'Tunde Adeyemi',
      created: DateTime(2026, 11, 20, 12),
    ),
    _salary('s3', 185000, DateTime(2026, 9), status: SalaryStatus.current),
    _salary(
      's2',
      160000,
      DateTime(2026),
      to: DateTime(2026, 8, 31),
      created: DateTime(2025, 12, 18, 12),
    ),
    _salary(
      's1',
      150000,
      DateTime(2025, 9, 5),
      to: DateTime(2025, 12, 31),
      by: 'Tunde Adeyemi',
      created: DateTime(2025, 9, 5, 12),
    ),
  ],
  pastAccounts: [
    _past('p1'),
    _past(
      'p2',
      bank: 'Kuda',
      code: '000',
      number: '2041237760',
      primary: false,
      reason: AccountEndReason.removed,
      by: 'Tunde Adeyemi',
      ended: DateTime(2026, 1, 14, 12),
    ),
  ],
);

StaffPayHistoryViewModel _model(StaffPay pay) => StaffPayHistoryViewModel(
  pay: pay,
  staffName: 'Ngozi Eze',
  staffMeta: 'Teacher · KCL/STF/0002',
);

void main() {
  group('StaffPayHistoryViewModel', () {
    test('words every salary, newest first, with ranges and who set it', () {
      final salaries = _model(_fullPay()).salaries;

      expect(salaries.map((s) => s.amount), [
        '₦200,000',
        '₦185,000',
        '₦160,000',
        '₦150,000',
      ]);
      expect(salaries.map((s) => s.chip), ['Upcoming', 'Current', null, null]);
      expect(salaries.map((s) => s.dateLine), [
        'From 1 Jan 2027',
        'From 1 Sep 2026',
        '1 Jan 2026 – 31 Aug 2026',
        '5 Sep 2025 – 31 Dec 2025 · Starting salary',
      ]);
      expect(salaries.map((s) => s.caption), [
        'Set by Tunde Adeyemi · 20 Nov 2026',
        'Set by Amaka Okafor · 28 Aug 2026',
        'Set by Amaka Okafor · 18 Dec 2025',
        'Set by Tunde Adeyemi · 5 Sep 2025',
      ]);
    });

    test('a missing name says Someone', () {
      final model = _model(
        StaffPay(
          canEdit: true,
          salaryHistory: [
            _salary('a', 1000, DateTime(2026), by: null),
            _salary('b', 2000, DateTime(2025), by: '  '),
          ],
        ),
      );

      expect(model.salaries.first.caption, startsWith('Set by Someone'));
      expect(model.salaries.last.caption, startsWith('Set by Someone'));
    });

    test(
      'a same-day correction is Corrected and never the Starting salary',
      () {
        final model = _model(
          StaffPay(
            canEdit: true,
            salaryHistory: [
              _salary(
                'b',
                160000,
                DateTime(2026),
                status: SalaryStatus.current,
              ),
              _salary(
                'a',
                150000,
                DateTime(2026),
                status: SalaryStatus.superseded,
              ),
            ],
          ),
        );

        final [current, corrected] = model.salaries;
        expect(current.chip, 'Current');
        // The corrected row is the oldest, but the one that stood is the start.
        expect(current.dateLine, 'From 1 Jan 2026 · Starting salary');
        expect(corrected.chip, 'Corrected');
        expect(corrected.dateLine, 'From 1 Jan 2026');
        expect(
          corrected.caption,
          'Set by Amaka Okafor · 28 Aug 2026 · corrected the same day',
        );
      },
    );

    test('words past accounts: what they were and who ended them', () {
      final entries = _model(_fullPay()).pastAccounts;

      expect(entries.map((e) => e.chip), ['Changed', 'Removed']);
      expect(entries.map((e) => e.line), [
        '069 ••• 1123 · Ngozi Eze · was primary',
        '204 ••• 7760 · Ngozi Eze · was backup',
      ]);
      expect(entries.map((e) => e.caption), [
        'Changed by Amaka Okafor · 3 Mar 2026',
        'Removed by Tunde Adeyemi · 14 Jan 2026',
      ]);
    });

    test('an account with no end reason or name still reads', () {
      final entry = _model(
        StaffPay(
          canEdit: true,
          pastAccounts: [_past('x', reason: null, by: null)],
        ),
      ).pastAccounts.single;

      expect(entry.chip, 'Removed');
      expect(entry.caption, 'Removed by Someone · 3 Mar 2026');
    });

    test('an answer without the new fields shows quiet past rows', () {
      final pay = StaffPay.fromJson({
        'can_edit': true,
        'salary': {
          'id': 'a',
          'monthly_gross': 185000,
          'effective_from': '2026-09-01',
        },
        'salary_history': [
          {'id': 'a', 'monthly_gross': 185000, 'effective_from': '2026-09-01'},
        ],
      });
      final entry = _model(pay).salaries.single;

      expect(entry.status, SalaryStatus.past);
      expect(entry.chip, isNull);
      expect(entry.dateLine, 'From 1 Sep 2026 · Starting salary');
      expect(entry.caption, 'Set by Someone');
    });

    test(
      'the current and scheduled salary are added if history left them out',
      () {
        final pay = StaffPay(
          canEdit: true,
          salary: _salary('c', 2, DateTime(2026), status: SalaryStatus.current),
          nextSalary: _salary(
            'n',
            3,
            DateTime(2027),
            status: SalaryStatus.upcoming,
          ),
          salaryHistory: [_salary('o', 1, DateTime(2025))],
        );

        expect(pay.timeline.map((s) => s.id), ['n', 'c', 'o']);
        expect(pay.historySummary, '3 salaries');
      },
    );

    test('initials come from the first and last name', () {
      expect(_model(_fullPay()).initials, 'NE');
    });
  });

  group('Pay history screen', () {
    Future<void> pump(WidgetTester tester, StaffPay pay) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: StaffPayHistoryScreen(
            pay: pay,
            staffName: 'Ngozi Eze',
            staffMeta: 'Teacher · KCL/STF/0002',
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    BoxDecoration dotOf(WidgetTester tester, String status) =>
        tester
                .widget<Container>(
                  find.byKey(ValueKey('history-dot-$status')).first,
                )
                .decoration!
            as BoxDecoration;

    testWidgets('the person, both sections and the timeline in order', (
      tester,
    ) async {
      await pump(tester, _fullPay());

      expect(find.text('Pay history'), findsOneWidget); // the app bar
      expect(find.text('Ngozi Eze'), findsOneWidget);
      expect(find.text('Teacher · KCL/STF/0002'), findsOneWidget);
      expect(find.text('NE'), findsOneWidget);
      expect(find.text('Salary'), findsOneWidget);
      expect(find.text('Monthly, before deductions'), findsOneWidget);
      expect(find.text('Past accounts'), findsOneWidget);
      expect(find.text('Removed or changed'), findsOneWidget);

      final upcoming = tester.getTopLeft(find.text('₦200,000')).dy;
      final current = tester.getTopLeft(find.text('₦185,000')).dy;
      final past = tester.getTopLeft(find.text('₦160,000')).dy;
      final first = tester.getTopLeft(find.text('₦150,000')).dy;
      expect(upcoming < current && current < past && past < first, isTrue);

      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('Current'), findsOneWidget);
      expect(find.text('From 1 Jan 2027'), findsOneWidget);
      expect(find.text('1 Jan 2026 – 31 Aug 2026'), findsOneWidget);
      expect(
        find.text('5 Sep 2025 – 31 Dec 2025 · Starting salary'),
        findsOneWidget,
      );
      expect(find.text('Set by Tunde Adeyemi · 20 Nov 2026'), findsOneWidget);
    });

    testWidgets('dots: hollow warning ring, success fill, stone-300 for past', (
      tester,
    ) async {
      await pump(tester, _fullPay());

      final upcoming = dotOf(tester, 'upcoming');
      expect(upcoming.color, AppPalette.white);
      expect(
        (upcoming.border! as Border).top.color,
        LightColors.warningWarningDefault,
      );
      expect(dotOf(tester, 'current').color, LightColors.successSuccessDefault);
      expect(find.byKey(const ValueKey('history-dot-past')), findsNWidgets(2));
      expect(dotOf(tester, 'past').color, AppPalette.stone300);
    });

    testWidgets('a corrected row shows a hollow stone dot and its caption', (
      tester,
    ) async {
      await pump(
        tester,
        StaffPay(
          canEdit: true,
          salaryHistory: [
            _salary('b', 160000, DateTime(2026), status: SalaryStatus.current),
            _salary(
              'a',
              150000,
              DateTime(2026),
              status: SalaryStatus.superseded,
            ),
          ],
        ),
      );

      expect(find.text('Corrected'), findsOneWidget);
      expect(
        find.text('Set by Amaka Okafor · 28 Aug 2026 · corrected the same day'),
        findsOneWidget,
      );
      final dot = dotOf(tester, 'superseded');
      expect(dot.color, AppPalette.white);
      expect((dot.border! as Border).top.color, AppPalette.stone300);
    });

    testWidgets('past accounts: chip, what it was and who ended it', (
      tester,
    ) async {
      await pump(tester, _fullPay());

      expect(find.text('Access Bank Nigeria'), findsOneWidget);
      expect(find.text('Kuda'), findsOneWidget);
      expect(find.text('Changed'), findsOneWidget);
      expect(find.text('Removed'), findsOneWidget);
      expect(
        find.text('069 ••• 1123 · Ngozi Eze · was primary'),
        findsOneWidget,
      );
      expect(
        find.text('204 ••• 7760 · Ngozi Eze · was backup'),
        findsOneWidget,
      );
      expect(find.text('Changed by Amaka Okafor · 3 Mar 2026'), findsOneWidget);
      expect(
        find.text('Removed by Tunde Adeyemi · 14 Jan 2026'),
        findsOneWidget,
      );
      // The logo sits at 60%.
      final fade = tester.widget<Opacity>(
        find.ancestor(
          of: find.byKey(const ValueKey('bank-logo')).first,
          matching: find.byType(Opacity),
        ),
      );
      expect(fade.opacity, 0.6);
    });

    testWidgets('no past accounts: that section is left out', (tester) async {
      await pump(
        tester,
        StaffPay(
          canEdit: true,
          salaryHistory: [_salary('a', 150000, DateTime(2026))],
        ),
      );

      expect(find.text('Salary'), findsOneWidget);
      expect(find.text('Past accounts'), findsNothing);
      expect(find.byType(AppEmptyState), findsNothing);
    });

    testWidgets('no salaries: only past accounts', (tester) async {
      await pump(tester, StaffPay(canEdit: true, pastAccounts: [_past('p1')]));

      expect(find.text('Salary'), findsNothing);
      expect(find.text('Past accounts'), findsOneWidget);
    });

    testWidgets('nothing at all shows the empty state', (tester) async {
      await pump(tester, const StaffPay(canEdit: true));

      expect(find.byType(AppEmptyState), findsOneWidget);
      expect(find.text('No pay history yet'), findsOneWidget);
      expect(find.text('Salary'), findsNothing);
      expect(find.text('Past accounts'), findsNothing);
      expect(find.text('Ngozi Eze'), findsOneWidget);
    });
  });

  group('Pay history entry on the Pay card', () {
    MemberSchool school(OrganizationMemberRole role) => MemberSchool(
      organization: Organization(
        id: 'kings',
        name: 'Kings College',
        status: OrganizationStatus.trial,
        createdBy: 'platform',
        numberPrefix: 'KCL',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
      roles: [role],
    );

    Future<StaffPayViewModel> pump(
      WidgetTester tester,
      StaffPay pay, {
      OrganizationMemberRole role = OrganizationMemberRole.owner,
    }) async {
      tester.view.physicalSize = const Size(390, 1700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final model = StaffPayViewModel(
        school: school(role),
        staffId: 's1',
        staffName: 'Ngozi Eze',
        pay: FakePayService(pay: pay),
        banks: fakeBankService(),
      )..staffMeta = 'Teacher · KCL/STF/0002';
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: ViewUtil.navigatorKey,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ListenableBuilder(
                listenable: model,
                builder: (context, _) => StaffPaySection(model: model),
              ),
            ),
          ),
        ),
      );
      await model.load();
      await tester.pumpAndSettle();
      return model;
    }

    testWidgets('shows the counts under the salary when there is history', (
      tester,
    ) async {
      await pump(tester, _fullPay());

      expect(find.byKey(const ValueKey('pay-history')), findsOneWidget);
      expect(find.text('Pay history'), findsOneWidget);
      expect(find.text('4 salaries · 2 past accounts'), findsOneWidget);
    });

    testWidgets('counts are singular and leave out a zero', (tester) async {
      await pump(
        tester,
        StaffPay(
          canEdit: true,
          salary: _salary('a', 1, DateTime(2026), status: SalaryStatus.current),
          pastAccounts: [_past('p1')],
        ),
      );
      expect(find.text('1 salary · 1 past account'), findsOneWidget);
    });

    testWidgets('only past accounts still shows it', (tester) async {
      await pump(tester, StaffPay(canEdit: true, pastAccounts: [_past('p1')]));
      expect(find.text('1 past account'), findsOneWidget);
    });

    testWidgets('hidden with no salary and no past account', (tester) async {
      await pump(tester, const StaffPay(canEdit: true));
      expect(find.byKey(const ValueKey('pay-history')), findsNothing);
    });

    testWidgets('the bursar and read-only viewers get it too', (tester) async {
      await pump(
        tester,
        StaffPay(
          canEdit: false,
          salary: _salary('a', 1, DateTime(2026), status: SalaryStatus.current),
        ),
        role: OrganizationMemberRole.bursar,
      );
      expect(find.byKey(const ValueKey('pay-history')), findsOneWidget);
    });

    testWidgets('tapping it opens the history for that person', (tester) async {
      final model = await pump(tester, _fullPay());
      model
        ..staffName = 'Ngozi Eze'
        ..staffMeta = 'Teacher · KCL/STF/0002';

      await tester.tap(find.byKey(const ValueKey('pay-history')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('history-person')), findsOneWidget);
      expect(find.text('Teacher · KCL/STF/0002'), findsOneWidget);
      expect(find.text('Past accounts'), findsOneWidget);
    });
  });
}
