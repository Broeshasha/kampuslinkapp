-- 221_BUILD22_COUNTERS.sql  (founder 25 Dec 2026, for build 22). Totals only: no student id is stored in the new tables.
--
-- What it does (no DROP, nothing deleted):
--   1) app_config lesson_clips = false: the short silent clips inside lessons stay OFF until the founder opens them.
--   2) lesson_clip_totals: per day and clip: shown, played, replayed, lessons finished, answers to that section's questions
--      (total + right). lesson_clip_counts(build, rows): the app sends its small totals once a day; big or strange values are cut.
--      lesson_clip_report(days): admin only.
--   3) app_seen(): ONE more allowed counter, 'home_first' = "tapped the first Home card". Everything else is the text of file 190.
--   4) brain_shadow_totals + brain_shadow_save(day, totals): our notification Worker (service_role) keeps the daily comparison
--      "rules time against Brain time" in the database. Until now it was only in the Worker's own memory.
-- STOPS (changes nothing) if app_seen is not the text of 190. Safe to run twice (a switch that was already changed is kept).
-- Test: 222_TEST_BUILD22_COUNTERS.sql. Rollback: 221_ROLLBACK_BUILD22_COUNTERS.sql.
-- Expected result: tables = 2 | tables_closed = true | rights_ok = true | home_counter = true | lesson_clips = false | ready = true
begin;
set local lock_timeout = '5s';
do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'app_seen';
  if h is distinct from '10e144ce10c291c2ca2438e6b4db1c1b' and h is distinct from '3b301b06005d7111e4fb22005c6b52a2' then
    raise exception '221 STOPPED: app_seen is not the 190 text (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;

insert into public.app_config (key, value) values ('lesson_clips', 'false'::jsonb) on conflict (key) do nothing;

create table if not exists public.lesson_clip_totals (
  day date not null, clip text not null check (clip ~ '^[A-Z0-9]{2,8}-[A-Z0-9]{1,8}$'),
  shown integer not null default 0, played integer not null default 0, replayed integer not null default 0,
  finished integer not null default 0, q_total integer not null default 0, q_right integer not null default 0,
  primary key (day, clip));
create table if not exists public.brain_shadow_totals (
  day date primary key, mode text not null, totals jsonb not null, errors integer not null default 0, updated_at timestamptz not null default now());
do $g$ declare t text; begin
  foreach t in array array['lesson_clip_totals', 'brain_shadow_totals'] loop
    execute format('alter table public.%I enable row level security', t);          -- no policy: functions only
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant all on public.%I to service_role', t);
  end loop; end $g$;

create or replace function public.lesson_clip_counts(p_build integer, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); r jsonb; n int := 0; v int[]; k text; i int;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if coalesce(p_build, 0) < 22 then return jsonb_build_object('ok', false, 'error', 'bad_build'); end if;
  if not exists (select 1 from public.app_config where key = 'lesson_clips' and value = 'true'::jsonb) then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 100 then return jsonb_build_object('ok', false, 'error', 'bad_rows'); end if;
  -- sorted, so two phones sending at the same time never block each other
  for r in select e.value from jsonb_array_elements(p_rows) e where jsonb_typeof(e.value) = 'object' order by e.value ->> 'clip' loop
    if coalesce(r ->> 'clip', '') !~ '^[A-Z0-9]{2,8}-[A-Z0-9]{1,8}$' then continue; end if;
    v := '{}'; i := 0;
    foreach k in array array['shown', 'played', 'replayed', 'finished', 'q_total', 'q_right'] loop
      i := i + 1;
      v[i] := case when jsonb_typeof(r -> k) = 'number' then least(greatest(floor((r ->> k)::numeric), 0), 50)::int else 0 end;
    end loop;
    insert into public.lesson_clip_totals as t (day, clip, shown, played, replayed, finished, q_total, q_right)
    values (public.algiers_today(), r ->> 'clip', v[1], v[2], v[3], v[4], v[5], least(v[6], v[5]))
    on conflict (day, clip) do update set shown = t.shown + excluded.shown, played = t.played + excluded.played, replayed = t.replayed + excluded.replayed,
      finished = t.finished + excluded.finished, q_total = t.q_total + excluded.q_total, q_right = t.q_right + excluded.q_right;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'rows', n);
end $f$;

create or replace function public.lesson_clip_report(p_days integer default 14)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
begin
  if not coalesce(public.is_admin(), false) then return jsonb_build_object('ok', false, 'error', 'not_admin'); end if;
  return jsonb_build_object('ok', true, 'clips', coalesce((select jsonb_agg(to_jsonb(x) order by x.shown desc, x.clip) from (
    select t.clip, sum(t.shown) as shown, sum(t.played) as played, sum(t.replayed) as replayed, sum(t.finished) as finished,
           sum(t.q_total) as q_total, sum(t.q_right) as q_right
      from public.lesson_clip_totals t where t.day > public.algiers_today() - least(greatest(coalesce(p_days, 14), 1), 90) group by t.clip) x), '[]'::jsonb));
end $f$;

create or replace function public.brain_shadow_save(p_day date, p_mode text, p_totals jsonb, p_errors integer default 0)
returns jsonb language plpgsql security definer set search_path = public as $f$
begin
  if p_day is null or p_mode not in ('shadow', 'brain_v1') or jsonb_typeof(p_totals) is distinct from 'object' or length(p_totals::text) > 4000 then
    raise exception 'bad_totals'; end if;
  insert into public.brain_shadow_totals as t (day, mode, totals, errors) values (p_day, p_mode, p_totals, greatest(coalesce(p_errors, 0), 0))
  on conflict (day) do update set mode = excluded.mode, totals = excluded.totals, errors = excluded.errors, updated_at = now();
  return jsonb_build_object('ok', true);
end $f$;
revoke all on function public.lesson_clip_counts(integer, jsonb), public.lesson_clip_report(integer), public.brain_shadow_save(date, text, jsonb, integer) from public, anon, authenticated;
grant execute on function public.lesson_clip_counts(integer, jsonb), public.lesson_clip_report(integer) to authenticated;
grant execute on function public.brain_shadow_save(date, text, jsonb, integer) to service_role;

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
                        'challenge_sent', 'challenge_played', 'home_first']) and jsonb_typeof(v) = 'number' then
        f := f || jsonb_build_object(k, least(greatest(floor((v #>> '{}')::numeric), 0), 999)::int);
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

select x.*, (x.tables = 2 and x.tables_closed and x.rights_ok and x.home_counter) as ready from (select
  (select count(*) from pg_tables where schemaname = 'public' and tablename in ('lesson_clip_totals', 'brain_shadow_totals')) as tables,
  (not has_table_privilege('authenticated', 'public.lesson_clip_totals', 'select') and not has_table_privilege('authenticated', 'public.brain_shadow_totals', 'select')) as tables_closed,
  (has_function_privilege('authenticated', 'public.lesson_clip_counts(integer, jsonb)', 'execute') and not has_function_privilege('anon', 'public.lesson_clip_counts(integer, jsonb)', 'execute')
   and not has_function_privilege('authenticated', 'public.brain_shadow_save(date, text, jsonb, integer)', 'execute')) as rights_ok,
  (select md5(replace(prosrc, chr(13), '')) = '3b301b06005d7111e4fb22005c6b52a2' from pg_proc where proname = 'app_seen' and pronamespace = 'public'::regnamespace) as home_counter,
  (select value from public.app_config where key = 'lesson_clips') as lesson_clips) x;
