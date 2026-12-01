-- 40 · Staff pay: salary history and payout accounts
--
-- The staff page gets a Pay card (Paper § 9 People, "Flow 09 · Pay",
-- 9.45–9.52): one monthly gross salary in NGN with the date it starts, and up
-- to two bank accounts to pay it into, one primary and one backup. The bursar
-- reaches it through a read-only staff list and a pay-only staff page (9.51);
-- the staff member sees their own pay, read-only, in Hamrash Staff (9.52).
--
-- staff_salaries: one row per salary a staff member has had. Setting a salary
-- always INSERTS (set_staff_salary); rows are never updated or deleted, so the
-- table is the pay history. The salary in effect is the row with the latest
-- effective_from on or before today (Africa/Lagos), the newest row winning a
-- tie, so a typo fixed on the same day is a new row that wins. A row dated
-- after today is the upcoming salary.
--
-- staff_payout_accounts: the bank accounts. A row is "on file" while
-- ended_at is null. At most one primary and one backup on file per staff
-- member (two deferrable exclusion constraints), so never more than two, and a
-- backup always has a primary (deferred constraint trigger). The backup is
-- only kept on file; salary always goes to the primary. Nothing is deleted:
--   * remove   → the row is ended (end_reason 'removed');
--   * change   → the row is ended (end_reason 'changed') and a new row with
--                the new details takes its place (replaces_id = the old row);
--   * make primary swaps the two rows' is_primary in one transaction.
-- Removing the PRIMARY while a backup is on file PROMOTES the backup to
-- primary in the same transaction (not refused), so a staff member with any
-- account always has a primary to be paid into.
-- The bank is stored as typed by the picker: bank_code (the CBN/NIP code from
-- ng-bank-logos dist/banks_NGN.json, null for the rare bank with no code) and
-- bank_name. Not a foreign key: the bank list lives in the app. The account
-- number is a 10-digit NUBAN; the account name is typed by hand (no lookup).
--
-- Who (fixed roles, ADMIN_FEATURES.md "Payroll"):
--   * owner and bursar of the school: read and change everyone's pay, except
--     that the bursar can't change their OWN pay (only the owner does; an
--     owner on the staff list may change their own). The bursar still reads
--     it, like any staff member;
--   * the staff member: reads their own salary and accounts, never changes them;
--   * admin, principal, VP, teachers, parents, students, Hamrash: no access.
-- Reads are RLS (select only). Every write goes through the security-definer
-- RPCs below, which check the role first; authenticated has no insert,
-- update or delete grant on either table.
--
-- The bursar and staff records: every member of the school already reads the
-- staff profile (migration 05), so the bursar's staff list (list_staff) and
-- staff page need nothing new, and only leaders can change staff records
-- (migration 03). What changes here: the bursar NO LONGER reads other staff
-- members' staff_private_details (date of birth, address, state of origin,
-- employment date, residence). They keep reading their own row, like any
-- staff member.
--
-- Readable refusals (P0001 and 22023 reach the app as written, runRefusable):
--   * not owner/bursar, or a staff member or account in another school  → 42501
--   * the bursar changing their own pay ("The owner sets your own pay.") → 42501
--   * bad salary, date, bank, account number or name                     → 22023
--   * a third account, a duplicate account, an account already ended,
--     the same salary from the same date twice                           → P0001
--
-- Deleting a staff record (owner and admin) still cascades: their pay rows go
-- with them, like their private details. Staff who leave are marked exited,
-- not deleted, so their pay history stays.
--
-- No DROP. Changes one policy (staff_private_details read).
-- Test: supabase/tests/27_staff_pay_test.sql (and 02_people_access_test 11b2)
-- Design notes: docs/people-schema.md (Staff pay)

-- ─────────────────────────────────────────────────────────────
-- Who handles pay
-- ─────────────────────────────────────────────────────────────

