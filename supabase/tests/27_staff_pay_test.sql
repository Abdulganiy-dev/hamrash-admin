-- Access test for migration 40 (staff pay: salary history and payout
-- accounts; the bursar reads staff but not staff private details).
--
-- How to run: paste the whole file into the Supabase SQL editor and run it.
-- It acts as several fake users, checks every rule, then raises an exception on
-- purpose so EVERYTHING is rolled back. The "error" at the end is the report.
--
-- Requires migrations 01–40.
--
-- School "Test School" (TST): owner Olu, bursar Bea, admin Ada, principal Pat,
-- vice principal Vic and teacher Tee on the app; Sam has no login.
-- "Other School" (OTH): owner Oma on the app.

do $test$
declare
  v_log     text := '';
  v_n       int;
  v_ok      boolean;
  v_today   date := (now() at time zone 'Africa/Lagos')::date;
  v_org     uuid;  v_claim  text;
  v_org2    uuid;  v_claim2 text;
  v_code    text;
  v_bea     uuid;
  v_ada     uuid;
  v_pat     uuid;
  v_vic     uuid;
  v_tee     uuid;
  v_sam     uuid;
  v_olu     uuid;
  v_bea_acc uuid;
  v_salary  public.staff_salaries;
  v_acc_a   public.staff_payout_accounts;
  v_acc_b   public.staff_payout_accounts;
  v_acc_a2  public.staff_payout_accounts;
  v_acc     public.staff_payout_accounts;
  v_id      uuid;
  v_pay     jsonb;
