-- 105_CHANNEL_PUSH.sql  (launch job 5: the channel bell)
--
-- push_batch (the 15-minute push job of the kl-push Worker) gets a third part: channel pushes. For each joined
-- subject channel whose bell is ON (SQL 103), one push a day ("today's question is in the channel"), at most 3 a day
-- per student, never in school hours (same rule as the daily push), only between 13:05 and 21:59 (nothing after
-- 22:00). Its own small log table, so the "1 push a day" rule of the daily / comeback pushes stays exactly as it is.
-- Switch app_config push_channels_enabled: OFF (false) until the founder turns it on at launch.
--
-- Guarded: STOPS, changing nothing, if push_batch is not the version 85 put live. Needs 103 (channel members).
-- Safe to run twice. No DROP, no delete. Test: 106_TEST_CHANNEL_PUSH.sql (changes nothing).
-- Expected result (last select): ready = true, switch = false.
begin;

do $g$
declare h text;
begin
  if to_regclass('public.kl_channel_members') is null then
    raise exception '105 STOPPED: run 103 (channel members) first. Nothing changed.';
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = 'push_batch' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from 'f52cbdb92d62c1efb537dbabf82d2ee0' and h is distinct from 'e38718b970ce7366ec7931aed96e5f03' then
    raise exception '105 STOPPED: the live push_batch is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

create table if not exists public.kl_channel_push_log (
  user_id    uuid not null references public.profiles(id) on delete cascade,
  day        date not null,
  channel_id text not null,
  tokens     int not null default 0,
  created_at timestamptz not null default now(),
  primary key (user_id, day, channel_id)
);
alter table public.kl_channel_push_log enable row level security;   -- no policy: service only
revoke all on public.kl_channel_push_log from anon, authenticated;

insert into public.app_config (key, value) values
  ('push_channels_enabled', 'false'::jsonb),
  ('push_channels_max_day', '3'::jsonb)
on conflict (key) do nothing;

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
  v_subj text;   -- 105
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
  -- 105: channel pushes. Each joined subject channel with the bell ON: «سؤال اليوم» of that channel, once a day per
  -- channel, max push_channels_max_day (3) a day per student, own log (the 1-a-day rule above is untouched), never in
  -- school hours (same rule as the daily push), only 13:05-21:59 (the poll is at 13:00, nothing after 22:00).
  if coalesce((select value from public.app_config where key = 'push_channels_enabled'), 'false'::jsonb) = 'true'::jsonb
     and extract(hour from now_dz) * 60 + extract(minute from now_dz) between 13 * 60 + 5 and 21 * 60 + 59
     and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
         (case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end) then
    for r in
      select m.user_id, m.channel_id, coalesce(p.preferred_language, 'fr') as lang, array_agg(t.token) as tokens
        from public.kl_channel_members m
        join public.profiles p on p.id = m.user_id
        join public.push_tokens t on t.user_id = m.user_id
        left join public.user_reminder_state s on s.user_id = m.user_id
       where m.joined and m.push
         and m.channel_id ~ '^(se|m)-(maths|physics|svt)$'
         and not coalesce(s.unsubscribed, false)
         and not coalesce(s.stopped, false)
         and (s.paused_until is null or s.paused_until < now())
         and not exists (select 1 from public.kl_channel_push_log l
                          where l.user_id = m.user_id and l.day = today and l.channel_id = m.channel_id)
       group by m.user_id, m.channel_id, p.preferred_language
       order by m.user_id, m.channel_id
       limit greatest(p_limit - jsonb_array_length(out), 0)
    loop
      -- max a day per student, counted again here (several channels of one student in this same run)
      continue when (select count(*) from public.kl_channel_push_log l where l.user_id = r.user_id and l.day = today)
                    >= public._cfg_int('push_channels_max_day', 3);
      insert into public.kl_channel_push_log (user_id, day, channel_id, tokens)
      values (r.user_id, today, r.channel_id, cardinality(r.tokens))
      on conflict (user_id, day, channel_id) do nothing;
      continue when not found;
      v_subj := split_part(r.channel_id, '-', 2);
      title := 'Fhemt';
      body := case r.lang
        when 'ar' then 'سؤال اليوم في قناة ' || case v_subj when 'maths' then 'الرياضيات'
                         when 'physics' then 'العلوم الفيزيائية' else 'علوم الطبيعة والحياة' end || ': هل تعرف الإجابة؟'
        when 'en' then 'Today''s question in the ' || case v_subj when 'maths' then 'Mathematics'
                         when 'physics' then 'Physical sciences' else 'Natural and life sciences' end
                       || ' channel: do you know the answer?'
        else 'Question du jour dans la chaîne ' || case v_subj when 'maths' then 'Mathématiques'
               when 'physics' then 'Sciences physiques' else 'SVT' end || ' : tu connais la réponse ?' end;
      out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                       'kind', 'channel', 'channel', r.channel_id, 'step', 0);
    end loop;
  end if;
  return out;
end
$function$;

revoke all on function public.push_batch(integer) from public, anon, authenticated;
grant execute on function public.push_batch(integer) to service_role;
commit;

select position('kl_channel_push_log' in (select prosrc from pg_proc where proname = 'push_batch'
                                           and pronamespace = 'public'::regnamespace)) > 0 as ready,
       (select value from public.app_config where key = 'push_channels_enabled') as switch;
