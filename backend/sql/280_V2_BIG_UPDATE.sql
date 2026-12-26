-- 280_V2_BIG_UPDATE.sql  (founder order 26 Dec 2026: the waiting correction of 9 new-type modules publishes itself)
--
-- What waits: 3001 3002 3003 3005 3007 3011 3012 3014 3020: order of the answer options, reworded texts, 2 lesson summaries, 1 note.
-- What this file does (no DROP, nothing deleted, NO lesson is changed by this file; the switch is "off"):
--   * kl_v2_update : one prepared package per module (closed table): fingerprints of every chapter before and after, the changes, the files that
--     are already on Cloudflare. Loaded by our script (v2_update_load), only while the switch is off.
--   * v2_update_apply(module, time of the last backup): ONE transaction: switch armed, backup under 36 hours, 90 % of the active students on
--     build 22+ (at least 20 active), one module per 20 hours, not in the bac season; every chapter still exactly as prepared, else the module
--     is SKIPPED and left alone; then the logged functions of 219 / 225 and content_fix_summaries; then every chapter must have the prepared
--     fingerprint; then the phones are pointed to the new files. Any difference = everything is taken back and the switch becomes "halted".
--     Third argument true = rehearsal: does all of it and takes it back.
--   * Only a person (SQL editor): v2_update_arm() and v2_update_undo(module).
-- Switch: app_config v2_big_update = "off" | "armed" | "halted" | "done".
-- Arm:   select public.v2_update_arm();
-- Stop:  update public.app_config set value = '"off"' where key = 'v2_big_update';
-- STOPS (changes nothing) if 217, 219 or 225 have not run. Without SQL 246 it can be loaded, but the gate stays closed.
-- Safe to run twice. Test: 281_TEST_V2_BIG_UPDATE.sql. Rollback: 280_ROLLBACK_V2_BIG_UPDATE.sql. Text: docs/claude/V2_AUTO_UPDATE.md.
-- Expected result: switch = "off" | packages = 0 | counter_ready = true | students_blocked = true | ready = true
begin;
set local lock_timeout = '5s';
do $chk$ begin
  if to_regprocedure('public.content_v2_cdn_set(bigint, integer, text)') is null or to_regprocedure('public.content_reorder_options(jsonb)') is null
     or to_regprocedure('public.content_fix_texts(jsonb)') is null or to_regprocedure('public._content_v2_chapter(bigint, text, integer, text[])') is null then
    raise exception '280 STOPPED: run 217, 219 and 225 first. Nothing changed.'; end if;
  if (select data_type from information_schema.columns where table_schema = 'public' and table_name = 'app_config' and column_name = 'value') is distinct from 'jsonb' then
    raise exception '280 STOPPED: app_config is not the known table. Nothing changed. Send this line to Claude.'; end if;
end $chk$;

create table if not exists public.kl_v2_update (
  module_id    bigint primary key references public.study_modules(id),
  place        integer not null,
  base_rev     integer not null,
  new_rev      integer not null,
  base         jsonb not null,                 -- {chapter: fingerprint} before (without the revision number)
  new          jsonb not null,                 -- the same after
  payload      jsonb not null,                 -- {texts, blocks, summaries, questions, sets}
  files        jsonb not null,                 -- [{path, sha256, bytes}] on the CDN
  old_manifest text not null,
  manifest     text not null,
  ladder       jsonb not null,                 -- {subject, keys: {question: {old, new}}} for v2/brain/<subject>/ladder.json
  ladder_state text not null default 'none' check (ladder_state in ('none', 'forward', 'back', 'ok')),
  state        text not null default 'ready' check (state in ('ready', 'done', 'skipped', 'undone')),
  why          text,
  tries        integer not null default 0,
  loaded_at    timestamptz not null default now(),
  changed_at   timestamptz
);
alter table public.kl_v2_update enable row level security;      -- no policy: functions only
revoke all on public.kl_v2_update from public, anon, authenticated, service_role;
insert into public.app_config (key, value) values ('v2_big_update', '"off"'::jsonb) on conflict (key) do nothing;

