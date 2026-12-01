import 'package:flutter_test/flutter_test.dart';
import 'package:hamrash_admin/api/models/organization_models/member_school.dart';
import 'package:hamrash_admin/api/models/organization_models/organization.dart';
import 'package:hamrash_admin/api/models/organization_models/organization_member.dart';
import 'package:hamrash_admin/api/models/team/staff_member.dart';
import 'package:hamrash_admin/api/models/team/staff_private_details.dart';
import 'package:hamrash_admin/api/models/team/teaching.dart';
import 'package:hamrash_admin/api/services/supabase_services/class_structure_service.dart';
import 'package:hamrash_admin/api/services/supabase_services/subject_service.dart';
import 'package:hamrash_admin/api/services/supabase_services/supabase_refusal.dart';
import 'package:hamrash_admin/api/services/supabase_services/team_service.dart';
import 'package:hamrash_admin/views/team/staff_detail/staff_detail_view_model.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The rule: anyone with the Teacher role, or with classes to teach, is
/// teaching staff. The database enforces it; these tests cover what the app
/// shows and offers around it.

StaffLogin _login(
  OrganizationMemberRole role, {
  OrganizationMemberStatus status = OrganizationMemberStatus.active,
  String id = 'm1',
}) => StaffLogin(
  id: id,
  role: role,
  status: status,
  createdAt: DateTime(2026, 9, 3),
  joinedAt: DateTime(2026, 9, 3),
);

StaffMember _person({
  String staffType = 'non_teaching',
  List<StaffLogin> logins = const [],
}) => StaffMember(
  id: 's1',
  firstName: 'Ngozi',
  lastName: 'Eze',
  jobTitle: 'Admin',
  staffType: staffType,
  status: StaffRecordStatus.active,
  createdAt: DateTime(2026, 11, 8),
  memberId: logins.isEmpty ? null : logins.first.id,
  login: logins.isEmpty ? null : logins.first,
  memberships: logins,
);

/// Giving the Teacher role makes someone teaching staff, as the database does.
class _Team extends TeamService {
  _Team(this.person)
    : super(SupabaseClient('https://example.supabase.co', 'k'));

  StaffMember person;
  int reads = 0;

  @override
  Future<StaffMember> getStaff(String staffId) async {
    reads++;
    return person;
  }

  @override
  Future<({StaffMember staff, StaffPrivateDetails privateDetails})>
  getStaffForEditing(String staffId) async =>
      (staff: person, privateDetails: const StaffPrivateDetails());

  @override
  Future<StaffLogin> addMemberRole({
    required String memberId,
    required OrganizationMemberRole role,
  }) async {
    final added = _login(role, id: 'm-added');
    person = StaffMember(
      id: person.id,
      firstName: person.firstName,
      lastName: person.lastName,
      jobTitle: person.jobTitle,
      staffType: role == OrganizationMemberRole.teacher
          ? 'teaching'
          : person.staffType,
      status: person.status,
      createdAt: person.createdAt,
      memberId: person.memberId,
      login: person.login,
      memberships: [...person.logins, added],
    );
    return added;
  }
}

class _Structure implements ClassStructureService {
  _Structure(this.rows);

  final List<ClassTeacher> rows;

