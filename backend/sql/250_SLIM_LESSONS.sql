-- 250_SLIM_LESSONS.sql  (founder + advisor 26 Dec 2026: lesson drawings and long texts leave the database, one module per night)
--
-- What it does: the functions of skill A (slim_lessons). Creating them changes NO lesson; the switch is off (SQL 246).
--   Later, at night, and only when every check passed, the drawings and long texts of ONE new-type (V2) module are replaced by a small link
--   {"_r2": {"sha256", "bytes"}}. The full text is then in three places: the archive file (checked), the phone files on Cloudflare (checked), the
--   nightly backups. No row is deleted. Titles, questions, options, right answers, cards, ids, exams of the old type: all stay as they are.
--   App 1.4.2 (build 22) and newer read V2 lessons only from Cloudflare, so nothing changes for them.
--   * kl_slim_modules : which module is slim now.          * kl_slim_back : a waiting room for the undo, empty the rest of the time.
--   * Guards (triggers): the content of a slim module cannot be edited, imported, published or taken off Cloudflare by any tool. First the undo,
--     then the work, then it gets slim again by itself. Hiding a card or question after reports still works.
--   * get_my_content_v2 (builds 18 to 21) answers "not_available" for a slim module: these phones keep the lessons they have, or show the old type.
--   * content_v2_export refuses a slim module, so no half lesson can be published.
-- Gate, checked again inside the database at the moment of the change: 90 % of the students of 7 days on build 22 or newer; for a module that has no
--   old type (French, TM maths, philosophy, technology ...) 98 % of the students of 30 days, because an older app would show it empty.
-- STOPS (changes nothing) if 246 has not run or a live function is not the known text.
-- Safe to run twice. Test: 251_TEST_SLIM_LESSONS.sql. Rollback: 250_ROLLBACK_SLIM_LESSONS.sql (refuses while a module is slim).
-- Expected result: slim_now = 0 | guards = 11 | readers_ok = true | students_blocked = true | ready = true
begin;
set local lock_timeout = '5s';

do $s$
declare r record; h text;
begin
  if to_regprocedure('public._slim_guard(uuid, text, text)') is null then raise exception '250 STOPPED: run 246 first. Nothing changed.'; end if;
  if to_regclass('public.content_v2_releases') is null then raise exception '250 STOPPED: the lesson tables are not here. Nothing changed.'; end if;
  for r in select * from (values
      ('get_my_content_v2', 'd8c697d4f0fa9af50a6660b5f520e593', 'if public._slim_is(p_module, ''v2'')'),
      ('content_v2_export', '592c1963e6c4eedbfa1727e3e233d224', 'perform public._slim_stop(p_module, ''v2'');')) x(f, md5, mark) loop
    select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.f;
    if h is distinct from r.md5 and not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.f and position(r.mark in p.prosrc) > 0) then
      raise exception '250 STOPPED: % is not the known text (md5 %). Nothing changed. Send this line to Claude.', r.f, h; end if;
  end loop;
end $s$;

create table if not exists public.kl_slim_modules (
  module_id bigint not null references public.study_modules(id),
  part      text not null check (part in ('v2', 'v1')),
  unit      text not null,
  cells     int not null,
  bytes     bigint not null,
  at        timestamptz not null default now(),
  primary key (module_id, part)
);
create table if not exists public.kl_slim_back (
  unit text not null, t text not null, k text not null, c text not null, x text not null,
  primary key (unit, t, k, c)
);
alter table public.kl_slim_modules enable row level security;
alter table public.kl_slim_back enable row level security;
revoke all on public.kl_slim_modules, public.kl_slim_back from public, anon, authenticated, service_role;

create or replace function public._slim_is(p_module bigint, p_part text)
returns boolean language sql stable security definer set search_path = pg_catalog, pg_temp as $f$
  select exists (select 1 from public.kl_slim_modules m where m.module_id = p_module and m.part = p_part)
$f$;

create or replace function public._slim_stop(p_module bigint, p_part text)
returns void language plpgsql stable security definer set search_path = pg_catalog, pg_temp as $f$
-- for functions that give out or change full lessons
begin
  if public._slim_is(p_module, p_part) then
    raise exception 'content_on_cdn: the lessons of module % are on Cloudflare only. Put them back first (undo tool of the autopilot).', p_module; end if;
end $f$;

create or replace function public._slim_sha(p_text text)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $f$ select encode(sha256(convert_to(p_text, 'UTF8')), 'hex') $f$;

create or replace function public._slim_lesson_unit(p_unit text, out module bigint, out part text, out rev int)
returns record language plpgsql immutable set search_path = pg_catalog, pg_temp as $f$
-- '3001/v2/r11' = module, kind of lessons, revision. A new revision is a new unit: after an undo + correction + publish it can get slim again.
begin
  if p_unit is null or p_unit !~ '^[0-9]{1,9}/v[12]/r[0-9]{1,9}$' then perform public._slim_no('KL007', 'unknown unit'); end if;
  module := split_part(p_unit, '/', 1)::bigint; part := split_part(p_unit, '/', 2); rev := substr(split_part(p_unit, '/', 3), 2)::int;
