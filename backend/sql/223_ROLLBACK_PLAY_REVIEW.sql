-- 223_ROLLBACK_PLAY_REVIEW.sql  (only if the advisor says so). Switch OFF, prompt_claim back to the text of 197, the two new functions
-- closed. Nothing is deleted: the counters and the wider "kind" rule stay (they are harmless).
-- Expected result: review_prompt_on = false | prompt_claim_197 = true | students_can_ask = false
begin;
do $chk$ declare h text; begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'prompt_claim';
  if h is distinct from '4604a77dee02cf971148e0f124718ab1' and h is distinct from 'd7fc41a9717cf262b67e2ed149059089' then
    raise exception '223 ROLLBACK STOPPED: prompt_claim is not the known text (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;
update public.app_config set value = 'false'::jsonb where key = 'review_prompt_on';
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
  -- never the two sheets on the same day
  if p_kind <> 'notif_card' and exists (select 1 from public.kl_prompts k where k.user_id = uid and k.last_day = v_today
       and k.kind = case p_kind when 'telegram' then 'notif_sheet' else 'telegram' end) then
    return jsonb_build_object('ok', true, 'show', false, 'why', 'other_today');
  end if;

  insert into public.kl_prompts as k (user_id, kind, shown, last_day) values (uid, p_kind, 1, v_today)
  on conflict (user_id, kind) do update set shown = k.shown + 1, last_day = v_today;
  insert into public.kl_prompt_daily as d (day, kind, shown) values (v_today, p_kind, 1)
  on conflict (day, kind) do update set shown = d.shown + 1;
  return jsonb_strip_nulls(jsonb_build_object('ok', true, 'show', true, 'url', v_url));
end
$f$;

do $r$ begin
  if to_regprocedure('public.review_claim(integer, integer)') is not null then
    revoke execute on function public.review_claim(integer, integer), public.review_link_tap() from authenticated; end if;
end $r$;
commit;
select (select value from public.app_config where key = 'review_prompt_on') as review_prompt_on,
  (select md5(replace(prosrc, chr(13), '')) = '4604a77dee02cf971148e0f124718ab1' from pg_proc where proname = 'prompt_claim' and pronamespace = 'public'::regnamespace) as prompt_claim_197,
  has_function_privilege('authenticated', 'public.review_claim(integer, integer)', 'execute') as students_can_ask;
