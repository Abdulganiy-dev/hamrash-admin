-- Test for migration 41 (anyone with the Teacher role, or with classes in an
-- open session, is teaching staff).
--
-- How to run: paste the whole file into the Supabase SQL editor and run it.
-- It acts as several fake users, checks every rule, then raises an exception on
-- purpose so EVERYTHING is rolled back. The "error" at the end is the report.
-- (Check 16 disables the new triggers for a moment, as the table owner, to
-- build records from before the rule; that is rolled back too.)
--
-- Requires migrations 01–41.
--
-- School "Test School" (TST), session 2026/2027 (current), JSS 1 arm A taking
-- Mathematics. Owner Olu on the app; staff records Nia (non-teaching, invited
-- as teacher), Ken (non-teaching, invited as staff then reissued as teacher),
-- Ada (teaching, no login), Sam (non-teaching, no login).

do $test$
declare
  v_log      text := '';
  v_org      uuid;  v_claim text;
  v_owner    public.organization_members;
  v_teacher_m public.organization_members;
  v_code     text;
  v_section  uuid;
  v_jss1     uuid;
  v_arm      uuid;
  v_session  uuid;
  v_old_sess uuid;
  v_term     uuid;
  v_maths    uuid;
  v_olu      uuid;
  v_nia      uuid;
  v_ken      uuid;
  v_ada      uuid;
  v_sam      uuid;
  v_b1       uuid;  v_b2 uuid;  v_b3 uuid;  v_b4 uuid;
  v_type     text;
  v_got      text;
  v_n        int;