end $f$;

create or replace function public._slim_cells(p_module bigint, p_part text)
returns table (t text, k text, c text, x jsonb) language plpgsql stable security definer set search_path = pg_catalog, pg_temp as $f$
-- THE allowed list: which column of which row may become a link. Only what the phones get from Cloudflare (live, not hidden), only 500 bytes or more.
-- Not here on purpose: learn_exam_papers (the server computes exam marks from it), cards, questions, options, titles, sets of the old type.
begin
  if p_part = 'v2' then
    return query
      select 'i18n', i.lesson_id || '/' || i.lang, 'blocks', i.blocks from public.learn_lesson_i18n i join public.learn_lessons l on l.id = i.lesson_id
       where l.module_id = p_module and l.v2_state = 'v2' and pg_column_size(i.blocks) >= 500 and not i.blocks ? '_r2'
      union all
      select 'card', d.id::text, 'figure', d.figure from public.learn_cards d join public.learn_lessons l on l.id = d.lesson_id
       where l.module_id = p_module and l.v2_state = 'v2' and not d.hidden and d.v2_state <> 'v2_removed' and pg_column_size(d.figure) >= 500 and not d.figure ? '_r2'
      union all
      select 'question', q.id::text, y.c, y.x from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
        cross join lateral (values ('figure', q.figure), ('option_figures', q.option_figures)) y(c, x)
       where l.module_id = p_module and l.v2_state = 'v2' and not q.hidden and q.v2_state <> 'v2_removed' and pg_column_size(y.x) >= 500 and not y.x ? '_r2'
      union all
      select 'item', i.kind || '/' || i.ref, 'body', i.body from public.content_v2_items i
       where i.module_id = p_module and i.v2_state = 'v2' and pg_column_size(i.body) >= 500 and not i.body ? '_r2';
  elsif p_part = 'v1' then
    return query
      select 'i18n', i.lesson_id || '/' || i.lang, 'blocks', i.blocks from public.learn_lesson_i18n i join public.learn_lessons l on l.id = i.lesson_id
       where l.module_id = p_module and l.v2_state is null and l.status = 'published' and pg_column_size(i.blocks) >= 500 and not i.blocks ? '_r2'
      union all
      select 'practice', p.id::text, y.c, y.x from public.learn_practice p
        cross join lateral (values ('statement', p.statement), ('figure', p.figure), ('table_data', p.table_data), ('parts', p.parts)) y(c, x)
       where p.module_id = p_module and p.status = 'published' and not p.hidden and pg_column_size(y.x) >= 500 and not y.x ? '_r2';
  end if;
end $f$;

create or replace function public._slim_line(p_t text, p_k text, p_c text, p_x jsonb)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $f$ select jsonb_build_array(p_t, p_k, p_c, p_x::text)::text $f$;

create or replace function public._slim_lesson_rest(p_module bigint, p_part text)
returns text language sql stable security definer set search_path = pg_catalog, pg_temp set timezone = 'UTC' as $f$
-- one checksum of everything that must NOT change when a module gets slim or comes back
  select public._slim_sha(coalesce(string_agg(h, '' order by h collate "C"), '')) from (
    select md5('l' || to_jsonb(l)::text) as h from public.learn_lessons l where l.module_id = p_module and (l.v2_state is not null) = (p_part = 'v2')
    union all select md5('i' || (to_jsonb(i) - 'blocks')::text) from public.learn_lesson_i18n i join public.learn_lessons l on l.id = i.lesson_id where l.module_id = p_module and (l.v2_state is not null) = (p_part = 'v2')
    union all select md5('c' || (to_jsonb(d) - 'figure')::text) from public.learn_cards d join public.learn_lessons l on l.id = d.lesson_id where l.module_id = p_module and (l.v2_state is not null) = (p_part = 'v2')
    union all select md5('q' || (to_jsonb(q) - 'figure' - 'option_figures')::text) from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id where l.module_id = p_module and (l.v2_state is not null) = (p_part = 'v2')
    union all select md5('b' || (to_jsonb(b) - 'body')::text) from public.content_v2_items b where p_part = 'v2' and b.module_id = p_module
    union all select md5('p' || (to_jsonb(p) - 'statement' - 'figure' - 'table_data' - 'parts')::text) from public.learn_practice p where p_part = 'v1' and p.module_id = p_module
    union all select md5('r' || to_jsonb(r)::text) from public.content_v2_releases r where r.module_id = p_module
    union all select md5('v' || to_jsonb(v)::text) from public.module_content_versions v where v.module_id = p_module) z
