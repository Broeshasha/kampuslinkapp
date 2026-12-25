-- 223_PLAY_REVIEW.sql  (founder 25 Dec 2026, for build 22): when may the app call Google Play's rating sheet?
--
-- The app only CALLS Google's official in-app review. Google decides if a sheet shows, and never tells us if the student rated.
-- No question before it, no reward, no text about stars.
-- What it does (no table or row is deleted):
--   1) app_config review_prompt_on = false: OFF until the founder opens it.
--   2) kl_prompts / kl_prompt_daily also accept the kind 'review' (and 'review_link' in the daily totals). For this the CHECK rule on
--      the column "kind" is replaced by a wider one (drop + add of the RULE in one transaction; no data is touched).
--   3) review_claim(build, sessions): called right after a win. Says yes only if ALL are true:
--      switch on, build 22+, active on 3 or more different days, 5 or more finished lessons + Brain sessions,
--      no other prompt today (reminder sheet, reminder card, Telegram sheet), last time 60 or more days ago, fewer than 3 times ever.
--   4) prompt_claim(): ONE change: on a day when the rating was asked, no other prompt shows. Everything else as in file 197.
--   5) review_link_tap(): counts taps on the plain link in Settings.
-- Daily totals (prompt_totals, admin only): review shown = eligible (we said yes), review accepted = the Google call was made,
-- review_link shown = taps on the Settings link. No student id in the daily totals.
-- STOPS (changes nothing) if 197 has not run or prompt_claim is not the known text. Safe to run twice (the switch is kept).
-- Test: 224_TEST_PLAY_REVIEW.sql. Rollback: 223_ROLLBACK_PLAY_REVIEW.sql.
-- To open later (one line, only after the phone test): update public.app_config set value = 'true'::jsonb where key = 'review_prompt_on';
-- Expected result: kinds_ok = true | rights_ok = true | one_per_day = true | review_prompt_on = false | ready = true
begin;
set local lock_timeout = '5s';
do $chk$
declare h text;
begin
  if to_regclass('public.kl_prompts') is null or to_regclass('public.kl_prompt_daily') is null then raise exception '223 STOPPED: run 197 first. Nothing changed.'; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'prompt_claim';
  if h is distinct from '4604a77dee02cf971148e0f124718ab1' and h is distinct from 'd7fc41a9717cf262b67e2ed149059089' then
    raise exception '223 STOPPED: prompt_claim is not the known text (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;

insert into public.app_config (key, value) values ('review_prompt_on', 'false'::jsonb) on conflict (key) do nothing;
alter table public.kl_prompts drop constraint if exists kl_prompts_kind_check;
alter table public.kl_prompts add constraint kl_prompts_kind_check check (kind in ('notif_sheet', 'notif_card', 'telegram', 'review'));
alter table public.kl_prompt_daily drop constraint if exists kl_prompt_daily_kind_check;
alter table public.kl_prompt_daily add constraint kl_prompt_daily_kind_check check (kind in ('notif_sheet', 'notif_card', 'telegram', 'review', 'review_link'));

create or replace function public.prompt_claim(p_kind text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $f$
-- 197: may this prompt be shown now? show = true is counted at once (two phones, a double tap: only one yes).
declare
  uid uuid := auth.uid();
  v_today date := public.algiers_today();
  v_first date;
  v_max int;
  v_gap int;
  v_url text;
  r public.kl_prompts;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_kind is null or p_kind not in ('notif_sheet', 'notif_card', 'telegram') then
    return jsonb_build_object('ok', false, 'error', 'bad_kind');
  end if;
  -- one claim at a time per student (the lock also makes the same-day rule between the two sheets safe)
  select (p.created_at at time zone 'Africa/Algiers')::date into v_first from public.profiles p where p.id = uid;
  if not found then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_prompts:' || uid::text, 0));

  if p_kind = 'telegram' then
    v_max := 3; v_gap := 14;
    if not exists (select 1 from public.app_config c where c.key = 'telegram_prompt_on' and c.value = 'true'::jsonb) then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'off');
    end if;
    select c.value #>> '{}' into v_url from public.app_config c where c.key = 'telegram_url';
    if v_url is null or v_url !~ '^https://t\.me/[A-Za-z0-9_+/-]{3,80}$' then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'no_url');
    end if;
    if v_first is null or v_first >= v_today then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'first_day');
    end if;
  else
    v_max := 5; v_gap := 3;
  end if;

  select * into r from public.kl_prompts k where k.user_id = uid and k.kind = p_kind;
  if found then
    if p_kind = 'telegram' and r.accepted then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'joined');
    end if;
    if p_kind = 'notif_card' and r.last_day = v_today and r.answered < r.shown then
      return jsonb_build_object('ok', true, 'show', true);        -- the same card, still on Home today: not counted again
    end if;
    if r.shown >= v_max then return jsonb_build_object('ok', true, 'show', false, 'why', 'max'); end if;
    if r.last_day > v_today - v_gap then return jsonb_build_object('ok', true, 'show', false, 'why', 'too_soon'); end if;
  end if;
  -- never the two sheets on the same day; 223: and nothing else on a day when the Play rating was asked
  if exists (select 1 from public.kl_prompts k where k.user_id = uid and k.last_day = v_today
       and (k.kind = 'review'
            or (p_kind <> 'notif_card' and k.kind = case p_kind when 'telegram' then 'notif_sheet' else 'telegram' end))) then
    return jsonb_build_object('ok', true, 'show', false, 'why', 'other_today');
  end if;

  insert into public.kl_prompts as k (user_id, kind, shown, last_day) values (uid, p_kind, 1, v_today)
  on conflict (user_id, kind) do update set shown = k.shown + 1, last_day = v_today;
  insert into public.kl_prompt_daily as d (day, kind, shown) values (v_today, p_kind, 1)
  on conflict (day, kind) do update set shown = d.shown + 1;
  return jsonb_strip_nulls(jsonb_build_object('ok', true, 'show', true, 'url', v_url));
