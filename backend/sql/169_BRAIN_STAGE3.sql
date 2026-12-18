-- 169_BRAIN_STAGE3.sql - Brain V1 stage 3 (design docs/claude/BRAIN_STAGE34_DESIGN.md, "Stage 3a" + "Stage 3b").
-- What it does (only NEW things; no existing function or table is replaced, app_config is NOT touched):
--   1) New table brain_notif_hints: one small hint per student for the notification planner (usual study minute,
--      due cards, days since last open, gentle flag, variant weights). Written later by the nightly job (stage 4).
--      Max 1 KB per row, must be a json object. RLS on, no policy, no grants to students: nobody reads it from
--      the app. A deleted account takes its row with it (on delete cascade from profiles).
--   2) brain_notif_hints_page(p_after, p_limit): kl-push reads the hints in pages (service role ONLY), and only
--      for students who have the brain on (brain off = no hint = today's push plan exactly).
--   3) brain_worker_config(): kl-push reads home_ranker / notif_planner / mode (service role ONLY).
--   4) brain_home_config(): the phone (signed-in student) learns if the brain Home order is on for him. Returns
--      home_ranker = "off" unless the brain is on for this student. brain_config() (SQL 164) stays as it is.
--   5) Two switches in brain_settings, both OFF: home_ranker = "off", notif_planner = "rules_v1".
--      Never overwritten when the file runs again (on conflict do nothing).
-- Why: stage 3 needs the switches + the hint table before any phone or kl-push code can use them. With the
-- switches off nothing changes for any student, and old app versions (1.4.0) see exactly what they see today.
-- STOPS (changes nothing) if 160/161 have not run, or if brain_notif_hints already exists with another shape.
-- Safe to run twice. Test: 170_TEST_BRAIN_STAGE3.sql. Rollback: 169_ROLLBACK_BRAIN_STAGE3.sql.
-- Expected result (last select): home_ranker = off | notif_planner = rules_v1 | rls_on = true |
--   students_can_read_hints = false | worker_can_call = true | students_can_call_worker = false |
--   students_can_call_home = true | ready = true

begin;

do $chk$
begin
  if to_regclass('public.brain_settings') is null or to_regprocedure('public._brain_on(uuid)') is null
     or to_regclass('public.profiles') is null then
    raise exception 'STOP: run 160 and 161 first (brain_settings / _brain_on missing). Nothing changed.';
  end if;
  -- a table with the same name but another shape would be skipped silently by "create table if not exists"
  if to_regclass('public.brain_notif_hints') is not null
     and (select count(*) from information_schema.columns c where c.table_schema = 'public'
           and (c.table_name, c.column_name, c.data_type) in
               (('brain_notif_hints', 'user_id', 'uuid'), ('brain_notif_hints', 'hint', 'jsonb'),
                ('brain_notif_hints', 'updated_at', 'timestamp with time zone'))) <> 3 then
    raise exception 'STOP: brain_notif_hints already exists with another shape, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

create table if not exists public.brain_notif_hints (
  user_id    uuid        primary key references public.profiles(id) on delete cascade,
  hint       jsonb       not null,
  updated_at timestamptz not null default now(),
  constraint brain_notif_hints_object check (jsonb_typeof(hint) = 'object'),
  constraint brain_notif_hints_size check (octet_length(hint::text) <= 1024)
);
alter table public.brain_notif_hints enable row level security;
revoke all on table public.brain_notif_hints from public, anon, authenticated;
grant all on table public.brain_notif_hints to service_role;

