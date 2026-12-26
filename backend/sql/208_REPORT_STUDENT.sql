-- 208_REPORT_STUDENT.sql  (Social: report a student, not only a photo; Google Play asks for both; HANDOVER_SOCIAL.md)
-- Run AFTER 204. It does not need 206 (order: 204, 205, 208, 209, then 206, 207). 206 does not change a function of 208; it only teaches
--   _profile_open the desk, so after 206 a student whose page is open because of a desk can be reported too.
--
-- What it does (only NEW things; no DROP, no row deleted, no older function changed):
--   1) New table kl_user_reports (RLS on, no policy).
--   2) Student function report_user(username, reason): only from a page the student may open; one per student, 10 a day.
--      3 different students = one Telegram line to the founder. Nothing happens to the reported student by itself.
--   3) Admin functions (is_admin() only): admin_user_reports_list(), admin_user_report_resolve(username, 'ignore' | 'pause').
--      pause = no public posting for 14 days (same rule as 204). The student who reported is never shown, not even to the admin.
-- STOPS (changes nothing) if something it needs is missing. Safe to run twice.
-- Test: 209_TEST_REPORT_STUDENT.sql. Rollback: 208_ROLLBACK_REPORT_STUDENT.sql (only if the advisor asks).
-- Expected result (last select): functions = 3 | anon_blocked = true | table_closed = true

begin;
set local lock_timeout = '5s';
do $chk$
begin
  if to_regprocedure('public._profile_open(uuid, uuid)') is null or to_regprocedure('public._social_uid(text)') is null or to_regclass('public.kl_social_alerts') is null then
    raise exception 'STOP: run 204 first. Nothing changed.'; end if;
end $chk$;

create table if not exists public.kl_user_reports (
  id          bigint generated always as identity primary key,
  reported    uuid not null references public.profiles(id) on delete cascade,
  reporter    uuid not null references public.profiles(id) on delete cascade,
  reason      text not null check (reason in ('face', 'name', 'school', 'insult', 'shocking', 'other')),
  created_at  timestamptz not null default now(),
  resolved_at timestamptz,
  unique (reported, reporter),
  check (reported <> reporter)
);
alter table public.kl_user_reports enable row level security;
revoke all on public.kl_user_reports from public, anon, authenticated;

create or replace function public.report_user(p_user text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); o uuid := public._social_uid(p_user); n int;
  e text := case when public._social_on('social_notes', auth.uid()) then public._social_gate('social_notes') else public._social_gate('social_desk') end;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if coalesce(p_reason, '') not in ('face', 'name', 'school', 'insult', 'shocking', 'other') then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  if o = uid then return jsonb_build_object('ok', false, 'error', 'self'); end if;
  if not coalesce(public._profile_open(uid, o), false) then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_report_user:' || o::text, 0));
  if exists (select 1 from public.kl_user_reports where reported = o and reporter = uid) then return jsonb_build_object('ok', true, 'again', true); end if;
  if (select count(*) from public.kl_user_reports where reporter = uid and created_at > now() - interval '24 hours') >= 10 then
    return jsonb_build_object('ok', false, 'error', 'daily_limit'); end if;
  insert into public.kl_user_reports (reported, reporter, reason) values (o, uid, p_reason);
  select count(*) into n from public.kl_user_reports where reported = o and resolved_at is null;
  if n = 3 then insert into public.kl_social_alerts (item_kind, item_id, reports) values ('user', o, n); end if;
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public.admin_user_reports_list()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
begin
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  return jsonb_build_object('ok', true, 'users', coalesce((select jsonb_agg(jsonb_build_object('u', z.username, 'reports', z.n, 'reasons', z.reasons,
      'removed_before', z.removed, 'paused_until', z.paused) order by z.n desc, z.last desc) from (
    select p.username, count(*)::int as n, max(r.created_at) as last, jsonb_agg(distinct r.reason) as reasons,
           coalesce(max(s.removed_all), 0) as removed, max(s.paused_until) filter (where s.paused_until > now()) as paused
      from public.kl_user_reports r join public.profiles p on p.id = r.reported left join public.kl_social_standing s on s.user_id = r.reported
     where r.resolved_at is null group by r.reported, p.username limit 100) z), '[]'::jsonb));
end
$f$;

create or replace function public.admin_user_report_resolve(p_user text, p_action text)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare o uuid := public._social_uid(p_user); v timestamptz;
begin
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  if coalesce(p_action, '') not in ('ignore', 'pause') then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  if o is null or not exists (select 1 from public.kl_user_reports where reported = o and resolved_at is null) then
    return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if p_action = 'pause' then
    insert into public.kl_social_standing (user_id, paused_until) values (o, now() + interval '14 days')
    on conflict (user_id) do update set paused_until = greatest(coalesce(kl_social_standing.paused_until, now()), now() + interval '14 days')
    returning paused_until into v;
  end if;
  update public.kl_user_reports set resolved_at = now() where reported = o and resolved_at is null;
  return jsonb_build_object('ok', true, 'paused_until', v);
end
$f$;

do $g$
declare f text;
begin
  foreach f in array array['report_user(text, text)', 'admin_user_reports_list()', 'admin_user_report_resolve(text, text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $g$;
commit;

select count(*) filter (where has_function_privilege('authenticated', p.oid, 'execute')) as functions,
  bool_and(not has_function_privilege('anon', p.oid, 'execute')) as anon_blocked,
  (select c.relrowsecurity and not has_table_privilege('authenticated', c.oid, 'select') from pg_class c where c.oid = 'public.kl_user_reports'::regclass) as table_closed
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('report_user', 'admin_user_reports_list', 'admin_user_report_resolve');
