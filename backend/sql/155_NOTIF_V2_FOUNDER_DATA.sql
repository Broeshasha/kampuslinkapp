-- 155_NOTIF_V2_FOUNDER_DATA.sql  (Notifications V2: founder role + founder functions + data; decisions 8, 11, 20)
--
-- BEFORE YOU RUN (founder): open the app > /diag > "Copy report", find your user id (looks like
-- 1a2b3c4d-....-....-....-............). Put it in place of PASTE-YOUR-USER-ID-HERE in STEP 1 below (keep the
-- quotes). The result row shows that id and its username: check it is YOU. With the placeholder left as it is,
-- the file still runs and adds NO founder (admin_added = false); run it again later with your id (safe twice).
--
-- What it does (nothing deleted except what the rollback says; no DROP):
--   1) kl_notif_admins: your id (the founder role for the notification page; NOT the Store's is_admin).
--   2) Founder functions (signed in + founder row checked INSIDE each one; everybody else gets not_allowed):
--      notif_admin_whoami, notif_broadcast_save / _preview ("N students") / _send / _cancel / _list,
--      notif_admin_stats (per day x kind: queued / sent / failed / opened / studied within 2 h + token counts),
--      notif_test_me(kind, form) (founder + push testers: a "Test:" notification at the next 5-min run, any time).
--   3) kl_notification_templates rows with {name} (first name on the lock screen, minors rule): enabled = false.
--      No row deleted. Their ids are kept in app_config notif_v2_155 so the rollback re-enables EXACTLY those.
--   4) kl_calendar_days: new column "source"; summer holiday rows 2027-07-09 .. 2027-08-31 (CONFIRMED in
--      docs/claude/CALENDAR_2026_2027.md, row A: teachers on leave from 8 Jul 2027) inserted with
--      source = 'notif_v2_155' (existing days such as 15 Aug Mawlid are kept as they are). The rollback deletes
--      ONLY rows with that mark (decision 8). Rows B (June - 8 Jul) and D (Sep 2027) wait for the founder's dates:
--      see the TODO block at the end.
--   5) Prayer times: a NOTICE (not an error) if kl_prayer_times ends within 60 days.
-- STOPS (changes nothing) if register_push_token changed or 151 / 153 did not run.
-- Test: 156_TEST_NOTIF_V2_FOUNDER_DATA.sql. Rollback: 155_ROLLBACK_NOTIF_V2_FOUNDER_DATA.sql.
-- Expected result (last select): your_id | your_username | admin_added = true | founder_functions = 9 |
--   name_templates_enabled = 0 | summer_rows_marked = 53 | prayer_days_left | ready = true

begin;

-- STEP 1: your user id (from /diag "Copy report") between the quotes
create temp table _n155_admin on commit drop as select '83c13571-69e7-4a3c-be8b-c0a2cc005adb'::text as id_text; -- founder id (16 Dec, from /diag)

do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'register_push_token';
  if h is distinct from 'ee2d74da3aa5f254820707b94fe2881e' then
    raise exception 'STOP: register_push_token changed (md5 %), send this line to Claude. Nothing changed.', h;
  end if;
  if to_regclass('public.kl_notif_admins') is null or to_regclass('public.kl_broadcasts') is null
     or to_regprocedure('public._notif_in_audience(uuid, jsonb)') is null or to_regprocedure('public.notif_due(timestamptz, jsonb)') is null then
    raise exception 'STOP: 151 and 153 must run first, send this line to Claude. Nothing changed.';
  end if;
  if to_regclass('public.kl_notification_templates') is null or to_regclass('public.kl_calendar_days') is null
     or to_regclass('public.kl_push_testers') is null or to_regclass('public.kl_question_stats') is null then
    raise exception 'STOP: kl_notification_templates / kl_calendar_days / kl_push_testers / kl_question_stats missing, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