-- kl-push: one page of hints (brain-on students only), ordered by user id. p_after null = first page.
create or replace function public.brain_notif_hints_page(p_after uuid default null, p_limit int default 500)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare v_rows jsonb; v_n int := least(greatest(coalesce(p_limit, 500), 1), 1000);
begin
  select coalesce(jsonb_agg(jsonb_build_object('u', x.user_id, 'h', x.hint) order by x.user_id), '[]'::jsonb)
    into v_rows
    from (select h.user_id, h.hint from public.brain_notif_hints h
           where (p_after is null or h.user_id > p_after) and public._brain_on(h.user_id)
           order by h.user_id limit v_n) x;
  return jsonb_build_object('ok', true, 'rows', v_rows,
    'next_after', case when jsonb_array_length(v_rows) = v_n then v_rows -> -1 -> 'u' else 'null'::jsonb end);
end $$;

-- kl-push: the stage 3 switches (one read per run). Unknown or missing = the safe default.
create or replace function public.brain_worker_config()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object('ok', true, 'v', 1,
    'mode', coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'mode'), 'off'),
    'home_ranker', coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'home_ranker'), 'off'),
    'notif_planner', coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'notif_planner'), 'rules_v1'))
$$;

-- phone: is the brain Home order on for ME? (only when the brain is on for this student)
create or replace function public.brain_home_config()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare uid uuid := auth.uid(); v_on boolean;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out', 'home_ranker', 'off'); end if;
  v_on := public._brain_on(uid);
  return jsonb_build_object('ok', true, 'v', 1, 'enabled', v_on,
    'home_ranker', case when v_on
      then coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'home_ranker'), 'off')
      else 'off' end);
end $$;

revoke all on function public.brain_notif_hints_page(uuid, int) from public, anon, authenticated;
revoke all on function public.brain_worker_config() from public, anon, authenticated;
revoke all on function public.brain_home_config() from public, anon;
grant execute on function public.brain_notif_hints_page(uuid, int) to service_role;
grant execute on function public.brain_worker_config() to service_role;
grant execute on function public.brain_home_config() to authenticated;

insert into public.brain_settings (key, value) values
  ('home_ranker', '"off"'::jsonb),
  ('notif_planner', '"rules_v1"'::jsonb)
on conflict (key) do nothing;

commit;

-- Check (read only)
select
  (select value #>> '{}' from public.brain_settings where key = 'home_ranker') as home_ranker,
  (select value #>> '{}' from public.brain_settings where key = 'notif_planner') as notif_planner,
  (select relrowsecurity from pg_class where oid = to_regclass('public.brain_notif_hints')) as rls_on,
  (has_table_privilege('authenticated', 'public.brain_notif_hints', 'select')
     or has_table_privilege('anon', 'public.brain_notif_hints', 'select')) as students_can_read_hints,
  (has_function_privilege('service_role', 'public.brain_notif_hints_page(uuid, int)', 'execute')
     and has_function_privilege('service_role', 'public.brain_worker_config()', 'execute')) as worker_can_call,
  (has_function_privilege('authenticated', 'public.brain_notif_hints_page(uuid, int)', 'execute')
     or has_function_privilege('authenticated', 'public.brain_worker_config()', 'execute')
     or has_function_privilege('anon', 'public.brain_worker_config()', 'execute')) as students_can_call_worker,
  has_function_privilege('authenticated', 'public.brain_home_config()', 'execute') as students_can_call_home,
  (select relrowsecurity from pg_class where oid = to_regclass('public.brain_notif_hints'))
    and not has_table_privilege('authenticated', 'public.brain_notif_hints', 'select')
    and not has_table_privilege('anon', 'public.brain_notif_hints', 'select')
    and has_function_privilege('service_role', 'public.brain_notif_hints_page(uuid, int)', 'execute')
    and has_function_privilege('service_role', 'public.brain_worker_config()', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_notif_hints_page(uuid, int)', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_worker_config()', 'execute')
    and not has_function_privilege('anon', 'public.brain_home_config()', 'execute')
    and has_function_privilege('authenticated', 'public.brain_home_config()', 'execute')
    and (select value #>> '{}' from public.brain_settings where key = 'home_ranker') is not null
    and (select value #>> '{}' from public.brain_settings where key = 'notif_planner') is not null as ready;
