-- 260_ROLLBACK_ANSWER_MEMORY.sql : ONLY if the advisor asks. Safe to run twice. Deletes nothing.
-- The two live functions go back to their text of SQL 85 and 129. From then on SQL 248 refuses to move answers (skill D cannot work).
-- STOPS if something is remembered already: then the old functions would give wrong numbers. Undo those days first (runbook, "Undo").
begin;
set local lock_timeout = '5s';
do $chg$
declare v_def text; v_md5 text; v_n bigint := 0;
begin
  if to_regclass('public.kl_answer_memory') is not null then execute 'select count(*) from public.kl_answer_memory' into v_n; end if;
  if v_n > 0 then raise exception '260 ROLLBACK STOPPED: old answers of % students have left. Undo these days first. Nothing changed.', v_n; end if;
  select md5(replace(p.prosrc, chr(13), '')) into v_md5 from pg_proc p where p.oid = to_regprocedure('public._refresh_question_stats()');
  if v_md5 is null or v_md5 not in ('147591129cd6f0088f098b556aa2bf1e', '0d911af2cf988b1c65de6923810505f3') then
    raise exception '260 ROLLBACK STOPPED: _refresh_question_stats is not the known text (%). Nothing changed. Send this line to Claude.', v_md5; end if;
  if to_regprocedure('public._push_batch_at(integer, timestamptz)') is null then raise exception '260 ROLLBACK STOPPED: _push_batch_at is missing. Nothing changed. Send this line to Claude.'; end if;
  select md5(replace(p.prosrc, chr(13), '')), pg_get_functiondef(p.oid) into v_md5, v_def from pg_proc p where p.oid = to_regprocedure('public._push_batch_at(integer, timestamptz)');
  if v_md5 = '1bf1ef79237ffa8bbc7f5cabc4128e88' then
    execute replace(replace(v_def,
      'where a2.user_id = r.user_id union all select public._answer_left_modules(r.user_id))', 'where a2.user_id = r.user_id)'),
      'where a3.user_id = r.user_id and a3.question_id = qs.question_id) and not public._answer_left(r.user_id, qs.question_id)', 'where a3.user_id = r.user_id and a3.question_id = qs.question_id)');
    select md5(replace(p.prosrc, chr(13), '')) into v_md5 from pg_proc p where p.oid = to_regprocedure('public._push_batch_at(integer, timestamptz)');
  end if;
  if v_md5 <> '4b76802e5a94f993906583a2a0975ad4' then raise exception '260 ROLLBACK STOPPED: _push_batch_at is not the known text (%). Nothing changed. Send this line to Claude.', v_md5; end if;
end $chg$;
create or replace function public._refresh_question_stats()
returns integer language plpgsql security definer set search_path = public as $$
declare v_rows int;
begin
  with f as (
    select distinct on (a.user_id, a.question_id) a.question_id, a.is_correct
      from public.learn_quiz_attempts a
     where a.question_id is not null
     order by a.user_id, a.question_id, a.created_at
  )
  insert into public.kl_question_stats (question_id, n, wrong, updated_at)
  select f.question_id, count(*), count(*) filter (where not f.is_correct), now() from f group by f.question_id
  on conflict (question_id) do update set n = excluded.n, wrong = excluded.wrong, updated_at = now();
  get diagnostics v_rows = row_count;
  return v_rows;
end $$;
update public.app_config set value = 'false'::jsonb where key = 'slim_raw';
commit;
select (select count(*) = 2 from pg_proc p where (p.oid = to_regprocedure('public._refresh_question_stats()') and md5(replace(p.prosrc, chr(13), '')) = '147591129cd6f0088f098b556aa2bf1e')
     or (p.oid = to_regprocedure('public._push_batch_at(integer, timestamptz)') and md5(replace(p.prosrc, chr(13), '')) = '4b76802e5a94f993906583a2a0975ad4')) as back_to_before,
  not public._slim_table_free('learn_quiz_attempts') as answers_stay;
