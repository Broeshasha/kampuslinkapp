"""Builds backend/sql/83_DAILY_PUSH.sql and its rollback from the LIVE push_batch
(backend/sql/live/push_batch_2026-12-01.sql = the founder's export of 1 Dec 2026, CRLF body).

  python tools/sqlgen/make_83.py
"""
import hashlib
from pathlib import Path

root = Path(__file__).resolve().parents[2]
live = (root / 'backend/sql/live/push_batch_2026-12-01.sql').read_bytes().decode('utf-8')
head, rest = live.split('AS $function$', 1)
body = rest.rsplit('$function$', 1)[0]
assert '\r\n' in body


def md5_nocr(s):
    return hashlib.md5(s.replace('\r', '').encode('utf-8')).hexdigest()


def crlf(s):
    return s.replace('\r\n', '\n').replace('\n', '\r\n')


def patch(b, anchor, new):
    assert b.count(anchor) == 1, anchor
    return b.replace(anchor, new)


nb = patch(body, "  title  text; body text;\r\n",
           "  title  text; body text;\r\n"
           "  v_kind text;   -- 83\r\n")
DAILY = crlf("""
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
""")
nb = patch(nb, "  end loop;\r\n  return out;\r\nend\r\n", "  end loop;\r\n" + DAILY.lstrip('\r\n') + "  return out;\r\nend\r\n")


def fn(b):
    return head + 'AS $function$' + b + '$function$;\n'


up = f"""-- =====================================================================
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
  if h is distinct from '{md5_nocr(body)}' and h is distinct from '{md5_nocr(nb)}' then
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
  ('streak_save', 'ar', 'Fhemt 🔥 {{streak}}', 'تحدي اليوم يكمّل سلسلتك: 5 أسئلة فقط.'),
  ('streak_save', 'fr', 'Fhemt 🔥 {{streak}}', 'Le défi du jour prolonge ta série : juste 5 questions.'),
  ('streak_save', 'en', 'Fhemt 🔥 {{streak}}', 'Today''s challenge keeps your streak going: just 5 questions.')
on conflict (kind, lang, body) do nothing;

{fn(nb)}
revoke all on function public.push_batch(integer) from public, anon, authenticated;
grant execute on function public.push_batch(integer) to service_role;
commit;

select '83 daily push ready' as result,
       position('daily5' in (select prosrc from pg_proc where proname = 'push_batch'
                              and pronamespace = 'public'::regnamespace)) > 0 as push_batch_knows_it,
       (select count(*) from public.kl_notification_templates where kind in ('daily5', 'streak_save')) as templates_6,
       has_function_privilege('authenticated', 'public.push_batch(integer)', 'execute') as students_can_call_it;
"""

down = f"""-- 83_ROLLBACK_DAILY_PUSH.sql - ONLY if 83 causes a problem. Puts push_batch back to the live text of 1 Dec 2026
-- (comeback pushes only). The column, the setting and the templates stay (no DROP, no delete). Safe to run twice.
begin;
{fn(body)}
revoke all on function public.push_batch(integer) from public, anon, authenticated;
grant execute on function public.push_batch(integer) to service_role;
commit;

select md5(replace(prosrc, chr(13), '')) = '{md5_nocr(body)}' as push_batch_back_to_1_dec
  from pg_proc where proname = 'push_batch' and pronamespace = 'public'::regnamespace;
"""

(root / 'backend/sql/83_DAILY_PUSH.sql').write_text(up, encoding='utf-8', newline='\n')
(root / 'backend/sql/83_ROLLBACK_DAILY_PUSH.sql').write_text(down, encoding='utf-8', newline='\n')
print('live', md5_nocr(body), 'new', md5_nocr(nb))
