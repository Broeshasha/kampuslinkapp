-- =====================================================================
-- 85_COMEBACK_PUSH.sql  (Phase 2 backend step 8: comeback pushes with a real number)
-- push_batch, comeback part (students who stopped studying):
--   * days away: 2, 4, 7, 14, 30, then silence until they study again (was 1, 3, 6, 13 - PLAN_COMEBACK, approved).
--   * students on the new app get a real bac question to come back to:
--       "7 of 10 students got this wrong. Do you know the answer?"
--     The number comes from the first answer of every student to that question, and is used ONLY when at least
--     30 students answered it (app_config push_pct_min_answers). Otherwise: "A bac question for you. 30 seconds?"
--     The question: from a subject they studied, one they never answered; the push carries its id so the app opens it.
--   * old apps: same comeback texts as today (the question would not open there).
-- kl_question_stats: one row per question (students, wrong first answers), rebuilt in ONE batch at most every
-- 20 hours by push_batch itself (Supabase stays light). Server only.
-- Same rules as before: max 1 server push a day, never 22:00-07:00, after the phone's own reminder.
-- Guarded: stops, changing nothing, if push_batch is not the version 83 put live.
-- Safe to run twice. No DROP, no delete. Test: 86_TEST_COMEBACK_PUSH.sql.
-- =====================================================================
begin;

do $g$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = 'push_batch' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from 'aab5df6d3c2572035bcb0e97a36f8e3d' and h is distinct from 'f52cbdb92d62c1efb537dbabf82d2ee0' then
    raise exception '85 STOPPED: the live push_batch is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

insert into public.app_config (key, value) values ('push_pct_min_answers', '30'::jsonb)
on conflict (key) do nothing;
update public.app_config set value = '[2,4,7,14,30]'::jsonb, updated_at = now()
 where key = 'push_missed_days' and value = '[1,3,6,13]'::jsonb;

create table if not exists public.kl_question_stats (
  question_id bigint primary key,
  n           int not null,                 -- students who answered it (first answer each)
  wrong       int not null,                 -- of them, wrong on the first try
  updated_at  timestamptz not null default now()
);
alter table public.kl_question_stats enable row level security;
revoke all on public.kl_question_stats from anon, authenticated;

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
revoke all on function public._refresh_question_stats() from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.push_batch(p_limit integer DEFAULT 300)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  now_dz timestamp := now() at time zone 'Africa/Algiers';
  today  date := (now() at time zone 'Africa/Algiers')::date;
  steps  jsonb := coalesce((select value from public.app_config where key = 'push_missed_days'), '[1,3,6,13]');
  out    jsonb := '[]'::jsonb;
  r      record;
  tpl    record;
  title  text; body text;
  v_kind text;   -- 83
  v_q bigint; v_n int;   -- 85
