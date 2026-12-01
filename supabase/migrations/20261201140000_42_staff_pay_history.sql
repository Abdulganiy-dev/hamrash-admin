-- 42 · Staff pay: date ranges, status and names for the Pay history screen
--
-- The Pay history screen (Paper § 9 People, 9.53) lists every salary a staff
-- member has had as a range ("1 Jan 2026 – 31 Mar 2026"), tags each one
-- (Upcoming, Current, Past, Corrected) and says who set it; past accounts say
-- who added and who ended them. get_staff_pay (migration 40) returned the raw
-- rows and Clerk user ids only. Same signature, same access rules; the
-- function is replaced and every object gains fields. Nothing is removed.
--
-- Salary objects (`salary`, `next_salary` and every `salary_history` item):
--   * effective_to    date | null. The day before the next EFFECTIVE salary's
--                     effective_from. "Effective" = not superseded (below).
--                     null for the latest effective salary (open-ended) and
--                     for superseded rows. Computed on read, so a back-dated
--                     salary added later shortens the range before it.
--   * status          'upcoming'   effective_from after today (Africa/Lagos),
--                                  not superseded;
--                     'current'    the one in effect today: the effective row
--                                  with the latest effective_from on or
--                                  before today (same row as `salary`);
--                     'past'       an effective row before the current one;
--                     'superseded' another row with the SAME effective_from
--                                  was entered later (newest created_at, then
--                                  id, wins): a same-day correction, never
--                                  actually paid. The app shows "Corrected".
--   * created_by_name text | null. Who set it.
-- `salary` and `next_salary` are the same rows as before (the current one,
-- and the earliest upcoming one). `salary_history` keeps its order: latest
-- effective_from first, newest first within a date, so a superseded row sits
-- right after the row that replaced it.
--
-- Account objects: `accounts` and `past_accounts` items gain created_by_name;
-- `past_accounts` items also gain ended_by_name.
--
-- Names: created_by / ended_by hold Clerk user ids. The name is "First Last"
-- from the staff record of that person at the SAME school: a staff record
-- whose member_id is a membership row of the school with that clerk_user_id.
-- Any of their rows counts (add_member_role leaves staff.member_id on the
-- first row; their other roles are separate rows with the same clerk_user_id,
-- see migration 41). An active row is preferred, then the oldest record. No
-- staff record (a Hamrash admin, someone removed, 'sql' rows) → null; the app
-- shows "Someone". Nothing else about them is returned.
--
-- Why a helper: get_staff_pay is security invoker. Every member reads the
-- staff table (migration 05), but organization_members is readable only for
-- one's own rows and by leaders (owner, admin, principal, VP; migration 01).
-- The bursar and a staff member reading their own pay can't map someone
-- else's Clerk id to a staff record. private.pay_person_name is security
-- definer and narrow: it returns a name only when the caller may read that
-- staff member's pay (owner/bursar of the school, or the staff member
-- themselves) AND the Clerk id is a created_by / ended_by on that staff
-- member's own pay rows. So it reveals nothing the Pay card doesn't already
-- point at, and it can't be used to look up arbitrary ids.
--
-- No DROP. No table, policy or grant on tables changes.
-- Test: supabase/tests/29_staff_pay_history_test.sql
-- Design notes: docs/people-schema.md (Staff pay)