  @override
  Future<List<ClassTeacher>> getStaffHomerooms({
    required String organizationId,
    required String staffId,
  }) async => rows;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Subjects implements SubjectService {
  _Subjects(this.rows);

  final List<TeachingAssignment> rows;

  @override
  Future<List<TeachingAssignment>> getStaffSubjects({
    required String organizationId,
    required String staffId,
  }) async => rows;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _homeroom = ClassTeacher(
  sessionId: 'se',
  armId: 'a',
  staffId: 's1',
  isLead: true,
  staffName: 'Ngozi Eze',
  className: 'JSS 1',
  armName: 'Gold',
);

final _subject = TeachingAssignment(
  sessionId: 'se',
  armId: 'a',
  subjectId: 'sub',
  staffId: 's1',
  staffName: 'Ngozi Eze',
  subjectName: 'Mathematics',
  className: 'JSS 1',
  armName: 'Gold',
);

final _school = MemberSchool(
  organization: Organization(
    id: 'kings',
    name: 'Kings College',
    status: OrganizationStatus.trial,
    createdBy: 'platform',
    numberPrefix: 'KCL',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  ),
  roles: const [OrganizationMemberRole.owner],
);

Future<(StaffDetailViewModel, _Team)> _loaded(
  StaffMember person, {
  List<ClassTeacher> homerooms = const [],
  List<TeachingAssignment> subjects = const [],
}) async {
  final team = _Team(person);
  final model = StaffDetailViewModel(
    school: _school,
    staffId: person.id,
    team: team,
    structure: _Structure(homerooms),
    subjects: _Subjects(subjects),
  );
  await model.load();
  return (model, team);
}

void main() {
  group('what keeps someone on Teaching', () {
    test('an invited or active Teacher role does', () async {
      for (final status in [
        OrganizationMemberStatus.invited,
        OrganizationMemberStatus.active,
      ]) {
        final (model, _) = await _loaded(
          _person(
            staffType: 'teaching',
            logins: [_login(OrganizationMemberRole.teacher, status: status)],
          ),
        );
        expect(model.holdsTeacherRole, isTrue, reason: status.value);
      }
    });

    test('a Teacher role held next to another one does', () async {
      final (model, _) = await _loaded(
        _person(
          staffType: 'teaching',
          logins: [
            _login(OrganizationMemberRole.admin),
            _login(OrganizationMemberRole.teacher, id: 'm2'),
          ],
        ),
      );
      expect(model.holdsTeacherRole, isTrue);
    });

    test('a suspended Teacher role, or another role, does not', () async {
      final (suspended, _) = await _loaded(
        _person(
          staffType: 'teaching',
          logins: [
            _login(
              OrganizationMemberRole.teacher,
              status: OrganizationMemberStatus.suspended,
            ),
          ],
        ),
      );
      final (bursar, _) = await _loaded(
        _person(
          staffType: 'teaching',
          logins: [_login(OrganizationMemberRole.bursar)],
        ),
      );
      expect(suspended.holdsTeacherRole, isFalse);
      expect(bursar.holdsTeacherRole, isFalse);
      expect(bursar.hasTeachingAssignments, isFalse);
    });

    test('a homeroom or a subject does', () async {
      final (homeroom, _) = await _loaded(
        _person(staffType: 'teaching'),
        homerooms: [_homeroom],
      );
      final (subject, _) = await _loaded(
        _person(staffType: 'teaching'),
        subjects: [_subject],
      );
      expect(homeroom.hasTeachingAssignments, isTrue);
      expect(subject.hasTeachingAssignments, isTrue);
    });
  });

  group('adding the Teacher role', () {
    test('to non-teaching staff says they become teaching staff', () async {
      final (model, _) = await _loaded(
        _person(logins: [_login(OrganizationMemberRole.admin)]),
      );

      expect(model.becomesTeaching(OrganizationMemberRole.teacher), isTrue);
      expect(
        model.addRoleBullets(OrganizationMemberRole.teacher),
        contains("They'll become teaching staff."),
      );
      expect(
        model.addRoleBullets(OrganizationMemberRole.bursar),
        isNot(contains("They'll become teaching staff.")),
      );
    });

    test('to someone already teaching adds no note', () async {
      final (model, _) = await _loaded(
        _person(
          staffType: 'teaching',
          logins: [_login(OrganizationMemberRole.admin)],
        ),
      );

      expect(model.becomesTeaching(OrganizationMemberRole.teacher), isFalse);
      expect(
        model.addRoleBullets(OrganizationMemberRole.teacher),
        hasLength(3),
      );
    });

    test('refreshes the page so the type reads Teaching', () async {
      final (model, team) = await _loaded(
        _person(logins: [_login(OrganizationMemberRole.admin)]),
      );
      expect(model.staffTypeLabel, 'Non-teaching');
      expect(model.showTeaching, isFalse);
      final readsBefore = team.reads;

      final error = await model.addRole(OrganizationMemberRole.teacher);

      expect(error, isNull);
      expect(team.reads, greaterThan(readsBefore));
      expect(model.staffTypeLabel, 'Teaching');
      expect(model.identityMeta, 'Admin · Teaching');
      expect(model.showTeaching, isTrue);
      expect(model.changed, isTrue);
    });

    test('an invite for a teacher carries the same note', () async {
      final (model, _) = await _loaded(_person());
      expect(
        model.inviteNoteFor(OrganizationMemberRole.teacher),
        endsWith("Nothing is sent. They'll become teaching staff."),
      );
      expect(
        model.inviteNoteFor(OrganizationMemberRole.bursar),
        isNot(contains('teaching staff')),
      );
    });
  });

  group('non-teaching staff', () {
    test('are offered no homeroom or subject setup', () async {
      final (model, _) = await _loaded(
        _person(logins: [_login(OrganizationMemberRole.bursar)]),
        homerooms: [_homeroom],
        subjects: [_subject],
      );

      expect(model.canSetTeaching, isFalse);
      expect(model.showTeaching, isFalse);
      // Not even read: there is nothing to show.
      expect(model.homerooms, isEmpty);
      expect(model.subjectsTaught, isEmpty);
    });
  });

  group('the database refusing', () {
    Future<Object?> refused(String code, String message) async {
      try {
        await runRefusable<void>(
          'test',
          () async => throw PostgrestException(message: message, code: code),
          log: (_) => const {},
          forbidden: 'forbidden',
        );
      } catch (error) {
        return error;
      }
      return null;
    }

    test('switching to non-teaching reads as the database says it', () async {
      for (final code in ['P0001', '22023']) {
        final error = await refused(
          code,
          'Remove their teacher role and classes first.',
        );
        expect(error, isA<SupabaseRefusal>(), reason: code);
        expect(
          (error! as SupabaseRefusal).message,
          'Remove their teacher role and classes first.',
        );
      }
    });

    test(
      'a class for non-teaching staff reads as the database says it',
      () async {
        final error = await refused(
          'P0001',
          'Only teaching staff can be given classes.',
        );
        expect(
          (error! as SupabaseRefusal).message,
          'Only teaching staff can be given classes.',
        );
      },
    );
  });
}
