-- Test for migration 42 (get_staff_pay: effective_to, status and the names of
-- who set a salary or added / ended an account, for the Pay history screen).
--
-- How to run: paste the whole file into the Supabase SQL editor and run it.
-- It acts as several fake users, checks every rule, then raises an exception on
-- purpose so EVERYTHING is rolled back. The "error" at the end is the report.
-- (Check 08 inserts two salary rows as the table owner, with setters who have
-- no staff record at the school; that is rolled back too.)
--
-- Requires migrations 01–42.
--
-- School "Test School" (TST): owner Olu, bursar Bea and teacher Tee on the
-- app; Sam has no login. "Other School" (OTH): owner Oma on the app.
-- T = today (Africa/Lagos).

do $test$
declare
  v_log     text := '';
  v_today   date := (now() at time zone 'Africa/Lagos')::date;
  v_org     uuid;  v_claim  text;
  v_org2    uuid;  v_claim2 text;
  v_code    text;
  v_bea     uuid;
  v_tee     uuid;
  v_sam     uuid;
  v_tee_m   uuid;
  v_a       uuid;  v_b uuid;  v_b2 uuid;  v_c uuid;  v_c2 uuid;  v_d uuid;  v_e uuid;  v_f uuid;
  v_x       uuid;  v_y uuid;
  v_acc     public.staff_payout_accounts;
  v_pay     jsonb;
  v_ids     text;
  v_got     text;