-- ─────────────────────────────────────────────────────────────
-- Who set it: a Clerk id on a staff member's pay rows → "First Last"
-- ─────────────────────────────────────────────────────────────
create function private.pay_person_name(p_staff_id uuid, p_clerk_user_id text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select btrim(n.first_name) || ' ' || btrim(n.last_name)
  from public.staff t
  join public.organization_members m
    on m.organization_id = t.organization_id
   and m.clerk_user_id = p_clerk_user_id
  join public.staff n
    on n.organization_id = t.organization_id
   and n.member_id = m.id
  where t.id = p_staff_id
    and p_clerk_user_id is not null
    -- the caller may read this staff member's pay
    and (private.can_manage_pay(t.organization_id)
         or t.id in (select private.my_staff_ids()))
    -- and the id is on this staff member's pay rows
    and (exists (select 1 from public.staff_salaries ss
                 where ss.staff_id = t.id and ss.created_by = p_clerk_user_id)
         or exists (select 1 from public.staff_payout_accounts a
                    where a.staff_id = t.id
                      and (a.created_by = p_clerk_user_id or a.ended_by = p_clerk_user_id)))
  order by (m.status = 'active') desc, n.created_at, n.id
  limit 1;
$$;

-- ─────────────────────────────────────────────────────────────
-- get_staff_pay: one staff member's pay, for the Pay card, Pay history and My pay
-- ─────────────────────────────────────────────────────────────
-- Returns one jsonb object:
--   {
--     "staff_id":       "…",
--     "can_edit":       true | false,   -- the caller is the owner, or the bursar
--                                      -- looking at someone else
--     "salary":         { id, monthly_gross, effective_from, effective_to, status,
--                         created_at, created_by, created_by_name } | null,
--                                      -- in effect today (Africa/Lagos), status 'current'
--     "next_salary":    { … } | null,  -- the earliest upcoming one, status 'upcoming'
--     "salary_history": [ { … }, … ],  -- every row, latest effective_from first,
--                                      -- newest first within a date
--     "accounts":       [ { id, is_primary, bank_code, bank_name, account_number,
--                           account_name, created_at, created_by, created_by_name,
--                           updated_at }, … ],
--                                      -- on file, primary first (0, 1 or 2)
--     "past_accounts":  [ { …, replaces_id, ended_at, ended_by, ended_by_name,
--                           end_reason }, … ]
--                                      -- removed or changed, newest first
--   }
-- Security invoker: RLS reads the rows. The explicit check makes anyone who
-- isn't the owner, the bursar or the staff member themselves get a readable
-- 42501 instead of an empty pay card.
create or replace function public.get_staff_pay(p_staff_id uuid)
returns jsonb
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
  v_today    date := (now() at time zone 'Africa/Lagos')::date;
  v_org      uuid;
  v_can_edit boolean;
  v_is_self  boolean;
  v_history  jsonb;
begin
  select s.organization_id into v_org
  from public.staff s
  where s.id = p_staff_id;

  v_is_self  := p_staff_id in (select private.my_staff_ids());
  v_can_edit := v_org is not null and private.can_manage_pay(v_org);
  if v_org is null or not (v_can_edit or v_is_self) then
    raise exception 'Staff member not found, or you can''t see their pay' using errcode = '42501';
  end if;
  -- the bursar reads their own pay but only the owner changes it
  if v_is_self and v_org not in (select private.my_org_ids(array['owner']::public.member_role[])) then
    v_can_edit := false;
  end if;

  -- every salary row with its range and status
  with ranked as (
    -- wins = the newest row for its effective_from (the others are superseded)
    select ss.*,
           row_number() over (partition by ss.effective_from
                              order by ss.created_at desc, ss.id desc) = 1 as wins
    from public.staff_salaries ss
    where ss.staff_id = p_staff_id
  ),
  effective as (
    select r.id,
           lead(r.effective_from) over (order by r.effective_from) - 1 as effective_to,
           r.effective_from = max(r.effective_from) filter (where r.effective_from <= v_today) over () as is_current
    from ranked r
    where r.wins
  )
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'id', r.id, 'monthly_gross', r.monthly_gross,
             'effective_from', r.effective_from, 'effective_to', e.effective_to,
             'status', case when not r.wins                 then 'superseded'
                            when r.effective_from > v_today then 'upcoming'
                            when e.is_current               then 'current'
                            else 'past' end,
             'created_at', r.created_at, 'created_by', r.created_by,
             'created_by_name', private.pay_person_name(p_staff_id, r.created_by))
           order by r.effective_from desc, r.created_at desc, r.id desc), '[]'::jsonb)
  into v_history
  from ranked r
  left join effective e on e.id = r.id;

  return jsonb_build_object(
    'staff_id', p_staff_id,
    'can_edit', v_can_edit,
    'salary', (
      select h from jsonb_array_elements(v_history) h
      where h ->> 'status' = 'current'
      limit 1
    ),
    'next_salary', (
      select h from jsonb_array_elements(v_history) h
      where h ->> 'status' = 'upcoming'
      order by (h ->> 'effective_from')::date
      limit 1
    ),
    'salary_history', v_history,
    'accounts', coalesce((
      select jsonb_agg(
               jsonb_build_object('id', a.id, 'is_primary', a.is_primary, 'bank_code', a.bank_code,
                                  'bank_name', a.bank_name, 'account_number', a.account_number,
                                  'account_name', a.account_name, 'created_at', a.created_at,
                                  'created_by', a.created_by,
                                  'created_by_name', private.pay_person_name(p_staff_id, a.created_by),
                                  'updated_at', a.updated_at)
               order by a.is_primary desc, a.created_at)
      from public.staff_payout_accounts a
      where a.staff_id = p_staff_id and a.ended_at is null
    ), '[]'::jsonb),
    'past_accounts', coalesce((
      select jsonb_agg(
               jsonb_build_object('id', a.id, 'is_primary', a.is_primary, 'bank_code', a.bank_code,
                                  'bank_name', a.bank_name, 'account_number', a.account_number,
                                  'account_name', a.account_name, 'created_at', a.created_at,
                                  'created_by', a.created_by,
                                  'created_by_name', private.pay_person_name(p_staff_id, a.created_by),
                                  'replaces_id', a.replaces_id,
                                  'ended_at', a.ended_at, 'ended_by', a.ended_by,
                                  'ended_by_name', private.pay_person_name(p_staff_id, a.ended_by),
                                  'end_reason', a.end_reason)
               order by a.ended_at desc, a.id)
      from public.staff_payout_accounts a
      where a.staff_id = p_staff_id and a.ended_at is not null
    ), '[]'::jsonb)
  );
end;
$$;

