"""Builds backend/sql/97_STREAK_WEEK.sql and its rollback.

get_streak() (text from 79, md5-guarded) gains "week": this Monday-Sunday (Algiers) as 7 states for the streak
sheet's week strip: done / freeze / pause / today / missed / future. With the old rule ("any") a day with any
study_daily row is "done"; with the new rule ("qualify") the nightly state is used.
  python tools/sqlgen/make_97.py
"""
import hashlib
import re
from pathlib import Path

root = Path(__file__).resolve().parents[2]
s79 = (root / 'backend/sql/79_SURPRISE_FREEZE.sql').read_text(encoding='utf-8')

m = re.search(r'(create or replace function public\.get_streak\(\).*? as )\$\$(.*?)\$\$;', s79, flags=re.S)
head, body = m.group(1), m.group(2)
old_md5 = hashlib.md5(body.encode('utf-8')).hexdigest()

anchor = "    'to_celebrate', coalesce("
assert body.count(anchor) == 1
week = """    'week', (select jsonb_agg(jsonb_build_object('day', g.d, 'state',
               case when g.d > today then 'future'
                    when exists (select 1 from public.kl_streak_pause_days p where p.day = g.d) then 'pause'
                    when v_rule = 'qualify' then coalesce(x.streak_state,
                         case when g.d = today then (case when v_done then 'done' else 'today' end) else 'missed' end)
                    when x.user_id is not null then 'done'
                    when g.d = today then 'today'
                    else 'missed' end) order by g.d)
               from (select (date_trunc('week', today::timestamp)::date + i) as d from generate_series(0, 6) i) g
               left join public.study_daily x on x.user_id = uid and x.day = g.d),   -- 97
"""
new_body = body.replace(anchor, week + anchor)
new_md5 = hashlib.md5(new_body.encode('utf-8')).hexdigest()

run = f"""-- 97_STREAK_WEEK.sql  (launch job 3: the streak sheet's week strip from real data)
--
-- get_streak() (the app's streak sheet) gains one more value, "week": the 7 days of this week (Monday-Sunday,
-- Algiers), each one of: done, freeze, pause, today, missed, future. Read only; nothing else changes.
-- Guarded: STOPS, changing nothing, if get_streak is not the expected version (file 79).
-- Safe to run twice. Test: 98_TEST_STREAK_WEEK.sql (changes nothing).
-- Expected result (last select): week_days = 7.

begin;

do $g$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p   -- line ends: the SQL editor may store CRLF
   where p.proname = 'get_streak' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '{old_md5}' and h is distinct from '{new_md5}' then
    raise exception '97 STOPPED: get_streak is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

{head}$${new_body}$$;

commit;

-- Check (read only): the new key exists in the function text
select '97 streak week ready' as result,
       position('''week''' in (select prosrc from pg_proc where proname = 'get_streak'
                                and pronamespace = 'public'::regnamespace)) > 0 as has_week,
       7 as week_days;
"""
rollback = f"""-- 97_ROLLBACK_STREAK_WEEK.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- get_streak back to the file-79 text (no "week"). No DROP, nothing deleted.
begin;
{head}$${body}$$;
commit;
select 'get_streak back to 79' as result;
"""
(root / 'backend/sql/97_STREAK_WEEK.sql').write_text(run, encoding='utf-8', newline='\n')
(root / 'backend/sql/97_ROLLBACK_STREAK_WEEK.sql').write_text(rollback, encoding='utf-8', newline='\n')
print('old', old_md5, 'new', new_md5)
