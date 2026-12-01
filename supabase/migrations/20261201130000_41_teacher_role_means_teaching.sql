-- 41 · Anyone with the Teacher role, or with classes, is teaching staff
--
-- staff.staff_type ('teaching' / 'non_teaching') and the Teacher role were not
-- tied together: the owner is created non_teaching on redeem (migrations 11,
-- 13, 25), invite_staff and add_member_role (migration 35) give 'teacher'
-- whatever the staff type, update_staff (migration 29) could set non_teaching
-- while someone held the teacher role, and nothing stopped a non-teaching
-- record from being made a class teacher or given a subject. The rule now:
--
--   anyone with the Teacher role, or with any teaching assignment in an open
--   session, is teaching staff (staff.staff_type = 'teaching').
--
-- "Holds the Teacher role": an organization_members row with role 'teacher'
-- and status invited or active that is the person's own login. A staff record
-- points at ONE membership (staff.member_id); a person's other roles are
-- separate rows with the same clerk_user_id (migration 35 does not move
-- member_id). So the teacher row counts when it IS staff.member_id, or when it
-- has the same school and clerk_user_id as staff.member_id's row. A suspended
-- teacher row doesn't count (restoring it counts again).
--
-- "Teaching assignment": a class_teachers row (homeroom lead or assistant) or
-- a teaching_assignments row (subject teacher). Only assignments in OPEN
-- sessions (academic_sessions.closed_at is null) count. A closed session is
-- history (migration 19: read-only, can't be deleted), so a teacher who
-- taught last year and now works in the office can be made non-teaching
-- without rewriting history. Reopening a closed session doesn't flip anyone
-- back; the rule is checked when staff_type or an assignment changes.
-- sections.head_staff_id (head of section) is a leadership post, not a class,
-- and is not checked.
--
-- 1. Giving the Teacher role makes them teaching staff, automatically.
--    Trigger organization_members_teacher_makes_teaching (AFTER INSERT or
--    UPDATE OF role, status, clerk_user_id): when the row is an invited or
--    active teacher, every non-teaching staff record that is that person's
--    (member_id = the row, or member_id = another row of theirs at the school)
--    becomes 'teaching'. Covers add_member_role, a role changed to teacher,
--    a suspended teacher restored, and a teacher invite being redeemed.
--    An invite issued by invite_staff is inserted BEFORE the staff record is
--    linked to it, so the staff trigger below also flips a record when a
--    teacher login is linked to it (insert with member_id, or member_id
--    changed). Together every path that gives someone the role is covered.
--
-- 2. Switching to non-teaching is refused while they still teach.
--    Trigger staff_teacher_stays_teaching (BEFORE INSERT or UPDATE OF
--    staff_type, member_id): a change from 'teaching' to 'non_teaching' is
--    refused (P0001 "Remove their teacher role and classes first.") while
--    they hold an invited or active teacher role or have any class teacher or
--    subject assignment in an open session. Covers update_staff and any
--    direct update.
--
-- 3. Only teaching staff can be given classes.
--    Triggers class_teachers_only_teaching_staff and
--    teaching_assignments_only_teaching_staff (BEFORE INSERT or UPDATE OF
--    staff_id): refused (P0001 "Only teaching staff can be given classes.")
--    when the staff record is non_teaching. Assigning does NOT switch them:
--    the leader switches the staff type (or gives the Teacher role) first.
--    The staff row is read FOR SHARE, so an assignment and a switch to
--    non-teaching made at the same time can't both succeed.
--
-- 4. The owner: still created non_teaching on redeem (owner isn't teacher).
--    Giving the owner the Teacher role later (add_member_role) flips their
--    record to teaching through (1); assigning them a class before that is
--    refused by (3).
--
-- 5. Backfill (data fix, below): every non_teaching staff record that holds an
--    invited/active teacher role or has an open-session assignment becomes
--    teaching. Run the SELECT just below first to see who changes. Their
--    updated_at moves to the time of the migration (staff_set_updated_at).
--
-- Readable refusals (P0001 reaches the app as written, runRefusable):
--   * non_teaching while holding the role or classes → P0001 "Remove their teacher role and classes first."
--   * a class or subject for non-teaching staff      → P0001 "Only teaching staff can be given classes."
--
-- Security: the three trigger functions are security definer (search_path
-- ''), so the checks read organization_members, class_teachers,
-- teaching_assignments and academic_sessions whatever the caller's RLS, and
-- trigger (1) can update staff for add_member_role and redeem. No grants
-- change; the helpers are not callable by clients.
--
-- No DROP. New functions and triggers, and one data fix.
-- Test: supabase/tests/28_teacher_staff_type_test.sql
-- Design notes: docs/people-schema.md (Teaching staff)

-- ─────────────────────────────────────────────────────────────
-- Who is affected (read-only; run this first, before applying)
-- ─────────────────────────────────────────────────────────────
-- select o.name as school, s.staff_number, s.first_name, s.last_name, s.job_title,
--        t.has_teacher_role, t.is_class_teacher, t.teaches_subject
-- from public.staff s
-- join public.organizations o on o.id = s.organization_id
-- cross join lateral (
--   select
--     exists (select 1
--             from public.organization_members t
--             left join public.organization_members m on m.id = s.member_id
--             where t.organization_id = s.organization_id
--               and t.role = 'teacher' and t.status in ('invited', 'active')
--               and (t.id = s.member_id
--                    or (t.clerk_user_id is not null and t.clerk_user_id = m.clerk_user_id))) as has_teacher_role,
--     exists (select 1
--             from public.class_teachers ct
--             join public.academic_sessions a on a.id = ct.session_id
--             where ct.organization_id = s.organization_id and ct.staff_id = s.id
--               and a.closed_at is null) as is_class_teacher,
--     exists (select 1
--             from public.teaching_assignments ta
--             join public.academic_sessions a on a.id = ta.session_id
--             where ta.organization_id = s.organization_id and ta.staff_id = s.id
--               and a.closed_at is null) as teaches_subject
-- ) t
-- where s.staff_type = 'non_teaching'
--   and (t.has_teacher_role or t.is_class_teacher or t.teaches_subject)
-- order by o.name, s.last_name, s.first_name;

-- ─────────────────────────────────────────────────────────────
-- Helpers
-- ─────────────────────────────────────────────────────────────

-- The person whose login is p_member_id holds an invited or active teacher
-- role at the school: that row itself, or another of their rows (same
-- clerk_user_id) there.
create function private.holds_teacher_role(p_organization_id uuid, p_member_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_member_id is not null and exists (
    select 1
    from public.organization_members t
    left join public.organization_members m on m.id = p_member_id
    where t.organization_id = p_organization_id
      and t.role = 'teacher'
      and t.status in ('invited', 'active')
      and (t.id = p_member_id
           or (t.clerk_user_id is not null and t.clerk_user_id = m.clerk_user_id))
  );
$$;

-- The staff member is a class teacher (lead or assistant) or teaches a
-- subject in a session that isn't closed.
create function private.has_open_teaching(p_organization_id uuid, p_staff_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.class_teachers ct
    join public.academic_sessions a on a.id = ct.session_id
    where ct.organization_id = p_organization_id
      and ct.staff_id = p_staff_id
      and a.closed_at is null
  ) or exists (
    select 1
    from public.teaching_assignments ta
    join public.academic_sessions a on a.id = ta.session_id
    where ta.organization_id = p_organization_id
      and ta.staff_id = p_staff_id
      and a.closed_at is null
  );
$$;

-- ─────────────────────────────────────────────────────────────
-- 2 (+ the linking half of 1). staff: keep teachers teaching
-- ─────────────────────────────────────────────────────────────
create function private.keep_teachers_teaching()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.staff_type = 'teaching' then
    return new;
  end if;

  -- an explicit switch from teaching to non-teaching
  if tg_op = 'UPDATE' and old.staff_type = 'teaching' then
    if private.holds_teacher_role(new.organization_id, new.member_id)
       or private.has_open_teaching(new.organization_id, new.id) then
      raise exception 'Remove their teacher role and classes first.' using errcode = 'P0001';
    end if;
    return new;
  end if;

  -- a non-teaching record created with, or newly linked to, a teacher login
  -- (invite_staff links the invite after inserting it): giving the role
  if (tg_op = 'INSERT' or new.member_id is distinct from old.member_id)
     and private.holds_teacher_role(new.organization_id, new.member_id) then
    new.staff_type := 'teaching';
  end if;

  return new;
end;
$$;

create trigger staff_teacher_stays_teaching
  before insert or update of staff_type, member_id on public.staff
  for each row execute function private.keep_teachers_teaching();

-- ─────────────────────────────────────────────────────────────
-- 1. organization_members: the Teacher role makes them teaching staff
-- ─────────────────────────────────────────────────────────────
create function private.teacher_role_makes_teaching()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.staff s
  set staff_type = 'teaching'
  where s.organization_id = new.organization_id
    and s.staff_type <> 'teaching'
    and (s.member_id = new.id
         or (new.clerk_user_id is not null
             and s.member_id in (select m.id
                                 from public.organization_members m
                                 where m.organization_id = new.organization_id
                                   and m.clerk_user_id = new.clerk_user_id)));
  return null;
end;
$$;

create trigger organization_members_teacher_makes_teaching
  after insert or update of role, status, clerk_user_id on public.organization_members
  for each row
  when (new.role = 'teacher' and new.status in ('invited', 'active'))
  execute function private.teacher_role_makes_teaching();

-- ─────────────────────────────────────────────────────────────
-- 3. class_teachers, teaching_assignments: only teaching staff
-- ─────────────────────────────────────────────────────────────
create function private.only_teaching_staff_teach()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type public.staff_type;
begin
  -- FOR SHARE: waits for (and blocks) a concurrent change to the staff row,
  -- so a switch to non-teaching and a new class can't both go through.
  select s.staff_type into v_type
  from public.staff s
  where s.organization_id = new.organization_id
    and s.id = new.staff_id
  for share;

  if found and v_type <> 'teaching' then
    raise exception 'Only teaching staff can be given classes.' using errcode = 'P0001';
  end if;

  return new;
end;
$$;

create trigger class_teachers_only_teaching_staff
  before insert or update of staff_id on public.class_teachers
  for each row execute function private.only_teaching_staff_teach();

create trigger teaching_assignments_only_teaching_staff
  before insert or update of staff_id on public.teaching_assignments
  for each row execute function private.only_teaching_staff_teach();

-- ─────────────────────────────────────────────────────────────
-- Privileges: trigger functions and helpers are not for clients
-- ─────────────────────────────────────────────────────────────
revoke execute on function private.holds_teacher_role(uuid, uuid)  from public, anon, authenticated;
revoke execute on function private.has_open_teaching(uuid, uuid)   from public, anon, authenticated;
revoke execute on function private.keep_teachers_teaching()        from public, anon, authenticated;
revoke execute on function private.teacher_role_makes_teaching()   from public, anon, authenticated;
revoke execute on function private.only_teaching_staff_teach()     from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────
-- 5. Backfill: everyone who already teaches becomes teaching staff
-- ─────────────────────────────────────────────────────────────
-- Same rule as the triggers; the SELECT at the top lists these rows.
update public.staff s
set staff_type = 'teaching'
where s.staff_type = 'non_teaching'
  and (private.holds_teacher_role(s.organization_id, s.member_id)
       or private.has_open_teaching(s.organization_id, s.id));

-- ─────────────────────────────────────────────────────────────
-- In the app
-- ─────────────────────────────────────────────────────────────
-- Nothing new to call. update_staff, invite_staff, add_member_role, the role
-- change on organization_members, and the class_teachers / teaching_assignments
-- writes can now be refused with the two P0001 messages above (shown as
-- written). After giving someone the Teacher role, re-read the staff row: its
-- staff_type may now be 'teaching'.

-- Down (manual). The backfill is not undone (it only fixed records that broke
-- the rule).
--   drop trigger teaching_assignments_only_teaching_staff on public.teaching_assignments;
--   drop trigger class_teachers_only_teaching_staff on public.class_teachers;
--   drop trigger organization_members_teacher_makes_teaching on public.organization_members;
--   drop trigger staff_teacher_stays_teaching on public.staff;
--   drop function private.only_teaching_staff_teach();
--   drop function private.teacher_role_makes_teaching();
--   drop function private.keep_teachers_teaching();
--   drop function private.has_open_teaching(uuid, uuid);
--   drop function private.holds_teacher_role(uuid, uuid);
