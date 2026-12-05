-- =====================================================================
-- 77_STREAK_CORE.sql  (Phase 2 backend step 4: streak core, PLAN_COMEBACK Part A)
-- OFF until the founder switches it on (app_config streak_rule = "qualify", with the big update).
-- While it is off, every student keeps today's streak rule exactly (the old code runs unchanged).
--
-- When ON:
--   * a streak day = 5 different quiz answers, OR 1 lesson finished, OR 1 Live session, OR «تحدي اليوم» done
--     (counted on the day the work was DONE, offline ok; late ops fix their day).
--   * freezes: 2 once per student (the switch-day gift), max 3 held, used automatically on a missed day by
--     the nightly close. Earned: 10 answers in a day (max 1 a week), each milestone reached.
--   * repair: within 48 h of a break, a double day (10 answers or 2 lessons) brings the old streak back.
--   * pause days (bac exam, results day): neither count nor break. Filled later by the founder.
--   * milestones 3/7/14/30/50/66/100/200/365: one row each, celebrated once (2 phones ok).
--   * streak_close_day(): nightly batch (server key only), ONE call per night.
--   * get_streak() for the app; celebrate_milestone(n).
-- Counters (answers, lessons) are counted from now on, switch on or off (they change nothing on their own).
-- Patches 3 live functions (texts of the founder's export, 1 Dec 2026), each guarded: the file stops and
-- changes nothing if one is not exactly that version.
-- Safe to run twice. No DROP, no delete. Rollback: 77_ROLLBACK_STREAK_CORE.sql. Test: 78_TEST_STREAK_CORE.sql.
-- =====================================================================
begin;

do $g$
declare h text;
begin
  select md5(p.prosrc) into h from pg_proc p
   where p.proname = '_touch_activity' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from 'c6e7a7232aa1118e5892a7a0cab4afa8' and h is distinct from '386ad184ee4a3020e2e273a6fedb8f77' then
    raise exception '77 STOPPED: the live _touch_activity is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
  select md5(p.prosrc) into h from pg_proc p
   where p.proname = 'submit_answer' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '685156ff1e79813f352616292188929f' and h is distinct from 'cb44132cf3062a3fa3df35e451e1b2fd' then
    raise exception '77 STOPPED: the live submit_answer is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
  select md5(p.prosrc) into h from pg_proc p
   where p.proname = 'complete_lesson' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from 'b4e35f48177d8a3e6237f4489d8a4921' and h is distinct from 'dd63980406282dd11644a1fb8f0d686c' then
    raise exception '77 STOPPED: the live complete_lesson is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

-- 1) Settings (change any time in the SQL editor). streak_rule: "any" = today's rule, "qualify" = the new rule.
insert into public.app_config (key, value) values
  ('streak_rule', '"any"'::jsonb),
  ('streak_min_answers', '5'::jsonb),
  ('streak_repair_answers', '10'::jsonb),
  ('streak_repair_lessons', '2'::jsonb),
  ('streak_repair_hours', '48'::jsonb),
  ('freeze_cap', '3'::jsonb),
  ('freeze_signup', '2'::jsonb),
  ('streak_milestones', '[3,7,14,30,50,66,100,200,365]'::jsonb)
on conflict (key) do nothing;

-- 2) Day counters + how the day counted (one row per student per day exists already).
alter table public.study_daily add column if not exists answers int not null default 0;
alter table public.study_daily add column if not exists episodes int not null default 0;
alter table public.study_daily add column if not exists live_sessions int not null default 0;
alter table public.study_daily add column if not exists streak_state text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'study_daily_streak_state_check') then
    alter table public.study_daily add constraint study_daily_streak_state_check
      check (streak_state in ('done', 'freeze', 'pause'));
  end if;
end $$;

-- 3) Freeze stock + repair window.
alter table public.kl_user_streak add column if not exists repair_until timestamptz;
alter table public.kl_user_streak add column if not exists repair_streak int;
alter table public.kl_user_streak add column if not exists broken_at date;
alter table public.kl_user_streak add column if not exists signup_given boolean not null default false;

