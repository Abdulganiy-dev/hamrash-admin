import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hamrash_admin/api/models/pay/bank.dart';
import 'package:hamrash_admin/api/models/pay/payout_account.dart';
import 'package:hamrash_admin/api/models/pay/staff_pay.dart';
import 'package:hamrash_admin/api/models/pay/staff_salary.dart';
import 'package:hamrash_admin/api/services/bank_services/bank_service.dart';
import 'package:hamrash_admin/api/services/supabase_services/pay_service.dart';
import 'package:hamrash_admin/api/services/supabase_services/supabase_refusal.dart';
import 'package:hamrash_admin/core/utils/money_format.dart';
import 'package:hamrash_admin/views/team/pay/widgets/pay_input_formatters.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response _json(Object? body, http.Request request, {int status = 200}) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );

http.Response _refused(String code, http.Request request, String message) =>
    _json(
      {'code': code, 'message': message, 'details': null, 'hint': null},
      request,
      status: 400,
    );

(PayService, List<http.Request>) _service(
  http.Response Function(http.Request request) respond,
) {
  final requests = <http.Request>[];
  final client = SupabaseClient(
    'https://example.supabase.co',
    'test-key',
    httpClient: MockClient((request) async {
      requests.add(request);
      return respond(request);
    }),
  );
  addTearDown(client.dispose);
  return (PayService(client), requests);
}

Map<String, dynamic> _body(http.Request request) =>
    jsonDecode(request.body) as Map<String, dynamic>;

Map<String, dynamic> _account({
  String id = 'a1',
  bool primary = true,
  String number = '0123454821',
}) => {
  'id': id,
  'is_primary': primary,
  'bank_code': '000013',
  'bank_name': 'GTBank Plc',
  'account_number': number,
  'account_name': 'Ngozi Eze',
  'created_at': '2026-12-01T09:00:00Z',
  'created_by': 'user_1',
  'updated_at': '2026-12-01T09:00:00Z',
};