-- ─────────────────────────────────────────────────────────────
-- Privileges (this project's defaults grant EXECUTE to anon on new objects)
-- ─────────────────────────────────────────────────────────────
-- get_staff_pay runs as the caller, so the caller needs pay_person_name. It
-- checks the caller's access itself and returns null otherwise.
revoke execute on function private.pay_person_name(uuid, text) from public, anon;
grant  execute on function private.pay_person_name(uuid, text) to authenticated;
-- get_staff_pay keeps migration 40's grants (create or replace keeps them).

-- ─────────────────────────────────────────────────────────────
-- Using it from the app (PayService.getStaffPay; same call as migration 40)
-- ─────────────────────────────────────────────────────────────
--   final pay = Map<String, dynamic>.from(await _supabase.rpc('get_staff_pay',
--       params: {'p_staff_id': staffId}) as Map);
--   // each salary: effective_to ('yyyy-mm-dd' | null), status
--   //   ('upcoming' | 'current' | 'past' | 'superseded'), created_by_name (String? → "Someone")
--   // each account: created_by_name; each past account: ended_by_name too

-- Down (manual): put migration 40's version back, then drop the helper.
--   create or replace function public.get_staff_pay(p_staff_id uuid)
--   returns jsonb
--   language plpgsql
--   stable
--   security invoker
--   set search_path = ''
--   as $$
--   declare
--     v_today    date := (now() at time zone 'Africa/Lagos')::date;
--     v_org      uuid;
--     v_can_edit boolean;
--     v_is_self  boolean;
--   begin
--     select s.organization_id into v_org
--     from public.staff s
--     where s.id = p_staff_id;
--
--     v_is_self  := p_staff_id in (select private.my_staff_ids());
--     v_can_edit := v_org is not null and private.can_manage_pay(v_org);
--     if v_org is null or not (v_can_edit or v_is_self) then
--       raise exception 'Staff member not found, or you can''t see their pay' using errcode = '42501';
--     end if;
--     if v_is_self and v_org not in (select private.my_org_ids(array['owner']::public.member_role[])) then
--       v_can_edit := false;
--     end if;
--
--     return jsonb_build_object(
--       'staff_id', p_staff_id,
--       'can_edit', v_can_edit,
--       'salary', (
--         select jsonb_build_object('id', ss.id, 'monthly_gross', ss.monthly_gross, 'effective_from', ss.effective_from,
--                                   'created_at', ss.created_at, 'created_by', ss.created_by)
--         from public.staff_salaries ss
--         where ss.staff_id = p_staff_id and ss.effective_from <= v_today
--         order by ss.effective_from desc, ss.created_at desc, ss.id desc
--         limit 1
--       ),
--       'next_salary', (
--         select jsonb_build_object('id', ss.id, 'monthly_gross', ss.monthly_gross, 'effective_from', ss.effective_from,
--                                   'created_at', ss.created_at, 'created_by', ss.created_by)
--         from public.staff_salaries ss
--         where ss.staff_id = p_staff_id and ss.effective_from > v_today
--         order by ss.effective_from, ss.created_at desc, ss.id desc
--         limit 1
--       ),
--       'salary_history', coalesce((
--         select jsonb_agg(
--                  jsonb_build_object('id', ss.id, 'monthly_gross', ss.monthly_gross, 'effective_from', ss.effective_from,
--                                     'created_at', ss.created_at, 'created_by', ss.created_by)
--                  order by ss.effective_from desc, ss.created_at desc, ss.id desc)
--         from public.staff_salaries ss
--         where ss.staff_id = p_staff_id
--       ), '[]'::jsonb),
--       'accounts', coalesce((
--         select jsonb_agg(
--                  jsonb_build_object('id', a.id, 'is_primary', a.is_primary, 'bank_code', a.bank_code,
--                                     'bank_name', a.bank_name, 'account_number', a.account_number,
--                                     'account_name', a.account_name, 'created_at', a.created_at,
--                                     'created_by', a.created_by, 'updated_at', a.updated_at)
--                  order by a.is_primary desc, a.created_at)
--         from public.staff_payout_accounts a
--         where a.staff_id = p_staff_id and a.ended_at is null
--       ), '[]'::jsonb),
--       'past_accounts', coalesce((
--         select jsonb_agg(
--                  jsonb_build_object('id', a.id, 'is_primary', a.is_primary, 'bank_code', a.bank_code,
--                                     'bank_name', a.bank_name, 'account_number', a.account_number,
--                                     'account_name', a.account_name, 'created_at', a.created_at,
--                                     'created_by', a.created_by, 'replaces_id', a.replaces_id,
--                                     'ended_at', a.ended_at, 'ended_by', a.ended_by, 'end_reason', a.end_reason)
--                  order by a.ended_at desc, a.id)
--         from public.staff_payout_accounts a
--         where a.staff_id = p_staff_id and a.ended_at is not null
--       ), '[]'::jsonb)
--     );
--   end;
--   $$;
--   drop function private.pay_person_name(uuid, text);
