-- 202_SOCIAL_NOTIF.sql  (Social Phase 1: the push side, founder decisions 24 Dec 2026, HANDOVER_SOCIAL.md)
--
-- What it does (no DROP of a table or column, no row deleted, NO existing function changed: 203 proves it by md5):
--   1) kl_notif_sends: the list of allowed kinds becomes the 6 old kinds + 5 social ones. This swaps ONE check rule in
--      one transaction (founder + advisor OK, 24 Dec, point 15). No row is touched.
--   2) kl_social_prefs: one switch per social alert, ALL OFF until the student says yes (extra alerts = opt-in).
--      get_social_prefs / set_social_prefs are new, so build +20 and its set_notif_prefs see no change at all.
--   3) social_due (kl-push, every 5 min): sends "Encourager" nudges and the optional 20:00 reminder.
--   4) social_hold_kind: the Worker's self-protection for the new kinds (notif_release_kind already works for all).
-- Rules inside SQL: switch on, not paused, not held, never 22:00-08:00, never in the existing quiet times (school,
-- Maghrib, Ramadan), only phones with app_build >= app_config social_min_build. Not counted in the 2-a-day budget.
-- Social rows are written straight as 'queued' (or 'skipped' + reason) with attempts = 2: the old engine never plans,
-- retries or sends them.
-- STOPS (changes nothing) if 151, 153 or 200 is missing, or if the kind rule is not the one from 151.
-- Safe to run twice. Test: 203_TEST_SOCIAL_NOTIF.sql. Rollback: 202_ROLLBACK_SOCIAL_NOTIF.sql (only if the advisor asks).
-- Expected result (last select): kinds = 11 | app_functions = 2 | worker_functions = 2 | students_blocked = true | ready = true

begin;
set local lock_timeout = '5s';

do $chk$
declare n int; d text; k text;
begin
  if to_regclass('public.kl_notif_sends') is null or to_regprocedure('public._notif_cfg()') is null
     or to_regprocedure('public._notif_paused(uuid, timestamptz)') is null or to_regprocedure('public._notif_held(text)') is null
     or to_regprocedure('public._push_quiet_reason(timestamp)') is null then
    raise exception 'STOP: 151 / 153 are missing, send this line to Claude. Nothing changed.';
  end if;
  if to_regclass('public.kl_buddy_nudges') is null or to_regprocedure('public._social_gate(text)') is null then
    raise exception 'STOP: run 200 first. Nothing changed.';
  end if;
  select count(*), max(pg_get_constraintdef(c.oid)) into n, d from pg_constraint c
   where c.conrelid = 'public.kl_notif_sends'::regclass and c.contype = 'c'
     and c.conkey = array[(select a.attnum from pg_attribute a where a.attrelid = c.conrelid and a.attname = 'kind')];
  if n <> 1 or not exists (select 1 from pg_constraint where conrelid = 'public.kl_notif_sends'::regclass and conname = 'kl_notif_sends_kind_check') then
    raise exception 'STOP: the kind rule is not the expected one (% found: %), send this line to Claude. Nothing changed.', n, d;
  end if;
  -- every kind in today's rule must be one we know, so the swap can never remove one
  for k in select m[1] from regexp_matches(d, '''([a-z0-9_]+)''', 'g') m loop
    if k not in ('study', 'channels', 'broadcast', 'nb', 'challenge', 'test', 'buddy_nudge', 'buddy_reminder_20h',
                 'desk_reaction', 'note_reaction', 'new_followers') then
      raise exception 'STOP: the kind rule already allows "%", which 202 does not know, send this line to Claude. Nothing changed.', k;
    end if;
  end loop;
end $chk$;

-- 1) the kind rule: old 6 + new 5
alter table public.kl_notif_sends drop constraint kl_notif_sends_kind_check,
  add constraint kl_notif_sends_kind_check check (kind in ('study', 'channels', 'broadcast', 'nb', 'challenge', 'test',
    'buddy_nudge', 'buddy_reminder_20h', 'desk_reaction', 'note_reaction', 'new_followers'));

-- the first app build that knows the social alerts. Older phones never get one. Change it if the build number changes.
insert into public.app_config (key, value) values ('social_min_build', '23'::jsonb) on conflict (key) do nothing;