-- 4) New tables (RLS on, no policy: students read them only through get_streak).
create table if not exists public.kl_freeze_ledger (
  id      bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  at      timestamptz not null default now(),
  delta   smallint not null check (delta between -3 and 3 and delta <> 0),
  reason  text not null check (reason in ('signup', 'answers10', 'chapter', 'milestone', 'group_goal', 'challenge',
                                          'surprise', 'auto_used', 'late_fix')),
  week    date not null                                   -- Monday of the week (weekly caps)
);
create index if not exists kl_freeze_ledger_user on public.kl_freeze_ledger (user_id, week);
create unique index if not exists kl_freeze_ledger_answers10_once on public.kl_freeze_ledger (user_id, week)
  where reason = 'answers10';
alter table public.kl_freeze_ledger enable row level security;
revoke all on public.kl_freeze_ledger from anon, authenticated;

create table if not exists public.kl_streak_milestones (
  user_id       uuid not null references public.profiles(id) on delete cascade,
  milestone     int not null,
  reached_at    timestamptz not null default now(),
  celebrated_at timestamptz,
  shared_at     timestamptz,
  primary key (user_id, milestone)
);
alter table public.kl_streak_milestones enable row level security;
revoke all on public.kl_streak_milestones from anon, authenticated;

create table if not exists public.kl_streak_pause_days (
  day    date primary key,
  reason text not null check (reason in ('bac_exam', 'bac_results'))
);
alter table public.kl_streak_pause_days enable row level security;
revoke all on public.kl_streak_pause_days from anon, authenticated;

-- 5) Helpers (server only).
create or replace function public._streak_rule()
returns text language sql stable security definer set search_path = public as $$
  select coalesce((select c.value #>> '{}' from public.app_config c where c.key = 'streak_rule'), 'any')
$$;

create or replace function public._streak_qualifies(p_user uuid, p_day date)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select d.answers >= public._cfg_int('streak_min_answers', 5) or d.episodes >= 1 or d.live_sessions >= 1
                     from public.study_daily d where d.user_id = p_user and d.day = p_day), false)
      or exists (select 1 from public.kl_daily5_results r where r.user_id = p_user and r.day = p_day)
$$;

-- +1 freeze unless already at the cap; "answers10" at most once a week. True when given.
create or replace function public._earn_freeze(p_user uuid, p_reason text, p_day date)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  v_week date := date_trunc('week', p_day::timestamp)::date;
  fz int;
begin
  if p_reason = 'answers10' and exists (select 1 from public.kl_freeze_ledger l
       where l.user_id = p_user and l.reason = 'answers10' and l.week = v_week) then
    return false;
  end if;
  insert into public.kl_user_streak (user_id) values (p_user) on conflict (user_id) do nothing;
  select u.freezes into fz from public.kl_user_streak u where u.user_id = p_user for update;
  if coalesce(fz, 0) >= public._cfg_int('freeze_cap', 3) then return false; end if;
  update public.kl_user_streak set freezes = freezes + 1, updated_at = now() where user_id = p_user;
  insert into public.kl_freeze_ledger (user_id, delta, reason, week) values (p_user, 1, p_reason, v_week);
  return true;
end $$;

