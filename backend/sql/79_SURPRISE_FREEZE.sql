-- =====================================================================
-- 79_SURPRISE_FREEZE.sql  (Phase 2 backend step 5: surprise reward)
-- The 3rd «تحدي اليوم» finished in a week (Monday-Sunday, Algiers) gives a bonus freeze ("Surprise! A bonus
-- freeze"), if the student holds fewer than 3. At most one a week. No chance, no loot box, never money.
-- Only while the new streak rule is on (app_config streak_rule = "qualify"); with it off nothing changes.
-- get_streak also returns surprise_week (given this week?) and daily5_week (challenges done this week).
-- Changes 3 functions added by 75 / 77 (guarded: stops, changing nothing, if one is not the expected text).
-- Safe to run twice. No DROP, no delete. Rollback: 79_ROLLBACK_SURPRISE_FREEZE.sql. Test: 80_TEST_SURPRISE_FREEZE.sql.
-- =====================================================================
begin;

do $g$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p   -- line ends: the SQL editor may store CRLF
   where p.proname = '_apply_daily5_done' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '2cc82c4bcab43bce7bce8c16b7700498' and h is distinct from '6358652c89dfb61e4abb67672cedbe98' then
    raise exception '79 STOPPED: _apply_daily5_done is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p   -- line ends: the SQL editor may store CRLF
   where p.proname = '_earn_freeze' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '6264d13bb1ba0bab9d1371a25cecb675' and h is distinct from '350fbbb5eee2f779463e346e850d8ca2' then
    raise exception '79 STOPPED: _earn_freeze is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p   -- line ends: the SQL editor may store CRLF
   where p.proname = 'get_streak' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '36369a18112cbb440212af295e8b4d56' and h is distinct from '52dd70245e564a1407dc827be60f1da3' then
    raise exception '79 STOPPED: get_streak is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

create unique index if not exists kl_freeze_ledger_surprise_once on public.kl_freeze_ledger (user_id, week)
  where reason = 'surprise';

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
    -- 79: surprise reward = the 3rd «تحدي اليوم» of the week gives a bonus freeze (max 1 a week, new rule only)
    if public._streak_rule() = 'qualify'
       and (select count(*) from public.kl_daily5_results r where r.user_id = p_uid
              and r.day >= date_trunc('week', v_day::timestamp)::date
              and r.day < date_trunc('week', v_day::timestamp)::date + 7) = 3 then
      perform public._earn_freeze(p_uid, 'surprise', v_day);
    end if;
  end if;
end $$;

create or replace function public._earn_freeze(p_user uuid, p_reason text, p_day date)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  v_week date := date_trunc('week', p_day::timestamp)::date;
  fz int;
begin
  if p_reason in ('answers10', 'surprise') and exists (select 1 from public.kl_freeze_ledger l
       where l.user_id = p_user and l.reason = p_reason and l.week = v_week) then   -- 79: both weekly
    return false;
  end if;
  insert into public.kl_user_streak (user_id) values (p_user) on conflict (user_id) do nothing;
  select u.freezes into fz from public.kl_user_streak u where u.user_id = p_user for update;
  if coalesce(fz, 0) >= public._cfg_int('freeze_cap', 3) then return false; end if;
  update public.kl_user_streak set freezes = freezes + 1, updated_at = now() where user_id = p_user;
  insert into public.kl_freeze_ledger (user_id, delta, reason, week) values (p_user, 1, p_reason, v_week);
  return true;
end $$;

create or replace function public.get_streak()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  today date := public.algiers_today();
  st public.study_stats; ks public.kl_user_streak; dd public.study_daily;
  v_cur int; v_rule text := public._streak_rule(); v_next int; v_done boolean;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into st from public.study_stats s where s.user_id = uid;
  select * into ks from public.kl_user_streak u where u.user_id = uid;
  select * into dd from public.study_daily x where x.user_id = uid and x.day = today;
  v_cur := case when st.last_active_date >= today - 1 then coalesce(st.current_streak, 0) else 0 end;
  v_done := case when v_rule = 'qualify' then coalesce(dd.streak_state = 'done', false)
                 else st.last_active_date = today end;
  select min(x::int) into v_next from jsonb_array_elements_text(coalesce(
    (select c.value from public.app_config c where c.key = 'streak_milestones'), '[]'::jsonb)) x where x::int > v_cur;
  return jsonb_build_object(
    'rule', v_rule,
    'current', v_cur,
    'longest', coalesce(st.longest_streak, 0),
    'last_day', st.last_active_date,
    'today', jsonb_build_object(
      'answers', coalesce(dd.answers, 0), 'need_answers', public._cfg_int('streak_min_answers', 5),
      'lessons', coalesce(dd.episodes, 0), 'live', coalesce(dd.live_sessions, 0),
      'daily5', exists (select 1 from public.kl_daily5_results r where r.user_id = uid and r.day = today),
      'done', coalesce(v_done, false),
      'paused', exists (select 1 from public.kl_streak_pause_days p where p.day = today)),
    'freezes', coalesce(ks.freezes, 0),
    'freeze_cap', public._cfg_int('freeze_cap', 3),
    'repair', case when ks.repair_streak is not null and ks.repair_until > now() then jsonb_build_object(
                'streak', ks.repair_streak, 'until', ks.repair_until,
                'need_answers', public._cfg_int('streak_repair_answers', 10),
                'need_lessons', public._cfg_int('streak_repair_lessons', 2)) end,
    'next_milestone', v_next,
    'surprise_week', exists (select 1 from public.kl_freeze_ledger l where l.user_id = uid and l.reason = 'surprise'
                              and l.week = date_trunc('week', today::timestamp)::date),   -- 79
    'daily5_week', (select count(*) from public.kl_daily5_results r where r.user_id = uid
                     and r.day >= date_trunc('week', today::timestamp)::date and r.day <= today),
    'to_celebrate', coalesce((select jsonb_agg(m.milestone order by m.milestone) from public.kl_streak_milestones m
                               where m.user_id = uid and m.celebrated_at is null), '[]'::jsonb));
end $$;

commit;

select '79 surprise freeze ready' as result,
       position('surprise' in (select prosrc from pg_proc where proname = '_apply_daily5_done'
                                and pronamespace = 'public'::regnamespace)) > 0 as daily5_gives_it,
       has_function_privilege('authenticated', 'public._earn_freeze(uuid, text, date)', 'execute') as students_can_earn_directly;