-- 2) switches
create table if not exists public.kl_social_prefs (
  user_id        uuid primary key references public.profiles(id) on delete cascade,
  buddy_nudge    boolean not null default false,
  buddy_reminder boolean not null default false,
  desk_reactions boolean not null default false,
  note_reactions boolean not null default false,
  new_followers  boolean not null default false,
  updated_at     timestamptz not null default now()
);
alter table public.kl_social_prefs enable row level security;   -- no policy: functions only
revoke all on public.kl_social_prefs from public, anon, authenticated;

create or replace function public.get_social_prefs()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- "asked": false = the app may ask once ("Tu veux ces alertes ?"); no row = everything off
declare uid uuid := auth.uid(); p public.kl_social_prefs;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  select * into p from public.kl_social_prefs where user_id = uid;
  return jsonb_build_object('ok', true, 'asked', p.user_id is not null,
    'buddy_nudge', coalesce(p.buddy_nudge, false), 'buddy_reminder', coalesce(p.buddy_reminder, false),
    'desk_reactions', coalesce(p.desk_reactions, false), 'note_reactions', coalesce(p.note_reactions, false),
    'new_followers', coalesce(p.new_followers, false));
end
$f$;

create or replace function public.set_social_prefs(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- partial change, only the keys sent, true/false. An unknown key is ignored and listed in "ignored" (a newer app
-- never loses its other changes, the trap of set_notif_prefs).
declare uid uuid := auth.uid(); k text; ign jsonb := '[]'::jsonb;
  sw constant text[] := array['buddy_nudge', 'buddy_reminder', 'desk_reactions', 'note_reactions', 'new_followers'];
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'error', 'bad_prefs'); end if;
  if (select count(*) from jsonb_object_keys(p)) > 20 then return jsonb_build_object('ok', false, 'error', 'bad_prefs'); end if;
  for k in select jsonb_object_keys(p) loop
    if not (k = any(sw)) then ign := ign || to_jsonb(left(k, 40));
    elsif jsonb_typeof(p -> k) <> 'boolean' then return jsonb_build_object('ok', false, 'error', 'bad_value', 'key', k); end if;
  end loop;
  if not exists (select 1 from public.profiles where id = uid) then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  insert into public.kl_social_prefs (user_id) values (uid) on conflict (user_id) do nothing;
  update public.kl_social_prefs set
    buddy_nudge    = coalesce((p ->> 'buddy_nudge')::boolean, buddy_nudge),
    buddy_reminder = coalesce((p ->> 'buddy_reminder')::boolean, buddy_reminder),
    desk_reactions = coalesce((p ->> 'desk_reactions')::boolean, desk_reactions),
    note_reactions = coalesce((p ->> 'note_reactions')::boolean, note_reactions),
    new_followers  = coalesce((p ->> 'new_followers')::boolean, new_followers),
    updated_at = now()
  where user_id = uid;
  return public.get_social_prefs() || jsonb_build_object('ignored', ign);
end
$f$;

-- 3) helpers + the Worker function
create or replace function public._social_switch_on(p_user uuid, p_kind text)
returns boolean language sql stable security definer set search_path = public as $f$
  select coalesce((select case p_kind when 'buddy_nudge' then p.buddy_nudge when 'buddy_reminder_20h' then p.buddy_reminder
                                      when 'desk_reaction' then p.desk_reactions when 'note_reaction' then p.note_reactions
                                      when 'new_followers' then p.new_followers else false end
                     from public.kl_social_prefs p where p.user_id = p_user), false)
$f$;

create or replace function public._social_quiet(p_local timestamp)
returns boolean language sql stable security definer set search_path = public as $f$
  -- never 22:00-08:00, and never in the existing quiet times (the ONE rule, not copied)
  select extract(hour from p_local) >= 22 or extract(hour from p_local) < 8 or public._push_quiet_reason(p_local) is not null
$f$;