begin
  execute 'reset role';
  insert into public.platform_admins (clerk_user_id, full_name)
  values ('user_dummy_platform_admin', 'Dummy Platform Admin')
  on conflict (clerk_user_id) do nothing;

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
  insert into public.staff (organization_id, first_name, last_name) values (v_org, 'Ada', 'Admin')     returning id into v_ada;
  insert into public.staff (organization_id, first_name, last_name) values (v_org, 'Pat', 'Principal') returning id into v_pat;
  insert into public.staff (organization_id, first_name, last_name) values (v_org, 'Vic', 'Vice')      returning id into v_vic;
  insert into public.staff (organization_id, first_name, last_name) values (v_org, 'Tee', 'Teacher')   returning id into v_tee;
  insert into public.staff (organization_id, first_name, last_name) values (v_org, 'Sam', 'Nologin')   returning id into v_sam;

  v_code := public.invite_staff(v_bea, 'bursar');
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_bursar","role":"authenticated"}', true);
  execute 'set local role authenticated';
  perform public.redeem_claim_code(v_code);

  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_code := public.invite_staff(v_ada, 'admin');
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_admin","role":"authenticated"}', true);
  execute 'set local role authenticated';
  perform public.redeem_claim_code(v_code);

  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_code := public.invite_staff(v_pat, 'principal');
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_principal","role":"authenticated"}', true);
  execute 'set local role authenticated';
  perform public.redeem_claim_code(v_code);

  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_code := public.invite_staff(v_vic, 'vice_principal');
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"sub":"test_vp","role":"authenticated"}', true);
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
  select s.id into v_olu
  from public.staff s join public.organization_members m on m.id = s.member_id
  where s.organization_id = v_org and m.clerk_user_id = 'test_owner';

  -- ════ Salary ════════════════════════════════════════════════

  -- 01 the owner sets Sam's salary
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    v_salary := public.set_staff_salary(v_sam, 200000, v_today - 200);
    v_log := v_log || E'\n' || case when v_salary.monthly_gross = 200000 and v_salary.organization_id = v_org
                                         and v_salary.created_by = 'test_owner' then 'PASS' else 'FAIL' end
      || ' 01 owner sets a salary';
  exception when others then
    v_log := v_log || E'\nFAIL 01 owner sets a salary [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- 02 the bursar raises it: a new row, the old one kept
  perform set_config('request.jwt.claims', '{"sub":"test_bursar","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    perform public.set_staff_salary(v_sam, 250000.50, v_today - 10);
    select count(*) into v_n from public.staff_salaries where staff_id = v_sam;
    v_log := v_log || E'\n' || case when v_n = 2 then 'PASS' else 'FAIL' end || ' 02 bursar adds a salary, history kept [' || v_n || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 02 bursar adds a salary [' || sqlerrm || ']';
  end;

  -- 03 a future-dated raise is the upcoming salary, not the current one
  begin
    perform public.set_staff_salary(v_sam, 300000, v_today + 30);
    v_pay := public.get_staff_pay(v_sam);
    v_log := v_log || E'\n' || case when (v_pay -> 'salary' ->> 'monthly_gross')::numeric = 250000.50
                                         and (v_pay -> 'next_salary' ->> 'monthly_gross')::numeric = 300000
                                         and jsonb_array_length(v_pay -> 'salary_history') = 3
                                         and (v_pay ->> 'can_edit')::boolean
                                    then 'PASS' else 'FAIL' end
      || ' 03 current, upcoming and history [' || coalesce(v_pay -> 'salary' ->> 'monthly_gross', 'null') || ' · '
      || coalesce(v_pay -> 'next_salary' ->> 'monthly_gross', 'null') || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 03 current, upcoming and history [' || sqlerrm || ']';
  end;

  -- 04 the same salary from the same date twice is refused
  begin
    perform public.set_staff_salary(v_sam, 300000, v_today + 30);
    v_log := v_log || E'\nFAIL 04 duplicate salary accepted';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = 'P0001' then 'PASS' else 'FAIL' end || ' 04 duplicate salary refused [' || sqlerrm || ']';
  end;

  -- 05 a correction on the same date wins (newest row)
  begin
    perform public.set_staff_salary(v_sam, 260000, v_today - 10);
    v_pay := public.get_staff_pay(v_sam);
    v_log := v_log || E'\n' || case when (v_pay -> 'salary' ->> 'monthly_gross')::numeric = 260000 then 'PASS' else 'FAIL' end
      || ' 05 same-day correction wins [' || (v_pay -> 'salary' ->> 'monthly_gross') || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 05 same-day correction [' || sqlerrm || ']';
  end;

  -- 06 bad input: zero, three decimals, no date, more than a year ahead
  v_n := 0;
  begin perform public.set_staff_salary(v_sam, 0, v_today);               exception when others then if sqlstate = '22023' then v_n := v_n + 1; end if; end;
  begin perform public.set_staff_salary(v_sam, 1000.555, v_today);        exception when others then if sqlstate = '22023' then v_n := v_n + 1; end if; end;
  begin perform public.set_staff_salary(v_sam, 1000, null);               exception when others then if sqlstate = '22023' then v_n := v_n + 1; end if; end;
  begin perform public.set_staff_salary(v_sam, 1000, v_today + 400);      exception when others then if sqlstate = '22023' then v_n := v_n + 1; end if; end;
  v_log := v_log || E'\n' || case when v_n = 4 then 'PASS' else 'FAIL' end || ' 06 bad salary input refused with 22023 [' || v_n || '/4]';

  -- bursar also sets the teacher's salary, for the self-read checks below
  perform public.set_staff_salary(v_tee, 150000, v_today - 5);
  execute 'reset role';

  -- 07–10 admin, principal, VP and teacher can't set salaries
  perform set_config('request.jwt.claims', '{"sub":"test_admin","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    perform public.set_staff_salary(v_sam, 1, v_today);
    v_log := v_log || E'\nFAIL 07 admin set a salary';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = '42501' then 'PASS' else 'FAIL' end || ' 07 admin cannot set salaries [' || sqlerrm || ']';
  end;
  execute 'reset role';

  perform set_config('request.jwt.claims', '{"sub":"test_principal","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    perform public.set_staff_salary(v_sam, 1, v_today);
    v_log := v_log || E'\nFAIL 08 principal set a salary';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = '42501' then 'PASS' else 'FAIL' end || ' 08 principal cannot set salaries [' || sqlerrm || ']';
  end;
  execute 'reset role';

  perform set_config('request.jwt.claims', '{"sub":"test_vp","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    perform public.set_staff_salary(v_sam, 1, v_today);
    v_log := v_log || E'\nFAIL 09 VP set a salary';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = '42501' then 'PASS' else 'FAIL' end || ' 09 VP cannot set salaries [' || sqlerrm || ']';
  end;
  execute 'reset role';

  perform set_config('request.jwt.claims', '{"sub":"test_teacher","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    perform public.set_staff_salary(v_tee, 999999, v_today);
    v_log := v_log || E'\nFAIL 10 teacher set their own salary';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = '42501' then 'PASS' else 'FAIL' end || ' 10 teacher cannot set their own salary [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- 11 another school's owner can't set it
  perform set_config('request.jwt.claims', '{"sub":"test_owner2","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    perform public.set_staff_salary(v_sam, 1, v_today);
    v_log := v_log || E'\nFAIL 11 other school set a salary';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = '42501' then 'PASS' else 'FAIL' end || ' 11 other school refused [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- ════ Payout accounts ═══════════════════════════════════════
  perform set_config('request.jwt.claims', '{"sub":"test_bursar","role":"authenticated"}', true);
  execute 'set local role authenticated';

  -- 12 the first account is the primary
  v_acc_a := public.add_staff_payout_account(v_sam, '058', 'Guaranty Trust Bank', '0123456789', '  Sam   Nologin ');
  v_log := v_log || E'\n' || case when v_acc_a.is_primary and v_acc_a.account_name = 'Sam Nologin' and v_acc_a.bank_code = '058'
                                  then 'PASS' else 'FAIL' end || ' 12 first account is primary, name tidied';

  -- 13 the same account again is refused
  begin
    perform public.add_staff_payout_account(v_sam, '058', 'Guaranty Trust Bank', '0123456789', 'Sam Nologin');
    v_log := v_log || E'\nFAIL 13 duplicate account accepted';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = 'P0001' then 'PASS' else 'FAIL' end || ' 13 duplicate account refused [' || sqlerrm || ']';
  end;

  -- 14 a bad account number is refused
  v_n := 0;
  begin perform public.add_staff_payout_account(v_sam, '044', 'Access Bank', '12345', 'Sam');       exception when others then if sqlstate = '22023' then v_n := v_n + 1; end if; end;
  begin perform public.add_staff_payout_account(v_sam, '044', 'Access Bank', '01234567890', 'Sam'); exception when others then if sqlstate = '22023' then v_n := v_n + 1; end if; end;
  begin perform public.add_staff_payout_account(v_sam, '044', 'Access Bank', '01234S6789', 'Sam');  exception when others then if sqlstate = '22023' then v_n := v_n + 1; end if; end;
  begin perform public.add_staff_payout_account(v_sam, '044', '  ', '0123456789', 'Sam');            exception when others then if sqlstate = '22023' then v_n := v_n + 1; end if; end;
  begin perform public.add_staff_payout_account(v_sam, '044', 'Access Bank', '0123456789', ' ');    exception when others then if sqlstate = '22023' then v_n := v_n + 1; end if; end;
  v_log := v_log || E'\n' || case when v_n = 5 then 'PASS' else 'FAIL' end || ' 14 bad account input refused with 22023 [' || v_n || '/5]';

  -- 15 the second account is the backup; spaces and dashes in the number are dropped
  v_acc_b := public.add_staff_payout_account(v_sam, null, 'Tangerine Money', '0987-654 321', 'Sam Nologin');
  v_log := v_log || E'\n' || case when not v_acc_b.is_primary and v_acc_b.account_number = '0987654321' and v_acc_b.bank_code is null
                                  then 'PASS' else 'FAIL' end || ' 15 second account is the backup';

  -- 16 a third is refused
  begin
    perform public.add_staff_payout_account(v_sam, '044', 'Access Bank', '1111111111', 'Sam Nologin');
    v_log := v_log || E'\nFAIL 16 third account accepted';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = 'P0001' then 'PASS' else 'FAIL' end || ' 16 third account refused [' || sqlerrm || ']';
  end;

  -- 17 make the backup primary: the two swap
  begin
    v_acc := public.make_staff_payout_account_primary(v_acc_b.id);
    select count(*) into v_n from public.staff_payout_accounts a
      where a.staff_id = v_sam and a.ended_at is null
        and ((a.id = v_acc_b.id and a.is_primary) or (a.id = v_acc_a.id and not a.is_primary));
    v_log := v_log || E'\n' || case when v_n = 2 and v_acc.id = v_acc_b.id then 'PASS' else 'FAIL' end || ' 17 make primary swaps the two [' || v_n || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 17 make primary [' || sqlerrm || ']';
  end;

  -- 18 making the primary primary again changes nothing
  begin
    v_acc := public.make_staff_payout_account_primary(v_acc_b.id);
    select count(*) into v_n from public.staff_payout_accounts a where a.staff_id = v_sam and a.ended_at is null and a.is_primary;
    v_log := v_log || E'\n' || case when v_n = 1 and v_acc.is_primary then 'PASS' else 'FAIL' end || ' 18 make primary twice is a no-op';
  exception when others then
    v_log := v_log || E'\nFAIL 18 make primary twice [' || sqlerrm || ']';
  end;

  -- 19 change the backup: old row ended as changed, new row takes its place
  begin
    v_acc_a2 := public.update_staff_payout_account(v_acc_a.id, '058', 'Guaranty Trust Bank', '0123456780', 'Sam Nologin');
    select count(*) into v_n from public.staff_payout_accounts a
      where a.id = v_acc_a.id and a.ended_at is not null and a.end_reason = 'changed' and a.ended_by = 'test_bursar';
    v_log := v_log || E'\n' || case when v_n = 1 and v_acc_a2.id <> v_acc_a.id and not v_acc_a2.is_primary
                                         and v_acc_a2.replaces_id = v_acc_a.id and v_acc_a2.account_number = '0123456780'
                                    then 'PASS' else 'FAIL' end || ' 19 change keeps the old row and its role';
  exception when others then
    v_log := v_log || E'\nFAIL 19 change an account [' || sqlerrm || ']';
  end;

  -- 20 an ended account can't be changed again
  begin
    perform public.update_staff_payout_account(v_acc_a.id, '058', 'Guaranty Trust Bank', '0123456781', 'Sam Nologin');
    v_log := v_log || E'\nFAIL 20 changed an ended account';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = 'P0001' then 'PASS' else 'FAIL' end || ' 20 ended account refused [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- 21–24 admin, principal, VP and teacher can't touch accounts or read pay
  perform set_config('request.jwt.claims', '{"sub":"test_admin","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_ok := true;
  begin perform public.add_staff_payout_account(v_sam, '044', 'Access Bank', '2222222222', 'Sam'); v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  begin perform public.make_staff_payout_account_primary(v_acc_a2.id); v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  begin perform public.remove_staff_payout_account(v_acc_b.id);        v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  begin perform public.get_staff_pay(v_sam);                           v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  select count(*) into v_n from public.staff_salaries;
  select v_n + count(*) into v_n from public.staff_payout_accounts;
  v_log := v_log || E'\n' || case when v_ok and v_n = 0 then 'PASS' else 'FAIL' end || ' 21 admin has no pay access [' || v_n || ' rows]';
  execute 'reset role';

  perform set_config('request.jwt.claims', '{"sub":"test_principal","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_ok := true;
  begin perform public.update_staff_payout_account(v_acc_b.id, '044', 'Access Bank', '2222222222', 'Sam'); v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  begin perform public.get_staff_pay(v_sam); v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  select count(*) into v_n from public.staff_salaries;
  select v_n + count(*) into v_n from public.staff_payout_accounts;
  v_log := v_log || E'\n' || case when v_ok and v_n = 0 then 'PASS' else 'FAIL' end || ' 22 principal has no pay access [' || v_n || ' rows]';
  execute 'reset role';

  perform set_config('request.jwt.claims', '{"sub":"test_vp","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_ok := true;
  begin perform public.remove_staff_payout_account(v_acc_b.id); v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  begin perform public.get_staff_pay(v_sam); v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  select count(*) into v_n from public.staff_salaries;
  select v_n + count(*) into v_n from public.staff_payout_accounts;
  v_log := v_log || E'\n' || case when v_ok and v_n = 0 then 'PASS' else 'FAIL' end || ' 23 VP has no pay access [' || v_n || ' rows]';
  execute 'reset role';

  -- the owner gives the teacher an account, for the self-read checks
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_acc := public.add_staff_payout_account(v_tee, '044', 'Access Bank', '3333333333', 'Tee Teacher');
  execute 'reset role';

  perform set_config('request.jwt.claims', '{"sub":"test_teacher","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_ok := true;
  begin perform public.get_staff_pay(v_sam);                    v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  begin perform public.remove_staff_payout_account(v_acc.id);   v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  begin perform public.add_staff_payout_account(v_tee, '044', 'Access Bank', '4444444444', 'Tee'); v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  v_log := v_log || E'\n' || case when v_ok then 'PASS' else 'FAIL' end || ' 24 teacher cannot read others'' pay or change their own';

  -- 25 the teacher reads their own pay, and only their own rows
  begin
    v_pay := public.get_staff_pay(v_tee);
    select count(*) into v_n from public.staff_salaries;
    v_ok := v_n = 1;
    select count(*) into v_n from public.staff_payout_accounts;
    v_ok := v_ok and v_n = 1;
    v_log := v_log || E'\n' || case when v_ok and (v_pay -> 'salary' ->> 'monthly_gross')::numeric = 150000
                                         and jsonb_array_length(v_pay -> 'accounts') = 1
                                         and not (v_pay ->> 'can_edit')::boolean
                                    then 'PASS' else 'FAIL' end || ' 25 teacher reads only their own pay';
  exception when others then
    v_log := v_log || E'\nFAIL 25 teacher reads own pay [' || sqlerrm || ']';
  end;

  -- 26 tables are read-only to clients, even for the staff member
  begin
    insert into public.staff_salaries (organization_id, staff_id, monthly_gross, effective_from, created_by)
    values (v_org, v_tee, 999999, v_today, 'test_teacher');
    v_log := v_log || E'\nFAIL 26 teacher inserted a salary';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = '42501' then 'PASS' else 'FAIL' end || ' 26 no direct insert [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- 27 nor for the owner or bursar: no update or delete grant
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_ok := true;
  begin update public.staff_payout_accounts set account_number = '5555555555' where id = v_acc.id; v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  begin delete from public.staff_salaries where staff_id = v_sam; v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  v_log := v_log || E'\n' || case when v_ok then 'PASS' else 'FAIL' end || ' 27 owner cannot write the tables directly';
  execute 'reset role';

  -- 28 another school's owner sees none of it and can't change it
  perform set_config('request.jwt.claims', '{"sub":"test_owner2","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_ok := true;
  begin perform public.remove_staff_payout_account(v_acc_b.id); v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  begin perform public.get_staff_pay(v_sam);                    v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  select count(*) into v_n from public.staff_payout_accounts;
  v_log := v_log || E'\n' || case when v_ok and v_n = 0 then 'PASS' else 'FAIL' end || ' 28 other school has no access';
  execute 'reset role';

  -- 29 Hamrash platform admins can't see pay
  perform set_config('request.jwt.claims', '{"sub":"user_dummy_platform_admin","role":"authenticated"}', true);
  execute 'set local role authenticated';
  v_ok := true;
  begin perform public.get_staff_pay(v_sam); v_ok := false; exception when others then if sqlstate <> '42501' then v_ok := false; end if; end;
  select count(*) into v_n from public.staff_salaries;
  v_log := v_log || E'\n' || case when v_ok and v_n = 0 then 'PASS' else 'FAIL' end || ' 29 platform admin has no pay access';
  execute 'reset role';

  -- 30 removing the primary promotes the backup
  perform set_config('request.jwt.claims', '{"sub":"test_bursar","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    v_id := public.remove_staff_payout_account(v_acc_b.id);
    v_pay := public.get_staff_pay(v_sam);
    v_log := v_log || E'\n' || case when v_id = v_acc_a2.id
                                         and jsonb_array_length(v_pay -> 'accounts') = 1
                                         and (v_pay -> 'accounts' -> 0 ->> 'id')::uuid = v_acc_a2.id
                                         and (v_pay -> 'accounts' -> 0 ->> 'is_primary')::boolean
                                         and jsonb_array_length(v_pay -> 'past_accounts') = 2
                                    then 'PASS' else 'FAIL' end || ' 30 removing the primary promotes the backup, history kept';
  exception when others then
    v_log := v_log || E'\nFAIL 30 remove primary [' || sqlerrm || ']';
  end;

  -- 31 removing it again is refused
  begin
    perform public.remove_staff_payout_account(v_acc_b.id);
    v_log := v_log || E'\nFAIL 31 removed an ended account';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = 'P0001' then 'PASS' else 'FAIL' end || ' 31 already removed refused [' || sqlerrm || ']';
  end;

  -- 32 removing the last account leaves none and returns null
  begin
    v_id := public.remove_staff_payout_account(v_acc_a2.id);
    select count(*) into v_n from public.staff_payout_accounts a where a.staff_id = v_sam and a.ended_at is null;
    v_log := v_log || E'\n' || case when v_id is null and v_n = 0 then 'PASS' else 'FAIL' end || ' 32 removing the only account';
  exception when others then
    v_log := v_log || E'\nFAIL 32 remove only account [' || sqlerrm || ']';
  end;

  -- ════ The bursar's own pay: only the owner changes it ═══════

  -- 41 the bursar can't set their own salary or add their own account
  v_ok := true;
  begin perform public.set_staff_salary(v_bea, 900000, v_today);
        v_ok := false; exception when others then if sqlstate <> '42501' or sqlerrm <> 'The owner sets your own pay.' then v_ok := false; end if; end;
  begin perform public.add_staff_payout_account(v_bea, '044', 'Access Bank', '8888888888', 'Bea Bursar');
        v_ok := false; exception when others then if sqlstate <> '42501' or sqlerrm <> 'The owner sets your own pay.' then v_ok := false; end if; end;
  v_log := v_log || E'\n' || case when v_ok then 'PASS' else 'FAIL' end || ' 41 bursar cannot set their own salary or add their own account';
  execute 'reset role';

  -- 42 the owner sets the bursar's pay
  perform set_config('request.jwt.claims', '{"sub":"test_owner","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    perform public.set_staff_salary(v_bea, 180000, v_today - 1);
    v_bea_acc := (public.add_staff_payout_account(v_bea, '044', 'Access Bank', '8888888888', 'Bea Bursar')).id;
    perform public.add_staff_payout_account(v_bea, '058', 'Guaranty Trust Bank', '9999999999', 'Bea Bursar');
    v_log := v_log || E'\nPASS 42 owner sets the bursar''s pay';
  exception when others then
    v_log := v_log || E'\nFAIL 42 owner sets the bursar''s pay [' || sqlerrm || ']';
  end;

  -- 43 an owner on the staff list changes their own pay
  begin
    perform public.set_staff_salary(v_olu, 500000, v_today);
    v_pay := public.get_staff_pay(v_olu);
    v_log := v_log || E'\n' || case when (v_pay ->> 'can_edit')::boolean then 'PASS' else 'FAIL' end || ' 43 owner changes their own pay';
  exception when others then
    v_log := v_log || E'\nFAIL 43 owner changes their own pay [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- 44 the bursar reads their own pay, can_edit false, and can't change their accounts
  perform set_config('request.jwt.claims', '{"sub":"test_bursar","role":"authenticated"}', true);
  execute 'set local role authenticated';
  begin
    v_pay := public.get_staff_pay(v_bea);
    v_log := v_log || E'\n' || case when not (v_pay ->> 'can_edit')::boolean
                                         and (v_pay -> 'salary' ->> 'monthly_gross')::numeric = 180000
                                         and jsonb_array_length(v_pay -> 'accounts') = 2
                                    then 'PASS' else 'FAIL' end || ' 44 bursar reads own pay, can_edit false';
  exception when others then
    v_log := v_log || E'\nFAIL 44 bursar reads own pay [' || sqlerrm || ']';
  end;
  v_ok := true;
  select a.id into v_id from public.staff_payout_accounts a where a.staff_id = v_bea and a.ended_at is null and not a.is_primary;
  begin perform public.make_staff_payout_account_primary(v_id);
        v_ok := false; exception when others then if sqlstate <> '42501' or sqlerrm <> 'The owner sets your own pay.' then v_ok := false; end if; end;
  begin perform public.update_staff_payout_account(v_bea_acc, '044', 'Access Bank', '8888888880', 'Bea Bursar');
        v_ok := false; exception when others then if sqlstate <> '42501' or sqlerrm <> 'The owner sets your own pay.' then v_ok := false; end if; end;
  begin perform public.remove_staff_payout_account(v_bea_acc);
        v_ok := false; exception when others then if sqlstate <> '42501' or sqlerrm <> 'The owner sets your own pay.' then v_ok := false; end if; end;
  v_log := v_log || E'\n' || case when v_ok then 'PASS' else 'FAIL' end || ' 45 bursar cannot make primary, change or remove their own account';

  -- 46 but still changes someone else's, and sees can_edit there
  begin
    perform public.set_staff_salary(v_tee, 155000, v_today);
    v_pay := public.get_staff_pay(v_tee);
    v_log := v_log || E'\n' || case when (v_pay ->> 'can_edit')::boolean then 'PASS' else 'FAIL' end || ' 46 bursar still edits others'' pay';
  exception when others then
    v_log := v_log || E'\nFAIL 46 bursar edits others'' pay [' || sqlerrm || ']';
  end;

  -- ════ The bursar and staff records ══════════════════════════

  -- 33 the bursar lists every staff member, without logins
  begin
    v_pay := public.list_staff(v_org, p_statuses => array['active']::public.staff_status[]);
    v_log := v_log || E'\n' || case when (v_pay ->> 'total')::int = 7 then 'PASS' else 'FAIL' end
      || ' 33 bursar lists the staff [' || (v_pay ->> 'total') || ']';
  exception when others then
    v_log := v_log || E'\nFAIL 33 bursar lists staff [' || sqlerrm || ']';
  end;

  -- 34 the bursar reads a staff page's fields
  select count(*) into v_n from public.staff s
    where s.id = v_sam and s.staff_number is not null and s.first_name = 'Sam' and s.status = 'active';
  v_log := v_log || E'\n' || case when v_n = 1 then 'PASS' else 'FAIL' end || ' 34 bursar reads a staff record';

  -- 35 but only their own private details
  select count(*) into v_n from public.staff_private_details;
  v_log := v_log || E'\n' || case when v_n = 1 then 'PASS' else 'FAIL' end || ' 35 bursar reads only their own private details [' || v_n || ']';
  select count(*) into v_n from public.staff_private_details where staff_id = v_bea;
  v_log := v_log || E'\n' || case when v_n = 1 then 'PASS' else 'FAIL' end || ' 35b the own row is theirs';

  -- 36 and can't change staff records or their details
  update public.staff set first_name = 'Changed' where id = v_sam;
  get diagnostics v_n = row_count;
  v_log := v_log || E'\n' || case when v_n = 0 then 'PASS' else 'FAIL' end || ' 36 bursar cannot edit a staff record [' || v_n || ']';
  update public.staff_private_details set address = 'Somewhere' where staff_id = v_sam;
  get diagnostics v_n = row_count;
  v_log := v_log || E'\n' || case when v_n = 0 then 'PASS' else 'FAIL' end || ' 36b bursar cannot edit private details [' || v_n || ']';
  begin
    insert into public.staff (organization_id, first_name, last_name) values (v_org, 'Sneaky', 'Hire');
    v_log := v_log || E'\nFAIL 36c bursar added staff';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = '42501' then 'PASS' else 'FAIL' end || ' 36c bursar cannot add staff [' || sqlerrm || ']';
  end;
  execute 'reset role';

  -- 37 leaders still read everyone's private details
  perform set_config('request.jwt.claims', '{"sub":"test_admin","role":"authenticated"}', true);
  execute 'set local role authenticated';
  select count(*) into v_n from public.staff_private_details;
  v_log := v_log || E'\n' || case when v_n = 7 then 'PASS' else 'FAIL' end || ' 37 admin still reads all private details [' || v_n || ']';
  execute 'reset role';

  -- ════ Constraints (second layer, as the table owner) ════════

  -- 38 a second primary on file is refused
  begin
    insert into public.staff_payout_accounts (organization_id, staff_id, is_primary, bank_name, account_number, account_name, created_by)
    values (v_org, v_tee, true, 'Access Bank', '6666666666', 'Tee', 'sql');
    v_log := v_log || E'\nFAIL 38 second primary accepted';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = '23P01' then 'PASS' else 'FAIL' end || ' 38 second primary refused [' || sqlerrm || ']';
  end;

  -- 39 a backup with no primary is refused at commit (checked now here)
  begin
    set constraints public.staff_payout_accounts_need_primary immediate;
    insert into public.staff_payout_accounts (organization_id, staff_id, is_primary, bank_name, account_number, account_name, created_by)
    values (v_org, v_sam, false, 'Access Bank', '7777777777', 'Sam', 'sql');
    v_log := v_log || E'\nFAIL 39 lone backup accepted';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = 'P0001' then 'PASS' else 'FAIL' end || ' 39 lone backup refused [' || sqlerrm || ']';
  end;
  set constraints public.staff_payout_accounts_need_primary deferred;

  -- 40 anon can't call it
  execute 'set local role anon';
  begin
    perform public.get_staff_pay(v_sam);
    v_log := v_log || E'\nFAIL 40 anon called get_staff_pay';
  exception when others then
    v_log := v_log || E'\n' || case when sqlstate = '42501' then 'PASS' else 'FAIL' end || ' 40 anon has no execute [' || sqlerrm || ']';
  end;

  execute 'reset role';
  raise exception 'TEST REPORT (all changes rolled back):%', v_log;
end;
$test$;