-- 1) the founder row (only a real id of an existing profile); the id given is kept in app_config notif_v2_155
insert into public.app_config (key, value) values ('notif_v2_155', '{"disabled_templates": []}'::jsonb) on conflict (key) do nothing;
do $adm$
declare v text := lower(trim((select id_text from _n155_admin)));
begin
  update public.app_config set value = (case when jsonb_typeof(value) = 'object' then value else '{}'::jsonb end)
         || jsonb_build_object('admin_id_given', left(v, 40)), updated_at = now() where key = 'notif_v2_155';
  if v !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise notice '155: no founder id given (placeholder still there): no founder added. Everything else is done.';
  elsif not exists (select 1 from public.profiles where id = v::uuid) then
    raise notice '155: no profile has the id %: no founder added. Check the id from /diag.', v;
  else
    insert into public.kl_notif_admins (user_id) values (v::uuid) on conflict (user_id) do nothing;
  end if;
end $adm$;

-- 2) founder functions
create or replace function public._notif_is_admin()
returns boolean language sql stable security definer set search_path = public as $f$
  select auth.uid() is not null and exists (select 1 from public.kl_notif_admins a where a.user_id = auth.uid())
$f$;

create or replace function public.notif_admin_whoami()
returns jsonb language sql stable security definer set search_path = public as $f$
  -- 155: the app shows the founder page only when admin = true (the server checks again in every function)
  select jsonb_build_object('ok', auth.uid() is not null, 'admin', public._notif_is_admin(),
    'tester', auth.uid() is not null and (public._notif_is_admin()
               or exists (select 1 from public.kl_push_testers t where t.user_id = auth.uid())),
    'mode', case when public._notif_is_admin() then public._notif_cfg() ->> 'mode' end)
$f$;

create or replace function public._notif_bc_count(p_aud jsonb, p_at timestamptz)
returns jsonb language sql stable security definer set search_path = public as $f$
  -- 155: who an announcement reaches (counts only): n = students in the audience; with_push = of them, a phone
  -- with the new app that may notify, Announcements ON, not paused at the start; card_only = the rest.
  with a as (
    select p.id, coalesce(p.preferred_language, 'fr') as lang, coalesce(public._notif_stream(p.id), '-') as stream,
           exists (select 1 from public.push_tokens t where t.user_id = p.id and t.notif_v >= 3 and t.notif_perm is distinct from false
                    and not coalesce('announcements_v3' = any(t.blocked_channels), false))
             and public._notif_switch_on(p.id, 'broadcast') and not public._notif_paused(p.id, p_at) as push
      from public.profiles p where public._notif_in_audience(p.id, p_aud))
  select jsonb_build_object('n', (select count(*) from a), 'with_push', (select count(*) from a where push),
    'card_only', (select count(*) from a where not push),
    'by_lang', coalesce((select jsonb_object_agg(lang, c) from (select lang, count(*) c from a group by lang) x), '{}'::jsonb),
    'by_stream', coalesce((select jsonb_object_agg(stream, c) from (select stream, count(*) c from a group by stream) x), '{}'::jsonb))
$f$;

create or replace function public.notif_broadcast_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 155: create (no "id") or change (with "id", only a draft) an announcement. p = {"id"?, "title": {"ar","fr","en"},
-- "body": {...}, "route": "/daily5" | null, "audience": {"all": true} | {"streams": ["se","m"]} | {"langs": ["ar"]},
-- "starts_at", "ends_at" (max 14 days), "push": true, "card": true}. Title <= 50, body <= 140, never {name}.
declare
  uid uuid := auth.uid(); v_id bigint; k text; v_t jsonb; v_b jsonb; v_aud jsonb; v_s timestamptz; v_e timestamptz;
  v_route text := nullif(p ->> 'route', '');