create or replace function public._social_tokens(p_user uuid)
returns jsonb language sql stable security definer set search_path = public as $f$
  -- only the social build or later, notifications allowed on the phone, channel social_v3 not blocked
  select coalesce(jsonb_agg(jsonb_build_object('t', t.token, 'legacy', false, 'lang', t.lang) order by t.token), '[]'::jsonb)
    from public.push_tokens t
   where t.user_id = p_user and t.notif_v >= 3 and t.notif_perm is distinct from false
     and t.app_build >= coalesce((select case when jsonb_typeof(c.value) = 'number' then (c.value #>> '{}')::numeric end
                                    from public.app_config c where c.key = 'social_min_build'), 1000000000)
     and not coalesce('social_v3' = any(t.blocked_channels), false)
$f$;

create or replace function public._social_send(p_user uuid, p_kind text, p_form text, p_now timestamptz, p_ref text default null,
  p_params jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- Writes ONE log row (queued, or skipped + reason) and returns the send for the Outbox (same shape as notif_due), or null.
declare
  loc timestamp := p_now at time zone 'Africa/Algiers'; d date := (p_now at time zone 'Africa/Algiers')::date; why text;
  tk jsonb; sq int; v_id bigint; v_lang text;
begin
  if not public._social_switch_on(p_user, p_kind) then why := 'switch_off';
  elsif public._notif_paused(p_user, p_now) then why := 'paused';
  elsif public._notif_held(p_kind) then why := 'held';
  end if;
  tk := public._social_tokens(p_user);
  if why is null and jsonb_array_length(tk) = 0 then why := 'no_token'; end if;
  select coalesce(max(seq), 0) + 1 into sq from public.kl_notif_sends where user_id = p_user and day = d and kind = p_kind and not test;
  if sq > 9 then return null; end if;
  select coalesce(p.preferred_language, 'fr') into v_lang from public.profiles p where p.id = p_user;
  insert into public.kl_notif_sends (user_id, day, kind, seq, form, planner, planned_minute, status, reason, ref, params,
                                     lang, tokens, tokens_legacy, attempts, queued_at)
  values (p_user, d, p_kind, sq, p_form, 'social', extract(hour from loc)::int * 60 + extract(minute from loc)::int,
          case when why is null then 'queued' else 'skipped' end, why, p_ref, p_params, v_lang,
          jsonb_array_length(tk), 0, 2, case when why is null then p_now end)
  on conflict (user_id, day, kind, seq) where not test do nothing
  returning id into v_id;
  if v_id is null or why is not null then return null; end if;
  return jsonb_build_object('sid', v_id, 'u', p_user, 'kind', p_kind, 'form', p_form, 'seq', sq, 'day', d, 'lang', v_lang,
    'ref', p_ref, 'params', p_params, 'exact_at', null, 'ttl_s', 3600, 'test', false, 'retry', false, 'channel_id', 'social_v3',
    'recent_variants', coalesce((select jsonb_agg(v.variant_id) from (select x.variant_id from public.kl_notif_sends x
        where x.user_id = p_user and x.kind = p_kind and x.variant_id is not null and x.status = 'sent'
        order by x.sent_at desc nulls last limit 7) v), '[]'::jsonb),
    'tokens', tk);
end
$f$;

create or replace function public._social_due_buddy(p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- nudges: at the next allowed minute of the SAME day, checked again (pair alive, buddy still not studied), at least
-- 60 min apart. 20:00 reminder: 20:00-21:59, first allowed minute, once a day, only if a buddy studied and I did
-- not, and not when a nudge already said it today.
declare
  loc timestamp := p_now at time zone 'Africa/Algiers'; d date := (p_now at time zone 'Africa/Algiers')::date;
  out jsonb := '[]'::jsonb; r record; s jsonb; why text;
begin
  update public.kl_buddy_nudges set state = 'skipped', reason = 'late' where state = 'new' and day < d;
  if public._social_quiet(loc) then return out; end if;
  for r in select n.*, p.ended_at from public.kl_buddy_nudges n join public.kl_buddy_pairs p on p.id = n.pair_id
            where n.state = 'new' and n.day = d order by n.id limit 500 for update of n skip locked loop
    why := case when r.ended_at is not null then 'ended'
                when not public._social_on('social_buddy', r.to_user) then 'off'
                when public._buddy_studied(r.to_user, d) then 'studied'
                when exists (select 1 from public.kl_notif_sends x where x.user_id = r.to_user and x.kind = 'buddy_nudge'
                              and not x.test and x.status in ('queued', 'sent') and x.queued_at > p_now - interval '60 minutes') then 'gap' end;
    s := null;
    if why is null then
      s := public._social_send(r.to_user, 'buddy_nudge', 'nudge', p_now);
      if s is null then why := 'not_sent'; end if;      -- the exact reason is in kl_notif_sends
    end if;
    update public.kl_buddy_nudges set state = case when s is null then 'skipped' else 'sent' end, reason = why,
           sent_at = case when s is not null then p_now end where id = r.id;
    if s is not null then out := out || s; end if;
  end loop;
  if extract(hour from loc) in (20, 21) then
    for r in
      select x.me from (
        select p.user_a as me, p.user_b as other from public.kl_buddy_pairs p where p.ended_at is null
        union all select p.user_b, p.user_a from public.kl_buddy_pairs p where p.ended_at is null) x
        join public.kl_social_prefs sp on sp.user_id = x.me and sp.buddy_reminder
       where public._social_on('social_buddy', x.me)
         and not exists (select 1 from public.kl_notif_sends k where k.user_id = x.me and k.day = d and not k.test
                          and (k.kind = 'buddy_reminder_20h' or (k.kind = 'buddy_nudge' and k.status in ('queued', 'sent'))))
         and not public._buddy_studied(x.me, d)
       group by x.me having bool_or(public._buddy_studied(x.other, d)) order by x.me limit 500 loop
      s := public._social_send(r.me, 'buddy_reminder_20h', 'reminder', p_now);
      if s is not null then out := out || s; end if;
    end loop;
  end if;
  return out;
end
$f$;

create or replace function public.social_due(p_now timestamptz default now())
returns jsonb language plpgsql security definer set search_path = public as $f$
-- kl-push, every 5 min, only while notif_v2 is on. Later phases add their alerts here.
declare mode text := coalesce(public._notif_cfg() ->> 'mode', 'off');
begin
  if p_now is null or p_now > now() + interval '2 days' or p_now < now() - interval '2 days' then
    return jsonb_build_object('mode', mode, 'error', 'bad_now', 'sends', '[]'::jsonb);
  end if;
  if mode <> 'on' then return jsonb_build_object('mode', mode, 'sends', '[]'::jsonb); end if;
  return jsonb_build_object('mode', mode, 'sends', public._social_due_buddy(p_now));
end
$f$;

create or replace function public.social_hold_kind(p_kind text, p_why text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- same as notif_hold_kind, for the social kinds. Resume with the existing notif_release_kind.
begin
  if p_kind is null or p_kind not in ('buddy_nudge', 'buddy_reminder_20h', 'desk_reaction', 'note_reaction', 'new_followers') then
    return jsonb_build_object('ok', false, 'error', 'bad_kind');
  end if;
  insert into public.app_config (key, value) values ('notif_v2_held', '{}'::jsonb) on conflict (key) do nothing;
  update public.app_config set value = (case when jsonb_typeof(value) = 'object' then value else '{}'::jsonb end)
           || jsonb_build_object(p_kind, jsonb_build_object('at', now(), 'why', left(coalesce(p_why, ''), 200))), updated_at = now()
   where key = 'notif_v2_held';
  return jsonb_build_object('ok', true, 'held', (select value from public.app_config where key = 'notif_v2_held'));
end
$f$;

do $g$
declare f text;
begin
  foreach f in array array['_social_switch_on(uuid, text)', '_social_quiet(timestamp)', '_social_tokens(uuid)',
      '_social_send(uuid, text, text, timestamptz, text, jsonb)', '_social_due_buddy(timestamptz)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
  end loop;
  foreach f in array array['get_social_prefs()', 'set_social_prefs(jsonb)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  foreach f in array array['social_due(timestamptz)', 'social_hold_kind(text, text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    execute 'grant execute on function public.' || f || ' to service_role';
  end loop;
end $g$;

commit;

-- Check (read only)
select
  (select count(*) from pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''[a-z0-9_]+''', 'g') m
    where c.conrelid = 'public.kl_notif_sends'::regclass and c.conname = 'kl_notif_sends_kind_check') as kinds,
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname in ('get_social_prefs', 'set_social_prefs') and has_function_privilege('authenticated', p.oid, 'execute')) as app_functions,
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname in ('social_due', 'social_hold_kind') and has_function_privilege('service_role', p.oid, 'execute')) as worker_functions,
  not has_function_privilege('authenticated', 'public.social_due(timestamptz)', 'execute')
    and not has_table_privilege('authenticated', 'public.kl_social_prefs', 'select') as students_blocked,
  (select convalidated from pg_constraint where conrelid = 'public.kl_notif_sends'::regclass and conname = 'kl_notif_sends_kind_check') as ready;
