-- =====================================================================
-- 75_DAILY5_DONE.sql  (Phase 2 backend step 3: «تحدي اليوم» finished)
-- New outbox op "daily5_done" {stream, day, score, seconds, at} sent by the app when a student finishes
-- the day's 5 questions. The 5 answers still travel as normal "answer" ops (progress, XP, metrics).
--   * kl_daily5_results: ONE row per student per day (the first finish counts; idempotent).
--   * first finish of the day: +50 XP (inside the daily XP cap) and the day counts for the streak
--     (_touch_activity, unchanged).
--   * sync_progress: the LIVE text (founder's export 1 Dec 2026) + ONE new branch. A guard stops the
--     file, changing nothing, if the live function is not exactly that version.
-- Old apps never send this op: nothing changes for them.
-- Safe to run twice. No DROP, no delete. Rollback: 75_ROLLBACK_DAILY5_DONE.sql. Test: 76_TEST_DAILY5_DONE.sql.
-- =====================================================================
begin;

do $g$
declare h text;
begin
  select md5(p.prosrc) into h from pg_proc p
   where p.proname = 'sync_progress' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '2493ec3d86fe37eb5add60a0ccd1e248' and h is distinct from 'f39c0699a49992333cd11d11959a77bc' then
    raise exception '75 STOPPED: the live sync_progress is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

create table if not exists public.kl_daily5_results (
  user_id    uuid not null references public.profiles(id) on delete cascade,
  day        date not null,
  stream     text not null check (stream in ('se', 'm', 'other')),
  score      smallint not null check (score between 0 and 5),
  seconds    integer not null check (seconds between 0 and 3600),
  done_at    timestamptz not null,
  created_at timestamptz not null default now(),
  primary key (user_id, day)
);
alter table public.kl_daily5_results enable row level security;   -- no policy: only the functions below
revoke all on public.kl_daily5_results from anon, authenticated;

create or replace function public._apply_daily5_done(p_uid uuid, pl jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_at  timestamptz := public._op_at(pl);                       -- clamped: not future, max 14 days old
  v_day date := (v_at at time zone 'Africa/Algiers')::date;      -- the day it was DONE (offline ok)
  v_stream text := lower(coalesce(pl ->> 'stream', ''));
  v_score  int := least(greatest(coalesce(nullif(pl ->> 'score', '')::int, 0), 0), 5);
  v_secs   int := least(greatest(coalesce(nullif(pl ->> 'seconds', '')::int, 0), 0), 3600);
begin
  if v_stream not in ('se', 'm') then v_stream := 'other'; end if;
  insert into public.kl_daily5_results (user_id, day, stream, score, seconds, done_at)
  values (p_uid, v_day, v_stream, v_score, v_secs, v_at)
  on conflict (user_id, day) do nothing;
  if found then
    perform public._touch_activity(p_uid, 50, v_day);           -- XP (capped) + streak day
  end if;
end $$;
revoke all on function public._apply_daily5_done(uuid, jsonb) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.sync_progress(p_ops jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid     uuid := auth.uid();
  item    jsonb;
  v_raw   text;
  v_id    uuid;
  v_kind  text;
  v_pl    jsonb;
  v_card  bigint;
  v_st    text;
  v_msg   text;
  v_coins integer := 0;
  v_mods  bigint[];
  v_streak boolean := false;
  results jsonb := '[]'::jsonb;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if p_ops is null or jsonb_typeof(p_ops) <> 'array' then raise exception 'invalid_ops'; end if;
  if jsonb_array_length(p_ops) > 200 then raise exception 'too_many_ops'; end if;

  for item in select e.value from jsonb_array_elements(p_ops) e loop
    -- B05: checked by pattern, not by a begin/exception block (one sub-transaction less per op).
    v_raw := item ->> 'op_id';
    if v_raw is null or v_raw !~* '^[0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{12}$' then
      results := results || jsonb_build_object('op_id', v_raw, 'status', 'rejected', 'message', 'invalid_op_id');
      continue;
    end if;
    v_id    := v_raw::uuid;
    v_kind  := item ->> 'kind';
    v_coins := 0;
    v_pl    := coalesce(item -> 'payload', '{}'::jsonb);

    if exists (select 1 from public.client_ops c where c.user_id = uid and c.op_id = v_id) then
      results := results || jsonb_build_object('op_id', v_id, 'status', 'duplicate');
      continue;
    end if;

    begin
      if v_kind = 'review' then
        perform public.review_card((v_pl ->> 'card_id')::bigint, (v_pl ->> 'correct')::boolean, public._op_at(v_pl));
      elsif v_kind = 'answer' then
        perform public.submit_answer((v_pl ->> 'question_id')::bigint, (v_pl ->> 'choice')::integer, public._op_at(v_pl));
      elsif v_kind = 'lesson_done' then
        perform public.complete_lesson((v_pl ->> 'lesson_id')::bigint, nullif(v_pl ->> 'score', '')::integer, public._op_at(v_pl));
      elsif v_kind = 'study_time' then
        perform public.log_study_time((v_pl ->> 'seconds')::integer, public._op_at(v_pl));
      elsif v_kind = 'reading_position' then
        perform public.save_reading_position((v_pl ->> 'lesson_id')::bigint, v_pl ->> 'block_id',
                                             (v_pl ->> 'progress')::real, nullif(v_pl ->> 'at', '')::timestamptz);
      elsif v_kind = 'case_progress' then
        perform public._apply_case_progress(uid, v_pl);
      elsif v_kind = 'content_report' then
        perform public._apply_content_report(uid, v_pl);
      elsif v_kind = 'exam_attempt' then
        perform public._apply_exam_attempt(uid, v_pl);
      elsif v_kind = 'practice_progress' then
        perform public._apply_practice_progress(uid, v_pl);
      elsif v_kind = 'reminder_response' then
        perform public._apply_reminder_response(uid, v_pl);
      elsif v_kind = 'app_open' then
        perform public._apply_app_open(uid, v_pl);
      elsif v_kind = 'story_answer' then
        v_coins := public._apply_story_answer(uid, v_id, v_pl);
      elsif v_kind = 'story_view' then
        perform public._apply_story_view(uid, v_pl);
      elsif v_kind = 'helper_use' then
        perform public._apply_helper_use(uid, v_pl);
      elsif v_kind = 'daily5_done' then
        perform public._apply_daily5_done(uid, v_pl);   -- 75: «تحدي اليوم» finished
      elsif v_kind in ('like', 'save') then
        v_card := (v_pl ->> 'card_id')::bigint;
        if v_mods is null then v_mods := array(select public.my_module_ids()); end if;
        if not exists (select 1 from public.learn_cards c
                         join public.learn_lessons l on l.id = c.lesson_id
                        where c.id = v_card and l.status = 'published' and l.module_id = any(v_mods)) then
          raise exception 'card_not_available';
        end if;
        if v_kind = 'like' then
          if coalesce((v_pl ->> 'on')::boolean, true) then
            insert into public.learn_card_likes (card_id, user_id) values (v_card, uid) on conflict do nothing;
          else
            delete from public.learn_card_likes where card_id = v_card and user_id = uid;
          end if;
        else
          if coalesce((v_pl ->> 'on')::boolean, true) then
            insert into public.learn_card_saves (card_id, user_id) values (v_card, uid) on conflict do nothing;
          else
            delete from public.learn_card_saves where card_id = v_card and user_id = uid;
          end if;
        end if;
      else
        raise exception 'unknown_kind';
      end if;
      -- B05: exam achievements per exam op; the streak achievement once per call (after the loop).
      if v_kind = 'exam_attempt' then
        v_coins := v_coins + public._coins_after_op(uid, v_id, v_kind, v_pl);
      elsif v_kind not in ('app_open', 'reading_position', 'story_view') then
        v_streak := true;
      end if;
      v_st := 'applied'; v_msg := null;
    exception when others then
      -- B-17: server trouble aborts the whole call; the phone keeps the ops and retries later.
      if sqlstate in ('40001', '40P01', '55P03', '57014') then raise; end if;
      v_st := 'rejected'; v_msg := sqlerrm;
    end;

    insert into public.client_ops (user_id, op_id, kind, status, message)
    values (uid, v_id, left(coalesce(v_kind, '?'), 30), v_st, left(v_msg, 200));
    results := results || jsonb_build_object('op_id', v_id, 'status', v_st, 'message', v_msg,
                                             'coins', case when v_st = 'applied' then v_coins else 0 end);
  end loop;

  if v_streak then
    perform public._coins_after_op(uid, null, 'review', '{}'::jsonb);
  end if;
  return results;
end $function$;

commit;

select '75 daily5_done ready' as result,
       (select count(*) from pg_proc where proname = '_apply_daily5_done') as helper,
       position('daily5_done' in (select prosrc from pg_proc where proname = 'sync_progress'
                                  and pronamespace = 'public'::regnamespace)) > 0 as sync_progress_knows_it;
