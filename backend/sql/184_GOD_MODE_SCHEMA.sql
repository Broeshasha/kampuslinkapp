-- 184_GOD_MODE_SCHEMA.sql  (FHEMT GOD MODE phase 1, 21 Dec 2026) - NEW tables + ONE new student function.
-- Changes NO existing table, function, switch or row. The 1.4.0 app never sees any of this.
-- Adds:
--   1) god_daily        one row per Algiers day: the heavy dashboard numbers (totals only, jsonb). Admin-only reads
--                       through the functions of SQL 186. Students and anon: no access.
--   2) god_switch_audit one row per switch change made in God mode: who (admin id), when, key, old value, new value.
--   3) god_manual       numbers the founder types by hand (Play installs per week, Play rollout %).
--   4) kl_app_seen      one row per student per Algiers day, written by the NEW app (build 21+) once a day:
--                       app build + small day counters (plans started/finished, placement, offline "Get ready",
--                       skills that became solid, Reels cards, challenges). Totals are read only by SQL 186 and only
--                       as counts ("<10" for small groups). Rows older than 60 days are deleted by the daily job.
--   5) app_seen(p_build, p_flags)  the function the new app calls (signed-in student only, own row only,
--                       whitelisted counter names, values 0..999). Returns {"ok": true}.
-- STOPS (changes nothing) if is_admin() / algiers_today() / profiles / app_config are missing, or if one of these
-- tables already exists with another shape. Safe to run twice.
-- Test: 185_TEST_GOD_MODE_SCHEMA.sql. Rollback: 184_ROLLBACK_GOD_MODE_SCHEMA.sql (revokes; deletes nothing).
-- Expected result (last select): tables = 4 | rls_on = true | students_can_read = false | students_can_call_seen = true |
--   anon_can_call_seen = false | ready = true

begin;

do $chk$
begin
  if to_regprocedure('public.is_admin()') is null or to_regprocedure('public.algiers_today()') is null
     or to_regclass('public.profiles') is null or to_regclass('public.app_config') is null then
    raise exception 'STOP: is_admin(), algiers_today(), profiles or app_config is missing, send this line to Claude. Nothing changed.';
  end if;
  if (to_regclass('public.god_daily') is not null and not exists (select 1 from information_schema.columns
        where table_schema = 'public' and table_name = 'god_daily' and column_name = 'data'))
     or (to_regclass('public.god_switch_audit') is not null and not exists (select 1 from information_schema.columns
        where table_schema = 'public' and table_name = 'god_switch_audit' and column_name = 'old_value'))
     or (to_regclass('public.god_manual') is not null and not exists (select 1 from information_schema.columns
        where table_schema = 'public' and table_name = 'god_manual' and column_name = 'value'))
     or (to_regclass('public.kl_app_seen') is not null and not exists (select 1 from information_schema.columns
        where table_schema = 'public' and table_name = 'kl_app_seen' and column_name = 'flags')) then
    raise exception 'STOP: a God mode table already exists with another shape, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

create table if not exists public.god_daily (
  day         date primary key,
  data        jsonb not null,
  computed_at timestamptz not null default now(),
  computed_by text not null default 'job' check (computed_by in ('job', 'founder')),
  constraint god_daily_object check (jsonb_typeof(data) = 'object'),
  constraint god_daily_size check (octet_length(data::text) <= 200000)
);

create table if not exists public.god_switch_audit (
  id        bigint generated always as identity primary key,
  at        timestamptz not null default now(),
  admin_id  uuid not null,
  key       text not null check (length(key) <= 60),
  old_value jsonb,
  new_value jsonb,
  note      text check (note is null or length(note) <= 200)
);
create index if not exists god_switch_audit_at on public.god_switch_audit (at desc);

create table if not exists public.god_manual (
  key        text primary key check (key ~ '^[a-z0-9_:-]{1,60}$'),
  value      jsonb not null check (octet_length(value::text) <= 2000),
  updated_at timestamptz not null default now()
);

create table if not exists public.kl_app_seen (
  user_id    uuid not null references public.profiles(id) on delete cascade,
  day        date not null,
  build      integer not null check (build between 1 and 99999),
  flags      jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, day),
  constraint kl_app_seen_flags check (jsonb_typeof(flags) = 'object' and octet_length(flags::text) <= 600)
);
create index if not exists kl_app_seen_day on public.kl_app_seen (day);

do $g$
declare t text;
begin
  foreach t in array array['god_daily', 'god_switch_audit', 'god_manual', 'kl_app_seen'] loop
    execute format('alter table public.%I enable row level security', t);       -- no policy: functions only
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute format('grant all on table public.%I to service_role', t);
    end if;
  end loop;
end $g$;

-- The new app (build 21+): once a day (and at most every 30 min when a counter changed) it sends its build and
-- TODAY's counters (totals for the day, so a resend never double counts: the larger value wins).
create or replace function public.app_seen(p_build integer, p_flags jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  v_day date := public.algiers_today();
  f jsonb := '{}'::jsonb;
  k text;
  v jsonb;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_build is null or p_build < 1 or p_build > 99999 then return jsonb_build_object('ok', false, 'error', 'bad_build'); end if;
  if not exists (select 1 from public.profiles p where p.id = uid) then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  if p_flags is not null and jsonb_typeof(p_flags) = 'object' then
    for k, v in select e.key, e.value from jsonb_each(p_flags) e loop
      if k = any (array['plan_start', 'plan_done', 'placement', 'offline_prep', 'solid', 'reels',
                        'challenge_sent', 'challenge_played']) and jsonb_typeof(v) = 'number' then
        f := f || jsonb_build_object(k, least(greatest(floor((v #>> '{}')::numeric)::int, 0), 999));
      end if;
    end loop;
  end if;
  insert into public.kl_app_seen as s (user_id, day, build, flags) values (uid, v_day, p_build, f)
  on conflict (user_id, day) do update
     set build = greatest(s.build, excluded.build),
         flags = (select coalesce(jsonb_object_agg(x.key, x.n), '{}'::jsonb)
                    from (select e.key, max((e.value #>> '{}')::int) as n
                            from (select * from jsonb_each(s.flags) union all select * from jsonb_each(excluded.flags)) e
                           group by e.key) x),
         updated_at = now();
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.app_seen(integer, jsonb) from public, anon;
grant execute on function public.app_seen(integer, jsonb) to authenticated;

commit;

select (select count(*) from pg_tables where schemaname = 'public'
         and tablename in ('god_daily', 'god_switch_audit', 'god_manual', 'kl_app_seen')) as tables,
  (select bool_and(relrowsecurity) from pg_class where oid in ('public.god_daily'::regclass, 'public.god_switch_audit'::regclass,
     'public.god_manual'::regclass, 'public.kl_app_seen'::regclass)) as rls_on,
  (has_table_privilege('authenticated', 'public.god_daily', 'select') or has_table_privilege('authenticated', 'public.kl_app_seen', 'select')
     or has_table_privilege('authenticated', 'public.god_switch_audit', 'select')) as students_can_read,
  has_function_privilege('authenticated', 'public.app_seen(integer, jsonb)', 'execute') as students_can_call_seen,
  has_function_privilege('anon', 'public.app_seen(integer, jsonb)', 'execute') as anon_can_call_seen,
  (to_regprocedure('public.app_seen(integer, jsonb)') is not null
   and has_function_privilege('authenticated', 'public.app_seen(integer, jsonb)', 'execute')
   and not has_function_privilege('anon', 'public.app_seen(integer, jsonb)', 'execute')) as ready;
