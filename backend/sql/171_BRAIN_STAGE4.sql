-- 171_BRAIN_STAGE4.sql - Brain V1 stage 4: the nightly job's tables + functions (design
-- docs/claude/BRAIN_STAGE34_DESIGN.md "Stage 4"; job: tools/brain/nightly, workflow brain_nightly.yml).
-- What it does (only NEW things; no existing function or table is replaced, app_config is NOT touched):
--   1) Table brain_student_params: one small row per student (personal FSRS weights, gentle flag), written only by
--      the nightly job, and only when a model is LIVE (every model starts in shadow = writes nothing here).
--      Max 2 KB, must be a json object. RLS on, no policy, no student grants. Deleted account = row deleted (cascade).
--   2) Table brain_nightly_runs: one row per night (what changed, shadow scores, undo events). Max 16 KB, no ids
--      (the log function refuses any text that looks like a user id or an anonymous id). RLS on, no student access.
--   3) brain_get_my_params(): a signed-in student reads ONLY his own row, and only when the brain is on for him.
--   4) Service role ONLY (the nightly job / kl-push): brain_nightly_config(), brain_nightly_students_page(p_after,
--      p_limit), brain_nightly_write(p_items) (max 500 per call), brain_nightly_log(p_run), brain_nightly_summary(p_last).
--   5) brain_settings key stage4_models = all 4 models "shadow" (computes, changes nothing). Never overwritten when
--      the file runs again (on conflict do nothing). "auto" (advisor only) = may go live after 7 winning nights.
-- STOPS (changes nothing) if 160/161 or 169 (stage 3: brain_notif_hints) have not run, or a table already exists
-- with another shape. Safe to run twice. Test: 172_TEST_BRAIN_STAGE4.sql. Rollback: 171_ROLLBACK_BRAIN_STAGE4.sql.
-- Expected result (last select): stage4_models = {"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow",
--   "calibration": "shadow"} | rls_on = true | students_can_read_tables = false | job_can_call = true |
--   students_can_call_job = false | students_can_call_params = true | anon_can_call_params = false | ready = true

begin;

do $chk$
begin
  if to_regclass('public.brain_settings') is null or to_regprocedure('public._brain_on(uuid)') is null
     or to_regclass('public.profiles') is null or to_regclass('public.brain_skill_state') is null
     or to_regclass('public.brain_card_memory') is null then
    raise exception 'STOP: run 160 and 161 first (brain tables / _brain_on missing). Nothing changed.';
  end if;
  if to_regclass('public.brain_notif_hints') is null then
    raise exception 'STOP: run 169 (brain stage 3) first: brain_notif_hints is missing. Nothing changed.';
  end if;
  -- a table with the same name but another shape would be skipped silently by "create table if not exists"
  if to_regclass('public.brain_student_params') is not null
     and (select count(*) from information_schema.columns c where c.table_schema = 'public'
           and (c.table_name, c.column_name, c.data_type) in
               (('brain_student_params', 'user_id', 'uuid'), ('brain_student_params', 'params', 'jsonb'),
                ('brain_student_params', 'updated_at', 'timestamp with time zone'))) <> 3 then
    raise exception 'STOP: brain_student_params already exists with another shape, send this line to Claude. Nothing changed.';
  end if;
  if to_regclass('public.brain_nightly_runs') is not null
     and (select count(*) from information_schema.columns c where c.table_schema = 'public'
           and (c.table_name, c.column_name, c.data_type) in
               (('brain_nightly_runs', 'id', 'bigint'), ('brain_nightly_runs', 'ran_at', 'timestamp with time zone'),
                ('brain_nightly_runs', 'summary', 'jsonb'))) <> 3 then
    raise exception 'STOP: brain_nightly_runs already exists with another shape, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