begin
  if coalesce((select value from public.app_config where key = 'push_enabled'), 'true'::jsonb) <> 'true'::jsonb then
    return out;
  end if;
  if extract(hour from now_dz) < 7 or extract(hour from now_dz) >= 22 then return out; end if;
  -- 85: question stats for the comeback text, refreshed at most once every 20 hours (one batch, not per push)
  if coalesce((select max(q.updated_at) from public.kl_question_stats q), '-infinity'::timestamptz) < now() - interval '20 hours' then
    perform public._refresh_question_stats();
  end if;

  for r in
    select s.user_id, s.step, coalesce(p.preferred_language, 'fr') as lang,
           array_agg(t.token) as tokens
      from public.user_reminder_state s
      join public.profiles p on p.id = s.user_id
      join public.push_tokens t on t.user_id = s.user_id
     where not coalesce(s.unsubscribed, false)
       and not coalesce(s.stopped, false)
       and (s.paused_until is null or s.paused_until < now())
       and s.step < jsonb_array_length(steps)   -- 85: one step per entry of push_missed_days
       and extract(isodow from now_dz)::smallint = any(coalesce(s.study_days, '{1,2,3,4,5,6,7}'::smallint[]))
       and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
           least(split_part(coalesce(nullif(s.study_time, ''), '18:00'), ':', 1)::int * 60
                 + split_part(coalesce(nullif(s.study_time, ''), '18:00'), ':', 2)::int + 60, 21 * 60 + 30)
       and today - (s.last_active_at at time zone 'Africa/Algiers')::date - 1 >= (steps ->> s.step::int)::int
       and (s.last_sent_at is null or s.last_sent_at < now() - interval '20 hours')
       and not exists (select 1 from public.kl_push_log l where l.user_id = s.user_id and l.day = today)
     group by s.user_id, s.step, p.preferred_language
     order by s.last_active_at desc
     limit greatest(p_limit, 0)
  loop
    select t.title, t.body into tpl
      from public.kl_notification_templates t
     where t.enabled and t.kind = 'comeback' and t.lang = r.lang and t.weight > 0
       and position('{name}' in t.title || t.body) = 0
     order by random() * t.weight desc limit 1;
    if tpl.body is not null then
      title := tpl.title; body := tpl.body;
    elsif r.lang = 'ar' then
      title := 'KampusLink'; body := 'بطاقاتك في انتظارك. 10 دقائق تكفي اليوم.';
    elsif r.lang = 'en' then
      title := 'KampusLink'; body := 'Your cards are waiting. 10 minutes is enough today.';
    else
      title := 'KampusLink'; body := 'Tes cartes t''attendent. 10 minutes suffisent aujourd''hui.';
    end if;
    -- 85: students on the new app (they did «تحدي اليوم») get a real bac question to come back to:
    -- "N of 10 students got this wrong. Do you know the answer?" - N from real first answers, only when at least
    -- push_pct_min_answers (30) students answered it; else "A bac question for you. 30 seconds?".
    -- The question is from a subject they studied and one they never answered. The app opens it (question_id).
    v_q := null; v_n := null;
    if exists (select 1 from public.kl_daily5_results d where d.user_id = r.user_id) then
      select qs.question_id, round(10.0 * qs.wrong / qs.n)::int into v_q, v_n
        from public.kl_question_stats qs
        join public.learn_questions q on q.id = qs.question_id
        join public.learn_lessons l on l.id = q.lesson_id and l.status = 'published'
       where qs.n >= public._cfg_int('push_pct_min_answers', 30)
         and round(10.0 * qs.wrong / qs.n) between 3 and 9
         and l.module_id in (select l2.module_id from public.learn_quiz_attempts a2
                               join public.learn_lessons l2 on l2.id = a2.lesson_id where a2.user_id = r.user_id)
         and not exists (select 1 from public.learn_quiz_attempts a3
                          where a3.user_id = r.user_id and a3.question_id = qs.question_id)
       order by md5(qs.question_id::text || today::text || r.user_id::text)
       limit 1;
      title := 'Fhemt';
      if v_q is not null then
        body := case r.lang when 'ar' then v_n || ' من 10 تلاميذ أخطأوا في هذا السؤال. هل تعرف الإجابة؟'
                            when 'en' then v_n || ' of 10 students got this wrong. Do you know the answer?'
                            else v_n || ' élèves sur 10 se sont trompés. Tu connais la réponse ?' end;
      else
        body := case r.lang when 'ar' then 'سؤال من البكالوريا ينتظرك. 30 ثانية؟'
                            when 'en' then 'A bac question for you. 30 seconds?'
                            else 'Une question du bac pour toi. 30 secondes ?' end;
      end if;
    end if;
    -- mark first (at most once), the Worker sends right after
    update public.user_reminder_state set step = r.step + 1, last_sent_at = now() where user_id = r.user_id;
    insert into public.kl_push_log (user_id, day, step, tokens) values (r.user_id, today, r.step + 1, cardinality(r.tokens))
      on conflict (user_id, day) do nothing;
    out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                     'kind', 'comeback', 'step', r.step + 1, 'question_id', v_q);   -- 85
  end loop;
  -- 83: the daily push «تحدي اليوم». Only students on the new app (they finished a challenge before), who studied
  -- yesterday or today (step 0: the comeback push above is for the others), have not done today's challenge
  -- and whose day does not count yet. Still max 1 server push a day (kl_push_log user+day) and the phone's own
  -- reminder first (their time + 60 min, latest 21:30; no time = 20:00). Never in school hours (Sun-Thu before
  -- 17:00, Tuesday before 12:00). Streak of 2+ = "your streak" text, else "today's challenge" text.
  if coalesce((select value from public.app_config where key = 'push_daily5_enabled'), 'true'::jsonb) = 'true'::jsonb then
    for r in
      select s.user_id, coalesce(p.preferred_language, 'fr') as lang, array_agg(t.token) as tokens,
             case when st.last_active_date >= today - 1 then coalesce(st.current_streak, 0) else 0 end as streak
        from public.user_reminder_state s
        join public.profiles p on p.id = s.user_id
        join public.push_tokens t on t.user_id = s.user_id
        left join public.study_stats st on st.user_id = s.user_id
       where not coalesce(s.unsubscribed, false)
         and not coalesce(s.stopped, false)
         and (s.paused_until is null or s.paused_until < now())
         and s.step = 0
         and extract(isodow from now_dz)::smallint = any(coalesce(s.study_days, '{1,2,3,4,5,6,7}'::smallint[]))
         and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
             greatest(least(split_part(coalesce(nullif(s.study_time, ''), '19:00'), ':', 1)::int * 60
                            + split_part(coalesce(nullif(s.study_time, ''), '19:00'), ':', 2)::int + 60, 21 * 60 + 30),
                      case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end)
         and exists (select 1 from public.kl_daily5_results d where d.user_id = s.user_id)
         and not exists (select 1 from public.kl_daily5_results d where d.user_id = s.user_id and d.day = today)
         and not exists (select 1 from public.study_daily x where x.user_id = s.user_id and x.day = today
                                                              and x.streak_state = 'done')
         and (s.last_sent_at is null or s.last_sent_at < now() - interval '20 hours')
         and not exists (select 1 from public.kl_push_log l where l.user_id = s.user_id and l.day = today)
       group by s.user_id, p.preferred_language, st.last_active_date, st.current_streak
       order by s.user_id
       limit greatest(p_limit - jsonb_array_length(out), 0)
    loop
      v_kind := case when r.streak >= 2 then 'streak_save' else 'daily5' end;

      select t.title, t.body into tpl
        from public.kl_notification_templates t
       where t.enabled and t.kind = v_kind and t.lang = r.lang and t.weight > 0
         and position('{name}' in t.title || t.body) = 0
       order by random() * t.weight desc limit 1;
      if tpl.body is not null then
        title := tpl.title; body := tpl.body;
      elsif v_kind = 'streak_save' then
        title := 'Fhemt 🔥 ' || r.streak;
        body := case r.lang when 'ar' then 'تحدي اليوم يكمّل سلسلتك: 5 أسئلة فقط.'
                            when 'en' then 'Today''s challenge keeps your streak going: just 5 questions.'
                            else 'Le défi du jour prolonge ta série : juste 5 questions.' end;
      else
        title := 'Fhemt';
        body := case r.lang when 'ar' then 'تحدي اليوم جاهز: 5 أسئلة بمستوى البكالوريا.'
                            when 'en' then 'Today''s challenge is ready: 5 bac-level questions.'
                            else 'Le défi du jour est prêt : 5 questions niveau bac.' end;
      end if;
      title := replace(title, '{streak}', r.streak::text);
      body := replace(body, '{streak}', r.streak::text);
      update public.user_reminder_state set last_sent_at = now() where user_id = r.user_id;
      insert into public.kl_push_log (user_id, day, step, tokens, kind)
      values (r.user_id, today, 0, cardinality(r.tokens), v_kind)
      on conflict (user_id, day) do nothing;
      out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                       'kind', v_kind, 'step', 0);
    end loop;
  end if;
  return out;
end
$function$;

revoke all on function public.push_batch(integer) from public, anon, authenticated;
grant execute on function public.push_batch(integer) to service_role;
commit;

select '85 comeback push ready' as result,
       (select value from public.app_config where key = 'push_missed_days') as days_away,
       position('kl_question_stats' in (select prosrc from pg_proc where proname = 'push_batch'
                                         and pronamespace = 'public'::regnamespace)) > 0 as push_batch_knows_it,
       has_function_privilege('authenticated', 'public.push_batch(integer)', 'execute') as students_can_call_it;
