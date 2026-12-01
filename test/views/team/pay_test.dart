import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hamrash_admin/api/models/organization_models/member_school.dart';
import 'package:hamrash_admin/api/models/organization_models/organization.dart';
import 'package:hamrash_admin/api/models/organization_models/organization_member.dart';
import 'package:hamrash_admin/api/models/organization_models/school_area.dart';
import 'package:hamrash_admin/api/models/pay/bank.dart';
import 'package:hamrash_admin/api/models/pay/staff_pay.dart';
import 'package:hamrash_admin/api/models/pay/staff_salary.dart';
import 'package:hamrash_admin/api/models/team/staff_filter.dart';
import 'package:hamrash_admin/api/models/team/staff_member.dart';
import 'package:hamrash_admin/api/models/team/staff_page.dart';
import 'package:hamrash_admin/api/services/supabase_services/pay_service.dart';
import 'package:hamrash_admin/api/services/supabase_services/supabase_refusal.dart';
import 'package:hamrash_admin/api/services/supabase_services/team_service.dart';
import 'package:hamrash_admin/core/widgets/app_icons.dart';
import 'package:hamrash_admin/core/widgets/button/app_button_variants.dart';
import 'package:hamrash_admin/singleton_locator/locator.dart';
import 'package:hamrash_admin/views/team/team_view_model.dart';
import 'package:hamrash_admin/views/team/widgets/staff_filter_sheet.dart';
import 'package:hamrash_admin/views/team/widgets/staff_list_card.dart';
import 'package:hamrash_admin/views/team/pay/staff_pay_view_model.dart';
import 'package:hamrash_admin/views/team/pay/widgets/bank_picker_sheet.dart';
import 'package:hamrash_admin/views/team/pay/widgets/staff_pay_section.dart';
import 'package:hamrash_admin/views/team/staff_detail/staff_detail_screen.dart';

import 'pay_fakes.dart';
import 'staff_page_fake.dart';