-- The caller is an active owner or bursar of the school (roles add up, so a
-- principal who is also the bursar counts).
create function private.can_manage_pay(p_organization_id uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select p_organization_id in (
    select private.my_org_ids(array['owner', 'bursar']::public.member_role[])
  );
$$;

-- ─────────────────────────────────────────────────────────────
-- staff_salaries: the salary history
-- ─────────────────────────────────────────────────────────────
create table public.staff_salaries (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  staff_id        uuid not null,
  monthly_gross   numeric(14, 2) not null,   -- NGN, naira with kobo
  effective_from  date not null,
  created_at      timestamptz not null default clock_timestamp(),  -- not now(): orders two rows set in one transaction
  created_by      text not null,             -- Clerk user id of the owner or bursar
  constraint staff_salaries_staff_fkey foreign key (organization_id, staff_id)
    references public.staff (organization_id, id) on delete cascade,
  constraint staff_salaries_amount_positive check (monthly_gross > 0)
);

alter table public.staff_salaries enable row level security;

-- the FK, and "latest effective row for this person"
create index staff_salaries_org_staff_idx
  on public.staff_salaries (organization_id, staff_id, effective_from desc, created_at desc);

comment on table public.staff_salaries is
  'Monthly gross salary history (NGN). Insert-only through set_staff_salary; the row in effect is the latest effective_from on or before today.';

-- ─────────────────────────────────────────────────────────────
-- staff_payout_accounts: up to two accounts on file
-- ─────────────────────────────────────────────────────────────
create table public.staff_payout_accounts (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  staff_id        uuid not null,
  is_primary      boolean not null,
  bank_code       text,                      -- CBN/NIP code from the app's bank list
  bank_name       text not null,
  account_number  text not null,             -- 10-digit NUBAN
  account_name    text not null,             -- typed by hand
  replaces_id     uuid references public.staff_payout_accounts (id) on delete set null,
  created_at      timestamptz not null default now(),
  created_by      text not null,
  updated_at      timestamptz not null default now(),
  ended_at        timestamptz,               -- null = on file
  ended_by        text,
  end_reason      text,
  constraint staff_payout_accounts_staff_fkey foreign key (organization_id, staff_id)
    references public.staff (organization_id, id) on delete cascade,
  constraint staff_payout_accounts_account_number_nuban check (account_number ~ '^[0-9]{10}$'),
  constraint staff_payout_accounts_bank_code_format check (bank_code is null or bank_code ~ '^[A-Za-z0-9]{3,12}$'),
  constraint staff_payout_accounts_bank_name_not_blank check (length(btrim(bank_name)) between 1 and 100),
  constraint staff_payout_accounts_account_name_not_blank check (length(btrim(account_name)) between 1 and 100),
  constraint staff_payout_accounts_end_reason check (
    (ended_at is null and ended_by is null and end_reason is null)
    or (ended_at is not null and end_reason in ('removed', 'changed'))
  ),
  -- one primary and one backup on file per staff member. Exclusion rather
  -- than partial unique indexes so they can be deferred while make primary
  -- swaps the two rows.
  constraint staff_payout_accounts_one_primary
    exclude using btree (staff_id with =) where (ended_at is null and is_primary)
    deferrable initially immediate,
  constraint staff_payout_accounts_one_backup
    exclude using btree (staff_id with =) where (ended_at is null and not is_primary)
    deferrable initially immediate
);

alter table public.staff_payout_accounts enable row level security;

create index staff_payout_accounts_org_staff_idx on public.staff_payout_accounts (organization_id, staff_id);
create index staff_payout_accounts_replaces_idx  on public.staff_payout_accounts (replaces_id);

create trigger staff_payout_accounts_set_updated_at
  before update on public.staff_payout_accounts
  for each row execute function private.set_updated_at();

comment on table public.staff_payout_accounts is
  'Bank accounts a staff member is paid into: at most one primary and one backup on file (ended_at null). Ended rows are kept as history. Written only through the payout account RPCs.';

-- Deferred check: a staff member with a backup on file also has a primary.
-- Runs at commit, so remove (which ends the primary, then promotes the backup)
-- passes. The RPCs never leave a lone backup; this is the second layer.
create function private.check_payout_has_primary()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if exists (
    select 1 from public.staff_payout_accounts a
    where a.staff_id = new.staff_id and a.ended_at is null and not a.is_primary
  ) and not exists (
    select 1 from public.staff_payout_accounts a
    where a.staff_id = new.staff_id and a.ended_at is null and a.is_primary
  ) then
    raise exception 'A backup account needs a primary account' using errcode = 'P0001';
  end if;
  return null;
end;
$$;

create constraint trigger staff_payout_accounts_need_primary
  after insert or update on public.staff_payout_accounts
  deferrable initially deferred
  for each row execute function private.check_payout_has_primary();

-- ─────────────────────────────────────────────────────────────
-- Policies: read only. Owner and bursar read the school's; the staff member
-- reads their own. No platform admin access and no write policies.
-- ─────────────────────────────────────────────────────────────
create policy "staff_salaries: owner, bursar and the staff member can read"
  on public.staff_salaries for select to authenticated
  using (
    organization_id in (select private.my_org_ids(array['owner', 'bursar']::public.member_role[]))
    or staff_id in (select private.my_staff_ids())
  );

create policy "staff_payout_accounts: owner, bursar and the staff member can read"
  on public.staff_payout_accounts for select to authenticated
  using (
    organization_id in (select private.my_org_ids(array['owner', 'bursar']::public.member_role[]))
    or staff_id in (select private.my_staff_ids())
  );

-- ─────────────────────────────────────────────────────────────
-- The bursar no longer reads other people's staff private details
-- (migration 05 let them). Leaders, the staff member and Hamrash still do.
-- ─────────────────────────────────────────────────────────────
alter policy "staff_private_details: leaders, bursars, self and platform admins can read"
  on public.staff_private_details
  rename to "staff_private_details: leaders, self and platform admins can read";
alter policy "staff_private_details: leaders, self and platform admins can read"
  on public.staff_private_details
  using (
    organization_id in (select private.my_org_ids(array['owner', 'admin', 'principal', 'vice_principal']::public.member_role[]))
    or staff_id in (select private.my_staff_ids())
    or (select private.is_platform_admin())
  );

-- ─────────────────────────────────────────────────────────────
-- Shared checks for the write RPCs
-- ─────────────────────────────────────────────────────────────

-- The staff member whose pay is being changed, locked so two changes to the
-- same person's pay run one after the other. Refuses (42501) when the caller
-- isn't the owner or bursar of their school, or the record doesn't exist, and
-- when a bursar (who isn't also the owner) tries to change their own pay.
create function private.lock_staff_for_pay(p_staff_id uuid)
returns public.staff
language plpgsql
set search_path = ''
as $$
declare
  v_staff public.staff;
begin
  select s.* into v_staff
  from public.staff s
  where s.id = p_staff_id
  for no key update;
  if not found or not private.can_manage_pay(v_staff.organization_id) then
    raise exception 'Staff member not found, or you can''t change their pay' using errcode = '42501';
  end if;
  if v_staff.id in (select private.my_staff_ids())
     and v_staff.organization_id not in (select private.my_org_ids(array['owner']::public.member_role[])) then
    raise exception 'The owner sets your own pay.' using errcode = '42501';
  end if;
  return v_staff;
end;
$$;

-- Cleans and checks a payout account's fields: trims the bank name and code,
-- drops spaces and dashes from the account number, collapses spaces in the
-- account name. Raises 22023 with a readable message for anything missing.
create function private.clean_payout_account(
  p_bank_code      text,
  p_bank_name      text,
  p_account_number text,
  p_account_name   text,
  out bank_code      text,
  out bank_name      text,
  out account_number text,
  out account_name   text
)
language plpgsql
immutable
set search_path = ''
as $$
begin
  bank_code      := nullif(btrim(p_bank_code), '');
  bank_name      := nullif(btrim(p_bank_name), '');
  account_number := regexp_replace(coalesce(p_account_number, ''), '[\s-]', '', 'g');
  account_name   := nullif(regexp_replace(btrim(coalesce(p_account_name, '')), '\s+', ' ', 'g'), '');

  if bank_name is null then
    raise exception 'Choose the bank' using errcode = '22023';
  end if;
  if length(bank_name) > 100 then
    raise exception 'The bank name is too long' using errcode = '22023';
  end if;
  if bank_code is not null and bank_code !~ '^[A-Za-z0-9]{3,12}$' then
    raise exception 'That bank code isn''t valid. Choose the bank from the list again' using errcode = '22023';
  end if;
  if account_number !~ '^[0-9]{10}$' then
    raise exception 'Enter the 10-digit account number' using errcode = '22023';
  end if;
  if account_name is null then
    raise exception 'Enter the account name as it is on the account' using errcode = '22023';
  end if;
  if length(account_name) > 100 then
    raise exception 'The account name is too long' using errcode = '22023';
  end if;
end;
$$;

-- An account on file, with its staff member locked and the caller checked.
-- 42501 when it doesn't exist or isn't the caller's to change; P0001 when it
-- was already removed or changed.
create function private.lock_payout_account(p_account_id uuid)
returns public.staff_payout_accounts
language plpgsql
set search_path = ''
as $$
declare
  v_staff_id uuid;
  v_account  public.staff_payout_accounts;
begin
  select a.staff_id into v_staff_id
  from public.staff_payout_accounts a
  where a.id = p_account_id;
  if not found then
    raise exception 'Account not found, or you can''t change their pay' using errcode = '42501';
  end if;

  begin
    perform private.lock_staff_for_pay(v_staff_id);
  exception when insufficient_privilege then
    if sqlerrm = 'The owner sets your own pay.' then
      raise;
    end if;
    raise exception 'Account not found, or you can''t change their pay' using errcode = '42501';
  end;

  select a.* into v_account
  from public.staff_payout_accounts a
  where a.id = p_account_id
  for update;
  if v_account.ended_at is not null then
    raise exception 'This account was already removed or changed. Refresh and try again' using errcode = 'P0001';
  end if;
  return v_account;
end;
$$;

-- ─────────────────────────────────────────────────────────────
-- set_staff_salary
-- ─────────────────────────────────────────────────────────────
-- Adds a salary to the history; never changes an old one. Returns the new row.
create function public.set_staff_salary(
  p_staff_id       uuid,
  p_monthly_gross  numeric,
  p_effective_from date
)
returns public.staff_salaries
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_sub    text := (select auth.jwt() ->> 'sub');
  v_today  date := (now() at time zone 'Africa/Lagos')::date;
  v_staff  public.staff;
  v_salary public.staff_salaries;
begin
  if v_sub is null or v_sub = '' then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;

  if p_monthly_gross is null or p_monthly_gross <= 0 then
    raise exception 'Enter a monthly salary above ₦0' using errcode = '22023';
  end if;
  if p_monthly_gross <> round(p_monthly_gross, 2) then
    raise exception 'The salary can have at most two decimal places (kobo)' using errcode = '22023';
  end if;
  if p_monthly_gross >= 1000000000 then
    raise exception 'That salary is too large. Check the amount' using errcode = '22023';
  end if;
  if p_effective_from is null then
    raise exception 'Choose the date the salary starts' using errcode = '22023';
  end if;
  if p_effective_from > v_today + 366 then
    raise exception 'Choose a start date within the next year' using errcode = '22023';
  end if;

  v_staff := private.lock_staff_for_pay(p_staff_id);

  if exists (
    select 1 from public.staff_salaries ss
    where ss.staff_id = p_staff_id
      and ss.effective_from = p_effective_from
      and ss.monthly_gross = p_monthly_gross
      and ss.created_at = (
        select max(x.created_at) from public.staff_salaries x
        where x.staff_id = p_staff_id and x.effective_from = p_effective_from
      )
  ) then
    raise exception 'That is already their salary from that date' using errcode = 'P0001';
  end if;

  insert into public.staff_salaries (organization_id, staff_id, monthly_gross, effective_from, created_by)
  values (v_staff.organization_id, p_staff_id, p_monthly_gross, p_effective_from, v_sub)
  returning * into v_salary;

  return v_salary;
end;
$$;

-- ─────────────────────────────────────────────────────────────
-- add_staff_payout_account
-- ─────────────────────────────────────────────────────────────
-- The first account on file becomes the primary, the second the backup.
-- Returns the new row.
create function public.add_staff_payout_account(
  p_staff_id       uuid,
  p_bank_code      text,
  p_bank_name      text,
  p_account_number text,
  p_account_name   text
)
returns public.staff_payout_accounts
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_sub     text := (select auth.jwt() ->> 'sub');
  v_staff   public.staff;
  v_clean   record;
  v_on_file int;
  v_account public.staff_payout_accounts;
begin
  if v_sub is null or v_sub = '' then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;

  select * into v_clean from private.clean_payout_account(p_bank_code, p_bank_name, p_account_number, p_account_name);
  v_staff := private.lock_staff_for_pay(p_staff_id);

  select count(*) into v_on_file
  from public.staff_payout_accounts a
  where a.staff_id = p_staff_id and a.ended_at is null;
  if v_on_file >= 2 then
    raise exception 'They already have a primary and a backup account. Change or remove one first'
      using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.staff_payout_accounts a
    where a.staff_id = p_staff_id and a.ended_at is null
      and a.account_number = v_clean.account_number
      and a.bank_name = v_clean.bank_name
  ) then
    raise exception 'That account is already on file for them' using errcode = 'P0001';
  end if;

  insert into public.staff_payout_accounts
    (organization_id, staff_id, is_primary, bank_code, bank_name, account_number, account_name, created_by)
  values
    (v_staff.organization_id, p_staff_id, v_on_file = 0,
     v_clean.bank_code, v_clean.bank_name, v_clean.account_number, v_clean.account_name, v_sub)
  returning * into v_account;

  return v_account;
end;
$$;

-- ─────────────────────────────────────────────────────────────
-- update_staff_payout_account ("Change")
-- ─────────────────────────────────────────────────────────────
-- Ends the account (end_reason 'changed') and puts a new row with the new
-- details in its place, same primary/backup role, replaces_id = the old row.
-- Returns the new row, or the same row when nothing changed.
create function public.update_staff_payout_account(
  p_account_id     uuid,
  p_bank_code      text,
  p_bank_name      text,
  p_account_number text,
  p_account_name   text
)
returns public.staff_payout_accounts
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_sub     text := (select auth.jwt() ->> 'sub');
  v_clean   record;
  v_old     public.staff_payout_accounts;
  v_account public.staff_payout_accounts;
begin
  if v_sub is null or v_sub = '' then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;

  select * into v_clean from private.clean_payout_account(p_bank_code, p_bank_name, p_account_number, p_account_name);
  v_old := private.lock_payout_account(p_account_id);

  if v_old.bank_code is not distinct from v_clean.bank_code
     and v_old.bank_name = v_clean.bank_name
     and v_old.account_number = v_clean.account_number
     and v_old.account_name = v_clean.account_name then
    return v_old;
  end if;

  if exists (
    select 1 from public.staff_payout_accounts a
    where a.staff_id = v_old.staff_id and a.ended_at is null and a.id <> v_old.id
      and a.account_number = v_clean.account_number
      and a.bank_name = v_clean.bank_name
  ) then
    raise exception 'That account is already on file for them' using errcode = 'P0001';
  end if;

  update public.staff_payout_accounts a
  set ended_at = now(), ended_by = v_sub, end_reason = 'changed'
  where a.id = v_old.id;

  insert into public.staff_payout_accounts
    (organization_id, staff_id, is_primary, bank_code, bank_name, account_number, account_name, replaces_id, created_by)
  values
    (v_old.organization_id, v_old.staff_id, v_old.is_primary,
     v_clean.bank_code, v_clean.bank_name, v_clean.account_number, v_clean.account_name, v_old.id, v_sub)
  returning * into v_account;

  return v_account;
end;
$$;

-- ─────────────────────────────────────────────────────────────
-- make_staff_payout_account_primary
-- ─────────────────────────────────────────────────────────────
-- Makes the backup the primary and the primary the backup, in one
-- transaction. Already primary: nothing changes. Returns the primary row.
create function public.make_staff_payout_account_primary(p_account_id uuid)
returns public.staff_payout_accounts
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_sub     text := (select auth.jwt() ->> 'sub');
  v_account public.staff_payout_accounts;
begin
  if v_sub is null or v_sub = '' then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;

  v_account := private.lock_payout_account(p_account_id);
  if v_account.is_primary then
    return v_account;
  end if;

  set constraints public.staff_payout_accounts_one_primary, public.staff_payout_accounts_one_backup deferred;

  update public.staff_payout_accounts a
  set is_primary = false
  where a.staff_id = v_account.staff_id and a.ended_at is null and a.is_primary;

  update public.staff_payout_accounts a
  set is_primary = true
  where a.id = v_account.id
  returning * into v_account;

  set constraints public.staff_payout_accounts_one_primary, public.staff_payout_accounts_one_backup immediate;

  return v_account;
end;
$$;

-- ─────────────────────────────────────────────────────────────
-- remove_staff_payout_account
-- ─────────────────────────────────────────────────────────────
-- Ends the account (end_reason 'removed'); the row stays as history. Removing
-- the primary while a backup is on file makes the backup the primary.
-- Returns the id of the account that became primary, or null.
create function public.remove_staff_payout_account(p_account_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_sub      text := (select auth.jwt() ->> 'sub');
  v_account  public.staff_payout_accounts;
  v_promoted uuid;
begin
  if v_sub is null or v_sub = '' then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;

  v_account := private.lock_payout_account(p_account_id);

  update public.staff_payout_accounts a
  set ended_at = now(), ended_by = v_sub, end_reason = 'removed'
  where a.id = v_account.id;

  if v_account.is_primary then
    update public.staff_payout_accounts a
    set is_primary = true
    where a.staff_id = v_account.staff_id and a.ended_at is null and not a.is_primary
    returning a.id into v_promoted;
  end if;

  return v_promoted;
end;
$$;

-- ─────────────────────────────────────────────────────────────
-- get_staff_pay: one staff member's pay, for the Pay card and My pay
-- ─────────────────────────────────────────────────────────────
-- Returns one jsonb object:
--   {
--     "staff_id":       "…",
--     "can_edit":       true | false,   -- the caller is the owner, or the bursar
--                                      -- looking at someone else
--     "salary":         { id, monthly_gross, effective_from, created_at, created_by } | null,
--                                      -- in effect today (Africa/Lagos)
--     "next_salary":    { … } | null,  -- the earliest one dated after today
--     "salary_history": [ { … }, … ],  -- every row, latest effective_from first
--     "accounts":       [ { id, is_primary, bank_code, bank_name, account_number,
--                           account_name, created_at, created_by, updated_at }, … ],
--                                      -- on file, primary first (0, 1 or 2)
--     "past_accounts":  [ { …, replaces_id, ended_at, ended_by, end_reason }, … ]
--                                      -- removed or changed, newest first
--   }
-- Security invoker: RLS reads the rows. The explicit check makes anyone who
-- isn't the owner, the bursar or the staff member themselves get a readable
-- 42501 instead of an empty pay card.
create function public.get_staff_pay(p_staff_id uuid)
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

  return jsonb_build_object(
    'staff_id', p_staff_id,
    'can_edit', v_can_edit,
    'salary', (
      select jsonb_build_object('id', ss.id, 'monthly_gross', ss.monthly_gross, 'effective_from', ss.effective_from,
                                'created_at', ss.created_at, 'created_by', ss.created_by)
      from public.staff_salaries ss
      where ss.staff_id = p_staff_id and ss.effective_from <= v_today
      order by ss.effective_from desc, ss.created_at desc, ss.id desc
      limit 1
    ),
    'next_salary', (
      select jsonb_build_object('id', ss.id, 'monthly_gross', ss.monthly_gross, 'effective_from', ss.effective_from,
                                'created_at', ss.created_at, 'created_by', ss.created_by)
      from public.staff_salaries ss
      where ss.staff_id = p_staff_id and ss.effective_from > v_today
      order by ss.effective_from, ss.created_at desc, ss.id desc
      limit 1
    ),
    'salary_history', coalesce((
      select jsonb_agg(
               jsonb_build_object('id', ss.id, 'monthly_gross', ss.monthly_gross, 'effective_from', ss.effective_from,
                                  'created_at', ss.created_at, 'created_by', ss.created_by)
               order by ss.effective_from desc, ss.created_at desc, ss.id desc)
      from public.staff_salaries ss
      where ss.staff_id = p_staff_id
    ), '[]'::jsonb),
    'accounts', coalesce((
      select jsonb_agg(
               jsonb_build_object('id', a.id, 'is_primary', a.is_primary, 'bank_code', a.bank_code,
                                  'bank_name', a.bank_name, 'account_number', a.account_number,
                                  'account_name', a.account_name, 'created_at', a.created_at,
                                  'created_by', a.created_by, 'updated_at', a.updated_at)
               order by a.is_primary desc, a.created_at)
      from public.staff_payout_accounts a
      where a.staff_id = p_staff_id and a.ended_at is null
    ), '[]'::jsonb),
    'past_accounts', coalesce((
      select jsonb_agg(
               jsonb_build_object('id', a.id, 'is_primary', a.is_primary, 'bank_code', a.bank_code,
                                  'bank_name', a.bank_name, 'account_number', a.account_number,
                                  'account_name', a.account_name, 'created_at', a.created_at,
                                  'created_by', a.created_by, 'replaces_id', a.replaces_id,
                                  'ended_at', a.ended_at, 'ended_by', a.ended_by, 'end_reason', a.end_reason)
               order by a.ended_at desc, a.id)
      from public.staff_payout_accounts a
      where a.staff_id = p_staff_id and a.ended_at is not null
    ), '[]'::jsonb)
  );
end;
$$;

-- ─────────────────────────────────────────────────────────────
-- Privileges (this project's defaults grant ALL / EXECUTE to anon on new objects)
-- ─────────────────────────────────────────────────────────────
revoke all on public.staff_salaries        from anon, authenticated;
revoke all on public.staff_payout_accounts from anon, authenticated;
grant select on public.staff_salaries        to authenticated;
grant select on public.staff_payout_accounts to authenticated;

-- get_staff_pay runs as the caller, so the caller needs can_manage_pay.
revoke execute on function private.can_manage_pay(uuid) from public, anon;
grant  execute on function private.can_manage_pay(uuid) to authenticated;

revoke execute on function private.check_payout_has_primary()                 from public, anon, authenticated;
revoke execute on function private.lock_staff_for_pay(uuid)                   from public, anon, authenticated;
revoke execute on function private.lock_payout_account(uuid)                  from public, anon, authenticated;
revoke execute on function private.clean_payout_account(text, text, text, text) from public, anon, authenticated;

revoke execute on function public.set_staff_salary(uuid, numeric, date)                          from public, anon;
revoke execute on function public.add_staff_payout_account(uuid, text, text, text, text)         from public, anon;
revoke execute on function public.update_staff_payout_account(uuid, text, text, text, text)      from public, anon;
revoke execute on function public.make_staff_payout_account_primary(uuid)                        from public, anon;
revoke execute on function public.remove_staff_payout_account(uuid)                              from public, anon;
revoke execute on function public.get_staff_pay(uuid)                                            from public, anon;
grant  execute on function public.set_staff_salary(uuid, numeric, date)                          to authenticated;
grant  execute on function public.add_staff_payout_account(uuid, text, text, text, text)         to authenticated;
grant  execute on function public.update_staff_payout_account(uuid, text, text, text, text)      to authenticated;
grant  execute on function public.make_staff_payout_account_primary(uuid)                        to authenticated;
grant  execute on function public.remove_staff_payout_account(uuid)                              to authenticated;
grant  execute on function public.get_staff_pay(uuid)                                            to authenticated;

-- ─────────────────────────────────────────────────────────────
-- Using it from the app (a PayService; nothing calls these yet)
-- ─────────────────────────────────────────────────────────────
--   final pay = Map<String, dynamic>.from(await _supabase.rpc('get_staff_pay',
--       params: {'p_staff_id': staffId}) as Map);
--   // pay['salary'] / pay['next_salary'] / pay['salary_history'] / pay['accounts'] (primary first) / pay['past_accounts']
--   // monthly_gross is a JSON number (naira, up to 2 decimals); effective_from is 'yyyy-mm-dd'
--
--   await _supabase.rpc('set_staff_salary', params: {
--     'p_staff_id': staffId, 'p_monthly_gross': 250000, 'p_effective_from': '2026-12-01',
--   });
--   await _supabase.rpc('add_staff_payout_account', params: {
--     'p_staff_id': staffId, 'p_bank_code': bank.code, 'p_bank_name': bank.name,
--     'p_account_number': '0123456789', 'p_account_name': 'Ada Okafor',
--   });
--   await _supabase.rpc('update_staff_payout_account', params: {
--     'p_account_id': accountId, 'p_bank_code': …, 'p_bank_name': …, 'p_account_number': …, 'p_account_name': …,
--   });                                            // returns the NEW row (new id)
--   await _supabase.rpc('make_staff_payout_account_primary', params: {'p_account_id': accountId});
--   final promotedId = await _supabase.rpc('remove_staff_payout_account',
--       params: {'p_account_id': accountId}) as String?;   // the backup that became primary, or null
--
-- The bursar's staff list and staff page use list_staff and the staff table as
-- they are; staff_private_details now returns no row for them (maybeSingle →
-- null), so the pay-only staff page (9.51) shows no personal details.

-- Down (manual):
--   drop function public.get_staff_pay(uuid);
--   drop function public.remove_staff_payout_account(uuid);
--   drop function public.make_staff_payout_account_primary(uuid);
--   drop function public.update_staff_payout_account(uuid, text, text, text, text);
--   drop function public.add_staff_payout_account(uuid, text, text, text, text);
--   drop function public.set_staff_salary(uuid, numeric, date);
--   drop function private.lock_payout_account(uuid);
--   drop function private.clean_payout_account(text, text, text, text);
--   drop function private.lock_staff_for_pay(uuid);
--   drop table public.staff_payout_accounts;
--   drop function private.check_payout_has_primary();
--   drop table public.staff_salaries;
--   drop function private.can_manage_pay(uuid);
--   alter policy "staff_private_details: leaders, self and platform admins can read"
--     on public.staff_private_details
--     rename to "staff_private_details: leaders, bursars, self and platform admins can read";
--   alter policy "staff_private_details: leaders, bursars, self and platform admins can read"
--     on public.staff_private_details
--     using (organization_id in (select private.my_org_ids(array['owner', 'admin', 'principal', 'vice_principal', 'bursar']::public.member_role[]))
--            or staff_id in (select private.my_staff_ids())
--            or (select private.is_platform_admin()));
