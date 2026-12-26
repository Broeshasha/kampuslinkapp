-- 260_ANSWER_MEMORY.sql  (26 Dec 2026: what must stay when old answers leave the database, skill D / slim_raw)
--
-- Why: two live functions read ALL old answers. Without this file, after old answers have left,
--   "7 of 10 got this wrong" would count a later try as the first one, and a student could be asked a question again that he already answered.
-- What it does:
--   * kl_answer_memory: one small row per student: the questions whose FIRST answer has left, right or wrong, and the day it left with.
--     About 6 bytes per question instead of a whole row with its indexes. Deleted with the account. Server only, students cannot read it.
--     It stays EMPTY until skill D works for the first time.
--   * _slim_memory_add / _slim_memory_undo: slim_rows_remove / slim_rows_restore (SQL 248) call them in the same transaction.
--   * _refresh_question_stats (SQL 85): counts rows + memory. _push_batch_at (SQL 129): two lines look at rows + memory.
--     While the memory is empty both give exactly what they give today.
-- STOPS (changes nothing) if one of the two live functions is not the known text, or if 248 is missing or is its first version (then run 248 again first).
-- No row changed, nothing deleted. Safe to run twice. Test: 261_TEST_ANSWER_MEMORY.sql. Rollback: 260_ROLLBACK_ANSWER_MEMORY.sql.
-- Expected result: remembered = 0 | both_read_it = true | students_blocked = true | answers_may_go = true | ready = true
begin;
set local lock_timeout = '5s';

do $s$
begin
  if to_regprocedure('public.slim_rows_remove(uuid, text, text)') is null or not exists (select 1 from pg_proc where oid = to_regprocedure('public.slim_rows_remove(uuid, text, text)')
       and position('_slim_memory_add' in prosrc) > 0) then
    raise exception '260 STOPPED: run 248 (the newest file) first. Nothing changed.'; end if;
  if to_regclass('public.kl_answer_memory') is not null and (select string_agg(column_name || ' ' || udt_name, ',' order by ordinal_position) from information_schema.columns
       where table_schema = 'public' and table_name = 'kl_answer_memory') is distinct from 'user_id uuid,q _int4,d _int2' then
    raise exception '260 STOPPED: kl_answer_memory exists with another shape. Nothing changed. Send this line to Claude.'; end if;
end $s$;

create table if not exists public.kl_answer_memory (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  q       int[]      not null,      -- question id: positive = first answer was right, negative = wrong
  d       smallint[] not null,      -- same place: the day (UTC) of that answer, as days since 1 January 2020
  check (cardinality(q) = cardinality(d) and cardinality(q) > 0)
);
alter table public.kl_answer_memory enable row level security;   -- no policy: server only
revoke all on public.kl_answer_memory from public, anon, authenticated, service_role;

create or replace function public._slim_memory_add(p_day date)
returns integer language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set timezone = 'UTC' as $f$
-- BEFORE the rows of p_day go: remember the first answers among them. Not first = an earlier row is still there, or it is remembered already.
declare n int;
begin
  with a as (
    select distinct on (t.user_id, t.question_id) t.user_id, t.question_id, t.is_correct from public.learn_quiz_attempts t
     where t.created_at >= p_day::timestamptz and t.created_at < (p_day + 1)::timestamptz and t.question_id is not null order by t.user_id, t.question_id, t.created_at, t.id
  ), f as (
    select a.user_id, (case when a.is_correct then a.question_id else -a.question_id end)::int as q, (p_day - date '2020-01-01')::smallint as d from a
     where not exists (select 1 from public.learn_quiz_attempts e where e.user_id = a.user_id and e.question_id = a.question_id and e.created_at < p_day::timestamptz)
       and not exists (select 1 from public.kl_answer_memory m where m.user_id = a.user_id and (a.question_id::int = any(m.q) or -a.question_id::int = any(m.q)))
  ), g as (select f.user_id, array_agg(f.q order by abs(f.q)) as q, array_agg(f.d) as d from f group by f.user_id),
  i as (
    insert into public.kl_answer_memory as m (user_id, q, d) select g.user_id, g.q, g.d from g
    on conflict (user_id) do update set (q, d) = (select array_agg(x.q order by x.d, abs(x.q)), array_agg(x.d order by x.d, abs(x.q)) from unnest(m.q || excluded.q, m.d || excluded.d) x(q, d))
    returning 1)
  select coalesce(sum(cardinality(g.q)), 0) into n from g;
  return n;
end $f$;

create or replace function public._slim_memory_undo(p_day date)
returns integer language plpgsql volatile security definer set search_path = pg_catalog, pg_temp as $f$
-- The rows of p_day are back: forget exactly what went with that day.
declare n int; v smallint := (p_day - date '2020-01-01')::smallint;
begin
  select coalesce(sum(cardinality(array_positions(m.d, v))), 0) into n from public.kl_answer_memory m where v = any(m.d);
  delete from public.kl_answer_memory m where v = all(m.d);
  update public.kl_answer_memory m set (q, d) = (select array_agg(x.q order by x.d, abs(x.q)), array_agg(x.d order by x.d, abs(x.q)) from unnest(m.q, m.d) x(q, d) where x.d <> v) where v = any(m.d);
  return n;
end $f$;

