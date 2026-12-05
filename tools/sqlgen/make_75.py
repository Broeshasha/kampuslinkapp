"""Builds backend/sql/75_DAILY5_DONE.sql and its rollback from the LIVE text of
sync_progress (= 59_B09_REAL_DATES.sql, confirmed by the founder's export of
1 Dec 2026; the live body uses CRLF line ends).

  python tools/sqlgen/make_75.py
"""
import hashlib
import re
from pathlib import Path

root = Path(__file__).resolve().parents[2]
src = (root / 'backend/sql/59_B09_REAL_DATES.sql').read_text(encoding='utf-8')
m = re.search(r'CREATE OR REPLACE FUNCTION public\.sync_progress\(p_ops jsonb\)\n(.*?)AS \$function\$(.*?)\$function\$;',
              src, flags=re.S)
header, body_lf = m.group(1), m.group(2)
body_live = body_lf.replace('\r\n', '\n').replace('\n', '\r\n')
live_md5 = hashlib.md5(body_live.encode('utf-8')).hexdigest()

anchor = "      elsif v_kind = 'helper_use' then\r\n        perform public._apply_helper_use(uid, v_pl);\r\n"
assert anchor in body_live
new_body = body_live.replace(
    anchor,
    anchor + "      elsif v_kind = 'daily5_done' then\r\n"
             "        perform public._apply_daily5_done(uid, v_pl);   -- 75: «تحدي اليوم» finished\r\n", 1)
new_md5 = hashlib.md5(new_body.encode('utf-8')).hexdigest()


def fn(body: str) -> str:
    return ('CREATE OR REPLACE FUNCTION public.sync_progress(p_ops jsonb)\n' + header
            + 'AS $function$' + body + '$function$;\n')


guard = f"""do $g$
declare h text;
begin
  select md5(p.prosrc) into h from pg_proc p
   where p.proname = 'sync_progress' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '{live_md5}' and h is distinct from '{new_md5}' then
    raise exception '75 STOPPED: the live sync_progress is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;
"""

up = f"""-- =====================================================================
-- 75_DAILY5_DONE.sql  (Phase 2 backend step 3: «تحدي اليوم» finished)
-- New outbox op "daily5_done" {{stream, day, score, seconds, at}} sent by the app when a student finishes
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

{guard}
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

{fn(new_body)}
commit;

select '75 daily5_done ready' as result,
       (select count(*) from pg_proc where proname = '_apply_daily5_done') as helper,
       position('daily5_done' in (select prosrc from pg_proc where proname = 'sync_progress'
                                  and pronamespace = 'public'::regnamespace)) > 0 as sync_progress_knows_it;
"""

down = f"""-- 75_ROLLBACK_DAILY5_DONE.sql
-- Puts sync_progress back to the live text of 1 Dec 2026 (without the daily5_done branch): the app's
-- daily5_done ops are then rejected and kept on the phone, as for any unknown op. The table
-- kl_daily5_results and its rows stay (no DROP, no delete). Safe to run twice.
begin;
{fn(body_live)}
do $r$ begin
  if to_regprocedure('public._apply_daily5_done(uuid, jsonb)') is not null then
    revoke all on function public._apply_daily5_done(uuid, jsonb) from public, anon, authenticated;
  end if;
end $r$;
commit;

select md5(prosrc) = '{live_md5}' as sync_progress_is_back_to_1_dec
  from pg_proc where proname = 'sync_progress' and pronamespace = 'public'::regnamespace;
"""

(root / 'backend/sql/75_DAILY5_DONE.sql').write_text(up, encoding='utf-8', newline='\n')
(root / 'backend/sql/75_ROLLBACK_DAILY5_DONE.sql').write_text(down, encoding='utf-8', newline='\n')
print('live md5', live_md5, 'new md5', new_md5)