begin
  execute 'reset role';
  insert into public.platform_admins (clerk_user_id, full_name)
  values ('user_dummy_platform_admin', 'Dummy Platform Admin')
  on conflict (clerk_user_id) do nothing;

  -- one salary_history item by id
  create function pg_temp.pay_item(p_pay jsonb, p_id uuid) returns jsonb language sql immutable as $f$
    select h from jsonb_array_elements(p_pay -> 'salary_history') h where h ->> 'id' = p_id::text;
  $f$;
  -- "status effective_to" of one item, for compact checks
  create function pg_temp.pay_range(p_pay jsonb, p_id uuid) returns text language sql immutable as $f$
    select (h ->> 'status') || ' ' || coalesce(h ->> 'effective_to', 'open')
    from jsonb_array_elements(p_pay -> 'salary_history') h where h ->> 'id' = p_id::text;
  $f$;

  -- ── setup: two schools ──
  perform set_config('request.jwt.claims', '{"sub":"user_dummy_platform_admin","role":"authenticated"}', true);
  execute 'set local role authenticated';
  select c.organization_id, c.owner_claim_code into v_org,  v_claim  from public.create_organization('Test School', 'TST') c;
  select c.organization_id, c.owner_claim_code into v_org2, v_claim2 from public.create_organization('Other School', 'OTH') c;

  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_owner2","role":"authenticated"}', true);
  execute 'set local role authenticated';
  perform public.redeem_claim_code(v_claim2, 'Oma', 'Owner');

  -- ── setup: Test School's team ──
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  perform public.redeem_claim_code(v_claim, 'Olu', 'Owner');
  insert into public.staff (organization_id, first_name, last_name, staff_type) values (v_org, 'Bea', 'Bursar', 'non_teaching') returning id into v_bea;
  insert into public.staff (organization_id, first_name, last_name) values (v_org, 'Tee', 'Teacher') returning id into v_tee;
  insert into public.staff (organization_id, first_name, last_name) values (v_org, 'Sam', 'Nologin') returning id into v_sam;

  v_code := public.invite_staff(v_bea, 'bursar');
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_bursar","role":"authenticated"}', true);
  execute 'set local role authenticated';
  perform public.redeem_claim_code(v_code);

  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_code := public.invite_staff(v_tee, 'teacher');
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_teacher","role":"authenticated"}', true);
  execute 'set local role authenticated';
  perform public.redeem_claim_code(v_code);
  execute 'reset role';
  select s.member_id into v_tee_m from public.staff s where s.id = v_tee;

  -- ════ Ranges and status ═════════════════════════════════════

  -- 01 a chain: A from T-200 (owner), B from T-100 (owner), C from T+30 (bursar)
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_a := (public.set_staff_salary(v_sam, 100000, v_today - 200)).id;
  v_b := (public.set_staff_salary(v_sam, 120000, v_today - 100)).id;
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_bursar","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_c := (public.set_staff_salary(v_sam, 150000, v_today + 30)).id;
  begin
    v_pay := public.get_staff_pay(v_sam);
    v_got := pg_temp.pay_range(v_pay, v_a) || ' | ' || pg_temp.pay_range(v_pay, v_b) || ' | ' || pg_temp.pay_range(v_pay, v_c);
    v_log := v_log || E'\n' || case when v_got = 'past '     || (v_today - 101) || ' | '
                                              || 'current '  || (v_today + 29)  || ' | '
                                              || 'upcoming open'
                                         and v_pay -> 'salary' ->> 'id' = v_b::text
                                         and v_pay -> 'salary' ->> 'status' = 'current'
                                         and v_pay -> 'salary' ->> 'effective_to' = (v_today + 29)::text
                                         and v_pay -> 'next_salary' ->> 'id' = v_c::text
                                         and v_pay -> 'next_salary' -> 'effective_to' = 'null'::jsonb
                                    then 'PASS' else 'FAIL' end || ' 01 chain: past, current, upcoming with ranges [' || v_got || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 01 chain [' || sqlerrm || ']';
  end;

  -- 02 a back-dated salary D from T-150 splits A's range
  begin
    v_d := (public.set_staff_salary(v_sam, 110000, v_today - 150)).id;
    v_pay := public.get_staff_pay(v_sam);
    v_got := pg_temp.pay_range(v_pay, v_a) || ' | ' || pg_temp.pay_range(v_pay, v_d) || ' | ' || pg_temp.pay_range(v_pay, v_b);
    v_log := v_log || E'\n' || case when v_got = 'past '    || (v_today - 151) || ' | '
                                              || 'past '    || (v_today - 101) || ' | '
                                              || 'current ' || (v_today + 29)
                                    then 'PASS' else 'FAIL' end || ' 02 back-dated salary recomputes ranges [' || v_got || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 02 back-dated salary [' || sqlerrm || ']';
  end;

  -- 03 two upcoming: E from T+60 ends C at T+59; next_salary is still C
  begin
    v_e := (public.set_staff_salary(v_sam, 160000, v_today + 60)).id;
    v_pay := public.get_staff_pay(v_sam);
    v_got := pg_temp.pay_range(v_pay, v_c) || ' | ' || pg_temp.pay_range(v_pay, v_e);
    v_log := v_log || E'\n' || case when v_got = 'upcoming ' || (v_today + 59) || ' | upcoming open'
                                         and v_pay -> 'next_salary' ->> 'id' = v_c::text
                                    then 'PASS' else 'FAIL' end || ' 03 two upcoming salaries [' || v_got || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 03 two upcoming [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- 04 a same-day correction of the current salary: B2 on T-100 supersedes B
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    v_b2 := (public.set_staff_salary(v_sam, 125000, v_today - 100)).id;
    v_pay := public.get_staff_pay(v_sam);
    v_got := pg_temp.pay_range(v_pay, v_b2) || ' | ' || pg_temp.pay_range(v_pay, v_b) || ' | ' || pg_temp.pay_range(v_pay, v_d);
    v_log := v_log || E'\n' || case when v_got = 'current ' || (v_today + 29) || ' | superseded open | past ' || (v_today - 101)
                                         and v_pay -> 'salary' ->> 'id' = v_b2::text
                                         and pg_temp.pay_item(v_pay, v_b) ->> 'created_by_name' = 'Olu Owner'
                                    then 'PASS' else 'FAIL' end || ' 04 same-day correction: superseded, winner keeps the range [' || v_got || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 04 same-day correction [' || sqlerrm || ']';
  end;

  -- 05 a superseded upcoming one: C2 on T+30 replaces C as next_salary
  begin
    v_c2 := (public.set_staff_salary(v_sam, 155000, v_today + 30)).id;
    v_pay := public.get_staff_pay(v_sam);
    v_got := pg_temp.pay_range(v_pay, v_c2) || ' | ' || pg_temp.pay_range(v_pay, v_c);
    v_log := v_log || E'\n' || case when v_got = 'upcoming ' || (v_today + 59) || ' | superseded open'
                                         and v_pay -> 'next_salary' ->> 'id' = v_c2::text
                                    then 'PASS' else 'FAIL' end || ' 05 superseded upcoming salary [' || v_got || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 05 superseded upcoming [' || sqlerrm || ']';
  end;

  -- 06 history order: latest date first, newest first within a date
  begin
    select string_agg(h ->> 'id', ',' order by n) into v_ids
    from jsonb_array_elements(v_pay -> 'salary_history') with ordinality as x(h, n);
    v_log := v_log || E'\n' || case when v_ids = concat_ws(',', v_e, v_c2, v_c, v_b2, v_b, v_d, v_a)
                                    then 'PASS' else 'FAIL' end || ' 06 history order, superseded right after its replacement';
  exception when others then
    v_log := v_log || E'\nFAIL 06 history order [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- ════ Names ═════════════════════════════════════════════════

  -- 07 the bursar (who can't read other members' logins) sees both setters' names
  perform set_config('request.jwt.claims', '{"sub":"test_bursar","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    v_pay := public.get_staff_pay(v_sam);
    v_got := coalesce(pg_temp.pay_item(v_pay, v_a) ->> 'created_by_name', 'null') || ' | '
          || coalesce(pg_temp.pay_item(v_pay, v_c) ->> 'created_by_name', 'null') || ' | '
          || coalesce(v_pay -> 'salary' ->> 'created_by_name', 'null');
    v_log := v_log || E'\n' || case when v_got = 'Olu Owner | Bea Bursar | Olu Owner'
                                    then 'PASS' else 'FAIL' end || ' 07 bursar sees owner and bursar names [' || v_got || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 07 bursar sees names [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- 08 a setter with no staff record at this school → null (another school's
  -- owner, and an unknown id); the range ignores who set it
  insert into public.staff_salaries (organization_id, staff_id, monthly_gross, effective_from, created_by)
  values (v_org, v_sam, 90000, v_today - 300, 'test_owner2') returning id into v_x;
  insert into public.staff_salaries (organization_id, staff_id, monthly_gross, effective_from, created_by)
  values (v_org, v_sam, 95000, v_today - 250, 'user_nobody') returning id into v_y;
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    v_pay := public.get_staff_pay(v_sam);
    v_log := v_log || E'\n' || case when pg_temp.pay_item(v_pay, v_x) ? 'created_by_name'
                                         and pg_temp.pay_item(v_pay, v_x) -> 'created_by_name' = 'null'::jsonb
                                         and pg_temp.pay_item(v_pay, v_y) -> 'created_by_name' = 'null'::jsonb
                                         and pg_temp.pay_range(v_pay, v_x) = 'past ' || (v_today - 251)
                                    then 'PASS' else 'FAIL' end || ' 08 no staff record at this school → null name';
  exception when others then
    v_log := v_log || E'\nFAIL 08 unknown setter [' || sqlerrm || ']';
  end;

  -- 09 Tee's pay: the owner sets the salary, the bursar adds an account, the
  -- owner changes it (ends it, new row)
  perform public.set_staff_salary(v_tee, 150000, v_today - 5);
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_bursar","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_acc := public.add_staff_payout_account(v_tee, '058', 'Guaranty Trust Bank', '0123456789', 'Tee Teacher');
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  perform public.update_staff_payout_account(v_acc.id, '044', 'Access Bank', '1234567890', 'Tee Teacher');
  execute 'reset role';

  -- the staff member reads their own pay and sees every name
  perform set_config('request.jwt.claims', '{"sub":"test_teacher","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    v_pay := public.get_staff_pay(v_tee);
    v_got := coalesce(v_pay -> 'salary' ->> 'created_by_name', 'null') || ' | '
          || coalesce(v_pay -> 'accounts' -> 0 ->> 'created_by_name', 'null') || ' | '
          || coalesce(v_pay -> 'past_accounts' -> 0 ->> 'created_by_name', 'null') || ' | '
          || coalesce(v_pay -> 'past_accounts' -> 0 ->> 'ended_by_name', 'null');
    v_log := v_log || E'\n' || case when v_got = 'Olu Owner | Olu Owner | Bea Bursar | Olu Owner'
                                         and v_pay -> 'salary' ->> 'status' = 'current'
                                         and v_pay -> 'salary' -> 'effective_to' = 'null'::jsonb
                                         and not (v_pay ->> 'can_edit')::boolean
                                    then 'PASS' else 'FAIL' end || ' 09 staff reading own pay sees names [' || v_got || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 09 own pay names [' || sqlerrm || ']';
  end;

  -- 10 the helper only names setters of pay the caller may read: Tee can't
  -- resolve names on Sam's pay, nor an id that isn't on their own pay rows
  begin
    v_got := coalesce(private.pay_person_name(v_sam, 'test_owner'), 'null') || ' | '
          || coalesce(private.pay_person_name(v_tee, 'test_admin_none'), 'null') || ' | '
          || coalesce(private.pay_person_name(v_tee, 'test_teacher'), 'null');
    v_log := v_log || E'\n' || case when v_got = 'null | null | null'
                                    then 'PASS' else 'FAIL' end || ' 10 helper scoped to the caller''s pay rows [' || v_got || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 10 helper scope [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- 11 someone whose staff record points at another of their logins (a role
  -- added with add_member_role, migration 35): Tee gets the bursar role and
  -- sets Sam's salary; the name still resolves
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  perform public.add_member_role(v_tee_m, 'bursar');
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_teacher","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    v_f := (public.set_staff_salary(v_sam, 130000, v_today - 50)).id;
    v_pay := public.get_staff_pay(v_sam);
    v_got := coalesce(pg_temp.pay_item(v_pay, v_f) ->> 'created_by_name', 'null');
    v_log := v_log || E'\n' || case when v_got = 'Tee Teacher'
                                         and pg_temp.pay_range(v_pay, v_b2) = 'past ' || (v_today - 51)
                                         and pg_temp.pay_range(v_pay, v_f) = 'current ' || (v_today + 29)
                                    then 'PASS' else 'FAIL' end || ' 11 name via a second role row [' || v_got || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 11 second role row [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- 12 anon can't call the helper
  execute 'set local role anon';
  begin
    perform private.pay_person_name(v_sam, 'test_owner');
    v_log := v_log || E'\nFAIL 12 anon called pay_person_name';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = '42501' then 'PASS' else 'FAIL' end || ' 12 anon has no execute [' || sqlerrm || ']';
  end;

  execute 'reset role';
  raise exception 'TEST REPORT (all changes rolled back):%', v_log;
end;
$test$;