-- ---------------------------------------------------------------- small parts
create or replace function public._v2u_switch() returns text language sql stable security definer set search_path = public, pg_temp as $f$
  select coalesce((select c.value #>> '{}' from public.app_config c where c.key = 'v2_big_update'), 'off') $f$;
create or replace function public._v2u_set(p_value text) returns void language sql volatile security definer set search_path = public, pg_temp as $f$
  update public.app_config set value = to_jsonb(p_value) where key = 'v2_big_update' $f$;

create or replace function public._v2u_print(p_module bigint)
returns jsonb language sql stable security definer set search_path = public, pg_temp as $f$
-- fingerprint of every chapter exactly as phones get it, without the revision number
  select coalesce(jsonb_object_agg(z.c, md5((public._content_v2_chapter(p_module, z.c, 0, array['v2']) - 'rev')::text)), '{}'::jsonb) from (
    select l.chapter_ref as c from public.learn_lessons l where l.module_id = p_module and l.v2_state = 'v2'
    union select i.chapter_ref from public.content_v2_items i where i.module_id = p_module and i.v2_state = 'v2') z where z.c is not null $f$;

create or replace function public._v2u_gate()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $f$
-- 90 % of the students active in 7 days are on build 22 or newer (SQL 246 counts; apps that do not report count as old)
declare g jsonb; d date := (now() at time zone 'Africa/Algiers')::date;
begin
  if to_regprocedure('public.slim_build_share(integer, integer)') is null then return jsonb_build_object('ok', false, 'why', 'the counter (SQL 246) is missing'); end if;
  execute 'select public.slim_build_share(22, 7)' into g;
  if extract(month from d) = 6 or (extract(month from d) = 5 and extract(day from d) >= 20) then return g || '{"ok": false, "why": "bac season"}'::jsonb; end if;
  if coalesce((g ->> 'active')::int, 0) < 20 then return coalesce(g, '{}'::jsonb) || '{"ok": false, "why": "fewer than 20 active students"}'::jsonb; end if;
  if coalesce((g ->> 'new')::numeric, 0) < 0.9 * (g ->> 'active')::numeric then return g || '{"ok": false, "why": "fewer than 90 percent have the new app"}'::jsonb; end if;
  return g || '{"ok": true}'::jsonb;
end $f$;

create or replace function public._v2u_close() returns boolean language plpgsql volatile security definer set search_path = public, pg_temp as $f$
-- everything done or skipped, and no brain file waits: the switch becomes "done"
begin
  if public._v2u_switch() <> 'armed' or not exists (select 1 from public.kl_v2_update)
     or exists (select 1 from public.kl_v2_update where state = 'ready' or ladder_state in ('forward', 'back')) then return false; end if;
  perform public._v2u_set('done');
  return true;
end $f$;

create or replace function public.content_fix_summaries(p jsonb)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $f$
-- like content_fix_texts, for the summary of a new-type lesson: {"module_id", "summaries": [{chapter, ref, lang, before, after}]}
declare v_mod bigint := (p ->> 'module_id')::bigint; j jsonb; v_id bigint; v_now text; n int := 0; n_same int := 0;
begin
  for j in select e.value from jsonb_array_elements(coalesce(p -> 'summaries', '[]'::jsonb)) e loop
    if j ->> 'lang' not in ('ar', 'fr', 'en') or coalesce(length(j ->> 'before'), 0) < 1 or coalesce(length(j ->> 'after'), 0) < 1 then raise exception 'bad_text'; end if;
    select li.lesson_id, li.summary into strict v_id, v_now from public.learn_lesson_i18n li join public.learn_lessons l on l.id = li.lesson_id
     where l.module_id = v_mod and l.v2_state is not null and l.chapter_ref = j ->> 'chapter' and l.ref = j ->> 'ref' and li.lang = j ->> 'lang' for update of li;
    if v_now = j ->> 'after' then n_same := n_same + 1; continue; end if;
    if v_now is distinct from j ->> 'before' then raise exception 'text_changed: summary of % is not the text we expect. Nothing changed.', j ->> 'ref'; end if;
    update public.learn_lesson_i18n set summary = j ->> 'after' where lesson_id = v_id and lang = j ->> 'lang';
    insert into public.content_v2_log (file, action, detail) values ('280', 'fix_summary', j || jsonb_build_object('module_id', v_mod, 'v2', true, 'row_id', v_id));
    n := n + 1;
  end loop;
  if n > 0 then update public.content_v2_releases set rev = rev + 1, updated_at = now() where module_id = v_mod; end if;
  return jsonb_build_object('module_id', v_mod, 'summaries', n, 'already', n_same);
end $f$;

-- ---------------------------------------------------------------- our script: load, state, notes
create or replace function public.v2_update_load(p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = public, pg_temp as $f$
-- p = {"md5": fingerprint of body, "body": {...}}. A package is replaced only while the switch is off and its module was never changed.
declare b jsonb := p -> 'body'; m bigint := (p #>> '{body,module_id}')::bigint;
begin
  if public._v2u_switch() <> 'off' then raise exception 'the switch is not off: nothing loaded'; end if;
  if md5(b::text) is distinct from p ->> 'md5' then raise exception 'the package was damaged on the way: nothing loaded'; end if;
  if exists (select 1 from public.kl_v2_update where module_id = m and state in ('done', 'undone')) then raise exception 'module % was already changed: nothing loaded', m; end if;
  insert into public.kl_v2_update as u (module_id, place, base_rev, new_rev, base, new, payload, files, old_manifest, manifest, ladder)
  values (m, (b ->> 'place')::int, (b ->> 'base_rev')::int, (b ->> 'new_rev')::int, b -> 'base', b -> 'new', b -> 'payload', b -> 'files', b ->> 'old_manifest', b ->> 'manifest', b -> 'ladder')
  on conflict (module_id) do update set place = excluded.place, base_rev = excluded.base_rev, new_rev = excluded.new_rev, base = excluded.base, new = excluded.new,
    payload = excluded.payload, files = excluded.files, old_manifest = excluded.old_manifest, manifest = excluded.manifest, ladder = excluded.ladder,
    ladder_state = 'none', state = 'ready', why = null, tries = 0, loaded_at = now();
  return jsonb_build_object('ok', true, 'module_id', m, 'packages', (select count(*) from public.kl_v2_update));
end $f$;

create or replace function public.v2_update_state()
returns jsonb language sql volatile security definer set search_path = public, pg_temp as $f$
  select jsonb_build_object('switch', public._v2u_switch(), 'gate', public._v2u_gate(),
    'rested', not exists (select 1 from public.kl_v2_update where changed_at > now() - interval '20 hours'),
    'modules', coalesce((select jsonb_agg(jsonb_build_object('module_id', u.module_id, 'state', u.state, 'why', u.why, 'tries', u.tries, 'ladder_state', u.ladder_state,
        'manifest', u.manifest, 'files', u.files, 'live', r.rev = u.new_rev and r.cdn_rev = u.new_rev and r.cdn_path = u.manifest and r.state = 'live',
        'ladder', case when u.ladder_state in ('forward', 'back') then u.ladder end) order by u.place)
      from public.kl_v2_update u left join public.content_v2_releases r on r.module_id = u.module_id), '[]'::jsonb)) $f$;

create or replace function public.v2_update_mark(p_module bigint, p_what text, p_why text default null)
returns jsonb language plpgsql volatile security definer set search_path = public, pg_temp as $f$
-- ladder_ok = the brain file is right again; broke = the line broke, 3 times = halted; halt = a check outside the database failed
declare n int;
begin
  if p_what = 'ladder_ok' then update public.kl_v2_update set ladder_state = 'ok' where module_id = p_module and ladder_state in ('forward', 'back');
  elsif p_what = 'broke' then
    update public.kl_v2_update set tries = tries + 1, why = left(p_why, 200) where module_id = p_module returning tries into n;
    if n >= 3 and public._v2u_switch() = 'armed' then perform public._v2u_set('halted'); end if;
  elsif p_what = 'halt' then
    update public.kl_v2_update set why = left(p_why, 200) where module_id = p_module;
    if public._v2u_switch() = 'armed' then perform public._v2u_set('halted'); end if;
  elsif p_what <> 'close' then raise exception 'unknown mark'; end if;
  return jsonb_build_object('closed', public._v2u_close(), 'switch', public._v2u_switch(), 'tries', n);
end $f$;

-- ---------------------------------------------------------------- the change
create or replace function public.v2_update_apply(p_module bigint, p_backup_at timestamptz, p_rehearsal boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = public, pg_temp set statement_timeout = '100s' set lock_timeout = '5s' as $f$
declare u public.kl_v2_update; r public.content_v2_releases; g jsonb; q jsonb; v_err text;
begin
  if not pg_try_advisory_xact_lock(280280) then return '{"ok": false, "code": "busy"}'::jsonb; end if;
  select * into u from public.kl_v2_update where module_id = p_module for update;
  if u.module_id is null then return '{"ok": false, "code": "not_loaded"}'::jsonb; end if;
  if u.state <> 'ready' then return jsonb_build_object('ok', u.state = 'done', 'code', u.state); end if;
  if not p_rehearsal then
    if public._v2u_switch() <> 'armed' then return '{"ok": false, "code": "switch_off"}'::jsonb; end if;
    if p_backup_at is null or p_backup_at < now() - interval '36 hours' or p_backup_at > now() + interval '10 minutes' then return '{"ok": false, "code": "no_backup"}'::jsonb; end if;
    if exists (select 1 from public.kl_v2_update where changed_at > now() - interval '20 hours') then return '{"ok": false, "code": "one_per_night"}'::jsonb; end if;
    g := public._v2u_gate();
    if (g ->> 'ok')::boolean is distinct from true then return jsonb_build_object('ok', false, 'code', 'gate_closed', 'gate', g); end if;
  end if;
  select * into r from public.content_v2_releases where module_id = p_module for update;
  if r.state is distinct from 'live' or r.rev is distinct from u.base_rev or r.cdn_rev is distinct from u.base_rev or r.cdn_path is distinct from u.old_manifest
     or public._v2u_print(p_module) is distinct from u.base then
    if not p_rehearsal then
      update public.kl_v2_update set state = 'skipped', why = 'the lessons are not the ones we prepared for' where module_id = p_module;
      insert into public.content_v2_log (file, action, detail) values ('280', 'skipped', jsonb_build_object('module_id', p_module, 'rev', r.rev));
    end if;
    return jsonb_build_object('ok', false, 'code', 'live_changed', 'closed', public._v2u_close());
  end if;
  q := u.payload || jsonb_build_object('module_id', p_module, 'v2', true);
  begin                                                     -- everything in here happens together or not at all
    if jsonb_array_length(q -> 'texts') + jsonb_array_length(q -> 'blocks') > 0 then perform public.content_fix_texts(jsonb_build_object('module_id', p_module, 'v2', true, 'texts', q -> 'texts', 'blocks', q -> 'blocks')); end if;
    if jsonb_array_length(q -> 'summaries') > 0 then perform public.content_fix_summaries(q); end if;
    if jsonb_array_length(q -> 'questions') + jsonb_array_length(q -> 'sets') > 0 then perform public.content_reorder_options(q); end if;
    if (select x.rev from public.content_v2_releases x where x.module_id = p_module) is distinct from u.new_rev then raise exception 'the revision is not the prepared one'; end if;
    if public._v2u_print(p_module) is distinct from u.new then raise exception 'the result is not the prepared one'; end if;
    perform public.content_v2_cdn_set(p_module, u.new_rev, u.manifest);
    if p_rehearsal then raise exception 'rehearsal' using errcode = 'KLV00'; end if;
    update public.kl_v2_update set state = 'done', why = null, changed_at = now(), ladder_state = 'forward' where module_id = p_module;
    insert into public.content_v2_log (file, action, detail) values ('280', 'big_update', jsonb_build_object('module_id', p_module, 'from', u.base_rev, 'to', u.new_rev));
  exception
    when sqlstate 'KLV00' then return '{"ok": true, "code": "rehearsal"}'::jsonb;
    when lock_not_available or deadlock_detected or serialization_failure then raise;      -- somebody was in the way: all taken back, tomorrow again
    when others then v_err := sqlstate || ' ' || left(sqlerrm, 150);
  end;
  if v_err is not null then
    if not p_rehearsal then update public.kl_v2_update set why = v_err where module_id = p_module; perform public._v2u_set('halted'); end if;
    return jsonb_build_object('ok', false, 'code', 'failed', 'sqlstate', left(v_err, 5));
  end if;
  return jsonb_build_object('ok', true, 'code', 'done', 'rev', u.new_rev, 'closed', public._v2u_close());
end $f$;

-- ---------------------------------------------------------------- only a person, in the SQL editor
create or replace function public.v2_update_arm()
returns text language plpgsql volatile security definer set search_path = public, pg_temp as $f$
declare n int;
begin
  select count(*) into n from public.kl_v2_update;
  if n <> 9 then raise exception 'NOT ARMED: % of 9 packages are loaded.', n; end if;
  if to_regprocedure('public.slim_build_share(integer, integer)') is null then raise exception 'NOT ARMED: SQL 246 has not run, nobody can count the new apps.'; end if;
  if not exists (select 1 from public.kl_v2_update where state = 'ready' or ladder_state in ('forward', 'back')) then raise exception 'NOT ARMED: nothing waits.'; end if;
  update public.kl_v2_update set tries = 0;
  perform public._v2u_set('armed');
  return 'ARMED. Every night: one module, when 90 % of the active students have build 22 or newer.';
end $f$;

create or replace function public.v2_update_undo(p_module bigint)
returns text language plpgsql volatile security definer set search_path = public, pg_temp set statement_timeout = '100s' set lock_timeout = '5s' as $f$
-- the module goes back to exactly the lessons, revision number and files of before; the switch becomes "halted"
declare u public.kl_v2_update; r public.content_v2_releases; p jsonb; l record;
begin
  perform pg_advisory_xact_lock(280280);
  select * into u from public.kl_v2_update where module_id = p_module for update;
  if u.module_id is null or u.state <> 'done' then raise exception 'NOTHING TO UNDO: module % was not changed by this update.', p_module; end if;
  select * into r from public.content_v2_releases where module_id = p_module for update;
  if r.rev <> u.new_rev or public._v2u_print(p_module) is distinct from u.new then raise exception 'UNDO REFUSED: module % was changed again since, or its lessons are only on Cloudflare now. Nothing changed.', p_module; end if;
  select jsonb_build_object('module_id', p_module, 'v2', true, 'blocks', '[]'::jsonb,
    'texts', (select coalesce(jsonb_agg(e.value || jsonb_build_object('before', e.value -> 'after', 'after', e.value -> 'before')), '[]') from jsonb_array_elements(u.payload -> 'texts') e),
    'summaries', (select coalesce(jsonb_agg(e.value || jsonb_build_object('before', e.value -> 'after', 'after', e.value -> 'before')), '[]') from jsonb_array_elements(u.payload -> 'summaries') e),
    'questions', (select coalesce(jsonb_agg(public._v2u_back(e.value)), '[]') from jsonb_array_elements(u.payload -> 'questions') e),
    'sets', (select coalesce(jsonb_agg(e.value || jsonb_build_object('slides', (select jsonb_agg(public._v2u_back(s.value)) from jsonb_array_elements(e.value -> 'slides') s))), '[]') from jsonb_array_elements(u.payload -> 'sets') e)) into p;
  perform public.content_reorder_options(p);
  perform public.content_fix_summaries(p);
  perform public.content_fix_texts(p);
  if jsonb_array_length(u.payload -> 'blocks') > 0 then       -- the note goes back to its place (kept in content_v2_log by 225, same transaction = same time as the change)
    for l in select distinct on (g.detail ->> 'lesson_id', g.detail ->> 'lang') g.detail as d from public.content_v2_log g where g.file = '225' and g.action = 'take_out_note'
                and (g.detail ->> 'module_id')::bigint = p_module and g.detail -> 'v2' = 'true'::jsonb and exists (select 1 from jsonb_array_elements(u.payload -> 'blocks') b where b.value ->> 'block' = g.detail #>> '{block,id}')
              order by g.detail ->> 'lesson_id', g.detail ->> 'lang', g.id desc loop
      update public.learn_lesson_i18n set blocks = jsonb_insert(blocks, array[l.d ->> 'place'], l.d -> 'block') where lesson_id = (l.d ->> 'lesson_id')::bigint and lang = l.d ->> 'lang';
    end loop;
  end if;
  if public._v2u_print(p_module) is distinct from u.base then raise exception 'UNDO REFUSED: the result is not the old version. Nothing changed.'; end if;
  update public.content_v2_releases set rev = u.base_rev where module_id = p_module;      -- phones compare "is it another number?", so going back works
  perform public.content_v2_cdn_set(p_module, u.base_rev, u.old_manifest);
  update public.kl_v2_update set state = 'undone', why = 'undone by a person', ladder_state = 'back' where module_id = p_module;
  insert into public.content_v2_log (file, action, detail) values ('280', 'undo', jsonb_build_object('module_id', p_module, 'from', u.new_rev, 'to', u.base_rev));
  perform public._v2u_set('halted');
  return format('UNDONE: module %s has its old lessons again. The update is halted.', p_module);
end $f$;
create or replace function public._v2u_back(q jsonb)
returns jsonb language sql immutable set search_path = public, pg_temp as $f$
-- one re-ordered question, the other way round
  select q || jsonb_build_object('before', q -> 'after', 'after', q -> 'before', 'old', q -> 'new', 'new', q -> 'old',
    'perm', (select jsonb_agg(x.i - 1 order by x.o::int) from jsonb_array_elements_text(q -> 'perm') with ordinality x(o, i))) $f$;

do $g$
declare f text;
begin
  for f in select oid::regprocedure::text from pg_proc where pronamespace = 'public'::regnamespace
             and (proname like '\_v2u\_%' or proname like 'v2\_update\_%' or proname = 'content_fix_summaries') loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated, service_role';
    if f ~ '(v2_update_load|v2_update_state|v2_update_mark|v2_update_apply|content_fix_summaries)\(' then execute 'grant execute on function ' || f || ' to service_role'; end if;
  end loop;
end $g$;
commit;

select x.*, (x.students_blocked and x.server_ok) as ready from (select
  (select value from public.app_config where key = 'v2_big_update') as switch, (select count(*) from public.kl_v2_update) as packages,
  to_regprocedure('public.slim_build_share(integer, integer)') is not null as counter_ready,
  (not has_table_privilege('anon', 'public.kl_v2_update', 'select') and not has_table_privilege('authenticated', 'public.kl_v2_update', 'select')
   and not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and (proname ~ '^(_v2u_|v2_update_)' or proname = 'content_fix_summaries')
     and (has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute')))) as students_blocked,
  (has_function_privilege('service_role', 'public.v2_update_apply(bigint, timestamptz, boolean)', 'execute') and not has_function_privilege('service_role', 'public.v2_update_arm()', 'execute')
   and not has_function_privilege('service_role', 'public.v2_update_undo(bigint)', 'execute')) as server_ok) x;
