-- =====================================================================
-- 83_DAILY_PUSH.sql  (Phase 2 backend step 7: the daily push «تحدي اليوم»)
-- push_batch (the list kl-push sends every 15 min) gets a second part after the comeback pushes:
--   WHO   students on the new app (they finished «تحدي اليوم» at least once), who studied yesterday or today,
--         have notifications on, have not done today's challenge and whose day does not count yet.
--   WHEN  their reminder time + 60 min (the phone's own reminder comes first), latest 21:30; no time = 20:00.
--         Never 22:00-07:00, never in school hours (Sun-Thu before 17:00, Tuesday before 12:00).
--   HOW MANY  still at most ONE server push per student per day (all kinds together).
--   TEXT  streak 2+ -> "Fhemt 🔥 N · Today's challenge keeps your streak going: just 5 questions."
--         else      -> "Fhemt · Today's challenge is ready: 5 bac-level questions."
--         (no name on the lock screen, no guilt words; editable in kl_notification_templates, kinds daily5 /
--          streak_save; Arabic marked "needs native check").
-- Switch: app_config push_daily5_enabled (true). kl_push_log gets a "kind" column (old rows = comeback).
-- The comeback part of push_batch is unchanged. Guarded: stops, changing nothing, if push_batch is not the
-- live text of 1 Dec 2026. Old apps: they never did «تحدي اليوم», so they get nothing new.
-- Safe to run twice. No DROP of data, no delete. Test: 84_TEST_DAILY_PUSH.sql.
-- =====================================================================
begin;

do $g$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = 'push_batch' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from 'e9728218f049ecf6e7528d1af6897098' and h is distinct from 'aab5df6d3c2572035bcb0e97a36f8e3d' then
    raise exception '83 STOPPED: the live push_batch is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

insert into public.app_config (key, value) values ('push_daily5_enabled', 'true'::jsonb)
on conflict (key) do nothing;

alter table public.kl_push_log add column if not exists kind text not null default 'comeback';

-- two new template kinds (the list keeps every kind that exists today)
do $k$
declare c text; d text;
begin
  select conname, pg_get_constraintdef(oid) into c, d from pg_constraint
   where conrelid = 'public.kl_notification_templates'::regclass and contype = 'c' and conname = 'kl_notification_templates_kind_check';
  if c is not null and position('daily5' in d) = 0 then
    alter table public.kl_notification_templates drop constraint kl_notification_templates_kind_check;
    alter table public.kl_notification_templates add constraint kl_notification_templates_kind_check
      check (kind in ('due_cards', 'new_lesson', 'streak', 'generic', 'second_chance', 'exam_season', 'story_qotd',
                      'comeback', 'daily5', 'streak_save'));
  end if;
end $k$;

insert into public.kl_notification_templates (kind, lang, title, body) values
  ('daily5', 'ar', 'Fhemt', 'تحدي اليوم جاهز: 5 أسئلة بمستوى البكالوريا.'),
  ('daily5', 'fr', 'Fhemt', 'Le défi du jour est prêt : 5 questions niveau bac.'),
  ('daily5', 'en', 'Fhemt', 'Today''s challenge is ready: 5 bac-level questions.'),
  ('streak_save', 'ar', 'Fhemt 🔥 {streak}', 'تحدي اليوم يكمّل سلسلتك: 5 أسئلة فقط.'),
  ('streak_save', 'fr', 'Fhemt 🔥 {streak}', 'Le défi du jour prolonge ta série : juste 5 questions.'),
  ('streak_save', 'en', 'Fhemt 🔥 {streak}', 'Today''s challenge keeps your streak going: just 5 questions.')
on conflict (kind, lang, body) do nothing;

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
begin
  if coalesce((select value from public.app_config where key = 'push_enabled'), 'true'::jsonb) <> 'true'::jsonb then
    return out;
  end if;
  if extract(hour from now_dz) < 7 or extract(hour from now_dz) >= 22 then return out; end if;

  for r in
    select s.user_id, s.step, coalesce(p.preferred_language, 'fr') as lang,
           array_agg(t.token) as tokens
      from public.user_reminder_state s
      join public.profiles p on p.id = s.user_id
      join public.push_tokens t on t.user_id = s.user_id
     where not coalesce(s.unsubscribed, false)
       and not coalesce(s.stopped, false)
       and (s.paused_until is null or s.paused_until < now())
       and s.step < 4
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
    -- mark first (at most once), the Worker sends right after
    update public.user_reminder_state set step = r.step + 1, last_sent_at = now() where user_id = r.user_id;
    insert into public.kl_push_log (user_id, day, step, tokens) values (r.user_id, today, r.step + 1, cardinality(r.tokens))
      on conflict (user_id, day) do nothing;
    out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                     'kind', 'comeback', 'step', r.step + 1);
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

select '83 daily push ready' as result,
       position('daily5' in (select prosrc from pg_proc where proname = 'push_batch'
                              and pronamespace = 'public'::regnamespace)) > 0 as push_batch_knows_it,
       (select count(*) from public.kl_notification_templates where kind in ('daily5', 'streak_save')) as templates_6,
       has_function_privilege('authenticated', 'public.push_batch(integer)', 'execute') as students_can_call_it;