$f$;

create or replace function public._slim_lesson_gate(p_skill text, p_module bigint)
returns text language plpgsql stable security definer set search_path = pg_catalog, pg_temp as $f$
-- null = this module may get slim now; else the reason, in words that are safe for a public log
declare r public.content_v2_releases; v public.module_content_versions; v_share numeric;
begin
  select * into r from public.content_v2_releases x where x.module_id = p_module;
  select * into v from public.module_content_versions x where x.module_id = p_module;
  if r.module_id is null or r.state <> 'live' or r.cdn_path is null or r.cdn_rev is distinct from r.rev then return 'new lessons are not complete on Cloudflare'; end if;
  if coalesce((select s.value #>> '{}' from public.content_v2_settings s where s.key = 'cdn_percent'), '0') <> '100'
     or coalesce((select s.value #>> '{}' from public.content_v2_settings s where s.key = 'cdn_min_build'), '999') <> '22' then return 'Cloudflare lessons are not open for everybody'; end if;
  if p_skill = 'slim_lessons' then
    v_share := (public.slim_build_share(22, 7) ->> 'share')::numeric;
    if v_share is null or v_share < 0.90 then return 'under 90 % on build 22'; end if;
    if v.cdn_path is null or v.cdn_version is distinct from v.version or not exists (select 1 from public.learn_lessons l where l.module_id = p_module and l.v2_state is null and l.status = 'published') then
      v_share := (public.slim_build_share(22, 30) ->> 'share')::numeric;
      if v_share is null or v_share < 0.98 then return 'only new lessons: waits for 98 % on build 22'; end if;
    end if;
    return null;
  elsif p_skill = 'slim_old_v1' then
    if (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('get_module_manifest', 'get_practice', 'get_lesson_bundle', 'get_module_bundle', 'cdn_module_export') and p.prosrc ~ '_slim_(stop|open)\(') <> 5 then
      return 'SQL 252 has not run'; end if;                                                        -- the old readers would give half a lesson
    v_share := (public.slim_build_share(22, 30) ->> 'share')::numeric;
    if v_share is null or v_share < 0.98 then return 'under 98 % on build 22 (30 days)'; end if;
    if v.cdn_path is null or v.cdn_version is distinct from v.version then return 'old lessons are not complete on Cloudflare'; end if;
    if coalesce((select c.value #>> '{}' from public.app_config c where c.key = 'cdn_percent'), '0') <> '100' then return 'Cloudflare lessons are not open for everybody'; end if;
    return null;
  end if;
  return 'unknown skill';
end $f$;

create or replace function public.slim_lesson_ready(p_skill text)
returns setof jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set statement_timeout = '5min' as $f$
-- report: every module that is not slim yet: {"unit", "rows" = links to make, "bytes" = size in the database now, "why" = reason it waits, null = ready}. Changes nothing.
declare v_part text := case p_skill when 'slim_lessons' then 'v2' when 'slim_old_v1' then 'v1' end;
begin
  if v_part is null then perform public._slim_no('KL007', 'unknown skill'); end if;
  return query
    select jsonb_build_object('unit', r.module_id || '/' || v_part || '/r' || coalesce(case v_part when 'v2' then r.rev else v.version end, 0), 'rows', z.n, 'bytes', z.b, 'why', public._slim_lesson_gate(p_skill, r.module_id))
      from public.content_v2_releases r left join public.module_content_versions v on v.module_id = r.module_id
      cross join lateral (select count(*) as n, coalesce(sum(pg_column_size(y.x)), 0) as b from public._slim_cells(r.module_id, v_part) y) z
     where not public._slim_is(r.module_id, v_part) and z.n > 0
     order by z.b, r.module_id;       -- the smallest module first: the first night is the smallest risk
end $f$;

create or replace function public.slim_lesson_lines(p_token uuid, p_skill text, p_unit text)
returns setof text language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set timezone = 'UTC' set statement_timeout = '10min' as $f$
-- first line {..} = facts; lines [table, key, column, exact text] = what goes into the archive; lines ["=", ...] = short texts, only to compare with Cloudflare
declare u record; v_why text;
begin
  perform public._slim_run(p_token, 'live');
  select * into u from public._slim_lesson_unit(p_unit);
  if (p_skill, u.part) not in (('slim_lessons', 'v2'), ('slim_old_v1', 'v1')) then perform public._slim_no('KL007', 'unit of another skill'); end if;
  if not public._slim_on(p_skill) then perform public._slim_no('KL002', 'switched off or halted'); end if;
  v_why := public._slim_lesson_gate(p_skill, u.module);
  if v_why is not null or public._slim_is(u.module, u.part) then perform public._slim_no('KL009', 'this module may not get slim now'); end if;
  return query select jsonb_build_object('rows', count(*), 'bytes', coalesce(sum(y.b), 0), 'sum_lines', public._slim_sha(string_agg(y.h, '' order by y.h collate "C")), 'rest', public._slim_lesson_rest(u.module, u.part),
      'path', case u.part when 'v2' then (select r.cdn_path from public.content_v2_releases r where r.module_id = u.module) else (select v.cdn_path from public.module_content_versions v where v.module_id = u.module) end)::text
    from (select public._slim_sha(public._slim_line(z.t, z.k, z.c, z.x)) as h, pg_column_size(z.x) as b from public._slim_cells(u.module, u.part) z) y;
  return query select public._slim_line(z.t, z.k, z.c, z.x) from public._slim_cells(u.module, u.part) z;
  return query select jsonb_build_array('=', 'i18n', i.lesson_id || '/' || i.lang, jsonb_build_object('title', i.title, 'summary', i.summary))::text
    from public.learn_lesson_i18n i join public.learn_lessons l on l.id = i.lesson_id where l.module_id = u.module and case u.part when 'v2' then l.v2_state = 'v2' else l.v2_state is null and l.status = 'published' end;
  return query select jsonb_build_array('=', 'card', d.id || '/' || i.lang, jsonb_build_object('front', i.front, 'back', i.back))::text
    from public.learn_card_i18n i join public.learn_cards d on d.id = i.card_id join public.learn_lessons l on l.id = d.lesson_id
   where l.module_id = u.module and not d.hidden and d.v2_state is distinct from 'v2_removed' and case u.part when 'v2' then l.v2_state = 'v2' else l.v2_state is null and l.status = 'published' end;
  return query select jsonb_build_array('=', 'question', q.id || '/' || i.lang, jsonb_build_object('prompt', i.prompt, 'options', i.options, 'explanation', i.explanation, 'correct_index', q.correct_index))::text
    from public.learn_question_i18n i join public.learn_questions q on q.id = i.question_id join public.learn_lessons l on l.id = q.lesson_id
   where l.module_id = u.module and not q.hidden and q.v2_state is distinct from 'v2_removed' and case u.part when 'v2' then l.v2_state = 'v2' else l.v2_state is null and l.status = 'published' end;
end $f$;

create or replace function public.slim_lesson_change(p_token uuid, p_skill text, p_unit text, p_rest text)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set timezone = 'UTC' set lock_timeout = '5s' set statement_timeout = '10min' as $f$
-- ONE module, all or nothing. p_rest = the checksum of everything else, from the moment the archive was made.
declare s public.kl_slim_steps; u record; v_why text; n bigint; h text; b bigint; m bigint; v_n bigint;
begin
  s := public._slim_guard(p_token, p_skill, p_unit);
  select * into u from public._slim_lesson_unit(p_unit);
  if (p_skill, u.part) not in (('slim_lessons', 'v2'), ('slim_old_v1', 'v1')) then perform public._slim_no('KL007', 'unit of another skill'); end if;
  perform 1 from public.content_v2_releases r where r.module_id = u.module for update;
  perform 1 from public.module_content_versions v where v.module_id = u.module for update;
  v_why := public._slim_lesson_gate(p_skill, u.module);
  if v_why is not null then perform public._slim_no('KL009', v_why); end if;
  if public._slim_is(u.module, u.part) then perform public._slim_no('KL006', 'already slim'); end if;
  if u.rev is distinct from (case u.part when 'v2' then (select r.rev from public.content_v2_releases r where r.module_id = u.module) else (select v.version from public.module_content_versions v where v.module_id = u.module) end) then
    perform public._slim_no('KL006', 'another revision'); end if;
  if s.rows_n < 1 or p_rest is distinct from public._slim_lesson_rest(u.module, u.part) then perform public._slim_no('KL006', 'something else of this module changed'); end if;

  perform set_config('kampus.slim', p_unit, true);                        -- opens the guards below for this transaction only
  create temp table kl_slim_now on commit drop as
    select z.t, z.k, z.c, public._slim_sha(public._slim_line(z.t, z.k, z.c, z.x)) as h, pg_column_size(z.x) as b,
           jsonb_build_object('_r2', jsonb_build_object('sha256', public._slim_sha(z.x::text), 'bytes', octet_length(z.x::text))) as link from public._slim_cells(u.module, u.part) z;
  select count(*), public._slim_sha(string_agg(z.h, '' order by z.h collate "C")), sum(z.b) into n, h, b from pg_temp.kl_slim_now z;
  if n <> s.rows_n or h is distinct from s.sum_lines then perform public._slim_no('KL006', 'the lessons are not the lessons in the archive: nothing changed'); end if;

  m := public._slim_lesson_write('kl_slim_now');
  if m <> n then perform public._slim_no('KL006', 'another number of rows changed'); end if;
  insert into public.kl_slim_modules (module_id, part, unit, cells, bytes) values (u.module, u.part, p_unit, n, b);
  drop table pg_temp.kl_slim_now;
  select count(*) into v_n from public._slim_cells(u.module, u.part);
  if v_n <> 0 or p_rest is distinct from public._slim_lesson_rest(u.module, u.part) then perform public._slim_no('KL006', 'the result is not as expected: nothing changed'); end if;
  perform set_config('kampus.slim', '', true);
  perform public._slim_changed(s.id, jsonb_build_object('links', n, 'rest', p_rest));
  return jsonb_build_object('ok', true, 'links', n, 'bytes', b);
end $f$;

create or replace function public._slim_lesson_write(p_from text)
returns bigint language plpgsql volatile security definer set search_path = pg_catalog, pg_temp as $f$
-- writes the column "link" of the temporary list (t, k, c, link) into the five allowed places; gives the number of cells
declare n bigint := 0; m bigint;
begin
  if p_from <> 'kl_slim_now' then perform public._slim_no('KL007', 'unknown list'); end if;
  update public.learn_lesson_i18n i set blocks = z.link from pg_temp.kl_slim_now z where z.t = 'i18n' and z.c = 'blocks' and i.lesson_id = split_part(z.k, '/', 1)::bigint and i.lang = split_part(z.k, '/', 2);
  get diagnostics m = row_count; n := n + m;
  update public.learn_cards d set figure = z.link from pg_temp.kl_slim_now z where z.t = 'card' and z.c = 'figure' and d.id = z.k::bigint;
  get diagnostics m = row_count; n := n + m;
  update public.learn_questions q set figure = z.link from pg_temp.kl_slim_now z where z.t = 'question' and z.c = 'figure' and q.id = z.k::bigint;
  get diagnostics m = row_count; n := n + m;
  update public.learn_questions q set option_figures = z.link from pg_temp.kl_slim_now z where z.t = 'question' and z.c = 'option_figures' and q.id = z.k::bigint;
  get diagnostics m = row_count; n := n + m;
  update public.content_v2_items b set body = z.link from pg_temp.kl_slim_now z where z.t = 'item' and z.c = 'body' and b.module_id = (select x.module from public._slim_lesson_unit(current_setting('kampus.slim')) x)
     and b.kind = split_part(z.k, '/', 1) and b.ref = substr(z.k, strpos(z.k, '/') + 1);
  get diagnostics m = row_count; n := n + m;
  update public.learn_practice p set statement = coalesce(z.a, p.statement), figure = coalesce(z.f, p.figure), table_data = coalesce(z.d, p.table_data), parts = coalesce(z.p, p.parts)
    from (select y.k, max(y.link::text) filter (where y.c = 'statement')::jsonb as a, max(y.link::text) filter (where y.c = 'figure')::jsonb as f,
                 max(y.link::text) filter (where y.c = 'table_data')::jsonb as d, max(y.link::text) filter (where y.c = 'parts')::jsonb as p from pg_temp.kl_slim_now y where y.t = 'practice' group by y.k) z
   where p.id = z.k::bigint;
  get diagnostics m = row_count;
  if m <> (select count(distinct z.k) from pg_temp.kl_slim_now z where z.t = 'practice') then perform public._slim_no('KL006', 'an exercise is missing'); end if;
  return n + (select count(*) from pg_temp.kl_slim_now z where z.t = 'practice');
end $f$;

create or replace function public.slim_lesson_links(p_unit text)
returns setof jsonb language plpgsql stable security definer set search_path = pg_catalog, pg_temp set statement_timeout = '5min' as $f$
-- the links of one slim module: [table, key, column, sha256, bytes]. No lesson text.
declare u record;
begin
  select * into u from public._slim_lesson_unit(p_unit);
  return query select jsonb_build_array(z.t, z.k, z.c, z.x #>> '{_r2,sha256}', (z.x #>> '{_r2,bytes}')::bigint) from (
      select 'i18n', i.lesson_id || '/' || i.lang, 'blocks', i.blocks from public.learn_lesson_i18n i join public.learn_lessons l on l.id = i.lesson_id where l.module_id = u.module and (l.v2_state is not null) = (u.part = 'v2')
      union all select 'card', d.id::text, 'figure', d.figure from public.learn_cards d join public.learn_lessons l on l.id = d.lesson_id where l.module_id = u.module and (l.v2_state is not null) = (u.part = 'v2')
      union all select 'question', q.id::text, y.c, y.x from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id cross join lateral (values ('figure', q.figure), ('option_figures', q.option_figures)) y(c, x)
        where l.module_id = u.module and (l.v2_state is not null) = (u.part = 'v2')
      union all select 'item', b.kind || '/' || b.ref, 'body', b.body from public.content_v2_items b where u.part = 'v2' and b.module_id = u.module
      union all select 'practice', p.id::text, y.c, y.x from public.learn_practice p cross join lateral (values ('statement', p.statement), ('figure', p.figure), ('table_data', p.table_data), ('parts', p.parts)) y(c, x)
        where u.part = 'v1' and p.module_id = u.module) z(t, k, c, x) where z.x ? '_r2';
end $f$;

create or replace function public.slim_lesson_put(p_token uuid, p_unit text, p_rows jsonb, p_first boolean default false)
returns bigint language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set statement_timeout = '10min' as $f$
-- undo, part 1: brings the texts [[table, key, column, exact text], ...] into the waiting room, some MB per call. No lesson changes here.
begin
  perform public._slim_run(p_token, 'undo');
  perform public._slim_lesson_unit(p_unit);
  if p_first then delete from public.kl_slim_back; end if;
  insert into public.kl_slim_back (unit, t, k, c, x) select p_unit, r.v ->> 0, r.v ->> 1, r.v ->> 2, (r.v ->> 3)::jsonb::text from jsonb_array_elements(p_rows) r(v)
    on conflict (unit, t, k, c) do update set x = excluded.x;
  return (select count(*) from public.kl_slim_back b where b.unit = p_unit);
end $f$;

create or replace function public.slim_lesson_restore(p_token uuid, p_skill text, p_unit text)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set timezone = 'UTC' set lock_timeout = '5s' set statement_timeout = '10min' as $f$
-- undo, part 2: ONE module back, all or nothing: every text must have exactly the checksum of its link
declare s public.kl_slim_steps; u record; n bigint; m bigint; h text; v_rest text;
begin
  s := public._slim_undo_guard(p_token, p_skill, p_unit);
  select * into u from public._slim_lesson_unit(p_unit);
  if (p_skill, u.part) not in (('slim_lessons', 'v2'), ('slim_old_v1', 'v1')) then perform public._slim_no('KL007', 'unit of another skill'); end if;
  perform 1 from public.kl_slim_modules m where m.module_id = u.module and m.part = u.part and m.unit = p_unit for update;
  if not found then perform public._slim_no('KL006', 'this module is not slim'); end if;
  select count(*), count(*) filter (where b.x is not null and public._slim_sha(b.x) = l.v ->> 3 and octet_length(b.x) = (l.v ->> 4)::bigint) into n, m
    from public.slim_lesson_links(p_unit) l(v) left join public.kl_slim_back b on b.unit = p_unit and b.t = l.v ->> 0 and b.k = l.v ->> 1 and b.c = l.v ->> 2;
  if n <> s.rows_n or m <> n or (select count(*) from public.kl_slim_back b where b.unit = p_unit) <> n then perform public._slim_no('KL006', 'the texts are not complete: nothing put back'); end if;
  v_rest := public._slim_lesson_rest(u.module, u.part);

  perform set_config('kampus.slim', p_unit, true);
  create temp table kl_slim_now on commit drop as select b.t, b.k, b.c, b.x::jsonb as link from public.kl_slim_back b where b.unit = p_unit;
  if public._slim_lesson_write('kl_slim_now') <> n then perform public._slim_no('KL006', 'another number of rows changed'); end if;
  drop table pg_temp.kl_slim_now;
  delete from public.kl_slim_modules x where x.module_id = u.module and x.part = u.part;
  if exists (select 1 from public.slim_lesson_links(p_unit)) or v_rest is distinct from public._slim_lesson_rest(u.module, u.part) then perform public._slim_no('KL006', 'the result is not as expected: nothing put back'); end if;
  perform set_config('kampus.slim', '', true);
  delete from public.kl_slim_back b where b.unit = p_unit;
  perform public._slim_undone(s.id, jsonb_build_object('put_back', n));
  return jsonb_build_object('ok', true, 'put_back', n);
end $f$;

create or replace function public.slim_lesson_check(p_unit text)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, pg_temp set statement_timeout = '5min' as $f$
-- after the change: what is there now (numbers only)
declare u record;
begin
  select * into u from public._slim_lesson_unit(p_unit);
  return jsonb_build_object('slim', exists (select 1 from public.kl_slim_modules m where m.module_id = u.module and m.part = u.part and m.unit = p_unit),
    'links', (select count(*) from public.slim_lesson_links(p_unit)), 'left', (select count(*) from public._slim_cells(u.module, u.part)),
    'path', case u.part when 'v2' then (select r.cdn_path from public.content_v2_releases r where r.module_id = u.module) else (select v.cdn_path from public.module_content_versions v where v.module_id = u.module) end);
end $f$;

create or replace function public.slim_lesson_pack(p_token uuid, p_table text)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set lock_timeout = '3s' set statement_timeout = '3min' as $f$
-- Postgres keeps freed room inside the table. This writes one lesson table anew without the empty room (cluster on its own key) and so gives the room back.
-- Nobody can read this table meanwhile (seconds). Only when it gives back 5 MB or more, only 01:00 to 06:00 in Algiers. No row and no value changes: count + checksum before = after.
declare v_before bigint; v_live bigint; a record; b record; v_h int := extract(hour from now() at time zone 'Africa/Algiers'); q text;
begin
  perform public._slim_run(p_token, 'live');
  if not (public._slim_on('slim_lessons') or public._slim_on('slim_old_v1')) then perform public._slim_no('KL002', 'switched off or halted'); end if;
  if p_table is null or p_table not in ('learn_lesson_i18n', 'content_v2_items', 'learn_practice') then perform public._slim_no('KL007', 'this table is not in the list'); end if;
  v_before := pg_total_relation_size(format('public.%I', p_table)::regclass);
  execute format('select coalesce(sum(pg_column_size(t.*)), 0) from only public.%I t', p_table) into v_live;
  if v_before - v_live * 1.35 < 5 * 1048576 then return jsonb_build_object('done', false, 'why', 'little to win'); end if;
  if v_h not between 1 and 5 then return jsonb_build_object('done', false, 'why', 'only at night'); end if;
  execute format('lock table only public.%I in access exclusive mode', p_table);
  q := format('select count(*) as n, sum(hashtextextended(t::text, 0)::numeric) as h from only public.%I t', p_table);
  execute q into a;
  execute format('cluster public.%I using %I', p_table, (select c.relname from pg_index i join pg_class c on c.oid = i.indexrelid where i.indrelid = format('public.%I', p_table)::regclass and i.indisprimary));
  execute format('alter table public.%I set without cluster', p_table);
  execute q into b;
  if a is distinct from b then perform public._slim_no('KL006', 'the table is not the same: nothing changed'); end if;
  return jsonb_build_object('done', true, 'mb_before', round(v_before / 1048576.0, 1), 'mb_after', round(pg_total_relation_size(format('public.%I', p_table)::regclass) / 1048576.0, 1));
end $f$;

-- ---------------------------------------------------------------- guards: a slim module cannot be changed by any tool
create or replace function public._slim_keep()
returns trigger language plpgsql security definer set search_path = pg_catalog, pg_temp as $f$
declare r jsonb; o jsonb; v_mod bigint; v_part text;
begin
  if coalesce(current_setting('kampus.slim', true), '') <> '' then return coalesce(new, old); end if;           -- the slim functions themselves
  if not exists (select 1 from public.kl_slim_modules) then return coalesce(new, old); end if;                   -- nothing is slim: as always
  if tg_table_name = 'content_v2_items' then v_mod := (case when tg_op = 'DELETE' then old else new end).module_id; v_part := 'v2';
  elsif tg_table_name = 'learn_practice' then v_mod := (case when tg_op = 'DELETE' then old else new end).module_id; v_part := 'v1';
  else
    r := to_jsonb(case when tg_op = 'DELETE' then old else new end);
    if tg_table_name = 'learn_lessons' then
      v_mod := (r ->> 'module_id')::bigint; v_part := case when r ->> 'v2_state' is null then 'v1' else 'v2' end;
    else
      select l.module_id, case when l.v2_state is null then 'v1' else 'v2' end into v_mod, v_part from public.learn_lessons l where l.id = coalesce((r ->> 'lesson_id')::bigint,
        (select d.lesson_id from public.learn_cards d where d.id = (r ->> 'card_id')::bigint), (select q.lesson_id from public.learn_questions q where q.id = (r ->> 'question_id')::bigint));
    end if;
  end if;
  if not public._slim_is(v_mod, v_part) then return coalesce(new, old); end if;
  if tg_op = 'UPDATE' then                                                                                      -- hiding after reports stays possible
    r := to_jsonb(new) - 'hidden' - 'updated_at'; o := to_jsonb(old) - 'hidden' - 'updated_at';
    if r = o then return new; end if;
  end if;
  perform public._slim_stop(v_mod, v_part);
  return null;
end $f$;

create or replace function public._slim_keep_release()
returns trigger language plpgsql security definer set search_path = pg_catalog, pg_temp as $f$
-- the Cloudflare files are now what phones live on: they cannot be switched off or exchanged while a module is slim
begin
  if tg_table_name = 'content_v2_settings' then
    if old.key in ('cdn_percent', 'cdn_min_build') and (tg_op = 'DELETE' or new.value is distinct from old.value or new.key <> old.key) and exists (select 1 from public.kl_slim_modules m where m.part = 'v2') then
      raise exception 'content_on_cdn: some modules are only on Cloudflare, so this cannot be switched off. Put them back first (undo tool of the autopilot).'; end if;
  elsif tg_op = 'DELETE' then perform public._slim_stop(old.module_id, 'v2');
  elsif (new.module_id, new.rev, new.state, new.cdn_path, new.cdn_rev) is distinct from (old.module_id, old.rev, old.state, old.cdn_path, old.cdn_rev) then perform public._slim_stop(old.module_id, 'v2');
  end if;
  return coalesce(new, old);
end $f$;

create or replace function public._slim_keep_version()
returns trigger language plpgsql security definer set search_path = pg_catalog, pg_temp as $f$
-- old-type lessons: the version decides whether phones read Cloudflare or the database
begin
  if coalesce(current_setting('kampus.slim', true), '') <> '' then return null; end if;                          -- slimming and undo never raise the version: no phone downloads again
  if public._slim_is(old.module_id, 'v1') then
    if (new.module_id, new.cdn_path, new.cdn_version) is distinct from (old.module_id, old.cdn_path, old.cdn_version) then perform public._slim_stop(old.module_id, 'v1'); end if;
    new.version := old.version; new.updated_at := old.updated_at;                                                 -- a hidden card must not send phones to the database
  end if;
  return new;
end $f$;

do $t$
declare t text;
begin
  foreach t in array array['learn_lessons', 'learn_lesson_i18n', 'learn_cards', 'learn_card_i18n', 'learn_questions', 'learn_question_i18n', 'learn_practice', 'content_v2_items'] loop
    if not exists (select 1 from pg_trigger where tgrelid = format('public.%I', t)::regclass and tgname = 'trg_slim_keep') then
      execute format('create trigger trg_slim_keep before insert or update or delete on public.%I for each row execute function public._slim_keep()', t); end if;
  end loop;
  foreach t in array array['content_v2_releases', 'content_v2_settings'] loop
    if not exists (select 1 from pg_trigger where tgrelid = format('public.%I', t)::regclass and tgname = 'trg_slim_keep') then
      execute format('create trigger trg_slim_keep before update or delete on public.%I for each row execute function public._slim_keep_release()', t); end if;
  end loop;
  if not exists (select 1 from pg_trigger where tgrelid = 'public.module_content_versions'::regclass and tgname = 'trg_slim_keep') then
    create trigger trg_slim_keep before update on public.module_content_versions for each row execute function public._slim_keep_version(); end if;
  for t in select tgrelid::regclass::text from pg_trigger where tgname = 'trg_slim_keep' and tgenabled = 'D' loop execute 'alter table ' || t || ' enable trigger trg_slim_keep'; end loop;   -- after a rollback
end $t$;

-- ---------------------------------------------------------------- the two readers of the new lessons: one line more in each
do $p$
declare r record; v_def text; v_new text;
begin
  for r in select * from (values
      ('get_my_content_v2(bigint, text)', 'if not (p_module = any(v_mods)) or v_rel.module_id is null', 'if public._slim_is(p_module, ''v2'') or not (p_module = any(v_mods)) or v_rel.module_id is null'),
      ('content_v2_export(bigint, text)', 'if p_chapter is not null then return', 'perform public._slim_stop(p_module, ''v2'');' || chr(10) || '  if p_chapter is not null then return')) x(f, a, b) loop
    v_def := replace(pg_get_functiondef(to_regprocedure('public.' || r.f)), chr(13), '');
    if position(r.b in v_def) > 0 then continue; end if;
    v_new := replace(v_def, r.a, r.b);
    if length(v_new) - length(v_def) <> length(r.b) - length(r.a) then raise exception '250 STOPPED: % has another shape. Nothing changed.', r.f; end if;
    execute v_new;
  end loop;
end $p$;

do $g$
declare f text; r text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('_slim_is', '_slim_stop', '_slim_sha', '_slim_lesson_unit', '_slim_cells', '_slim_line', '_slim_lesson_rest',
      '_slim_lesson_gate', '_slim_lesson_write', '_slim_keep', '_slim_keep_release', '_slim_keep_version', 'slim_lesson_ready', 'slim_lesson_lines', 'slim_lesson_change', 'slim_lesson_links', 'slim_lesson_put', 'slim_lesson_restore',
      'slim_lesson_check', 'slim_lesson_pack') loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated, service_role';
    if f !~ '^(public\.)?_slim' then
      foreach r in array array['service_role', 'kl_backup'] loop
        if exists (select 1 from pg_roles where rolname = r) then execute format('grant execute on function %s to %I', f, r); end if;
      end loop;
    end if;
  end loop;
end $g$;
commit;

select x.*, (x.guards = 11 and x.readers_ok and x.students_blocked) as ready from (select
  (select count(*) from public.kl_slim_modules) as slim_now,
  (select count(*) from pg_trigger where tgname = 'trg_slim_keep' and tgenabled = 'O') as guards,
  (select count(*) = 2 from pg_proc where pronamespace = 'public'::regnamespace and proname in ('get_my_content_v2', 'content_v2_export') and prosrc ~ '_slim_(is|stop)\(') as readers_ok,
  not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^_?slim_'
     and (has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute'))) as students_blocked) x;