-- The switch-day gift: 2 freezes once per student (never above the cap).
create or replace function public._streak_signup(p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
declare fz int; given boolean; add int;
begin
  insert into public.kl_user_streak (user_id) values (p_user) on conflict (user_id) do nothing;
  select u.freezes, u.signup_given into fz, given from public.kl_user_streak u where u.user_id = p_user for update;
  if given then return; end if;
  add := least(public._cfg_int('freeze_signup', 2), greatest(public._cfg_int('freeze_cap', 3) - coalesce(fz, 0), 0));
  update public.kl_user_streak set freezes = freezes + add, signup_given = true, updated_at = now() where user_id = p_user;
  if add > 0 then
    insert into public.kl_freeze_ledger (user_id, delta, reason, week)
    values (p_user, add, 'signup', date_trunc('week', public.algiers_today()::timestamp)::date);
  end if;
end $$;

-- 6) The new rule (called by _touch_activity when the switch is "qualify"). Same XP as before.
create or replace function public._touch_streak_v2(p_user uuid, p_xp integer, p_day date)
returns void language plpgsql security definer set search_path = public as $$
declare
  d      date := least(coalesce(p_day, public.algiers_today()), public.algiers_today());
  st     public.study_stats;
  ks     public.kl_user_streak;
  dd     public.study_daily;
  v_cap  integer := public._cfg_int('xp_daily_cap', 500);
  v_got  integer;
  v_xp   integer := greatest(coalesce(p_xp, 0), 0);
  s int; s0 int; v_last date; gap int; m int; counted boolean := false; v_week date;
begin
  insert into public.study_stats (user_id) values (p_user) on conflict (user_id) do nothing;
  select * into st from public.study_stats where user_id = p_user for update;

  if v_xp > 0 then
    insert into public.study_daily (user_id, day) values (p_user, d) on conflict (user_id, day) do nothing;
    select coalesce(x.xp, 0) into v_got from public.study_daily x where x.user_id = p_user and x.day = d;
    v_xp := least(v_xp, greatest(v_cap - coalesce(v_got, 0), 0));
    if v_xp > 0 then
      update public.study_daily set xp = xp + v_xp where user_id = p_user and day = d;
      update public.study_stats set xp = xp + v_xp where user_id = p_user;
    end if;
  end if;

  insert into public.user_reminder_state (user_id, last_active_at, step)
  values (p_user, now(), 0)
  on conflict (user_id) do update set last_active_at = now(), step = 0;

  if not public._streak_qualifies(p_user, d) then return; end if;   -- not a streak day (yet)

  perform public._streak_signup(p_user);
  insert into public.study_daily (user_id, day) values (p_user, d) on conflict (user_id, day) do nothing;
  select * into dd from public.study_daily x where x.user_id = p_user and x.day = d for update;
  select * into ks from public.kl_user_streak u where u.user_id = p_user for update;
  s := coalesce(st.current_streak, 0); s0 := s; v_last := st.last_active_date;
  v_week := date_trunc('week', d::timestamp)::date;

  if dd.streak_state is distinct from 'done' then
    if v_last is null or d > v_last then
      counted := true;
      gap := case when v_last is null then null
                  else (d - v_last - 1) - (select count(*)::int from public.kl_streak_pause_days p
                                            where p.day > v_last and p.day < d) end;
      if v_last is null or s = 0 then
        s := 1;
      elsif gap = 0 then
        s := s + 1;
      elsif gap between 1 and public._cfg_int('freeze_max_gap_days', 3) and coalesce(ks.freezes, 0) >= gap then
        -- the nightly close did not run for these days: use the freezes now
        update public.kl_user_streak set freezes = freezes - gap, last_freeze_on = d, last_freeze_days = gap,
               updated_at = now() where user_id = p_user;
        insert into public.kl_freeze_ledger (user_id, delta, reason, week) values (p_user, -gap, 'auto_used', v_week);
        insert into public.study_daily (user_id, day, streak_state)
        select p_user, g::date, 'freeze' from generate_series(v_last + 1, d - 1, interval '1 day') g
         where not exists (select 1 from public.kl_streak_pause_days p where p.day = g::date)
        on conflict (user_id, day) do update set streak_state = 'freeze' where public.study_daily.streak_state is null;
        s := s + 1;
      else
        -- missed days not covered and the close did not run: break now; repair window if still in time
        if now() < ((v_last + 2)::timestamp at time zone 'Africa/Algiers')
                   + make_interval(hours => public._cfg_int('streak_repair_hours', 48)) then
          update public.kl_user_streak set repair_streak = s, broken_at = v_last + 1,
                 repair_until = ((v_last + 2)::timestamp at time zone 'Africa/Algiers')
                                + make_interval(hours => public._cfg_int('streak_repair_hours', 48)),
                 updated_at = now() where user_id = p_user;
        end if;
        s := 1;
      end if;
    elsif dd.streak_state = 'freeze' then
      -- a late op shows that a day the close froze was really done: give the freeze back, count the day
      update public.kl_user_streak set freezes = least(freezes + 1, greatest(public._cfg_int('freeze_cap', 3), freezes)),
             updated_at = now() where user_id = p_user;
      insert into public.kl_freeze_ledger (user_id, delta, reason, week) values (p_user, 1, 'late_fix', v_week);
      s := s + 1;
    end if;
    -- a late op for the day the close BROKE the streak: the break did not happen
    select * into ks from public.kl_user_streak u where u.user_id = p_user;
    if ks.repair_streak is not null and ks.broken_at = d then
      s := ks.repair_streak + s + case when counted then 0 else 1 end;
      update public.kl_user_streak set repair_streak = null, repair_until = null, broken_at = null, updated_at = now()
       where user_id = p_user;
    end if;
    update public.study_daily set streak_state = 'done' where user_id = p_user and day = d;
  end if;

  -- repair: a double day inside the window brings the old streak back (once per break)
  select * into ks from public.kl_user_streak u where u.user_id = p_user;
  select * into dd from public.study_daily x where x.user_id = p_user and x.day = d;
  if ks.repair_streak is not null and ks.repair_until > now() and d > ks.broken_at
     and (dd.answers >= public._cfg_int('streak_repair_answers', 10)
          or dd.episodes >= public._cfg_int('streak_repair_lessons', 2)) then
    s := ks.repair_streak + s;
    update public.kl_user_streak set repair_streak = null, repair_until = null, broken_at = null,
           last_repair_on = d, updated_at = now() where user_id = p_user;
  end if;

  if s <> s0 or counted then
    update public.study_stats
       set current_streak = s,
           longest_streak = greatest(longest_streak, s),
           last_active_date = greatest(coalesce(last_active_date, d), d)
     where user_id = p_user;
  end if;

  -- milestones (one row each, ever) -> +1 freeze each
  for m in select x::int from jsonb_array_elements_text(coalesce(
             (select c.value from public.app_config c where c.key = 'streak_milestones'), '[]'::jsonb)) x loop
    if m > s0 and m <= s then
      insert into public.kl_streak_milestones (user_id, milestone) values (p_user, m) on conflict do nothing;
      if found then perform public._earn_freeze(p_user, 'milestone', d); end if;
    end if;
  end loop;

  -- 10 different answers in a day -> +1 freeze (max 1 a week)
  if dd.answers >= 10 then perform public._earn_freeze(p_user, 'answers10', d); end if;