void main() {
  group('StaffPay', () {
    test('reads what get_staff_pay answers', () {
      final pay = StaffPay.fromJson({
        'staff_id': 's1',
        'can_edit': true,
        'salary': {
          'id': 'sal1',
          'monthly_gross': 185000,
          'effective_from': '2026-09-01',
          'created_at': '2026-09-01T08:00:00Z',
          'created_by': 'user_1',
        },
        'next_salary': {
          'id': 'sal2',
          'monthly_gross': 200000.5,
          'effective_from': '2027-01-01',
          'created_at': '2026-12-01T08:00:00Z',
          'created_by': 'user_1',
        },
        'salary_history': [],
        'accounts': [
          _account(),
          _account(id: 'a2', primary: false, number: '8063450187'),
        ],
        'past_accounts': [],
      });

      expect(pay.canEdit, isTrue);
      expect(pay.salary!.monthlyGross, 185000);
      expect(pay.salary!.effectiveFrom, DateTime(2026, 9, 1));
      expect(pay.nextSalary!.monthlyGross, 200000.5);
      expect(pay.primary!.id, 'a1');
      expect(pay.backup!.id, 'a2');
      expect(pay.canAddAccount, isFalse);
    });

    test('an empty answer has nothing set and room for an account', () {
      final pay = StaffPay.fromJson({
        'can_edit': false,
        'salary': null,
        'next_salary': null,
        'salary_history': [],
        'accounts': [],
        'past_accounts': [],
      });

      expect(pay.canEdit, isFalse);
      expect(pay.salary, isNull);
      expect(pay.primary, isNull);
      expect(pay.canAddAccount, isTrue);
    });

    test('reads the status, range and names migration 42 adds', () {
      final pay = StaffPay.fromJson({
        'can_edit': true,
        'salary': {
          'id': 's2',
          'monthly_gross': 185000,
          'effective_from': '2026-09-01',
          'effective_to': null,
          'status': 'current',
          'created_by_name': 'Amaka Okafor',
        },
        'salary_history': [
          {
            'id': 's2',
            'monthly_gross': 185000,
            'effective_from': '2026-09-01',
            'effective_to': null,
            'status': 'current',
            'created_by_name': 'Amaka Okafor',
          },
          {
            'id': 's1',
            'monthly_gross': 160000,
            'effective_from': '2026-01-01',
            'effective_to': '2026-08-31',
            'status': 'past',
            'created_by_name': null,
          },
          {
            'id': 's0',
            'monthly_gross': 150000,
            'effective_from': '2026-01-01',
            'effective_to': '2026-01-01',
            'status': 'superseded',
          },
        ],
        'accounts': [
          {..._account(), 'created_by_name': 'Tunde Adeyemi'},
        ],
        'past_accounts': [
          {
            ..._account(id: 'p1', primary: false),
            'end_reason': 'changed',
            'ended_at': '2026-03-03T10:00:00Z',
            'created_by_name': 'Tunde Adeyemi',
            'ended_by_name': 'Amaka Okafor',
          },
          {..._account(id: 'p2'), 'end_reason': 'removed'},
        ],
      });

      final [current, past, corrected] = pay.salaryHistory;
      expect(pay.salary!.status, SalaryStatus.current);
      expect(current.effectiveTo, isNull);
      expect(current.createdByName, 'Amaka Okafor');
      expect(past.status, SalaryStatus.past);
      expect(past.effectiveTo, DateTime(2026, 8, 31));
      expect(past.createdByName, isNull);
      expect(corrected.status, SalaryStatus.superseded);
      expect(pay.accounts.single.createdByName, 'Tunde Adeyemi');

      final [changed, removed] = pay.pastAccounts;
      expect(changed.endReason, AccountEndReason.changed);
      expect(changed.endedAt, DateTime.utc(2026, 3, 3, 10));
      expect(changed.endedByName, 'Amaka Okafor');
      expect(removed.endReason, AccountEndReason.removed);
      expect(removed.endedByName, isNull);
    });

    test('an answer from before migration 42 still parses', () {
      final pay = StaffPay.fromJson({
        'can_edit': true,
        'salary': {
          'id': 's1',
          'monthly_gross': 185000,
          'effective_from': '2026-09-01',
        },
        'salary_history': [
          {'id': 's1', 'monthly_gross': 185000, 'effective_from': '2026-09-01'},
        ],
        'accounts': [_account()],
        'past_accounts': [
          {..._account(id: 'p1'), 'end_reason': 'changed'},
        ],
      });

      expect(pay.salary!.status, SalaryStatus.past);
      expect(pay.salary!.effectiveTo, isNull);
      expect(pay.salary!.createdByName, isNull);
      expect(pay.pastAccounts.single.endedAt, isNull);
      expect(pay.pastAccounts.single.endedByName, isNull);
      expect(pay.hasHistory, isTrue);
    });

    test('an unknown status or end reason reads as quiet', () {
      expect(SalaryStatus.fromJson('weird'), SalaryStatus.past);
      expect(SalaryStatus.fromJson(null), SalaryStatus.past);
      expect(AccountEndReason.fromJson('weird'), isNull);
    });

    test('history counts, singular and plural, and whether there is any', () {
      expect(const StaffPay(canEdit: true).hasHistory, isFalse);
      expect(const StaffPay(canEdit: true).historySummary, '');
      final one = StaffPay.fromJson({
        'can_edit': true,
        'salary_history': [
          {'id': 's', 'monthly_gross': 1, 'effective_from': '2026-01-01'},
        ],
        'past_accounts': [
          {..._account(), 'end_reason': 'removed'},
        ],
      });
      expect(one.historySummary, '1 salary · 1 past account');
    });

    test('an account masks its number and spaces it for the sheet', () {
      final account = PayoutAccount.fromJson(_account());

      expect(account.maskedNumber, '012 ••• 4821');
      expect(account.spacedNumber, '012 345 4821');
    });

    test('numeric can arrive as a string', () {
      final pay = StaffPay.fromJson({
        'can_edit': true,
        'salary': {
          'id': 's',
          'monthly_gross': '185000.00',
          'effective_from': '2026-09-01',
        },
      });

      expect(pay.salary!.monthlyGross, 185000);
    });
  });

  group('MoneyFormat', () {
    test('writes naira with thousands separators', () {
      expect(MoneyFormat.naira(185000), '₦185,000');
      expect(MoneyFormat.naira(1250000), '₦1,250,000');
      expect(MoneyFormat.naira(185000.5), '₦185,000.50');
      expect(MoneyFormat.naira(950), '₦950');
    });

    test('reads what was typed', () {
      expect(MoneyFormat.parse('185,000'), 185000);
      expect(MoneyFormat.parse('185,000.5'), 185000.5);
      expect(MoneyFormat.parse(''), isNull);
      expect(MoneyFormat.parse('abc'), isNull);
    });
  });

  group('input formatters', () {
    TextEditingValue type(
      TextInputFormatter formatter,
      String text, {
      int? caret,
    }) => formatter.formatEditUpdate(
      TextEditingValue.empty,
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: caret ?? text.length),
      ),
    );

    test('the amount groups thousands and keeps two decimals', () {
      const amount = AmountInputFormatter();

      expect(type(amount, '185000').text, '185,000');
      expect(type(amount, '1250000.456').text, '1,250,000.45');
      expect(type(amount, '007').text, '7');
      expect(type(amount, '.5').text, '0.5');
      expect(type(amount, '12a3').text, '123');
      expect(type(amount, '1234567890').text, '123,456,789');
    });

    test('the caret stays beside the same digit', () {
      const amount = AmountInputFormatter();

      // "1850|00" typed into the middle: 4 digits before the caret.
      final value = type(amount, '185000', caret: 4);
      expect(value.text, '185,000');
      expect(value.selection.baseOffset, 5);
    });

    test('the account number is ten digits in groups of 3, 3, 4', () {
      const number = AccountNumberInputFormatter();

      expect(type(number, '0123454821').text, '012 345 4821');
      expect(type(number, '0123').text, '012 3');
      expect(type(number, '01234548219999').text, '012 345 4821');
      expect(type(number, '012-345 4821').text, '012 345 4821');
      expect(
        AccountNumberInputFormatter.digitsOf('012 345 4821'),
        '0123454821',
      );
    });
  });

  group('Bank', () {
    test('reads a list entry, with or without a code', () {
      final bank = Bank.fromJson({
        'name': 'GTBank Plc',
        'aliases': ['GTB', ' Guaranty Trust Bank '],
        'bankCode': '000013',
        'category': 'commercial_banks',
        'logos': {'png': 'https://cdn.example/gt.png', 'svg': 'x'},
      });
      final none = Bank.fromJson({
        'name': 'Tangerine Money',
        'aliases': null,
        'bankCode': null,
        'logos': null,
      });

      expect(bank.code, '000013');
      expect(bank.aliases, ['GTB', 'Guaranty Trust Bank']);
      expect(bank.logoUrl, 'https://cdn.example/gt.png');
      expect(none.code, isNull);
      expect(none.logoUrl, isNull);
      expect(none.aliases, isEmpty);
    });

    test('search matches the name or an alias, ignoring case', () {
      final bank = Bank.fromJson({
        'name': 'GTBank Plc',
        'aliases': ['GTB', 'Guaranty Trust Bank'],
        'bankCode': '000013',
      });

      expect(bank.matches('gtbank'), isTrue);
      expect(bank.matches('GUARANTY'), isTrue);
      expect(bank.matches('  trust '), isTrue);
      expect(bank.matches('zenith'), isFalse);
      expect(bank.matches(''), isTrue);
    });

    test('initials, and sameness by code or by name', () {
      const a = Bank(name: 'Access Bank Nigeria', code: '000014');
      const sameCode = Bank(name: 'Access Bank', code: '000014');
      const noCode = Bank(name: 'Tangerine Money');

      expect(a.initials, 'AB');
      expect(noCode.initials, 'TM');
      expect(a.isSame(sameCode), isTrue);
      expect(noCode.isSame(const Bank(name: 'tangerine money')), isTrue);
      expect(a.isSame(noCode), isFalse);
    });
  });

  group('BankService', () {
    String list() => jsonEncode({
      'banks': [
        {'name': 'Zenith Bank Plc', 'bankCode': '000015'},
        {'name': 'access Bank', 'bankCode': '000014'},
        {'name': 'GTBank Plc', 'bankCode': '000013'},
      ],
    });

    test('sorts A–Z and reads the list only once', () async {
      var reads = 0;
      final service = BankService(
        loadJson: () async {
          reads++;
          return list();
        },
      );

      final first = await service.banks();
      final second = await service.banks();

      expect(
        [for (final bank in first) bank.name],
        ['access Bank', 'GTBank Plc', 'Zenith Bank Plc'],
      );
      expect(identical(first, second), isTrue);
      expect(service.cached, isNotNull);
      expect(reads, 1);
    });

    test('two calls at once share one read', () async {
      var reads = 0;
      final service = BankService(
        loadJson: () async {
          reads++;
          return list();
        },
      );

      await Future.wait([service.banks(), service.banks()]);

      expect(reads, 1);
    });

    test('a failed read is tried again next time', () async {
      var fail = true;
      final service = BankService(
        loadJson: () async {
          if (fail) throw StateError('offline');
          return list();
        },
      );

      await expectLater(service.banks(), throwsStateError);
      expect(service.cached, isNull);

      fail = false;
      expect(await service.banks(), hasLength(3));
    });

    test('a list in the wrong shape is refused', () async {
      final service = BankService(loadJson: () async => '{"banks": 5}');

      await expectLater(service.banks(), throwsFormatException);
    });
  });

  group('PayService', () {
    test('get_staff_pay sends the staff id and reads the answer', () async {
      final (service, requests) = _service(
        (request) => _json({
          'can_edit': true,
          'salary': null,
          'next_salary': null,
          'salary_history': [],
          'accounts': [_account()],
          'past_accounts': [],
        }, request),
      );

      final pay = await service.getStaffPay('s1');

      expect(requests.single.url.path, endsWith('/rpc/get_staff_pay'));
      expect(_body(requests.single), {'p_staff_id': 's1'});
      expect(pay.accounts.single.bankName, 'GTBank Plc');
    });

    test('set_staff_salary sends the amount and the start day', () async {
      final (service, requests) = _service((request) => _json({}, request));

      await service.setSalary(
        staffId: 's1',
        monthlyGross: 185000,
        effectiveFrom: DateTime(2026, 9, 1),
      );

      expect(requests.single.url.path, endsWith('/rpc/set_staff_salary'));
      expect(_body(requests.single), {
        'p_staff_id': 's1',
        'p_monthly_gross': 185000,
        'p_effective_from': '2026-09-01',
      });
    });

    test('add and change send the bank, number and name', () async {
      final (service, requests) = _service(
        (request) => _json(_account(id: 'new'), request),
      );

      await service.addAccount(
        staffId: 's1',
        bankCode: '000013',
        bankName: 'GTBank Plc',
        accountNumber: '0123454821',
        accountName: 'Ngozi Eze',
      );
      final newId = await service.updateAccount(
        accountId: 'a1',
        bankCode: null,
        bankName: 'Tangerine Money',
        accountNumber: '0123454821',
        accountName: 'Ngozi Eze',
      );

      expect(requests[0].url.path, endsWith('/rpc/add_staff_payout_account'));
      expect(_body(requests[0]), {
        'p_staff_id': 's1',
        'p_bank_code': '000013',
        'p_bank_name': 'GTBank Plc',
        'p_account_number': '0123454821',
        'p_account_name': 'Ngozi Eze',
      });
      expect(
        requests[1].url.path,
        endsWith('/rpc/update_staff_payout_account'),
      );
      expect(_body(requests[1])['p_account_id'], 'a1');
      expect(_body(requests[1])['p_bank_code'], isNull);
      expect(newId, 'new');
    });

    test('make primary and remove send the account id', () async {
      final (service, requests) = _service((request) {
        return request.url.path.endsWith('remove_staff_payout_account')
            ? _json('a2', request)
            : _json({}, request);
      });

      await service.makePrimary('a2');
      final promoted = await service.removeAccount('a1');

      expect(
        requests[0].url.path,
        endsWith('/rpc/make_staff_payout_account_primary'),
      );
      expect(_body(requests[0]), {'p_account_id': 'a2'});
      expect(_body(requests[1]), {'p_account_id': 'a1'});
      expect(promoted, 'a2');
    });

    test('removing with nothing to promote answers null', () async {
      final (service, _) = _service((request) => _json(null, request));

      expect(await service.removeAccount('a1'), isNull);
    });

    test('the database\'s own words reach the app', () async {
      for (final (code, message) in [
        ('42501', 'The owner sets your own pay.'),
        ('22023', 'Enter the 10-digit account number'),
        (
          'P0001',
          'They already have a primary and a backup account. Change or remove '
              'one first',
        ),
      ]) {
        final (service, _) = _service(
          (request) => _refused(code, request, message),
        );

        await expectLater(
          service.addAccount(
            staffId: 's1',
            bankCode: '000013',
            bankName: 'GTBank Plc',
            accountNumber: '12',
            accountName: 'Ngozi Eze',
          ),
          throwsA(
            isA<SupabaseRefusal>().having((e) => e.message, 'message', message),
          ),
        );
      }
    });

    test('anything else is rethrown for the caller\'s own message', () async {
      final (service, _) = _service(
        (request) => _refused('XX000', request, 'boom'),
      );

      await expectLater(
        service.setSalary(
          staffId: 's1',
          monthlyGross: 1,
          effectiveFrom: DateTime(2026),
        ),
        throwsA(isA<PostgrestException>()),
      );
    });
  });
}
