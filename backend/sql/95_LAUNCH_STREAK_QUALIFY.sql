-- 95_LAUNCH_STREAK_QUALIFY.sql  (LAUNCH DAY ONLY - do NOT run before the founder says "launch")
--
-- Turns on the new streak rule (built in files 77 + 79, OFF since then):
--   a day counts for the streak when the student answers 5+ questions, finishes a lesson, or plays a Live
--   session (instead of "opened the app"); freezes are earned and used automatically; repair window 48 h;
--   pause days never break a streak.
-- What happens after this file:
--   - From now, today is judged by the new rule.
--   - At 23:10 Algiers the kl-push Worker calls streak_close_day: the FIRST close gives every student who has a
--     streak their 2 starting freezes ("switch-day gift"), then uses freezes for missed days.
--   - Old app versions keep working (same functions; they just see the same streak numbers).
-- Run it in the MORNING of launch day (before 12:00), never after 22:00.
--
-- Safety: STOPS (changes nothing) if files 77/79 are missing or the rule is already "qualify".
-- One value changed: app_config.streak_rule. No DROP, no delete.
-- Test: 96_TEST_LAUNCH_STREAK_QUALIFY.sql (run it BEFORE this file, any day: it changes nothing).
-- Expected result (last select): rule = qualify, plus the numbers for the launch report.

begin;

do $chk$
declare v_missing text;
begin
  select string_agg(f, ', ') into v_missing
    from unnest(array['_streak_rule()', '_streak_qualifies(uuid,date)', '_touch_streak_v2(uuid,integer,date)',
                      'streak_close_day(date)', 'get_streak()', 'celebrate_milestone(integer)']) f
   where to_regprocedure('public.' || f) is null;
  if v_missing is not null then raise exception 'STREAK LAUNCH STOPPED: missing %', v_missing; end if;
  if public._streak_rule() = 'qualify' then raise exception 'STREAK LAUNCH STOPPED: already on'; end if;
end $chk$;

update public.app_config set value = '"qualify"'::jsonb, updated_at = now() where key = 'streak_rule';

commit;

-- Check + launch report (read only)
select public._streak_rule() as rule,
       (select count(*) from public.study_stats where current_streak > 0) as students_with_a_streak,
       (select count(*) from public.study_daily where day = public.algiers_today() and answers >= 5) as qualified_today,
       (select count(*) from public.kl_streak_pause_days where day >= public.algiers_today()) as pause_days_ahead;