end $$;

-- 7) Nightly close (server key only; the kl-push cron calls it once at ~00:10 Algiers for yesterday).
create or replace function public.streak_close_day(p_day date default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  d date := coalesce(p_day, public.algiers_today() - 1);
  v_cap int := public._cfg_int('freeze_cap', 3);
  v_week date := date_trunc('week', d::timestamp)::date;
  n_gift int := 0; n_pause int := 0; n_freeze int := 0; n_break int := 0; n_stale int := 0;
begin
  if public._streak_rule() <> 'qualify' then
    return jsonb_build_object('skipped', 'streak_rule is not qualify');
  end if;
  if d >= public.algiers_today() then raise exception 'day_not_over'; end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_streak_close', 0));

  -- switch-day gift for everyone with a streak (others get it on their first streak day)
  insert into public.kl_user_streak (user_id)
  select s.user_id from public.study_stats s where s.current_streak > 0
  on conflict (user_id) do nothing;
  with c as (
    select u.user_id, least(public._cfg_int('freeze_signup', 2), greatest(v_cap - u.freezes, 0)) as add
      from public.kl_user_streak u where not u.signup_given for update
  ), g as (
    update public.kl_user_streak u set freezes = u.freezes + c.add, signup_given = true, updated_at = now()
      from c where u.user_id = c.user_id returning u.user_id, c.add
  )
  insert into public.kl_freeze_ledger (user_id, delta, reason, week)
  select g.user_id, g.add, 'signup', date_trunc('week', public.algiers_today()::timestamp)::date from g where g.add > 0;
  get diagnostics n_gift = row_count;

  if exists (select 1 from public.kl_streak_pause_days p where p.day = d) then
    -- paused day: the streak carries over, nothing counts, nothing breaks
    with c as (
      update public.study_stats s set last_active_date = d
       where s.current_streak > 0 and s.last_active_date = d - 1 returning s.user_id
    )
    insert into public.study_daily (user_id, day, streak_state) select c.user_id, d, 'pause' from c
    on conflict (user_id, day) do update set streak_state = 'pause' where public.study_daily.streak_state is null;
    get diagnostics n_pause = row_count;
  else
    -- missed day + a freeze in stock: use it
    with c as (
      select s.user_id from public.study_stats s join public.kl_user_streak u on u.user_id = s.user_id
       where s.current_streak > 0 and s.last_active_date = d - 1 and u.freezes > 0
         for update of s, u
    ), f as (
      update public.kl_user_streak u set freezes = u.freezes - 1, last_freeze_on = d, last_freeze_days = 1, updated_at = now()
        from c where u.user_id = c.user_id returning u.user_id
    ), l as (
      insert into public.kl_freeze_ledger (user_id, delta, reason, week) select f.user_id, -1, 'auto_used', v_week from f
      returning user_id
    ), a as (
      update public.study_stats s set last_active_date = d from l where s.user_id = l.user_id returning s.user_id
    )
    insert into public.study_daily (user_id, day, streak_state) select a.user_id, d, 'freeze' from a
    on conflict (user_id, day) do update set streak_state = 'freeze' where public.study_daily.streak_state is null;
    get diagnostics n_freeze = row_count;

    -- missed day, no freeze: the streak breaks; the 48 h repair window opens
    with c as (
      select s.user_id, s.current_streak from public.study_stats s
       where s.current_streak > 0 and s.last_active_date = d - 1 for update of s
    ), r as (
      insert into public.kl_user_streak (user_id, repair_streak, broken_at, repair_until)
      select c.user_id, c.current_streak, d,
             ((d + 1)::timestamp at time zone 'Africa/Algiers') + make_interval(hours => public._cfg_int('streak_repair_hours', 48))
        from c
      on conflict (user_id) do update set repair_streak = excluded.repair_streak, broken_at = excluded.broken_at,
             repair_until = excluded.repair_until, updated_at = now()
      returning user_id
    )
    update public.study_stats s set current_streak = 0 from r where s.user_id = r.user_id;
    get diagnostics n_break = row_count;
  end if;

  -- old rows that still show a streak (last day before yesterday): 0, as students already see it
  update public.study_stats s set current_streak = 0
   where s.current_streak > 0 and s.last_active_date < d - 1;
  get diagnostics n_stale = row_count;

  -- repair windows that are over
  update public.kl_user_streak set repair_streak = null, repair_until = null, broken_at = null, updated_at = now()
   where repair_until is not null and repair_until <= now();

  return jsonb_build_object('day', d, 'gift', n_gift, 'pause', n_pause, 'freeze', n_freeze,
                            'break', n_break, 'stale', n_stale);
end $$;

-- 8) For the app.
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
    'to_celebrate', coalesce((select jsonb_agg(m.milestone order by m.milestone) from public.kl_streak_milestones m
                               where m.user_id = uid and m.celebrated_at is null), '[]'::jsonb));
