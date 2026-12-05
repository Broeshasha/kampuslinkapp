"""Builds backend/sql/87_FIRST_MATCH.sql and its rollback.
sync_progress = the version 75 put live (1 Dec 2026, CRLF body); _streak_qualifies = the version 77 put live.

  python tools/sqlgen/make_87.py
"""
import hashlib
import re
from pathlib import Path

root = Path(__file__).resolve().parents[2]
s75 = (root / 'backend/sql/75_DAILY5_DONE.sql').read_bytes().decode('utf-8')
i = s75.index('CREATE OR REPLACE FUNCTION public.sync_progress')
sp_head, rest = s75[i:].split('AS $function$', 1)
sp = rest.split('$function$;', 1)[0]
assert '\r\n' in sp and 'daily5_done' in sp

s77 = (root / 'tools/sqlgen/streak_core_body.sql').read_text(encoding='utf-8')
m = re.search(r'(create or replace function public\._streak_qualifies\(.*? as )\$\$(.*?)\$\$;', s77, flags=re.S)
sq_head, sq = m.group(1), m.group(2)


def md5_nocr(s):
    return hashlib.md5(s.replace('\r', '').encode('utf-8')).hexdigest()


def patch(b, anchor, new):
    assert b.count(anchor) == 1, anchor
    return b.replace(anchor, new)


anchor = "        perform public._apply_daily5_done(uid, v_pl);   -- 75: «تحدي اليوم» finished\r\n"
nsp = patch(sp, anchor, anchor + "      elsif v_kind = 'first_match_done' then\r\n"
                                 "        perform public._apply_first_match_done(uid, v_pl);   -- 87: first match finished\r\n")
nsq = patch(sq, "      or exists (select 1 from public.kl_daily5_results r where r.user_id = p_user and r.day = p_day)\n",
            "      or exists (select 1 from public.kl_daily5_results r where r.user_id = p_user and r.day = p_day)\n"
            "      or exists (select 1 from public.kl_first_match f where f.user_id = p_user and f.day = p_day)   -- 87\n")

guard = "do $g$\ndeclare h text;\nbegin\n" + "\n".join(f"""  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = '{n}' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '{md5_nocr(o)}' and h is distinct from '{md5_nocr(nw)}' then
    raise exception '87 STOPPED: {n} is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;""" for n, o, nw in [('sync_progress', sp, nsp), ('_streak_qualifies', sq, nsq)]) + "\nend $g$;\n"