create table if not exists public.brain_student_params (
  user_id    uuid        primary key references public.profiles(id) on delete cascade,
  params     jsonb       not null,
  updated_at timestamptz not null default now(),
  constraint brain_student_params_object check (jsonb_typeof(params) = 'object'),
  constraint brain_student_params_size check (octet_length(params::text) <= 2048)
);
create table if not exists public.brain_nightly_runs (
  id      bigint      generated always as identity primary key,
  ran_at  timestamptz not null default now(),
  summary jsonb       not null,
  constraint brain_nightly_runs_object check (jsonb_typeof(summary) = 'object'),
  constraint brain_nightly_runs_size check (octet_length(summary::text) <= 16384)
);
alter table public.brain_student_params enable row level security;
alter table public.brain_nightly_runs enable row level security;
revoke all on table public.brain_student_params from public, anon, authenticated;
revoke all on table public.brain_nightly_runs from public, anon, authenticated;
grant all on table public.brain_student_params to service_role;
grant all on table public.brain_nightly_runs to service_role;

-- phone: MY params (personal FSRS weights / gentle flag), only when the brain is on for me. No row = defaults.
create or replace function public.brain_get_my_params()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare uid uuid := auth.uid(); v_on boolean;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out', 'enabled', false); end if;
  v_on := public._brain_on(uid);
  return jsonb_build_object('ok', true, 'v', 1, 'enabled', v_on,
    'params', case when v_on then (select p.params from public.brain_student_params p where p.user_id = uid) end);
end $$;

-- nightly job: switches, the last run (its carried state), and the anonymous push totals of the last 60 days
-- (sent pushes per day x kind x variant, from Notifications V2; empty when that table does not exist).
create or replace function public.brain_nightly_config()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare v_models jsonb; v_notif jsonb := '[]'::jsonb;
begin
  v_models := (select c.value from public.brain_settings c where c.key = 'stage4_models');
  if v_models is null or jsonb_typeof(v_models) <> 'object' then
    v_models := '{"calibration": "shadow", "fsrs": "shadow", "bandit": "shadow", "dropout": "shadow"}'::jsonb;
  end if;
  if to_regclass('public.kl_notif_daily_stats') is not null then
    execute $q$
      select coalesce(jsonb_agg(jsonb_build_object('day', x.day, 'kind', x.kind, 'variant', x.variant_id,
                                                   'sent', x.sent, 'opened', x.opened)
                                order by x.day, x.kind, x.variant_id), '[]'::jsonb)
        from (select s.day, s.kind, s.variant_id, sum(s.n)::int as sent, sum(s.opened)::int as opened
                from public.kl_notif_daily_stats s
               where s.status = 'sent' and not s.test and s.variant_id <> '' and s.day >= current_date - 60
               group by s.day, s.kind, s.variant_id) x $q$
      into v_notif;
  end if;
  return jsonb_build_object('ok', true, 'v', 1,
    'mode', coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'mode'), 'off'),
    'stage4_models', v_models,
    'hints_table', to_regclass('public.brain_notif_hints') is not null,
    'last_run', (select r.summary from public.brain_nightly_runs r order by r.id desc limit 1),
    'notif', coalesce(v_notif, '[]'::jsonb));
end $$;

-- nightly job: one page of brain-on students (with brain data), ordered by user id: params + packed card memory.
-- p_after null = first page; at most 200 per page (card memory can be large).
create or replace function public.brain_nightly_students_page(p_after uuid default null, p_limit int default 100)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare v_rows jsonb; v_n int := least(greatest(coalesce(p_limit, 100), 1), 200);
begin
  select coalesce(jsonb_agg(jsonb_build_object(
           'u', x.uid,
           'p', (select p.params from public.brain_student_params p where p.user_id = x.uid),
           'c', coalesce((select jsonb_agg(jsonb_build_object('m', m.module_id, 'mem', m.mem) order by m.module_id)
                            from public.brain_card_memory m where m.user_id = x.uid), '[]'::jsonb))
           order by x.uid), '[]'::jsonb)
    into v_rows
    from (select u.uid
            from (select s.user_id as uid from public.brain_skill_state s
                  union select m.user_id from public.brain_card_memory m
                  union select p.user_id from public.brain_student_params p) u
           where (p_after is null or u.uid > p_after) and public._brain_on(u.uid)
           order by u.uid
           limit v_n) x;
  return jsonb_build_object('ok', true, 'rows', v_rows,
    'next_after', case when jsonb_array_length(v_rows) = v_n then v_rows -> -1 -> 'u' else 'null'::jsonb end);
