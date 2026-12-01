"""Builds backend/sql/85_COMEBACK_PUSH.sql and its rollback from push_batch as 83 left it (live since 1 Dec 2026).

  python tools/sqlgen/make_85.py
"""
import hashlib
from pathlib import Path

root = Path(__file__).resolve().parents[2]
s83 = (root / 'backend/sql/83_DAILY_PUSH.sql').read_bytes().decode('utf-8')
i = s83.index('CREATE OR REPLACE FUNCTION public.push_batch')
head, rest = s83[i:].split('AS $function$', 1)
body = rest.split('$function$;', 1)[0]
assert '\r\n' in body and 'daily5' in body


def md5_nocr(s):
    return hashlib.md5(s.replace('\r', '').encode('utf-8')).hexdigest()


def crlf(s):
    return s.replace('\r\n', '\n').replace('\n', '\r\n')


def patch(b, anchor, new):
    assert b.count(anchor) == 1, anchor
    return b.replace(anchor, new)


nb = patch(body, "  v_kind text;   -- 83\r\n",
           "  v_kind text;   -- 83\r\n  v_q bigint; v_n int;   -- 85\r\n")
nb = patch(nb, "       and s.step < 4\r\n",
           "       and s.step < jsonb_array_length(steps)   -- 85: one step per entry of push_missed_days\r\n")
nb = patch(nb, "  if extract(hour from now_dz) < 7 or extract(hour from now_dz) >= 22 then return out; end if;\r\n",
           "  if extract(hour from now_dz) < 7 or extract(hour from now_dz) >= 22 then return out; end if;\r\n"
           + crlf("""
  -- 85: question stats for the comeback text, refreshed at most once every 20 hours (one batch, not per push)
  if coalesce((select max(q.updated_at) from public.kl_question_stats q), '-infinity'::timestamptz) < now() - interval '20 hours' then
    perform public._refresh_question_stats();
  end if;
""").lstrip('\r\n'))
nb = patch(nb, "    -- mark first (at most once), the Worker sends right after\r\n", crlf("""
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
""").lstrip('\r\n') + "    -- mark first (at most once), the Worker sends right after\r\n")
nb = patch(nb, "                                     'kind', 'comeback', 'step', r.step + 1);\r\n",
           "                                     'kind', 'comeback', 'step', r.step + 1, 'question_id', v_q);   -- 85\r\n")


def fn(b):
    return head + 'AS $function$' + b + '$function$;\n'


up = f"""-- =====================================================================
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
  if h is distinct from '{md5_nocr(body)}' and h is distinct from '{md5_nocr(nb)}' then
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

{fn(nb)}
revoke all on function public.push_batch(integer) from public, anon, authenticated;
grant execute on function public.push_batch(integer) to service_role;
commit;

select '85 comeback push ready' as result,
       (select value from public.app_config where key = 'push_missed_days') as days_away,
       position('kl_question_stats' in (select prosrc from pg_proc where proname = 'push_batch'
                                         and pronamespace = 'public'::regnamespace)) > 0 as push_batch_knows_it,
       has_function_privilege('authenticated', 'public.push_batch(integer)', 'execute') as students_can_call_it;
"""

down = f"""-- 85_ROLLBACK_COMEBACK_PUSH.sql - ONLY if 85 causes a problem. Puts push_batch back as 83 left it and the days
-- away back to 1, 3, 6, 13. The stats table stays (no DROP, no delete). Safe to run twice.
begin;
{fn(body)}
revoke all on function public.push_batch(integer) from public, anon, authenticated;
grant execute on function public.push_batch(integer) to service_role;
update public.app_config set value = '[1,3,6,13]'::jsonb, updated_at = now()
 where key = 'push_missed_days' and value = '[2,4,7,14,30]'::jsonb;
commit;

select md5(replace(prosrc, chr(13), '')) = '{md5_nocr(body)}' as push_batch_back_to_83
  from pg_proc where proname = 'push_batch' and pronamespace = 'public'::regnamespace;
"""

(root / 'backend/sql/85_COMEBACK_PUSH.sql').write_text(up, encoding='utf-8', newline='\n')
(root / 'backend/sql/85_ROLLBACK_COMEBACK_PUSH.sql').write_text(down, encoding='utf-8', newline='\n')
print('83', md5_nocr(body), '85', md5_nocr(nb))