end
$f$;

create or replace function public.review_claim(p_build integer, p_sessions integer default 0)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); v_today date := public.algiers_today(); r public.kl_prompts; v_days int; v_done int;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if not exists (select 1 from public.app_config c where c.key = 'review_prompt_on' and c.value = 'true'::jsonb) then
    return jsonb_build_object('ok', true, 'show', false, 'why', 'off'); end if;
  if coalesce(p_build, 0) < 22 then return jsonb_build_object('ok', true, 'show', false, 'why', 'build'); end if;
  if not exists (select 1 from public.profiles p where p.id = uid) then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_prompts:' || uid::text, 0));     -- the same lock as prompt_claim
  if exists (select 1 from public.kl_prompts k where k.user_id = uid and k.last_day = v_today) then
    return jsonb_build_object('ok', true, 'show', false, 'why', 'other_today'); end if;
  select * into r from public.kl_prompts k where k.user_id = uid and k.kind = 'review';
  if found then
    if r.shown >= 3 then return jsonb_build_object('ok', true, 'show', false, 'why', 'max'); end if;
    if r.last_day > v_today - 60 then return jsonb_build_object('ok', true, 'show', false, 'why', 'too_soon'); end if;
  end if;
  select count(*) into v_days from (select 1 from public.study_daily d where d.user_id = uid and d.day <= v_today
     and (d.active_seconds > 0 or d.answers > 0 or d.cards_reviewed > 0 or d.episodes > 0 or d.xp > 0) limit 3) x;
  if v_days < 3 then return jsonb_build_object('ok', true, 'show', false, 'why', 'days'); end if;
  -- finished lessons are known here; Brain sessions are counted on the phone and sent with the question
  select count(*) into v_done from (select 1 from public.learn_lesson_progress l where l.user_id = uid and l.completed_at is not null limit 5) x;
  if v_done + least(greatest(coalesce(p_sessions, 0), 0), 5) < 5 then return jsonb_build_object('ok', true, 'show', false, 'why', 'sessions'); end if;
  insert into public.kl_prompts as k (user_id, kind, shown, last_day) values (uid, 'review', 1, v_today)
  on conflict (user_id, kind) do update set shown = k.shown + 1, last_day = v_today;
  insert into public.kl_prompt_daily as d (day, kind, shown) values (v_today, 'review', 1) on conflict (day, kind) do update set shown = d.shown + 1;
  return jsonb_build_object('ok', true, 'show', true);
end $f$;

create or replace function public.review_link_tap()
returns jsonb language plpgsql security definer set search_path = public as $f$
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  insert into public.kl_prompt_daily as d (day, kind, shown) values (public.algiers_today(), 'review_link', 1) on conflict (day, kind) do update set shown = d.shown + 1;
  return jsonb_build_object('ok', true);
end $f$;
revoke all on function public.prompt_claim(text), public.review_claim(integer, integer), public.review_link_tap() from public, anon;
grant execute on function public.prompt_claim(text), public.review_claim(integer, integer), public.review_link_tap() to authenticated;
commit;

select x.*, (x.kinds_ok and x.rights_ok and x.one_per_day) as ready from (select
  (select count(*) = 2 from pg_constraint where conname in ('kl_prompts_kind_check', 'kl_prompt_daily_kind_check') and pg_get_constraintdef(oid) like '%review%') as kinds_ok,
  (has_function_privilege('authenticated', 'public.review_claim(integer, integer)', 'execute') and not has_function_privilege('anon', 'public.review_claim(integer, integer)', 'execute')
   and not has_function_privilege('anon', 'public.review_link_tap()', 'execute') and not has_table_privilege('authenticated', 'public.kl_prompts', 'select')) as rights_ok,
  (select md5(replace(prosrc, chr(13), '')) = 'd7fc41a9717cf262b67e2ed149059089' from pg_proc where proname = 'prompt_claim' and pronamespace = 'public'::regnamespace) as one_per_day,
  (select value from public.app_config where key = 'review_prompt_on') as review_prompt_on) x;