up = f"""-- =====================================================================
-- 87_FIRST_MATCH.sql  (Phase 2 backend step 9: the first match of a new student, PLAN_1.5.0)
-- New outbox op "first_match_done" {{stream, score, bot_score, seconds, at}} sent by the new app when a new student
-- finishes the 5-question first match (against the labelled bot «روبوت فهمت · مبتدئ»). The 5 answers still travel
-- as normal "answer" ops.
--   * kl_first_match: ONE row per student, ever (a second first match adds nothing).
--   * +30 XP once (app_config first_match_xp, inside the daily XP cap); with the new streak rule (77) the day of
--     the first match counts as a streak day (5 questions, like «تحدي اليوم»).
--   * get_first_match(): the app asks if this student already played it (new phone, reinstall).
--   * the metric "first match finished" (target 80%+ of new students) comes from this table.
-- Changes sync_progress (one new branch, after daily5_done) and _streak_qualifies (one line). Guarded: stops,
-- changing nothing, if either is not the version 75 / 77 put live. Old apps never send this op.
-- Safe to run twice. No DROP, no delete. Test: 88_TEST_FIRST_MATCH.sql.
-- =====================================================================
begin;

{guard}
insert into public.app_config (key, value) values ('first_match_xp', '30'::jsonb)
on conflict (key) do nothing;

create table if not exists public.kl_first_match (
  user_id    uuid primary key references public.profiles(id) on delete cascade,
  stream     text not null check (stream in ('se', 'm', 'uni', 'other')),
  score      smallint not null check (score between 0 and 5),
  bot_score  smallint check (bot_score between 0 and 5),
  seconds    integer not null check (seconds between 0 and 3600),
  day        date not null,
  done_at    timestamptz not null,
  created_at timestamptz not null default now()
);
alter table public.kl_first_match enable row level security;   -- no policy: only the functions below
revoke all on public.kl_first_match from anon, authenticated;

create or replace function public._apply_first_match_done(p_uid uuid, pl jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_at  timestamptz := public._op_at(pl);                       -- clamped: not future, max 14 days old
  v_day date := (v_at at time zone 'Africa/Algiers')::date;
  v_stream text := lower(coalesce(pl ->> 'stream', ''));
  v_score  int := least(greatest(coalesce(nullif(pl ->> 'score', '')::int, 0), 0), 5);
  v_bot    int := case when nullif(pl ->> 'bot_score', '') is null then null
                       else least(greatest((pl ->> 'bot_score')::int, 0), 5) end;
  v_secs   int := least(greatest(coalesce(nullif(pl ->> 'seconds', '')::int, 0), 0), 3600);
begin
  if v_stream not in ('se', 'm', 'uni') then v_stream := 'other'; end if;
  insert into public.kl_first_match (user_id, stream, score, bot_score, seconds, day, done_at)
  values (p_uid, v_stream, v_score, v_bot, v_secs, v_day, v_at)
  on conflict (user_id) do nothing;
  if found then
    perform public._touch_activity(p_uid, public._cfg_int('first_match_xp', 30), v_day);   -- XP (capped) + day
  end if;
end $$;
revoke all on function public._apply_first_match_done(uuid, jsonb) from public, anon, authenticated;

create or replace function public.get_first_match()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare uid uuid := auth.uid(); f public.kl_first_match;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into f from public.kl_first_match where user_id = uid;
  if f.user_id is null then return jsonb_build_object('done', false); end if;
  return jsonb_build_object('done', true, 'stream', f.stream, 'score', f.score, 'bot_score', f.bot_score, 'day', f.day);
end $$;
revoke all on function public.get_first_match() from public, anon;
grant execute on function public.get_first_match() to authenticated;

{sq_head}$${nsq}$$;

{sp_head}AS $function${nsp}$function$;
commit;

select '87 first match ready' as result,
       position('first_match_done' in (select prosrc from pg_proc where proname = 'sync_progress'
                                         and pronamespace = 'public'::regnamespace)) > 0 as sync_progress_knows_it,
       has_function_privilege('authenticated', 'public.get_first_match()', 'execute') as students_can_ask;
"""

down = f"""-- 87_ROLLBACK_FIRST_MATCH.sql - ONLY if 87 causes a problem. Puts sync_progress back as 75 left it and
-- _streak_qualifies as 77 left it (first_match_done ops are then rejected and kept on the phone, as any unknown op).
-- The table and its rows stay (no DROP, no delete). Safe to run twice.
begin;
{sp_head}AS $function${sp}$function$;

{sq_head}$${sq}$$;
do $r$ begin
  if to_regprocedure('public.get_first_match()') is not null then
    revoke all on function public.get_first_match() from public, anon, authenticated;
  end if;
end $r$;
commit;

select bool_and(case p.proname
         when 'sync_progress'     then md5(replace(p.prosrc, chr(13), '')) = '{md5_nocr(sp)}'
         when '_streak_qualifies' then md5(replace(p.prosrc, chr(13), '')) = '{md5_nocr(sq)}' end) as back_to_75_and_77
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname in ('sync_progress', '_streak_qualifies');
"""

(root / 'backend/sql/87_FIRST_MATCH.sql').write_text(up, encoding='utf-8', newline='\n')
(root / 'backend/sql/87_ROLLBACK_FIRST_MATCH.sql').write_text(down, encoding='utf-8', newline='\n')
print('sync_progress', md5_nocr(sp), md5_nocr(nsp), '_streak_qualifies', md5_nocr(sq), md5_nocr(nsq))