end $$;

create or replace function public.celebrate_milestone(p_milestone integer)
returns boolean language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  update public.kl_streak_milestones set celebrated_at = now()
   where user_id = uid and milestone = p_milestone and celebrated_at is null;
  return found;
end $$;

revoke all on function public._streak_rule() from public, anon, authenticated;
revoke all on function public._streak_qualifies(uuid, date) from public, anon, authenticated;
revoke all on function public._earn_freeze(uuid, text, date) from public, anon, authenticated;
revoke all on function public._streak_signup(uuid) from public, anon, authenticated;
revoke all on function public._touch_streak_v2(uuid, integer, date) from public, anon, authenticated;
revoke all on function public.streak_close_day(date) from public, anon, authenticated;
grant execute on function public.streak_close_day(date) to service_role;
revoke all on function public.get_streak() from public, anon;
grant execute on function public.get_streak() to authenticated;
revoke all on function public.celebrate_milestone(integer) from public, anon;
grant execute on function public.celebrate_milestone(integer) to authenticated;

CREATE OR REPLACE FUNCTION public._touch_activity(p_user uuid, p_xp integer DEFAULT 0, p_day date DEFAULT NULL::date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  -- B09: the day the work was DONE (offline ops arrive later); never in the future.
  today date := least(coalesce(p_day, public.algiers_today()), public.algiers_today());
  st    public.study_stats;
  streak integer; missed integer; fz integer;
  v_cap  integer := public._cfg_int('xp_daily_cap', 500);
  v_got  integer;
  v_xp   integer := greatest(coalesce(p_xp, 0), 0);
begin
  if public._streak_rule() = 'qualify' then   -- 77: new streak rule (switch app_config.streak_rule)
    perform public._touch_streak_v2(p_user, p_xp, p_day);
    return;
  end if;
  insert into public.study_stats (user_id) values (p_user) on conflict (user_id) do nothing;
  select * into st from public.study_stats where user_id = p_user for update;

  if v_xp > 0 then
    insert into public.study_daily (user_id, day) values (p_user, today) on conflict (user_id, day) do nothing;
    select coalesce(d.xp, 0) into v_got from public.study_daily d where d.user_id = p_user and d.day = today;
    v_xp := least(v_xp, greatest(v_cap - coalesce(v_got, 0), 0));
    if v_xp > 0 then
      update public.study_daily set xp = xp + v_xp where user_id = p_user and day = today;
    end if;
  end if;

  streak := coalesce(st.current_streak, 0);
  -- B09: work from a day BEFORE the last active day (second phone, late op) adds its XP to that day
  -- but never rewrites the streak.
  if st.last_active_date is not null and today < st.last_active_date then
    update public.study_stats set xp = xp + v_xp where user_id = p_user;
    return;
  end if;
  if st.last_active_date is distinct from today then
    if st.last_active_date = today - 1 then
      streak := streak + 1;
    else
      missed := case when st.last_active_date is null then null else today - st.last_active_date - 1 end;
      select u.freezes into fz from public.kl_user_streak u where u.user_id = p_user for update;
      if missed is not null and streak > 0 and missed between 1 and public._cfg_int('freeze_max_gap_days', 3) and coalesce(fz, 0) >= missed then
        update public.kl_user_streak
           set freezes = freezes - missed, last_freeze_on = today, last_freeze_days = missed, updated_at = now()
         where user_id = p_user;
        streak := streak + 1;
      else
        streak := 1;
      end if;
    end if;
  end if;

  update public.study_stats
     set xp = xp + v_xp,
         current_streak = streak,
         longest_streak = greatest(longest_streak, streak),
         last_active_date = today
   where user_id = p_user;

  insert into public.user_reminder_state (user_id, last_active_at, step)
  values (p_user, now(), 0)
  on conflict (user_id) do update set last_active_at = now(), step = 0;
end
$function$;

CREATE OR REPLACE FUNCTION public.submit_answer(p_question bigint, p_choice integer, p_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid := auth.uid();
  q   public.learn_questions;
  les public.learn_lessons;
  ok  boolean;
  v_at    timestamptz := public._clamp_at(p_at);
  v_day   date := (v_at at time zone 'Africa/Algiers')::date;
  v_since timestamptz := (v_day::timestamp at time zone 'Africa/Algiers');
  v_tried boolean;
  v_right boolean;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into q from public.learn_questions where id = p_question;
  if q.id is null then raise exception 'question_not_found'; end if;
  select * into les from public.learn_lessons where id = q.lesson_id and status = 'published';
  if les.id is null or not public.user_in_module(les.module_id) then
    raise exception 'not_available';
  end if;

  select count(*) > 0, coalesce(bool_or(a.is_correct), false) into v_tried, v_right
    from public.learn_quiz_attempts a
   where a.user_id = uid and a.question_id = q.id and a.created_at >= v_since
     and a.created_at < v_since + interval '1 day';

  ok := (p_choice = q.correct_index);
  insert into public.learn_quiz_attempts (user_id, lesson_id, question_id, chosen_index, is_correct, created_at)
  values (uid, les.id, q.id, p_choice, ok, v_at);

  if not ok then
    -- founder decision B10/3: only cards without progress go to box 1; existing boxes are kept.
    insert into public.learn_card_progress (user_id, card_id, box, due_at)
    select uid, c.id, 1, v_at from public.learn_cards c where c.lesson_id = les.id
    on conflict (user_id, card_id) do nothing;
  end if;

  if not v_tried then   -- 77: distinct questions answered that day (streak rule: 5 answers)
    insert into public.study_daily (user_id, day, answers) values (uid, v_day, 1)
    on conflict (user_id, day) do update set answers = public.study_daily.answers + 1;
  end if;

  perform public._touch_activity(uid, case when ok and not v_right then 3
                                           when not ok and not v_tried then 1
                                           else 0 end, v_day);
  return jsonb_build_object('correct', ok, 'correct_index', q.correct_index);
end $function$;

CREATE OR REPLACE FUNCTION public.complete_lesson(p_lesson bigint, p_score integer DEFAULT NULL::integer, p_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid  uuid := auth.uid();
  les  public.learn_lessons;
  first_time boolean;
  nxt  bigint;
  v_at timestamptz := public._clamp_at(p_at);
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into les from public.learn_lessons where id = p_lesson and status = 'published';
  if les.id is null or not public.user_in_module(les.module_id) then
    raise exception 'not_available';
  end if;

  first_time := not exists (select 1 from public.learn_lesson_progress
                             where user_id = uid and lesson_id = p_lesson);
  insert into public.learn_lesson_progress (user_id, lesson_id, score, completed_at)
  values (uid, p_lesson, p_score, v_at)
  on conflict (user_id, lesson_id) do update
    set score = greatest(coalesce(public.learn_lesson_progress.score, 0), coalesce(excluded.score, 0));

  -- 77: lessons (episodes) finished that day (streak rule: 1 episode)
  insert into public.study_daily (user_id, day, episodes) values (uid, (v_at at time zone 'Africa/Algiers')::date, 1)
  on conflict (user_id, day) do update set episodes = public.study_daily.episodes + 1;

  perform public._touch_activity(uid, case when first_time then 10 else 1 end, (v_at at time zone 'Africa/Algiers')::date);

  select l.id into nxt from public.learn_lessons l
   where l.module_id = les.module_id and l.status = 'published'
     and (l.position, l.id) > (les.position, les.id)
   order by l.position, l.id limit 1;
  return jsonb_build_object('first_time', first_time, 'next_lesson_id', nxt);
end $function$;

commit;

select '77 streak core ready (switch is ' || public._streak_rule() || ')' as result,
       (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in
          ('_streak_rule', '_streak_qualifies', '_earn_freeze', '_streak_signup', '_touch_streak_v2',
           'streak_close_day', 'get_streak', 'celebrate_milestone')) as new_functions_8,
       has_function_privilege('authenticated', 'public.streak_close_day(date)', 'execute') as students_can_close_day;
