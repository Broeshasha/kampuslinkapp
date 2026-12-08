-- 129_ROLLBACK_NB_SERVER_REMINDER.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- Puts back the exact 127 _push_batch_at (127 = the comeback step cap: it is KEPT, it is a fix). The server Night
-- Battle reminder stops (switch nb_server_reminder "enabled": false; the phone keeps its own alarm), the app can no
-- longer call set_nb_reminder / get_nb_reminder / push_test_me / nb_push_test_me (it keeps its queue and retries).
-- The 3 new tables and the helpers stay (no DROP, nothing deleted). Safe to run twice.
-- Expected result (last select): back_to_127 = true | rpcs_closed = true | switch_off = true
begin;

do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = '_push_batch_at';
  if h is distinct from '4b76802e5a94f993906583a2a0975ad4' and h is distinct from '6f7d735286c71b1f07999387a7b98ade' then
    raise exception '129 ROLLBACK STOPPED: the live _push_batch_at is not 129 or 127 (md5 %). Nothing changed.', h;
  end if;
end $chk$;

CREATE OR REPLACE FUNCTION public._push_batch_at(p_limit integer, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  now_dz timestamp := p_now at time zone 'Africa/Algiers';   -- 121: the clock is a parameter (tests)
  today  date := (p_now at time zone 'Africa/Algiers')::date;
  steps  jsonb := coalesce((select value from public.app_config where key = 'push_missed_days'), '[1,3,6,13]');
  out    jsonb := '[]'::jsonb;
  r      record;
  tpl    record;
  title  text; body text;
  v_kind text;   -- 83
  v_q bigint; v_n int;   -- 85
  v_ram  jsonb := public._ramadan_cfg((p_now at time zone 'Africa/Algiers')::date);   -- 123
  v_chs  text[]; v_sent int; v_max int;   -- 125
begin
  if coalesce((select value from public.app_config where key = 'push_enabled'), 'true'::jsonb) <> 'true'::jsonb then
    return out;
  end if;
  -- 121: founder "Test channel push" (Reminders diagnostics; testers only, channel_push_test_me): sent at this
  -- run even in a quiet time (it is a test, the panel says so), the same text as a real channel push, never counted
  -- in the 3-a-day channel log.
  for r in
    select t.id, t.channel_id, t.tokens, coalesce(p.preferred_language, 'fr') as lang
      from public.kl_channel_push_tests t
      join public.profiles p on p.id = t.user_id
     where t.sent_at is null and t.asked_at > p_now - interval '1 hour'
     order by t.id
     limit 5
  loop
    update public.kl_channel_push_tests set sent_at = p_now where id = r.id;
    out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', 'Fhemt',
                                     'body', public._channel_push_body(r.lang, r.channel_id),
                                     'kind', 'channel', 'channel', r.channel_id, 'step', 0, 'test', true);
  end loop;
  -- 115 + 121: night (22:00, Ramadan 23:30) / school / Maghrib (Ramadan: iftar) -> nothing else this run
  if public._push_quiet_reason(now_dz) is not null then return out; end if;
  -- 85: question stats for the comeback text, refreshed at most once every 20 hours (one batch, not per push)
  if coalesce((select max(q.updated_at) from public.kl_question_stats q), '-infinity'::timestamptz) < p_now - interval '20 hours' then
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
       and (s.paused_until is null or s.paused_until < p_now)
       and s.step < least(jsonb_array_length(steps), 4)   -- 127: max 4 (table rule step 0-4): a longer
                                                          -- push_missed_days never breaks the run
       and extract(isodow from now_dz)::smallint = any(coalesce(s.study_days, '{1,2,3,4,5,6,7}'::smallint[]))
       and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
           public._push_nudge_minute(today, s.study_time, '18:00')   -- 121: own time + 60, latest 21:30 (Ramadan: 22:00-23:15)
       and today - (s.last_active_at at time zone 'Africa/Algiers')::date - 1 >= (steps ->> s.step::int)::int
       and (s.last_sent_at is null or s.last_sent_at < p_now - interval '20 hours')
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
      title := 'Fhemt'; body := 'بطاقاتك في انتظارك. 10 دقائق تكفي اليوم.';
    elsif r.lang = 'en' then
      title := 'Fhemt'; body := 'Your cards are waiting. 10 minutes is enough today.';
    else
      title := 'Fhemt'; body := 'Tes cartes t''attendent. 10 minutes suffisent aujourd''hui.';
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
    update public.user_reminder_state set step = r.step + 1, last_sent_at = p_now where user_id = r.user_id;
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
         and (s.paused_until is null or s.paused_until < p_now)
         and s.step = 0
         and extract(isodow from now_dz)::smallint = any(coalesce(s.study_days, '{1,2,3,4,5,6,7}'::smallint[]))
         and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
             greatest(public._push_nudge_minute(today, s.study_time, '19:00'),   -- 121 (Ramadan: later)
                      case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end)
         and exists (select 1 from public.kl_daily5_results d where d.user_id = s.user_id)
         and not exists (select 1 from public.kl_daily5_results d where d.user_id = s.user_id and d.day = today)
         and not exists (select 1 from public.study_daily x where x.user_id = s.user_id and x.day = today
                                                              and x.streak_state = 'done')
         and (s.last_sent_at is null or s.last_sent_at < p_now - interval '20 hours')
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
      update public.user_reminder_state set last_sent_at = p_now where user_id = r.user_id;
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
  -- 123: on a Ramadan day with a channel_window: only channel_from-channel_to (22:00-23:15), not before.
  -- 125: never all at once: max ONE channel push per student per run, and at least 60 minutes after that student's
  -- last channel push (kl_channel_push_log.created_at = this run's clock); still max 3 a day, one per channel.
  -- Ramadan (channel_window 22:00-23:15 has no room for 3 pushes 60 minutes apart): ONE push a day; with 2+ bell
  -- channels it is one combined push «أسئلة جديدة في قنواتك» (no channel id: the app opens Home, «قنواتي»),
  -- logged for each of its channels (max 3).
  if coalesce((select value from public.app_config where key = 'push_channels_enabled'), 'false'::jsonb) = 'true'::jsonb
     and (case when (v_ram ->> 'channel_from') is not null
               then extract(hour from now_dz) * 60 + extract(minute from now_dz)
                    between (v_ram ->> 'channel_from')::int and (v_ram ->> 'channel_to')::int
               else extract(hour from now_dz) * 60 + extract(minute from now_dz) between 13 * 60 + 5 and 21 * 60 + 59 end)
     and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
         (case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end) then
    v_max := public._cfg_int('push_channels_max_day', 3);
    for r in
      select m.user_id, coalesce(p.preferred_language, 'fr') as lang,
             (select array_agg(t.token order by t.token) from public.push_tokens t where t.user_id = m.user_id) as tokens,
             array_agg(m.channel_id order by m.channel_id) as channels
        from public.kl_channel_members m
        join public.profiles p on p.id = m.user_id
        left join public.user_reminder_state s on s.user_id = m.user_id
       where m.joined and m.push
         and m.channel_id ~ '^(se|m|mtm)-(maths|physics|svt)$'   -- 121: + TM physics channel
         and not coalesce(s.unsubscribed, false)
         and not coalesce(s.stopped, false)
         and (s.paused_until is null or s.paused_until < p_now)
         and exists (select 1 from public.push_tokens t where t.user_id = m.user_id)
         and not exists (select 1 from public.kl_channel_push_log l
                          where l.user_id = m.user_id and l.day = today and l.channel_id = m.channel_id)
         and not exists (select 1 from public.kl_channel_push_log l   -- 125: 60 minutes after the last one
                          where l.user_id = m.user_id and l.day = today and l.created_at > p_now - interval '60 minutes')
       group by m.user_id, p.preferred_language
       order by m.user_id
       limit greatest(p_limit - jsonb_array_length(out), 0)
    loop
      select count(*) into v_sent from public.kl_channel_push_log l where l.user_id = r.user_id and l.day = today;
      continue when v_sent >= v_max;
      if (v_ram ->> 'channel_from') is not null then
        continue when v_sent > 0;                                  -- 125: Ramadan, one push a day
        v_chs := r.channels[1:v_max];
      else
        v_chs := r.channels[1:1];                                  -- 125: one per run
      end if;
      insert into public.kl_channel_push_log (user_id, day, channel_id, tokens, created_at)
      select r.user_id, today, c, cardinality(r.tokens), p_now from unnest(v_chs) c
      on conflict (user_id, day, channel_id) do nothing;
      continue when not found;
      title := 'Fhemt';
      if cardinality(v_chs) = 1 then
        body := public._channel_push_body(r.lang, v_chs[1]);   -- 121: one text (also the founder test)
        out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                         'kind', 'channel', 'channel', v_chs[1], 'step', 0);
      else
        body := case r.lang when 'ar' then 'أسئلة جديدة في قنواتك: هل تعرف الإجابات؟'
                            when 'en' then 'New questions in your channels: do you know the answers?'
                            else 'Nouvelles questions dans tes chaînes : tu connais les réponses ?' end;
        out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                         'kind', 'channel', 'channels', to_jsonb(v_chs), 'step', 0);
      end if;
    end loop;
  end if;
  return out;
end
$function$;

revoke all on function public._push_batch_at(integer, timestamp with time zone) from public, anon, authenticated;
grant execute on function public._push_batch_at(integer, timestamp with time zone) to service_role;

update public.app_config set value = value || '{"enabled": false}'::jsonb, updated_at = now()
 where key = 'nb_server_reminder' and jsonb_typeof(value) = 'object';
revoke all on function public.get_nb_reminder() from public, anon, authenticated;
revoke all on function public.set_nb_reminder(text, date) from public, anon, authenticated;
revoke all on function public.push_test_me(text, text) from public, anon, authenticated;
revoke all on function public.nb_push_test_me(text) from public, anon, authenticated;

commit;

select
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = '_push_batch_at') = '6f7d735286c71b1f07999387a7b98ade' as back_to_127,
  not has_function_privilege('authenticated', 'public.set_nb_reminder(text, date)', 'execute')
    and not has_function_privilege('authenticated', 'public.push_test_me(text, text)', 'execute') as rpcs_closed,
  public._nb_server_cfg('2026-12-14') is null as switch_off;