begin
  execute 'reset role';
  insert into public.platform_admins (clerk_user_id, full_name)
  values ('user_dummy_platform_admin', 'Dummy Platform Admin')
  on conflict (clerk_user_id) do nothing;

  create function pg_temp.type_of(p_staff uuid) returns text language sql stable as $f$
    select s.staff_type::text from public.staff s where s.id = p_staff;
  $f$;

  -- ── setup ──
  perform set_config('request.jwt.claims', '{"sub":"user_dummy_platform_admin","role":"authenticated"}', true);
  execute 'set local role authenticated';
  select c.organization_id, c.owner_claim_code into v_org, v_claim from public.create_organization('Test School', 'TST') c;

  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_owner := public.redeem_claim_code(v_claim, 'Olu', 'Owner');
  select s.id into v_olu from public.staff s where s.member_id = v_owner.id;

  insert into public.sections (organization_id, name) values (v_org, 'Secondary') returning id into v_section;
  insert into public.classes (organization_id, section_id, name, sort_order) values (v_org, v_section, 'JSS 1', 1) returning id into v_jss1;
  insert into public.class_arms (organization_id, class_id, name) values (v_org, v_jss1, 'A') returning id into v_arm;
  insert into public.academic_sessions (organization_id, name, starts_on, ends_on)
    values (v_org, '2025/2026', '2025-09-01', '2026-07-31') returning id into v_old_sess;
  insert into public.academic_sessions (organization_id, name, starts_on, ends_on)
    values (v_org, '2026/2027', '2026-09-01', '2027-07-31') returning id into v_session;
  insert into public.academic_terms (organization_id, session_id, name, sequence, starts_on, ends_on)
    values (v_org, v_session, 'First Term', 1, '2026-09-07', '2026-12-18') returning id into v_term;
  perform public.set_current_term(v_term);
  insert into public.subjects (organization_id, name, code) values (v_org, 'Mathematics', 'MTH') returning id into v_maths;
  insert into public.arm_subjects (organization_id, arm_id, subject_id) values (v_org, v_arm, v_maths);

  insert into public.staff (organization_id, first_name, last_name, staff_type) values (v_org, 'Nia', 'Office', 'non_teaching') returning id into v_nia;
  insert into public.staff (organization_id, first_name, last_name, staff_type) values (v_org, 'Ken', 'Office', 'non_teaching') returning id into v_ken;
  insert into public.staff (organization_id, first_name, last_name, staff_type) values (v_org, 'Ada', 'Bello',  'teaching')     returning id into v_ada;
  insert into public.staff (organization_id, first_name, last_name, staff_type) values (v_org, 'Sam', 'Gate',   'non_teaching') returning id into v_sam;

  -- 01 the owner still joins, non-teaching
  v_type := pg_temp.type_of(v_olu);
  v_log := v_log || E'\n' || case when v_owner.role = 'owner' and v_owner.status = 'active' and v_type = 'non_teaching'
                                  then 'PASS' else 'FAIL' end || ' 01 owner redeems, staff record is non-teaching [' || coalesce(v_type, 'none') || ']';

  -- 02 non-teaching staff can't be made a class teacher
  begin
    insert into public.class_teachers (organization_id, session_id, arm_id, staff_id, is_lead)
      values (v_org, v_session, v_arm, v_olu, true);
    v_log := v_log || E'\nFAIL 02 non-teaching owner made class teacher';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = 'P0001' and sqlerrm = 'Only teaching staff can be given classes.'
                                    then 'PASS' else 'FAIL' end || ' 02 class teacher refused for non-teaching [' || sqlstate || ' ' || sqlerrm || ']';
  end;

  -- 03 …or given a subject
  begin
    insert into public.teaching_assignments (organization_id, session_id, arm_id, subject_id, staff_id)
      values (v_org, v_session, v_arm, v_maths, v_sam);
    v_log := v_log || E'\nFAIL 03 non-teaching staff given a subject';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = 'P0001' and sqlerrm = 'Only teaching staff can be given classes.'
                                    then 'PASS' else 'FAIL' end || ' 03 subject refused for non-teaching [' || sqlstate || ' ' || sqlerrm || ']';
  end;

  -- 04 handing a subject from a teacher to non-teaching staff is refused too
  insert into public.teaching_assignments (organization_id, session_id, arm_id, subject_id, staff_id)
    values (v_org, v_session, v_arm, v_maths, v_ada);
  begin
    update public.teaching_assignments set staff_id = v_sam
      where session_id = v_session and arm_id = v_arm and subject_id = v_maths;
    v_log := v_log || E'\nFAIL 04 subject moved to non-teaching staff';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = 'P0001' then 'PASS' else 'FAIL' end
             || ' 04 changing the teacher to non-teaching refused [' || sqlerrm || ']';
  end;

  -- 05 giving the owner the Teacher role (add_member_role) makes them teaching
  v_teacher_m := public.add_member_role(v_owner.id, 'teacher');
  v_type := pg_temp.type_of(v_olu);
  v_log := v_log || E'\n' || case when v_teacher_m.role = 'teacher' and v_type = 'teaching'
                                  then 'PASS' else 'FAIL' end || ' 05 add_member_role teacher flips the owner [' || v_type || ']';

  -- 06 …and now they can be a class teacher
  insert into public.class_teachers (organization_id, session_id, arm_id, staff_id, is_lead)
    values (v_org, v_session, v_arm, v_olu, true);
  select count(*) into v_n from public.class_teachers where staff_id = v_olu;
  v_log := v_log || E'\n' || case when v_n = 1 then 'PASS' else 'FAIL' end || ' 06 teaching owner made class teacher';

  -- 07 switching them back is refused while they hold the role and the class
  begin
    update public.staff set staff_type = 'non_teaching' where id = v_olu;
    v_log := v_log || E'\nFAIL 07 owner with teacher role switched to non-teaching';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = 'P0001' and sqlerrm = 'Remove their teacher role and classes first.'
                                    then 'PASS' else 'FAIL' end || ' 07 switch refused [' || sqlstate || ' ' || sqlerrm || ']';
  end;

  -- 08 invite_staff as teacher flips a non-teaching record (invite linked after insert)
  v_code := public.invite_staff(v_nia, 'teacher');
  v_type := pg_temp.type_of(v_nia);
  v_log := v_log || E'\n' || case when v_code is not null and v_type = 'teaching' then 'PASS' else 'FAIL' end
           || ' 08 teacher invite makes them teaching [' || v_type || ']';

  -- 09 an invited (not yet joined) teacher can't be switched back either
  begin
    update public.staff set staff_type = 'non_teaching' where id = v_nia;
    v_log := v_log || E'\nFAIL 09 invited teacher switched to non-teaching';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = 'P0001' then 'PASS' else 'FAIL' end || ' 09 invited teacher stays teaching';
  end;

  -- 10 redeeming keeps them teaching
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_nia","role":"authenticated"}', true);
  execute 'set local role authenticated';
  perform public.redeem_claim_code(v_code);
  execute 'reset role';
  v_type := pg_temp.type_of(v_nia);
  v_log := v_log || E'\n' || case when v_type = 'teaching' then 'PASS' else 'FAIL' end || ' 10 still teaching after joining';

  -- 11 an invite as staff keeps them non-teaching; reissuing it as teacher flips them
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  perform public.invite_staff(v_ken, 'staff');
  v_got := pg_temp.type_of(v_ken);
  perform public.invite_staff(v_ken, 'teacher');
  v_got := v_got || ' → ' || pg_temp.type_of(v_ken);
  v_log := v_log || E'\n' || case when v_got = 'non_teaching → teaching' then 'PASS' else 'FAIL' end
           || ' 11 staff invite, then teacher [' || v_got || ']';

  -- 12 a suspended teacher role doesn't count; restoring it flips them back
  update public.organization_members set status = 'suspended'
    where organization_id = v_org and clerk_user_id = 'test_nia';
  update public.staff set staff_type = 'non_teaching' where id = v_nia;
  v_got := pg_temp.type_of(v_nia);
  update public.organization_members set status = 'active'
    where organization_id = v_org and clerk_user_id = 'test_nia';
  v_got := v_got || ' → ' || pg_temp.type_of(v_nia);
  v_log := v_log || E'\n' || case when v_got = 'non_teaching → teaching' then 'PASS' else 'FAIL' end
           || ' 12 suspended: may switch; restored: teaching [' || v_got || ']';

  -- 13 a role changed to teacher flips them (Change details → Role)
  update public.organization_members set status = 'suspended'
    where organization_id = v_org and clerk_user_id = 'test_nia';
  update public.staff set staff_type = 'non_teaching' where id = v_nia;
  update public.organization_members set role = 'staff', status = 'active'
    where organization_id = v_org and clerk_user_id = 'test_nia';
  v_got := pg_temp.type_of(v_nia);
  update public.organization_members set role = 'teacher'
    where organization_id = v_org and clerk_user_id = 'test_nia';
  v_got := v_got || ' → ' || pg_temp.type_of(v_nia);
  v_log := v_log || E'\n' || case when v_got = 'non_teaching → teaching' then 'PASS' else 'FAIL' end
           || ' 13 role changed to teacher [' || v_got || ']';

  -- 14 no role, but a subject this session: refused; without it: allowed
  begin
    update public.staff set staff_type = 'non_teaching' where id = v_ada;
    v_log := v_log || E'\nFAIL 14 subject teacher switched to non-teaching';
  exception when others then
    v_got := sqlstate || ' ' || sqlerrm;
  end;
  delete from public.teaching_assignments where staff_id = v_ada;
  update public.staff set staff_type = 'non_teaching' where id = v_ada;
  v_got := coalesce(v_got, 'not refused') || ' | then ' || pg_temp.type_of(v_ada);
  v_log := v_log || E'\n' || case when v_got = 'P0001 Remove their teacher role and classes first. | then non_teaching'
                                  then 'PASS' else 'FAIL' end || ' 14 assignment blocks the switch, removing it frees it [' || v_got || ']';

  -- 15 a class in a CLOSED session doesn't block the switch
  update public.staff set staff_type = 'teaching' where id = v_ada;
  insert into public.class_teachers (organization_id, session_id, arm_id, staff_id, is_lead)
    values (v_org, v_old_sess, v_arm, v_ada, true);
  execute 'reset role';
  update public.academic_sessions set closed_at = now(), closed_by = 'test_owner' where id = v_old_sess;
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    update public.staff set staff_type = 'non_teaching' where id = v_ada;
    v_got := pg_temp.type_of(v_ada);
  exception when others then
    v_got := sqlstate || ' ' || sqlerrm;
  end;
  v_log := v_log || E'\n' || case when v_got = 'non_teaching' then 'PASS' else 'FAIL' end
           || ' 15 closed-session class does not block [' || v_got || ']';

  -- 16 backfill: records from before the rule (triggers off while building them)
  execute 'reset role';
  alter table public.staff disable trigger staff_teacher_stays_teaching;
  alter table public.organization_members disable trigger organization_members_teacher_makes_teaching;
  alter table public.class_teachers disable trigger class_teachers_only_teaching_staff;
  alter table public.teaching_assignments disable trigger teaching_assignments_only_teaching_staff;

  -- b1 invited teacher, b2 active teacher via a second role, b3 subject this
  -- session, b4 suspended teacher only; Ada (class in the closed session
  -- only, from 15) is set back to non-teaching
  insert into public.staff (organization_id, first_name, last_name, staff_type) values (v_org, 'Bf', 'One',   'non_teaching') returning id into v_b1;
  insert into public.staff (organization_id, first_name, last_name, staff_type) values (v_org, 'Bf', 'Two',   'non_teaching') returning id into v_b2;
  insert into public.staff (organization_id, first_name, last_name, staff_type) values (v_org, 'Bf', 'Three', 'non_teaching') returning id into v_b3;
  insert into public.staff (organization_id, first_name, last_name, staff_type) values (v_org, 'Bf', 'Four',  'non_teaching') returning id into v_b4;
  with m as (insert into public.organization_members (organization_id, role) values (v_org, 'teacher') returning id)
    update public.staff set member_id = (select id from m) where id = v_b1;
  with m as (insert into public.organization_members (organization_id, clerk_user_id, role, status, joined_at)
             values (v_org, 'test_bf2', 'bursar', 'active', now()) returning id)
    update public.staff set member_id = (select id from m) where id = v_b2;
  insert into public.organization_members (organization_id, clerk_user_id, role, status, joined_at)
    values (v_org, 'test_bf2', 'teacher', 'active', now());
  insert into public.teaching_assignments (organization_id, session_id, arm_id, subject_id, staff_id)
    values (v_org, v_session, v_arm, v_maths, v_b3);
  with m as (insert into public.organization_members (organization_id, clerk_user_id, role, status, joined_at)
             values (v_org, 'test_bf4', 'teacher', 'suspended', now()) returning id)
    update public.staff set member_id = (select id from m) where id = v_b4;
  update public.staff set staff_type = 'non_teaching' where id = v_ada;

  alter table public.staff enable trigger staff_teacher_stays_teaching;
  alter table public.organization_members enable trigger organization_members_teacher_makes_teaching;
  alter table public.class_teachers enable trigger class_teachers_only_teaching_staff;
  alter table public.teaching_assignments enable trigger teaching_assignments_only_teaching_staff;

  -- the migration's backfill statement, as written
  update public.staff s
  set staff_type = 'teaching'
  where s.staff_type = 'non_teaching'
    and (private.holds_teacher_role(s.organization_id, s.member_id)
         or private.has_open_teaching(s.organization_id, s.id));

  v_got := pg_temp.type_of(v_b1) || ',' || pg_temp.type_of(v_b2) || ',' || pg_temp.type_of(v_b3)
        || ',' || pg_temp.type_of(v_b4) || ',' || pg_temp.type_of(v_ada) || ',' || pg_temp.type_of(v_sam);
  v_log := v_log || E'\n' || case when v_got = 'teaching,teaching,teaching,non_teaching,non_teaching,non_teaching'
                                  then 'PASS' else 'FAIL' end
           || ' 16 backfill: invited, second-role and subject teachers flip; suspended, closed-session and others don''t [' || v_got || ']';

  -- 17 helpers and trigger functions aren't callable by clients
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    perform private.holds_teacher_role(v_org, v_owner.id);
    v_log := v_log || E'\nFAIL 17 authenticated called private.holds_teacher_role';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = '42501' then 'PASS' else 'FAIL' end || ' 17 helpers not callable [' || sqlerrm || ']';
  end;

  execute 'reset role';
  raise exception 'TEST REPORT (all changes rolled back):%', v_log;
end;
$test$;