begin
  if not public._notif_is_admin() then return jsonb_build_object('ok', false, 'error', 'not_allowed'); end if;
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  v_t := p -> 'title'; v_b := p -> 'body'; v_aud := coalesce(p -> 'audience', '{"all": true}'::jsonb);
  if jsonb_typeof(v_t) <> 'object' or jsonb_typeof(v_b) <> 'object' or v_t = '{}'::jsonb or v_b = '{}'::jsonb then
    return jsonb_build_object('ok', false, 'error', 'text_missing'); end if;
  for k in select jsonb_object_keys(v_t) union select jsonb_object_keys(v_b) loop
    if k not in ('ar', 'fr', 'en') then return jsonb_build_object('ok', false, 'error', 'bad_lang', 'lang', left(k, 10)); end if;
    if jsonb_typeof(v_t -> k) <> 'string' or jsonb_typeof(v_b -> k) <> 'string'
       or length(v_t ->> k) not between 1 and 50 or length(v_b ->> k) not between 1 and 140 then
      return jsonb_build_object('ok', false, 'error', 'bad_length', 'lang', k); end if;
  end loop;
  if position('{name}' in v_t::text || v_b::text) > 0 then return jsonb_build_object('ok', false, 'error', 'no_names'); end if;
  if v_route is not null and v_route !~ '^/[A-Za-z0-9/_?=&,.%:-]{0,199}$' then return jsonb_build_object('ok', false, 'error', 'bad_route'); end if;
  if jsonb_typeof(v_aud) <> 'object'
     or (v_aud ? 'streams' and (jsonb_typeof(v_aud -> 'streams') <> 'array' or exists (select 1 from jsonb_array_elements_text(v_aud -> 'streams') x
          where x not in (select lower(code) from public.kl_bac_streams))))
     or (v_aud ? 'langs' and (jsonb_typeof(v_aud -> 'langs') <> 'array' or exists (select 1 from jsonb_array_elements_text(v_aud -> 'langs') x
          where x not in ('ar', 'fr', 'en'))))
     or (not v_aud ? 'streams' and not v_aud ? 'langs' and v_aud -> 'all' is distinct from 'true'::jsonb) then
    return jsonb_build_object('ok', false, 'error', 'bad_audience'); end if;
  begin
    v_s := (p ->> 'starts_at')::timestamptz; v_e := (p ->> 'ends_at')::timestamptz;
  exception when others then return jsonb_build_object('ok', false, 'error', 'bad_time');
  end;
  if v_s is null or v_e is null or v_s < now() - interval '5 minutes' or v_e <= v_s or v_e > v_s + interval '14 days' then
    return jsonb_build_object('ok', false, 'error', 'bad_time'); end if;
  if p ? 'id' then
    v_id := case when coalesce(p ->> 'id', '') ~ '^[0-9]{1,18}$' then (p ->> 'id')::bigint end;
    update public.kl_broadcasts set title = v_t, body = v_b, route = v_route, audience = v_aud, starts_at = v_s, ends_at = v_e,
           push = coalesce((p ->> 'push')::boolean, true), card = coalesce((p ->> 'card')::boolean, true),
           preview_n = null, updated_at = now()
     where id = v_id and status = 'draft';
    if not found then return jsonb_build_object('ok', false, 'error', 'not_a_draft'); end if;
  else
    insert into public.kl_broadcasts (title, body, route, audience, starts_at, ends_at, push, card, status, created_by)
    values (v_t, v_b, v_route, v_aud, v_s, v_e, coalesce((p ->> 'push')::boolean, true), coalesce((p ->> 'card')::boolean, true),
            'draft', uid) returning id into v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'status', 'draft');
end
$f$;