end $$;

-- nightly job: batch write, max 500 items: [{"u": user id, "k": "params" | "hint", "d": {object}}].
-- Skipped (counted): bad id, unknown kind, not an object, too big (params 2 KB, hint 1 KB), no such student,
-- brain off for that student. Upsert: one row per student per table.
create or replace function public.brain_nightly_write(p_items jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare item jsonb; v_u uuid; v_k text; v_d jsonb; v_w int := 0; v_s int := 0;
begin
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  if jsonb_array_length(p_items) > 500 then
    return jsonb_build_object('ok', false, 'error', 'too_many'); end if;
  for item in select e.value from jsonb_array_elements(p_items) e loop
    v_u := null;
    v_k := coalesce(item ->> 'k', '');
    v_d := item -> 'd';
    if jsonb_typeof(item) = 'object'
       and lower(coalesce(item ->> 'u', '')) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      v_u := (item ->> 'u')::uuid;
    end if;
    if v_u is null or v_k not in ('params', 'hint') or v_d is null or jsonb_typeof(v_d) <> 'object'
       or octet_length(v_d::text) > (case when v_k = 'params' then 2048 else 1024 end)
       or not exists (select 1 from public.profiles p where p.id = v_u)
       or not public._brain_on(v_u) then
      v_s := v_s + 1;
      continue;
    end if;
    if v_k = 'params' then
      insert into public.brain_student_params as t (user_id, params, updated_at) values (v_u, v_d, now())
        on conflict (user_id) do update set params = excluded.params, updated_at = now();
    else
      insert into public.brain_notif_hints as t (user_id, hint, updated_at) values (v_u, v_d, now())
        on conflict (user_id) do update set hint = excluded.hint, updated_at = now();
    end if;
    v_w := v_w + 1;
  end loop;
  return jsonb_build_object('ok', true, 'written', v_w, 'skipped', v_s);
end $$;

-- nightly job: one run row. Refused: not an object, over 16 KB, or anything that looks like an id.
create or replace function public.brain_nightly_log(p_run jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare v_id bigint;
begin
  if p_run is null or jsonb_typeof(p_run) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  if octet_length(p_run::text) > 16384 then
    return jsonb_build_object('ok', false, 'error', 'too_big'); end if;
  if lower(p_run::text) ~ '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
     or lower(p_run::text) ~ '[0-9a-f]{32}' then
    return jsonb_build_object('ok', false, 'error', 'has_id'); end if;
  insert into public.brain_nightly_runs (summary) values (p_run) returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

-- kl-push 08:00 summary (one line) + /founder/brain (last runs, max 14). Service role only.
create or replace function public.brain_nightly_summary(p_last int default 1)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare v_last jsonb; v_at timestamptz; v_runs jsonb;
begin
  select r.summary, r.ran_at into v_last, v_at from public.brain_nightly_runs r order by r.id desc limit 1;
  if v_last is null then
    return jsonb_build_object('ok', true, 'line', 'Brain night: no run yet', 'runs', '[]'::jsonb); end if;
  select coalesce(jsonb_agg(jsonb_build_object('ran_at', x.ran_at, 'night', x.summary ->> 'night',
                                               'line', x.summary -> 'line', 'models', x.summary -> 'models',
                                               'undo', x.summary -> 'undo') order by x.id desc), '[]'::jsonb)
    into v_runs
    from (select r.id, r.ran_at, r.summary from public.brain_nightly_runs r order by r.id desc
           limit least(greatest(coalesce(p_last, 1), 1), 14)) x;
  return jsonb_build_object('ok', true, 'ran_at', v_at, 'night', v_last ->> 'night', 'fields', v_last -> 'line',
    'line', format('Brain night: %s models shadow, %s live, %s undo, %s students',
                   coalesce(v_last #>> '{line,shadow}', '?'), coalesce(v_last #>> '{line,live}', '?'),
                   coalesce(v_last #>> '{line,undo}', '?'), coalesce(v_last #>> '{line,students}', '?')),
    'runs', v_runs);
end $$;

revoke all on function public.brain_get_my_params() from public, anon;
revoke all on function public.brain_nightly_config() from public, anon, authenticated;
revoke all on function public.brain_nightly_students_page(uuid, int) from public, anon, authenticated;
revoke all on function public.brain_nightly_write(jsonb) from public, anon, authenticated;
revoke all on function public.brain_nightly_log(jsonb) from public, anon, authenticated;
revoke all on function public.brain_nightly_summary(int) from public, anon, authenticated;
grant execute on function public.brain_get_my_params() to authenticated;
grant execute on function public.brain_nightly_config() to service_role;
grant execute on function public.brain_nightly_students_page(uuid, int) to service_role;
grant execute on function public.brain_nightly_write(jsonb) to service_role;
grant execute on function public.brain_nightly_log(jsonb) to service_role;
grant execute on function public.brain_nightly_summary(int) to service_role;

insert into public.brain_settings (key, value) values
  ('stage4_models', '{"calibration": "shadow", "fsrs": "shadow", "bandit": "shadow", "dropout": "shadow"}'::jsonb)
on conflict (key) do nothing;

commit;

-- Check (read only)
select
  (select value from public.brain_settings where key = 'stage4_models') as stage4_models,
  (select bool_and(relrowsecurity) from pg_class
    where oid in (to_regclass('public.brain_student_params'), to_regclass('public.brain_nightly_runs'))) as rls_on,
  (has_table_privilege('authenticated', 'public.brain_student_params', 'select')
     or has_table_privilege('anon', 'public.brain_student_params', 'select')
     or has_table_privilege('authenticated', 'public.brain_nightly_runs', 'select')
     or has_table_privilege('anon', 'public.brain_nightly_runs', 'select')) as students_can_read_tables,
  (has_function_privilege('service_role', 'public.brain_nightly_config()', 'execute')
     and has_function_privilege('service_role', 'public.brain_nightly_students_page(uuid, int)', 'execute')
     and has_function_privilege('service_role', 'public.brain_nightly_write(jsonb)', 'execute')
     and has_function_privilege('service_role', 'public.brain_nightly_log(jsonb)', 'execute')
     and has_function_privilege('service_role', 'public.brain_nightly_summary(int)', 'execute')) as job_can_call,
  (has_function_privilege('authenticated', 'public.brain_nightly_config()', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_students_page(uuid, int)', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_write(jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_log(jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_summary(int)', 'execute')
     or has_function_privilege('anon', 'public.brain_nightly_write(jsonb)', 'execute')) as students_can_call_job,
  has_function_privilege('authenticated', 'public.brain_get_my_params()', 'execute') as students_can_call_params,
  has_function_privilege('anon', 'public.brain_get_my_params()', 'execute') as anon_can_call_params,
  (select bool_and(relrowsecurity) from pg_class
    where oid in (to_regclass('public.brain_student_params'), to_regclass('public.brain_nightly_runs')))
    and not has_table_privilege('authenticated', 'public.brain_student_params', 'select')
    and not has_table_privilege('anon', 'public.brain_student_params', 'select')
    and not has_table_privilege('authenticated', 'public.brain_nightly_runs', 'select')
    and not has_table_privilege('anon', 'public.brain_nightly_runs', 'select')
    and has_function_privilege('service_role', 'public.brain_nightly_config()', 'execute')
    and has_function_privilege('service_role', 'public.brain_nightly_students_page(uuid, int)', 'execute')
    and has_function_privilege('service_role', 'public.brain_nightly_write(jsonb)', 'execute')
    and has_function_privilege('service_role', 'public.brain_nightly_log(jsonb)', 'execute')
    and has_function_privilege('service_role', 'public.brain_nightly_summary(int)', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_nightly_config()', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_nightly_students_page(uuid, int)', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_nightly_write(jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_nightly_log(jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_nightly_summary(int)', 'execute')
    and has_function_privilege('authenticated', 'public.brain_get_my_params()', 'execute')
    and not has_function_privilege('anon', 'public.brain_get_my_params()', 'execute')
    and (select jsonb_typeof(value) = 'object' from public.brain_settings where key = 'stage4_models') as ready;