create or replace function public._answer_left(p_user uuid, p_question bigint)
returns boolean language sql stable security definer set search_path = pg_catalog, pg_temp as $f$
  select exists (select 1 from public.kl_answer_memory m where m.user_id = p_user and (p_question = any(m.q::bigint[]) or -p_question = any(m.q::bigint[])))
$f$;
create or replace function public._answer_left_modules(p_user uuid)
returns setof bigint language sql stable security definer set search_path = pg_catalog, pg_temp as $f$
  select distinct l.module_id::bigint from public.kl_answer_memory m, unnest(m.q) x(q)
    join public.learn_questions q on q.id = abs(x.q) join public.learn_lessons l on l.id = q.lesson_id where m.user_id = p_user
$f$;
revoke all on function public._slim_memory_add(date), public._slim_memory_undo(date), public._answer_left(uuid, bigint), public._answer_left_modules(uuid) from public, anon, authenticated, service_role;
do $k$ begin
  if exists (select 1 from pg_roles where rolname = 'kl_backup') then
    revoke all on function public._slim_memory_add(date), public._slim_memory_undo(date), public._answer_left(uuid, bigint), public._answer_left_modules(uuid) from kl_backup; end if;
end $k$;

do $chg$
declare v_def text; v_md5 text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into v_md5 from pg_proc p where p.oid = to_regprocedure('public._refresh_question_stats()');
  if v_md5 is null or v_md5 not in ('147591129cd6f0088f098b556aa2bf1e', '0d911af2cf988b1c65de6923810505f3') then
    raise exception '260 STOPPED: _refresh_question_stats is not the known text (%). Nothing changed. Send this line to Claude.', v_md5; end if;
  if to_regprocedure('public._push_batch_at(integer, timestamptz)') is null then raise exception '260 STOPPED: _push_batch_at is missing. Nothing changed. Send this line to Claude.'; end if;
  select md5(replace(p.prosrc, chr(13), '')), pg_get_functiondef(p.oid) into v_md5, v_def from pg_proc p where p.oid = to_regprocedure('public._push_batch_at(integer, timestamptz)');
  if v_md5 = '4b76802e5a94f993906583a2a0975ad4' then
    execute replace(replace(v_def,
      'where a2.user_id = r.user_id)', 'where a2.user_id = r.user_id union all select public._answer_left_modules(r.user_id))'),
      'where a3.user_id = r.user_id and a3.question_id = qs.question_id)', 'where a3.user_id = r.user_id and a3.question_id = qs.question_id) and not public._answer_left(r.user_id, qs.question_id)');
    select md5(replace(p.prosrc, chr(13), '')) into v_md5 from pg_proc p where p.oid = to_regprocedure('public._push_batch_at(integer, timestamptz)');
  end if;
  if v_md5 <> '1bf1ef79237ffa8bbc7f5cabc4128e88' then raise exception '260 STOPPED: _push_batch_at is not the known text (%). Nothing changed. Send this line to Claude.', v_md5; end if;
end $chg$;

create or replace function public._refresh_question_stats()
returns integer language plpgsql security definer set search_path = public as $$
declare v_rows int;
begin
  -- 260: first answers that left the table (kl_answer_memory) count like before. Empty memory = the text of SQL 85.
  with m as materialized (
    select x.user_id, abs(v.q)::bigint as question_id, v.q > 0 as is_correct from public.kl_answer_memory x, unnest(x.q) v(q)
  ),
  f as (
    select distinct on (a.user_id, a.question_id) a.question_id, a.is_correct
      from public.learn_quiz_attempts a
     where a.question_id is not null
       and not exists (select 1 from m where m.user_id = a.user_id and m.question_id = a.question_id)
     order by a.user_id, a.question_id, a.created_at
  ),
  g as (select f.question_id, f.is_correct from f union all select m.question_id, m.is_correct from m)
  insert into public.kl_question_stats (question_id, n, wrong, updated_at)
  select g.question_id, count(*), count(*) filter (where not g.is_correct), now() from g group by g.question_id
  on conflict (question_id) do update set n = excluded.n, wrong = excluded.wrong, updated_at = now();
  get diagnostics v_rows = row_count;
  return v_rows;
end $$;
commit;

select x.*, (x.both_read_it and x.students_blocked and x.answers_may_go) as ready from (select
  (select count(*) from public.kl_answer_memory) as remembered,
  (select count(*) = 2 from pg_proc p where (p.oid = to_regprocedure('public._refresh_question_stats()') and md5(replace(p.prosrc, chr(13), '')) = '0d911af2cf988b1c65de6923810505f3')
     or (p.oid = to_regprocedure('public._push_batch_at(integer, timestamptz)') and md5(replace(p.prosrc, chr(13), '')) = '1bf1ef79237ffa8bbc7f5cabc4128e88')) as both_read_it,
  (select relrowsecurity from pg_class where oid = 'public.kl_answer_memory'::regclass)
    and not has_table_privilege('anon', 'public.kl_answer_memory', 'select') and not has_table_privilege('authenticated', 'public.kl_answer_memory', 'select')
    and not has_function_privilege('authenticated', 'public._answer_left(uuid, bigint)', 'execute') and not has_function_privilege('anon', 'public._answer_left(uuid, bigint)', 'execute') as students_blocked,
  public._slim_table_free('learn_quiz_attempts') as answers_may_go) x;