create or replace function public.notif_broadcast_preview(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 155: "Are you sure? N students (X get a push, Y card only)". Counts only. Saves N for notif_broadcast_send.
declare b public.kl_broadcasts; c jsonb;
begin
  if not public._notif_is_admin() then return jsonb_build_object('ok', false, 'error', 'not_allowed'); end if;
  select * into b from public.kl_broadcasts where id = p_id;
  if b.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  c := public._notif_bc_count(b.audience, b.starts_at);
  if not b.push then c := c || jsonb_build_object('with_push', 0, 'card_only', c -> 'n'); end if;
  update public.kl_broadcasts set preview_n = (c ->> 'n')::int where id = p_id and status = 'draft';
  return jsonb_build_object('ok', true, 'id', p_id, 'status', b.status) || c;
end
$f$;

create or replace function public.notif_broadcast_send(p_id bigint, p_confirm_n int)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 155: the founder said "yes, N students". Refused if the count moved by more than 5 % since the preview, or if
-- another push announcement already starts that day (max 1 a day). The next kl-push run plans the pushes
-- (inside the 2-a-day budget; budget full = card only).
declare b public.kl_broadcasts; n int;
begin
  if not public._notif_is_admin() then return jsonb_build_object('ok', false, 'error', 'not_allowed'); end if;
  select * into b from public.kl_broadcasts where id = p_id for update;
  if b.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if b.status <> 'draft' then return jsonb_build_object('ok', false, 'error', 'not_a_draft', 'status', b.status); end if;
  if b.ends_at <= now() then return jsonb_build_object('ok', false, 'error', 'bad_time'); end if;
  n := (public._notif_bc_count(b.audience, b.starts_at) ->> 'n')::int;
  if p_confirm_n is null or abs(n - p_confirm_n) > greatest(1, ceil(0.05 * p_confirm_n)) then
    return jsonb_build_object('ok', false, 'error', 'count_changed', 'n', n);
  end if;
  if b.push and exists (select 1 from public.kl_broadcasts x where x.id <> b.id and x.push and x.status in ('scheduled', 'sending')
                         and (x.starts_at at time zone 'Africa/Algiers')::date = (b.starts_at at time zone 'Africa/Algiers')::date) then
    return jsonb_build_object('ok', false, 'error', 'one_per_day');
  end if;
  update public.kl_broadcasts set status = 'scheduled', confirmed_n = n, confirmed_at = now(), updated_at = now() where id = p_id;
  return jsonb_build_object('ok', true, 'id', p_id, 'status', 'scheduled', 'n', n);
end
$f$;

create or replace function public.notif_broadcast_cancel(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 155: cancel: planned pushes are skipped ('cancelled'), the Home card disappears at the next mirror (<= 5 min).
declare c int;
begin
  if not public._notif_is_admin() then return jsonb_build_object('ok', false, 'error', 'not_allowed'); end if;
  update public.kl_broadcasts set status = 'cancelled', cancelled_at = now(), updated_at = now()
   where id = p_id and status in ('draft', 'scheduled', 'sending');
  if not found then return jsonb_build_object('ok', false, 'error', 'not_cancellable'); end if;
  update public.kl_notif_sends set status = 'skipped', reason = 'cancelled'
   where kind = 'broadcast' and ref = p_id::text and status = 'planned';
  get diagnostics c = row_count;
  return jsonb_build_object('ok', true, 'id', p_id, 'status', 'cancelled', 'pushes_stopped', c);
end
$f$;

create or replace function public.notif_broadcast_list(p_limit int default 20)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- 155: history (newest first) with the real numbers of each announcement (counts only)
begin
  if not public._notif_is_admin() then return jsonb_build_object('ok', false, 'error', 'not_allowed'); end if;
  return jsonb_build_object('ok', true, 'items', coalesce((select jsonb_agg(j order by (j ->> 'id')::bigint desc) from (
    select jsonb_build_object('id', b.id, 'title', b.title, 'body', b.body, 'route', b.route, 'audience', b.audience,
      'starts_at', b.starts_at, 'ends_at', b.ends_at, 'push', b.push, 'card', b.card, 'status', b.status,
      'confirmed_n', b.confirmed_n, 'created_at', b.created_at,
      'planned', (select count(*) from public.kl_notif_sends s where s.kind = 'broadcast' and s.ref = b.id::text and not s.test),
      'sent', (select count(*) from public.kl_notif_sends s where s.kind = 'broadcast' and s.ref = b.id::text and s.status = 'sent' and not s.test),
      'failed', (select count(*) from public.kl_notif_sends s where s.kind = 'broadcast' and s.ref = b.id::text and s.status = 'failed' and not s.test),
      'opened', (select count(opened_at) from public.kl_notif_sends s where s.kind = 'broadcast' and s.ref = b.id::text and not s.test)) j
    from public.kl_broadcasts b order by b.id desc limit least(greatest(coalesce(p_limit, 20), 1), 100)) x), '[]'::jsonb));
end
$f$;

create or replace function public.notif_admin_stats(p_days int default 7)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- 155: per day x kind (last p_days, max 90): planned / queued / sent / failed / skipped (by reason) / held / expired /
-- opened / studied within 2 h; + phones: total, new app, old app (1.4.0), notifications off, blocked per channel.
declare d0 date := (now() at time zone 'Africa/Algiers')::date - least(greatest(coalesce(p_days, 7), 1), 90) + 1;
begin
  if not public._notif_is_admin() then return jsonb_build_object('ok', false, 'error', 'not_allowed'); end if;
  return jsonb_build_object('ok', true, 'mode', public._notif_cfg() ->> 'mode', 'from', d0,
    'days', coalesce((select jsonb_agg(j order by j ->> 'day' desc, j ->> 'kind') from (
      select jsonb_build_object('day', s.day, 'kind', s.kind,
        'planned', count(*) filter (where s.status = 'planned'), 'queued', count(*) filter (where s.status = 'queued'),
        'sent', count(*) filter (where s.status = 'sent'), 'failed', count(*) filter (where s.status = 'failed'),
        'skipped', count(*) filter (where s.status = 'skipped'), 'held', count(*) filter (where s.status = 'held'),
        'expired', count(*) filter (where s.status = 'expired'), 'opened', count(s.opened_at),
        'studied_2h', count(*) filter (where s.studied_2h),
        'skipped_by_reason', coalesce((select jsonb_object_agg(coalesce(x.reason, '-'), x.c) from (
            select s2.reason, count(*) c from public.kl_notif_sends s2 where s2.day = s.day and s2.kind = s.kind
               and s2.status = 'skipped' and not s2.test group by s2.reason) x), '{}'::jsonb)) j
      from public.kl_notif_sends s where s.day >= d0 and not s.test group by s.day, s.kind) z), '[]'::jsonb),
    'phones', (select jsonb_build_object('total', count(*), 'new_app', count(*) filter (where notif_v >= 3),
        'old_app', count(*) filter (where notif_v is null), 'notifications_off', count(*) filter (where notif_perm = false),
        'blocked', coalesce((select jsonb_object_agg(ch, c) from (select b ch, count(*) c from public.push_tokens t,
            unnest(coalesce(t.blocked_channels, '{}')) b group by b) y), '{}'::jsonb)) from public.push_tokens),
    'held', coalesce((select value from public.app_config where key = 'notif_v2_held'), '{}'::jsonb));
end
$f$;

create or replace function public.notif_test_me(p_kind text, p_form text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 155: founder + push testers only: one "Test:" notification of a kind to their OWN phones (new app, notifications
-- allowed), sent at the next 5-min kl-push run in any mode and any time (the ONLY quiet exception), on the kind's real
-- Android channel. Max one every 20 seconds. Never counted in the budget. kinds/forms: study (daily5 streak regular
-- comeback comeback_q fresh_start), channels (one multi), nb (nb_before nb_start), challenge (single group), broadcast.
declare
  uid uuid := auth.uid(); k text := lower(coalesce(p_kind, '')); f text := lower(coalesce(p_form, ''));
  v_id bigint; v_par jsonb; v_ref text; tk jsonb;
  now_dz timestamp := now() at time zone 'Africa/Algiers';
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if not public._notif_is_admin() and not exists (select 1 from public.kl_push_testers t where t.user_id = uid) then
    return jsonb_build_object('ok', false, 'error', 'not_allowed'); end if;
  if k not in ('study', 'channels', 'nb', 'challenge', 'broadcast') then return jsonb_build_object('ok', false, 'error', 'bad_kind'); end if;
  if f = '' then f := case k when 'study' then 'daily5' when 'channels' then 'one' when 'nb' then 'nb_before'
                             when 'challenge' then 'single' else 'card' end; end if;
  if not ((k = 'study' and f in ('daily5', 'streak', 'regular', 'comeback', 'comeback_q', 'fresh_start'))
       or (k = 'channels' and f in ('one', 'multi')) or (k = 'nb' and f in ('nb_before', 'nb_start'))
       or (k = 'challenge' and f in ('single', 'group')) or (k = 'broadcast' and f = 'card')) then
    return jsonb_build_object('ok', false, 'error', 'bad_form'); end if;
  if exists (select 1 from public.kl_notif_sends s where s.user_id = uid and s.test and s.created_at > now() - interval '20 seconds') then
    return jsonb_build_object('ok', false, 'error', 'too_soon'); end if;
  tk := public._notif_tokens(uid, k, f);
  v_par := case k
    when 'study' then jsonb_build_object('streak', coalesce((select current_streak from public.study_stats where user_id = uid), 0))
      || case when f = 'comeback_q' then coalesce((
           -- a REAL question stat (>= 30 answers, like 129); none = no n_wrong: the Worker uses the text without a number
           select jsonb_build_object('question_id', qs.question_id, 'n_wrong', round(10.0 * qs.wrong / qs.n)::int)
             from public.kl_question_stats qs
            where qs.n >= coalesce(public._cfg_int('push_pct_min_answers', 30), 30) and round(10.0 * qs.wrong / qs.n) between 3 and 9
            order by qs.n desc limit 1), '{}'::jsonb) else '{}'::jsonb end
    when 'channels' then jsonb_build_object('channels', case when f = 'one' then '["se-maths"]'::jsonb else '["se-maths", "se-physics"]'::jsonb end)
    when 'nb' then jsonb_build_object('start', '20:30')
    when 'challenge' then case when f = 'single'
      then jsonb_build_object('friend', coalesce((select username from public.profiles where id = uid), 'fhemt'), 'their', 8, 'mine', 7, 'n', 10)
      else jsonb_build_object('count', 2) end
    else null end;
  v_ref := case k when 'channels' then 'se-maths' when 'challenge' then 'TEST1'
                  when 'broadcast' then (select b.id::text from public.kl_broadcasts b order by b.id desc limit 1) end;
  insert into public.kl_notif_sends (user_id, day, kind, seq, form, planner, planned_minute, status, ref, params, test)
  values (uid, now_dz::date, k, 1, f, 'test', extract(hour from now_dz)::int * 60 + extract(minute from now_dz)::int,
          'planned', v_ref, v_par, true) returning id into v_id;
  return jsonb_build_object('ok', true, 'sid', v_id, 'kind', k, 'form', f, 'phones', jsonb_array_length(tk -> 'tokens'),
    'phones_left_out', jsonb_build_object('notifications_off', tk -> 'perm_off', 'channel_blocked', tk -> 'blocked',
                                          'old_app', tk -> 'legacy_left_out'),
    'mode', public._notif_cfg() ->> 'mode', 'quiet_now', public._push_quiet_reason(now_dz));
end
$f$;

revoke all on function public._notif_is_admin() from public, anon, authenticated;
revoke all on function public._notif_bc_count(jsonb, timestamptz) from public, anon, authenticated;
do $g$
declare f text;
begin
  foreach f in array array['public.notif_admin_whoami()', 'public.notif_broadcast_save(jsonb)', 'public.notif_broadcast_preview(bigint)',
      'public.notif_broadcast_send(bigint, integer)', 'public.notif_broadcast_cancel(bigint)', 'public.notif_broadcast_list(integer)',
      'public.notif_admin_stats(integer)', 'public.notif_test_me(text, text)'] loop
    execute 'revoke all on function ' || f || ' from public, anon';
    execute 'grant execute on function ' || f || ' to authenticated';
  end loop;
end $g$;

-- 3) {name} templates off (no delete). Ids kept for the rollback (app_config notif_v2_155).
with off as (
  update public.kl_notification_templates set enabled = false
   where enabled and position('{name}' in title || body) > 0
  returning id)
update public.app_config c set value = jsonb_set(case when jsonb_typeof(c.value) = 'object' then c.value else '{}'::jsonb end,
         '{disabled_templates}',
         coalesce(case when jsonb_typeof(c.value -> 'disabled_templates') = 'array' then c.value -> 'disabled_templates' end, '[]'::jsonb)
         || coalesce((select jsonb_agg(id order by id) from off), '[]'::jsonb)), updated_at = now()
 where c.key = 'notif_v2_155';

-- 4) calendar: summer holiday 2027 (confirmed part only), marked
alter table public.kl_calendar_days add column if not exists source text;
insert into public.kl_calendar_days (day, kind, label, source)
select g::date, 'holiday', 'summer_break', 'notif_v2_155'
  from generate_series('2027-07-09'::date, '2027-08-31'::date, interval '1 day') g
on conflict (day) do nothing;   -- keeps 2027-08-15 mawlid_1449 as it is (not marked, never removed)

-- 5) prayer times: warn only
do $p$
declare m date := (select max(day) from public.kl_prayer_times);
begin
  if m is null or m < (now() at time zone 'Africa/Algiers')::date + 60 then
    raise notice '155 NOTICE: kl_prayer_times ends on % (less than 60 days left). Maghrib quiet time stops after it: send this line to Claude.', m;
  end if;