MemberSchool _school([
  OrganizationMemberRole role = OrganizationMemberRole.owner,
]) => MemberSchool(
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

StaffMember _member({String staffType = 'teaching'}) => StaffMember(
  id: 's1',
  firstName: 'Ngozi',
  lastName: 'Eze',
  jobTitle: 'Teacher',
  phone: '+2348065550187',
  email: 'ngozi@kcl.ng',
  staffNumber: 'KCL/STF/0002',
  staffType: staffType,
  status: StaffRecordStatus.active,
  createdAt: DateTime(2026, 11, 8),
);

/// Only the reads the staff page and list make.
class _Team implements TeamService {
  @override
  Future<StaffMember> getStaff(String staffId) async => _member();

  @override
  Future<StaffPage> listStaffPage({
    required String organizationId,
    StaffFilter filter = StaffFilter.initial,
    int limit = TeamService.pageSize,
    String? cursor,
  }) async => fakeStaffPage([_member()], filter: filter);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(locator.reset);

  group('who sees pay and the staff list', () {
    MemberSchool school(List<OrganizationMemberRole> roles) =>
        MemberSchool(organization: _school().organization, roles: roles);

    test('only the owner and the bursar see pay', () {
      expect(school([OrganizationMemberRole.owner]).canSeePay, isTrue);
      expect(school([OrganizationMemberRole.bursar]).canSeePay, isTrue);
      // Roles add up.
      expect(
        school([
          OrganizationMemberRole.principal,
          OrganizationMemberRole.bursar,
        ]).canSeePay,
        isTrue,
      );
      for (final role in [
        OrganizationMemberRole.admin,
        OrganizationMemberRole.principal,
        OrganizationMemberRole.vicePrincipal,
        OrganizationMemberRole.teacher,
      ]) {
        expect(school([role]).canSeePay, isFalse, reason: role.name);
      }
    });

    test('the bursar reads the staff list but never manages it', () {
      final bursar = school([OrganizationMemberRole.bursar]);

      expect(bursar.accessTo(SchoolArea.team), AreaAccess.view);
      expect(bursar.canRunSetup, isFalse);
      expect(
        school([OrganizationMemberRole.teacher]).accessTo(SchoolArea.team),
        AreaAccess.none,
      );
      expect(
        school([OrganizationMemberRole.admin]).accessTo(SchoolArea.team),
        AreaAccess.manage,
      );
    });

    test('for the bursar a row is the job title, with no login or add', () {
      final bursar = TeamViewModel(
        school: school([OrganizationMemberRole.bursar]),
        team: _Team(),
      );
      final leader = TeamViewModel(school: _school(), team: _Team());
      final person = _member();

      expect(bursar.canAdd, isFalse);
      expect(bursar.showsLogin, isFalse);
      expect(bursar.subtitleFor(person), 'Teacher');
      expect(leader.canAdd, isTrue);
      expect(leader.showsLogin, isTrue);
      expect(leader.subtitleFor(person), 'Teacher · added 8 Nov');
    });

    testWidgets('the list row leaves out the login pill when told to', (
      tester,
    ) async {
      Future<void> pumpCard({required bool showLogin}) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StaffListCard(
              staff: [_member()],
              subtitleFor: (_) => 'Teacher',
              showLogin: showLogin,
              onOpen: (_) {},
            ),
          ),
        ),
      );

      await pumpCard(showLogin: true);
      expect(find.text('Not on app'), findsOneWidget);

      await pumpCard(showLogin: false);
      expect(find.text('Not on app'), findsNothing);
      expect(find.text('Ngozi Eze'), findsOneWidget);
    });

    testWidgets(
      'the filter leaves out Login when the viewer can\'t see logins',
      (tester) async {
        tester.view.physicalSize = const Size(390, 2600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        Future<void> open({required bool showLogin}) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => StaffFilterSheet.show(
                      context,
                      initial: StaffFilter.initial,
                      showLogin: showLogin,
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
        }

        await open(showLogin: true);
        expect(find.text('Login'), findsOneWidget);
        expect(find.text('Role'), findsOneWidget);
        Navigator.of(tester.element(find.text('Role'))).pop();
        await tester.pumpAndSettle();

        await open(showLogin: false);
        expect(find.text('Login'), findsNothing);
        expect(find.text('Role'), findsOneWidget);
      },
    );
  });

  StaffPayViewModel build(
    FakePayService pay, {
    MemberSchool? school,
    bool failBanks = false,
  }) => StaffPayViewModel(
    school: school ?? _school(),
    staffId: 's1',
    staffName: 'Ngozi Eze',
    pay: pay,
    banks: fakeBankService(fail: failBanks),
  );

  group('StaffPayViewModel', () {
    test('reads the pay and words the salary', () async {
      final model = build(
        FakePayService(
          pay: samplePay(
            next: StaffSalary(
              id: 'sal-b',
              monthlyGross: 200000,
              effectiveFrom: DateTime(2027),
            ),
          ),
        ),
      );
      expect(model.loading, isTrue);

      await model.load();

      expect(model.loading, isFalse);
      expect(model.canEdit, isTrue);
      expect(model.salaryCaption, 'Monthly salary · from 1 Sep 2026');
      expect(model.salaryAmount, '₦185,000');
      expect(model.nextSalaryNote, 'Then ₦200,000 from 1 Jan 2027');
      expect(model.accountLine(model.primary!), '012 ••• 4821 · Ngozi Eze');
    });

    test('nothing set reads as not set', () async {
      final model = build(FakePayService());

      await model.load();

      expect(model.salaryAmount, isNull);
      expect(model.salaryCaption, 'Monthly salary');
      expect(model.accounts, isEmpty);
    });

    test(
      'the add-backup row needs one account and the right to change',
      () async {
        Future<StaffPayViewModel> loaded(StaffPay pay) async {
          final model = build(FakePayService(pay: pay));
          await model.load();
          return model;
        }

        expect((await loaded(samplePay(accounts: 0))).showAddBackup, isFalse);
        expect((await loaded(samplePay(accounts: 1))).showAddBackup, isTrue);
        // Two accounts is the most there can be.
        expect((await loaded(samplePay())).showAddBackup, isFalse);
        expect((await loaded(samplePay())).showFootnote, isTrue);
        // The bursar looking at their own pay can't change it.
        expect(
          (await loaded(samplePay(accounts: 1, canEdit: false))).showAddBackup,
          isFalse,
        );
      },
    );

    test('the lock note says who else sees it', () {
      final pay = FakePayService();

      expect(build(pay).lockNote, 'Only the owner and bursar see this');
      expect(
        build(pay, school: _school(OrganizationMemberRole.bursar)).lockNote,
        'Only you and the owner see this',
      );
    });

    test(
      'a refused save returns the database\'s words and refreshes',
      () async {
        final pay = FakePayService()
          ..failure = const SupabaseRefusal('The owner sets your own pay.');
        final model = build(pay);
        await model.load();
        final reads = pay.reads;

        final error = await model.setSalary(
          amount: 185000,
          from: DateTime(2026, 9, 1),
        );

        expect(error, 'The owner sets your own pay.');
        expect(pay.reads, reads + 1);
        expect(model.salary, isNull);
      },
    );

    test('an unknown failure gets the plain fallback', () async {
      final pay = FakePayService()..failure = StateError('boom');
      final model = build(pay);
      await model.load();

      expect(
        await model.addAccount(
          bank: (await model.loadBanks()).first,
          accountNumber: '0123454821',
          accountName: 'Ngozi Eze',
        ),
        "Couldn't add the account. Try again.",
      );
    });

    test('a save refreshes the card', () async {
      final pay = FakePayService();
      final model = build(pay);
      await model.load();

      final error = await model.setSalary(
        amount: 250000.5,
        from: DateTime(2020),
      );

      expect(error, isNull);
      expect(model.salaryAmount, '₦250,000.50');
    });

    test('a failed read leaves the error for the card to retry', () async {
      final pay = FakePayService()..readFailure = StateError('offline');
      final model = build(pay);

      await model.load();
      expect(model.ready, isFalse);
      expect(model.error, isNotNull);

      pay
        ..readFailure = null
        ..pay = samplePay();
      await model.load();
      expect(model.ready, isTrue);
      expect(model.error, isNull);
    });

    test('what removing an account changes', () async {
      final both = build(FakePayService(pay: samplePay()));
      await both.load();
      final alone = build(FakePayService(pay: samplePay(accounts: 1)));
      await alone.load();

      List<String> lines(StaffPayViewModel m, bool primary) => [
        for (final e in m.removeEffects(primary ? m.primary! : m.backup!))
          '${e.isLoss ? '✕' : '✓'} ${e.text}',
      ];

      expect(lines(both, false), [
        '✕ Ngozi Eze no longer has a backup account',
        '✓ Salary keeps going to GTBank Plc, the primary account',
      ]);
      expect(lines(both, true), [
        '✕ Ngozi Eze no longer has a backup account',
        '✓ OPay becomes the primary account and salary goes there',
      ]);
      expect(lines(alone, true), [
        '✕ Ngozi Eze has no account for salary to go to',
      ]);
      expect(
        both.removeMessage(both.backup!),
        "806 345 0187 comes off Ngozi Eze's pay details. Their pay history "
        'keeps a record of it.',
      );
      expect(
        both.removeMessage(both.primary!),
        '012 345 4821 is their primary account. Their pay history keeps a '
        'record of it.',
      );
    });

    test('the bank list gives a saved account its logo', () async {
      final model = build(FakePayService(pay: samplePay()));
      await model.load();
      // The list loads in the background once accounts are on file.
      await model.loadBanks();

      expect(model.bankFor(model.primary!)!.aliases, contains('GTB'));
      expect(model.bankOf(model.backup!).name, 'OPay');
    });
  });

  group('Pay card', () {
    Future<(StaffPayViewModel, FakePayService)> pump(
      WidgetTester tester,
      StaffPay pay, {
      MemberSchool? school,
      bool failBanks = false,
    }) async {
      tester.view.physicalSize = const Size(390, 1700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = FakePayService(pay: pay);
      final model = build(service, school: school, failBanks: failBanks);
      await tester.pumpWidget(
        MaterialApp(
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
      return (model, service);
    }

    Finder field(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(EditableText),
    );

    testWidgets('nothing set: Set salary and Add account', (tester) async {
      await pump(tester, const StaffPay(canEdit: true));

      expect(find.text('Pay'), findsOneWidget);
      expect(find.text('Only the owner and bursar see this'), findsOneWidget);
      expect(find.text('Monthly salary'), findsOneWidget);
      expect(find.text('Not set'), findsOneWidget);
      expect(find.text('Set salary'), findsOneWidget);
      expect(find.text('No account yet'), findsOneWidget);
      expect(find.text('Where their salary is paid'), findsOneWidget);
      expect(find.text('Add account'), findsOneWidget);
      expect(find.text('Add a backup account'), findsNothing);
    });

    testWidgets('one account: a backup can be added', (tester) async {
      await pump(tester, samplePay(accounts: 1));

      expect(find.text('Monthly salary · from 1 Sep 2026'), findsOneWidget);
      expect(find.text('₦185,000'), findsOneWidget);
      expect(find.text('GTBank Plc'), findsOneWidget);
      expect(find.text('012 ••• 4821 · Ngozi Eze'), findsOneWidget);
      expect(find.text('Primary'), findsOneWidget);
      expect(find.text('Add a backup account'), findsOneWidget);
      expect(find.text(StaffPayViewModel.footnote), findsNothing);
    });

    testWidgets('two accounts: no add row, and the footnote', (tester) async {
      await pump(tester, samplePay());

      expect(find.text('Primary'), findsOneWidget);
      expect(find.text('Backup'), findsOneWidget);
      expect(find.text('806 ••• 0187 · Ngozi Eze'), findsOneWidget);
      expect(find.text('Add a backup account'), findsNothing);
      expect(find.text(StaffPayViewModel.footnote), findsOneWidget);
    });

    testWidgets('a scheduled salary shows under the current one', (
      tester,
    ) async {
      await pump(
        tester,
        samplePay(
          next: StaffSalary(
            id: 'sal-b',
            monthlyGross: 200000,
            effectiveFrom: DateTime(2027),
          ),
        ),
      );

      expect(find.text('Then ₦200,000 from 1 Jan 2027'), findsOneWidget);
    });

    testWidgets('read-only: no actions, no chevrons, taps do nothing', (
      tester,
    ) async {
      await pump(
        tester,
        samplePay(canEdit: false, accounts: 1),
        school: _school(OrganizationMemberRole.bursar),
      );

      expect(find.text('Only you and the owner see this'), findsOneWidget);
      expect(find.text('₦185,000'), findsOneWidget);
      expect(find.text('Add a backup account'), findsNothing);
      // The only chevron left is the Pay history row, which they may open.
      expect(find.byIcon(AppIcons.chevronRight), findsOneWidget);
      expect(find.byKey(const ValueKey('pay-history')), findsOneWidget);

      await tester.tap(find.text('₦185,000'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('GTBank Plc'));
      await tester.pumpAndSettle();
      expect(find.text('Starts from'), findsNothing);
      expect(find.text('Change account'), findsNothing);
    });

    testWidgets('read-only with nothing set has no Set salary or Add account', (
      tester,
    ) async {
      await pump(tester, const StaffPay(canEdit: false));

      expect(find.text('Not set'), findsOneWidget);
      expect(find.text('Set salary'), findsNothing);
      expect(find.text('Add account'), findsNothing);
      expect(find.text('Where their salary is paid'), findsOneWidget);
    });

    testWidgets('a failed read shows a retry that reads again', (tester) async {
      final service = FakePayService()..readFailure = StateError('offline');
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final model = build(service);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: model,
              builder: (context, _) => StaffPaySection(model: model),
            ),
          ),
        ),
      );
      await model.load();
      await tester.pumpAndSettle();

      expect(find.text("Couldn't load pay"), findsOneWidget);

      service
        ..readFailure = null
        ..pay = samplePay();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('₦185,000'), findsOneWidget);
    });

    testWidgets('Set salary saves the amount and the start day', (
      tester,
    ) async {
      final (_, service) = await pump(tester, const StaffPay(canEdit: true));

      await tester.tap(find.text('Set salary'));
      await tester.pumpAndSettle();
      expect(find.text('For Ngozi Eze'), findsOneWidget);
      expect(
        find.text('Gross pay, before tax and deductions.'),
        findsOneWidget,
      );
      expect(find.text('Starts from'), findsOneWidget);
      AppPrimaryButton button() => tester.widget<AppPrimaryButton>(
        find.widgetWithText(AppPrimaryButton, 'Save salary'),
      );
      expect(button().isDisabled, isTrue);

      await tester.enterText(field('salary-amount'), '250000');
      await tester.pumpAndSettle();
      expect(find.text('250,000'), findsOneWidget);
      expect(button().isDisabled, isFalse);

      await tester.tap(find.widgetWithText(AppPrimaryButton, 'Save salary'));
      await tester.pumpAndSettle();

      expect(service.lastSalary!.amount, 250000);
      final today = DateTime.now();
      expect(
        service.lastSalary!.from,
        DateTime(today.year, today.month, today.day),
      );
      // The sheet closed and the card shows the new salary.
      expect(find.text('Starts from'), findsNothing);
      expect(find.text('₦250,000'), findsOneWidget);
    });

    testWidgets('a refused salary stays in the sheet with its reason', (
      tester,
    ) async {
      final (_, service) = await pump(tester, samplePay(accounts: 0));
      service.failure = const SupabaseRefusal(
        'That is already their salary from that date',
      );

      await tester.tap(find.text('₦185,000'));
      await tester.pumpAndSettle();
      // Opens with the current amount.
      expect(find.text('185,000'), findsOneWidget);
      await tester.tap(find.widgetWithText(AppPrimaryButton, 'Save salary'));
      await tester.pumpAndSettle();

      expect(
        find.text('That is already their salary from that date'),
        findsOneWidget,
      );
      expect(find.text('Starts from'), findsOneWidget);
    });

    testWidgets('Add account: pick a bank by its other name, then save', (
      tester,
    ) async {
      final (_, service) = await pump(tester, const StaffPay(canEdit: true));

      await tester.tap(find.text('Add account'));
      await tester.pumpAndSettle();
      expect(find.text('For Ngozi Eze'), findsOneWidget);
      expect(
        find.text(
          'Their first account becomes the primary one. You can add one '
          'backup after.',
        ),
        findsOneWidget,
      );
      // The name starts as theirs.
      expect(find.text('Ngozi Eze'), findsWidgets);
      AppPrimaryButton save() => tester.widget<AppPrimaryButton>(
        find.widgetWithText(AppPrimaryButton, 'Add account'),
      );
      expect(save().isDisabled, isTrue);

      await tester.tap(find.byKey(const ValueKey('account-bank')));
      await tester.pumpAndSettle();
      expect(find.text('Pick a bank'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('bank-search')),
          matching: find.byType(EditableText),
        ),
        'guaranty',
      );
      await tester.pumpAndSettle();
      expect(find.text('Zenith Bank Plc'), findsNothing);
      await tester.tap(find.text('GTBank Plc'));
      await tester.pumpAndSettle();

      await tester.enterText(field('account-number'), '0123454821');
      await tester.pumpAndSettle();
      expect(find.text('012 345 4821'), findsOneWidget);
      expect(find.text('10/10'), findsOneWidget);
      expect(save().isDisabled, isFalse);

      await tester.tap(find.widgetWithText(AppPrimaryButton, 'Add account'));
      await tester.pumpAndSettle();

      expect(service.lastAccount, {
        'bankCode': '000013',
        'bankName': 'GTBank Plc',
        'accountNumber': '0123454821',
        'accountName': 'Ngozi Eze',
      });
      expect(find.text('012 ••• 4821 · Ngozi Eze'), findsOneWidget);
      expect(find.text('Primary'), findsOneWidget);
      expect(find.text('Add a backup account'), findsOneWidget);
    });

    testWidgets('a refused account keeps the sheet open with the reason', (
      tester,
    ) async {
      final (_, service) = await pump(tester, samplePay(accounts: 1));
      service.failure = const SupabaseRefusal(
        'That account is already on file for them',
      );

      await tester.tap(find.text('Add a backup account'));
      await tester.pumpAndSettle();
      expect(find.text('Add backup account'), findsOneWidget);
      // No first-account note for a backup.
      expect(find.textContaining('first account becomes'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('account-bank')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OPay'));
      await tester.pumpAndSettle();
      await tester.enterText(field('account-number'), '8063450187');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppPrimaryButton, 'Add account'));
      await tester.pumpAndSettle();

      expect(
        find.text('That account is already on file for them'),
        findsOneWidget,
      );
      expect(find.text('Add backup account'), findsOneWidget);
    });

    testWidgets('an account\'s actions: the backup can be made primary', (
      tester,
    ) async {
      final (_, service) = await pump(tester, samplePay());

      await tester.tap(find.text('OPay'));
      await tester.pumpAndSettle();

      expect(find.text('OPay · Backup'), findsOneWidget);
      expect(find.text('806 345 0187 · Ngozi Eze'), findsOneWidget);
      expect(find.text('Make primary'), findsOneWidget);
      expect(
        find.text(
          'Salary goes here from now on. GTBank Plc becomes the backup.',
        ),
        findsOneWidget,
      );
      expect(find.text('Change account'), findsOneWidget);
      expect(find.text('Salary keeps going to GTBank Plc.'), findsOneWidget);

      await tester.tap(find.text('Make primary'));
      await tester.pumpAndSettle();

      expect(service.calls, contains('makePrimary'));
      // OPay is now first, and the primary.
      final opay = tester.getTopLeft(find.text('OPay')).dy;
      final gt = tester.getTopLeft(find.text('GTBank Plc')).dy;
      expect(opay, lessThan(gt));
    });

    testWidgets('the primary has no Make primary', (tester) async {
      await pump(tester, samplePay());

      await tester.tap(find.text('GTBank Plc'));
      await tester.pumpAndSettle();

      expect(find.text('GTBank Plc · Primary'), findsOneWidget);
      expect(find.text('Make primary'), findsNothing);
      expect(find.text('Change account'), findsOneWidget);
      expect(find.text('OPay becomes the primary account.'), findsOneWidget);
    });

    testWidgets('Change account opens filled in and saves only a change', (
      tester,
    ) async {
      final (_, service) = await pump(tester, samplePay());

      await tester.tap(find.text('OPay'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change account'));
      await tester.pumpAndSettle();

      expect(find.text('806 345 0187'), findsOneWidget);
      AppPrimaryButton save() => tester.widget<AppPrimaryButton>(
        find.widgetWithText(AppPrimaryButton, 'Save changes'),
      );
      expect(save().isDisabled, isTrue);

      await tester.enterText(field('account-number'), '8063450999');
      await tester.pumpAndSettle();
      expect(save().isDisabled, isFalse);
      await tester.tap(find.widgetWithText(AppPrimaryButton, 'Save changes'));
      await tester.pumpAndSettle();

      expect(service.lastAccount!['accountId'], 'acc-op');
      expect(service.lastAccount!['accountNumber'], '8063450999');
      // The account came back under a new id, still the backup.
      expect(find.text('806 ••• 0999 · Ngozi Eze'), findsOneWidget);
      expect(find.text('Backup'), findsOneWidget);
    });

    testWidgets('removing the backup says what changes, then removes it', (
      tester,
    ) async {
      final (_, service) = await pump(tester, samplePay());

      await tester.tap(find.text('OPay'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove account'));
      await tester.pumpAndSettle();

      expect(find.text('Remove the OPay account?'), findsOneWidget);
      expect(
        find.text(
          "806 345 0187 comes off Ngozi Eze's pay details. Their pay history "
          'keeps a record of it.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Ngozi Eze no longer has a backup account'),
        findsOneWidget,
      );
      expect(
        find.text('Salary keeps going to GTBank Plc, the primary account'),
        findsOneWidget,
      );
      expect(find.text('Keep it'), findsOneWidget);

      await tester.tap(
        find.widgetWithText(AppDestructiveButton, 'Remove account'),
      );
      await tester.pumpAndSettle();

      expect(service.calls, contains('removeAccount'));
      expect(find.text('OPay'), findsNothing);
      expect(find.text('Add a backup account'), findsOneWidget);
    });

    testWidgets('removing the primary promotes the backup', (tester) async {
      await pump(tester, samplePay());

      await tester.tap(find.text('GTBank Plc'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove account'));
      await tester.pumpAndSettle();

      expect(find.text('Remove the GTBank Plc account?'), findsOneWidget);
      expect(
        find.text(
          '012 345 4821 is their primary account. Their pay history keeps a '
          'record of it.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('OPay becomes the primary account and salary goes there'),
        findsOneWidget,
      );

      await tester.tap(
        find.widgetWithText(AppDestructiveButton, 'Remove account'),
      );
      await tester.pumpAndSettle();

      expect(find.text('GTBank Plc'), findsNothing);
      expect(find.text('OPay'), findsOneWidget);
      expect(find.text('Primary'), findsOneWidget);
    });

    testWidgets('Keep it closes the confirm and removes nothing', (
      tester,
    ) async {
      final (_, service) = await pump(tester, samplePay());

      await tester.tap(find.text('OPay'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove account'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppSecondaryButton, 'Keep it'));
      await tester.pumpAndSettle();

      expect(service.calls, isEmpty);
      expect(find.text('Remove the OPay account?'), findsNothing);
      expect(find.text('OPay'), findsOneWidget);
    });

    testWidgets('a refused removal keeps the confirm open with the reason', (
      tester,
    ) async {
      final (_, service) = await pump(tester, samplePay());
      service.failure = const SupabaseRefusal(
        'This account was already removed or changed. Refresh and try again',
      );

      await tester.tap(find.text('OPay'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove account'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(AppDestructiveButton, 'Remove account'),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'This account was already removed or changed. Refresh and try again',
        ),
        findsOneWidget,
      );
      expect(find.text('Remove the OPay account?'), findsOneWidget);
    });
  });

  group('Bank picker', () {
    Future<void> open(
      WidgetTester tester, {
      bool fail = false,
      Bank? selected,
    }) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final banks = fakeBankService(fail: fail);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => BankPickerSheet.show(
                    context,
                    load: banks.banks,
                    selected: selected,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('one A–Z list with the picked bank ticked', (tester) async {
      await open(
        tester,
        selected: const Bank(name: 'GTBank Plc', code: '000013'),
      );

      final names = [
        'Access Bank Nigeria',
        'GTBank Plc',
        'OPay',
        'Tangerine Money',
        'Zenith Bank Plc',
      ];
      final tops = [for (final n in names) tester.getTopLeft(find.text(n)).dy];
      expect(tops, [...tops]..sort());
      expect(find.byIcon(AppIcons.check), findsOneWidget);
      // Banks without a logo show their initials.
      expect(find.text('AB'), findsOneWidget);
    });

    testWidgets('search matches names and other names, and can come up empty', (
      tester,
    ) async {
      await open(tester);
      final search = find.descendant(
        of: find.byKey(const ValueKey('bank-search')),
        matching: find.byType(EditableText),
      );

      await tester.enterText(search, 'zen');
      await tester.pumpAndSettle();
      expect(find.text('Zenith Bank Plc'), findsOneWidget);
      expect(find.text('OPay'), findsNothing);

      await tester.enterText(search, 'digital');
      await tester.pumpAndSettle();
      expect(find.text('OPay'), findsOneWidget);

      await tester.enterText(search, 'nothing like it');
      await tester.pumpAndSettle();
      expect(find.text('No results for “nothing like it”'), findsOneWidget);
    });

    testWidgets('a list that can\'t load says so and offers a retry', (
      tester,
    ) async {
      await open(tester, fail: true);

      expect(find.text("Couldn't load the banks"), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  group('On the staff page', () {
    Future<FakePayService> pumpPage(
      WidgetTester tester,
      OrganizationMemberRole role, {
      StaffPay? pay,
    }) async {
      tester.view.physicalSize = const Size(390, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = FakePayService(pay: pay ?? samplePay());
      locator
        ..registerSingleton<TeamService>(_Team())
        ..registerSingleton<PayService>(service)
        ..registerSingleton(fakeBankService());
      await tester.pumpWidget(
        MaterialApp(
          home: StaffDetailScreen(school: _school(role), staffId: 's1'),
        ),
      );
      await tester.pumpAndSettle();
      return service;
    }

    testWidgets('the owner sees Pay between Personal and Access', (
      tester,
    ) async {
      final service = await pumpPage(tester, OrganizationMemberRole.owner);

      expect(service.reads, 1);
      final personal = tester.getTopLeft(find.text('Personal')).dy;
      final pay = tester.getTopLeft(find.text('Pay')).dy;
      final access = tester.getTopLeft(find.text('Access')).dy;
      expect(personal, lessThan(pay));
      expect(pay, lessThan(access));
      expect(find.text('₦185,000'), findsOneWidget);
      expect(find.text('Only the owner and bursar see this'), findsOneWidget);
    });

    for (final role in [
      OrganizationMemberRole.admin,
      OrganizationMemberRole.principal,
      OrganizationMemberRole.vicePrincipal,
    ]) {
      testWidgets('${role.name}: no Pay card, and pay is never asked for', (
        tester,
      ) async {
        final service = await pumpPage(tester, role);

        expect(find.text('Pay'), findsNothing);
        expect(find.text('Monthly salary'), findsNothing);
        expect(service.reads, 0);
        // The rest of the page is unchanged.
        expect(find.text('Personal'), findsOneWidget);
        expect(find.textContaining('Homeroom'), findsOneWidget);
      });
    }

    testWidgets('the bursar: Details read-only and Pay, nothing else', (
      tester,
    ) async {
      final service = await pumpPage(tester, OrganizationMemberRole.bursar);

      expect(service.reads, 1);
      // Hero and the contact buttons.
      expect(find.text('Ngozi Eze'), findsWidgets);
      expect(find.text('Call'), findsOneWidget);
      // Details without Change, and without what a bursar can't read.
      expect(find.text('Details'), findsOneWidget);
      expect(find.text('Change'), findsNothing);
      expect(find.text('Staff number'), findsOneWidget);
      expect(find.text('Employed'), findsNothing);
      // Pay, with the bursar's own note.
      expect(find.text('Pay'), findsOneWidget);
      expect(find.text('Only you and the owner see this'), findsOneWidget);
      expect(find.text('₦185,000'), findsOneWidget);
      // No Teaching, Personal or Access, and no login pill.
      expect(find.textContaining('Homeroom'), findsNothing);
      expect(find.text('Personal'), findsNothing);
      expect(find.text('Access'), findsNothing);
      expect(find.text('On app'), findsNothing);
      expect(find.text('Not on app'), findsNothing);
    });

    testWidgets('the bursar\'s own page is read-only', (tester) async {
      await pumpPage(
        tester,
        OrganizationMemberRole.bursar,
        pay: samplePay(canEdit: false),
      );

      expect(find.text('₦185,000'), findsOneWidget);
      // Only the Pay history row has a chevron: nothing else can be changed.
      expect(find.byIcon(AppIcons.chevronRight), findsOneWidget);
      expect(find.text('Add a backup account'), findsNothing);
    });
  });
}