end $p$;

-- TODO (founder dates, NOT inserted; docs/claude/CALENDAR_2026_2027.md rows B and D are UNCONFIRMED):
--   B) first day of the summer holiday for 1AS/2AS .. 2027-07-08 (after term-3 exams 23-27 May + make-ups + marking;
--      the Ministry gave no date). When the founder gives the date, run (replace 2027-06-DD):
--        insert into public.kl_calendar_days (day, kind, label, source)
--        select g::date, 'holiday', 'summer_break', 'notif_v2_155'
--          from generate_series('2027-06-DD'::date, '2027-07-08'::date, interval '1 day') g
--        on conflict (day) do nothing;
--   C) 3AS post-bac days: covered by B (bac 2027 dates not announced yet).
--   D) 2027-09-01 .. the day before the 2027-2028 rentrée (not announced): same block with those dates, together
--      with the prayer times after 2027-08-31 (kl_prayer_times ends then).

commit;

-- Result (read only): check your_id and your_username are YOU
select
  (select value ->> 'admin_id_given' from public.app_config where key = 'notif_v2_155') as your_id,
  (select p.username from public.profiles p join public.kl_notif_admins a on a.user_id = p.id
     where p.id::text = (select value ->> 'admin_id_given' from public.app_config where key = 'notif_v2_155')) as your_username,
  exists (select 1 from public.kl_notif_admins a
           where a.user_id::text = (select value ->> 'admin_id_given' from public.app_config where key = 'notif_v2_155')) as admin_added,
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('notif_admin_whoami',
     'notif_broadcast_save', 'notif_broadcast_preview', 'notif_broadcast_send', 'notif_broadcast_cancel', 'notif_broadcast_list',
     'notif_admin_stats', 'notif_test_me', '_notif_is_admin')) as founder_functions,
  (select count(*) from public.kl_notification_templates where enabled and position('{name}' in title || body) > 0) as name_templates_enabled,
  (select count(*) from public.kl_calendar_days where source = 'notif_v2_155') as summer_rows_marked,
  (select max(day) - (now() at time zone 'Africa/Algiers')::date from public.kl_prayer_times) as prayer_days_left,
  (select count(*) from public.kl_notification_templates where enabled and position('{name}' in title || body) > 0) = 0 as ready;
