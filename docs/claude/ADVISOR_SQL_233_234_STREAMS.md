# SQL 233 + 234: every stream button from the server (25 Dec 2026) - for the advisor

- The server already had the 6 streams, names, order and open / closed. Missing: icon, a wait that survives, the push.
- Trap found: `set_bac_profile` deletes the waiting line when the student starts with another stream, so the push would never come.
  233 keeps bac waits in their own table (copied by a trigger). No existing function changes except `get_onboarding_options` (+2 fields, md5 checked).
- Push = kind "Announcements": its switch, pause, quiet times, 2 a day, 60 min apart. One per student and stream, ever. Only build 22+.
- Known limit: a student is marked as told when the message is handed to the push service, so a failed delivery is not tried again.
- Tested locally: test fails before, run twice, 9 of 9 twice, rollback twice, test fails, run again, 9 of 9. Old tests 154 (17/17) and 203 (14/14) still pass.
- The kl-push part is coded and tested, NOT deployed (deploy after 233).
- New Arabic for a native check: "شعبة {name} متاحة الآن."

## RUN 233
```sql
-- 233_STREAMS_FROM_SERVER.sql  (founder + advisor 25 Dec 2026 20:40: every stream button comes from the server)
--
-- What it does (nothing deleted, no lesson, no offer opened or closed):
--   1) kl_bac_streams.icon: a word the app turns into an icon. Name (kl_speciality_meta) and order (position) exist already.
--   2) get_onboarding_options: each stream also says "icon" and "waiting" (this student asked to be told). Old apps ignore both.
--   3) kl_stream_waits: who waits for which bac stream. Needed because set_bac_profile deletes the kl_waitlist line as soon as
--      the student starts with another stream. A trigger copies each new bac line; the lines of today are copied once.
--   4) stream_open_due: kl-push asks every 5 min. A waited stream that is open = ONE push per student and stream, ever.
--      Rules: switch "Announcements", pause, 08:00-22:00, school / Maghrib / Ramadan quiet times, max 2 a day, 60 min apart,
--      only app build 22 or later (older apps have no button for it): the line waits until the student has updated.
--      No name, no number of students, no pressure text.
-- STOPS (changes nothing) if get_onboarding_options is not the known text, or 153 / 202 is missing.
-- Safe to run twice. Test: 234_TEST_STREAMS_FROM_SERVER.sql. Rollback: 233_ROLLBACK_STREAMS_FROM_SERVER.sql.
-- Expected result: streams = 6 | icons = 6 | open_now = SE, M, MTM | students_blocked = true | ready = true  (waiting = information)
begin;
set local lock_timeout = '5s';
do $chk$ begin
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_onboarding_options') not in ('e4fb3ba92eafbb30ee0e61bbe9a6c283', 'd1e88c5afe24e42aab0a39b5d28f30f7') then
    raise exception '233 STOPPED: get_onboarding_options is not the known text (%). Nothing changed. Send this line to Claude.', (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_onboarding_options'); end if;
  if to_regprocedure('public._notif_tokens(uuid, text, text)') is null or to_regprocedure('public._social_quiet(timestamp)') is null
     or to_regprocedure('public._is_offered(integer, text)') is null or to_regclass('public.kl_waitlist') is null then
    raise exception '233 STOPPED: 153 or 202 is missing. Nothing changed. Send this line to Claude.'; end if;
end $chk$;

alter table public.kl_bac_streams add column if not exists icon text;
update public.kl_bac_streams b set icon = t.icon
  from (values ('SE', 'science'), ('M', 'math'), ('MTM', 'tools'), ('GE', 'trending'), ('LP', 'book'), ('LE', 'languages')) t(code, icon)
 where b.code = t.code and b.icon is null;

create table if not exists public.kl_stream_waits (
  user_id       uuid not null references public.profiles(id) on delete cascade,
  speciality_id integer not null references public.specialities(id),
  created_at    timestamptz not null default now(),
  pushed_at     timestamptz,                    -- set = finished, never pushed again
  primary key (user_id, speciality_id)
);
alter table public.kl_stream_waits enable row level security;   -- no policy: functions only
revoke all on public.kl_stream_waits from public, anon, authenticated;
create index if not exists kl_stream_waits_open on public.kl_stream_waits (speciality_id, created_at) where pushed_at is null;

create or replace function public._stream_wait_copy()
returns trigger language plpgsql security definer set search_path = public as $f$
begin
  insert into public.kl_stream_waits (user_id, speciality_id)
  select new.user_id, new.speciality_id
   where exists (select 1 from public.kl_bac_streams b where b.speciality_id = new.speciality_id)
     and exists (select 1 from public.profiles p where p.id = new.user_id)
  on conflict do nothing;
  return null;
end $f$;
create or replace trigger trg_stream_wait_copy after insert or update on public.kl_waitlist
  for each row execute function public._stream_wait_copy();
alter table public.kl_waitlist enable trigger trg_stream_wait_copy;

insert into public.kl_stream_waits (user_id, speciality_id, created_at)
select w.user_id, w.speciality_id, w.created_at from public.kl_waitlist w
  join public.kl_bac_streams b on b.speciality_id = w.speciality_id join public.profiles p on p.id = w.user_id
on conflict do nothing;

insert into public.app_config (key, value) values ('stream_push_min_build', '22'::jsonb) on conflict (key) do nothing;

CREATE OR REPLACE FUNCTION public.get_onboarding_options()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'universities', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'name', u.name, 'city', u.city, 'wilaya_id', u.wilaya_id) order by u.name)
                                from public.universities u), '[]'::jsonb),
    'specialities', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id, 'name', public._speciality_name(s.id), 'year_system', s.year_system, 'learn_enabled', s.learn_enabled,
        'levels', (select jsonb_agg(jsonb_build_object('year', l.year, 'position', l.position,
                                   'semesters', to_jsonb(l.semesters), 'label', l.label) order by l.position)
                     from public._levels_for(s.id) l
                     where exists (select 1 from public.kl_offers o where o.speciality_id = s.id and o.year = l.year and o.enabled)))
        order by public._speciality_name(s.id))
      from public.specialities s
      where s.year_system <> 'bac'
        and exists (select 1 from public.kl_offers o join public._levels_for(s.id) l on l.year = o.year
                    where o.speciality_id = s.id and o.enabled)), '[]'::jsonb),
    'other_specialities', coalesce((
      select jsonb_agg(jsonb_build_object('id', s.id, 'name', public._speciality_name(s.id)) order by public._speciality_name(s.id))
      from public.specialities s
      where s.year_system <> 'bac'
        and not exists (select 1 from public.kl_offers o where o.speciality_id = s.id and o.enabled)), '[]'::jsonb),
    'waitlisted', exists (select 1 from public.kl_waitlist w where w.user_id = auth.uid()),
    -- BAC-1: the bac branch (separate from universities; old apps ignore this key)
    'bac', jsonb_build_object(
      'streams', coalesce((select jsonb_agg(jsonb_build_object(
          'code', b.code, 'id', b.speciality_id, 'position', b.position,
          'name', public._speciality_name(b.speciality_id),
          'name_i18n', coalesce(sm.name_i18n, '{}'::jsonb),
          -- 233: icon key (the app has a neutral icon for an unknown one) + "this student asked to be told"
          'icon', b.icon,
          'waiting', exists (select 1 from public.kl_stream_waits sw where sw.user_id = auth.uid() and sw.speciality_id = b.speciality_id and sw.pushed_at is null),
          'active', public._is_offered(b.speciality_id, '3AS')) order by b.position)
        from public.kl_bac_streams b left join public.kl_speciality_meta sm on sm.speciality_id = b.speciality_id), '[]'::jsonb),
      'years', coalesce((select jsonb_agg(jsonb_build_object('year', l.year, 'position', l.position, 'label', l.label) order by l.position)
        from public.kl_study_levels l where l.year_system = 'bac'), '[]'::jsonb)))
$function$;

create or replace function public.stream_open_due(p_now timestamptz default now())
returns jsonb language plpgsql security definer set search_path = public as $f$
-- kl-push, every 5 min, only while notif_v2 is on. Same shape as notif_due. The log row is a "broadcast" (= Announcements)
-- written as 'queued' with attempts = 2, so the old engine never plans or retries it.
declare
  cfg jsonb := public._notif_cfg(); mode text := coalesce(public._notif_cfg() ->> 'mode', 'off');
  loc timestamp := p_now at time zone 'Africa/Algiers'; d date := (p_now at time zone 'Africa/Algiers')::date;
  budget int := coalesce((cfg ->> 'budget')::int, 2); gap int := coalesce((cfg ->> 'gap_min')::int, 60);
  minb numeric := coalesce((select case when jsonb_typeof(c.value) = 'number' then (c.value #>> '{}')::numeric end
                              from public.app_config c where c.key = 'stream_push_min_build'), 1000000000);
  r record; tk jsonb; sq int; v_id bigint; v_lang text; out jsonb := '[]'::jsonb;
begin
  if p_now is null or p_now > now() + interval '2 days' or p_now < now() - interval '2 days' then
    return jsonb_build_object('mode', mode, 'error', 'bad_now', 'sends', '[]'::jsonb); end if;
  if mode <> 'on' or public._notif_held('broadcast') or public._social_quiet(loc) then
    return jsonb_build_object('mode', mode, 'sends', '[]'::jsonb); end if;
  for r in
    select w.user_id, w.speciality_id, b.code, coalesce(m.name_i18n, '{}'::jsonb) as names, m.display_name, p.speciality_id as mine, p.preferred_language as plang
      from public.kl_stream_waits w
      join public.kl_bac_streams b on b.speciality_id = w.speciality_id
      join public.profiles p on p.id = w.user_id
      left join public.kl_speciality_meta m on m.speciality_id = w.speciality_id
     where w.pushed_at is null and public._is_offered(w.speciality_id, '3AS')
       and (p.speciality_id = w.speciality_id
            or exists (select 1 from public.push_tokens t where t.user_id = w.user_id and t.notif_v >= 3 and t.app_build >= minb))
     order by w.created_at, w.user_id limit 300 for update of w skip locked
  loop
    if r.mine = r.speciality_id then   -- already there: nothing to tell
      update public.kl_stream_waits set pushed_at = p_now where user_id = r.user_id and speciality_id = r.speciality_id; continue; end if;
    continue when not public._notif_switch_on(r.user_id, 'broadcast') or public._notif_paused(r.user_id, p_now);
    continue when (select count(*) from public.kl_notif_sends x where x.user_id = r.user_id and x.day = d and not x.test
                     and x.kind in ('study', 'channels', 'broadcast') and x.status in ('queued', 'sent')) >= budget
      or exists (select 1 from public.kl_notif_sends x where x.user_id = r.user_id and x.day = d and not x.test
                   and x.kind in ('study', 'channels', 'broadcast') and x.status in ('queued', 'sent')
                   and coalesce(x.sent_at, x.queued_at) > p_now - make_interval(mins => gap));
    select coalesce(jsonb_agg(jsonb_build_object('t', t.token, 'legacy', false, 'lang', t.lang) order by t.token), '[]'::jsonb) into tk
      from public.push_tokens t where t.user_id = r.user_id and t.notif_v >= 3 and t.notif_perm is distinct from false
       and t.app_build >= minb and not coalesce('announcements_v3' = any(t.blocked_channels), false);
    continue when jsonb_array_length(tk) = 0;
    select coalesce(max(x.seq), 0) + 1 into sq from public.kl_notif_sends x where x.user_id = r.user_id and x.day = d and x.kind = 'broadcast' and not x.test;
    continue when sq > 9;
    v_lang := coalesce(r.plang, 'fr'); v_id := null;
    insert into public.kl_notif_sends (user_id, day, kind, seq, form, planner, planned_minute, status, ref, lang, tokens, tokens_legacy, attempts, queued_at)
    values (r.user_id, d, 'broadcast', sq, 'stream_open', 'stream', extract(hour from loc)::int * 60 + extract(minute from loc)::int,
            'queued', 'stream:' || r.code, v_lang, jsonb_array_length(tk), 0, 2, p_now)
    on conflict (user_id, day, kind, seq) where not test do nothing returning id into v_id;
    continue when v_id is null;
    update public.kl_stream_waits set pushed_at = p_now where user_id = r.user_id and speciality_id = r.speciality_id;
    out := out || jsonb_build_object('sid', v_id, 'u', r.user_id, 'kind', 'broadcast', 'form', 'stream_open', 'seq', sq, 'day', d, 'lang', v_lang,
      'ref', 'stream:' || r.code, 'params', null, 'exact_at', null, 'ttl_s', 3600, 'test', false, 'retry', false,
      'channel_id', 'announcements_v3', 'recent_variants', '[]'::jsonb, 'tokens', tk,
      'broadcast', jsonb_build_object('id', 'stream_' || lower(r.code), 'route', '/profile/settings',
        'title', jsonb_build_object('fr', 'Fhemt', 'en', 'Fhemt', 'ar', 'فهمت'),
        'body', jsonb_build_object(                                                    -- native check: ar
          'fr', 'La filière ' || coalesce(r.names ->> 'fr', r.display_name, r.code) || ' est maintenant ouverte.',
          'en', 'The ' || coalesce(r.names ->> 'en', r.display_name, r.code) || ' stream is now open.',
          'ar', 'شعبة ' || coalesce(r.names ->> 'ar', r.display_name, r.code) || ' متاحة الآن.')));
  end loop;
  return jsonb_build_object('mode', mode, 'sends', out);
end $f$;
revoke all on function public.stream_open_due(timestamptz) from public, anon, authenticated;
grant execute on function public.stream_open_due(timestamptz) to service_role;
revoke all on function public._stream_wait_copy() from public, anon, authenticated;
commit;

select x.*, (x.streams = x.icons and x.streams >= 6 and x.students_blocked) as ready from (select
  (select count(*) from public.kl_bac_streams) as streams,
  (select count(*) from public.kl_bac_streams where icon is not null) as icons,
  (select string_agg(b.code, ', ' order by b.position) from public.kl_bac_streams b where public._is_offered(b.speciality_id, '3AS')) as open_now,
  not has_function_privilege('authenticated', 'public.stream_open_due(timestamptz)', 'execute')
    and not has_table_privilege('authenticated', 'public.kl_stream_waits', 'select') as students_blocked,
  (select count(*) from public.kl_stream_waits where pushed_at is null) as waiting) x;
```

## TEST 234 (must end: STREAMS TEST: ALL 9 PASSED)
```sql
-- 234_TEST_STREAMS_FROM_SERVER.sql - run AFTER 233. Changes nothing: it ends with an error on purpose (all rolled back).
-- It sends no push: test phones exist only inside this test. Uses 2 students without a phone.
-- Expected last line: "STREAMS TEST: ALL 9 PASSED (rolled back on purpose)"
do $t$
declare
  v_ok int := 0; s uuid[]; u uuid; r jsonb; c text; j jsonb; at timestamptz; n int; d date; k int;
  ge int := (select speciality_id from public.kl_bac_streams where code = 'GE');
begin
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_onboarding_options') <> 'd1e88c5afe24e42aab0a39b5d28f30f7' then raise exception 'STREAMS TEST T1 FAILED: 233 has not run'; end if;
  if not has_function_privilege('service_role', 'public.stream_open_due(timestamptz)', 'execute') then raise exception 'STREAMS TEST T1 FAILED: the push function is closed'; end if;
  select array_agg(id order by id) into s from (select p.id from public.profiles p
    where not exists (select 1 from public.push_tokens t where t.user_id = p.id) and not exists (select 1 from public.kl_waitlist t where t.user_id = p.id)
      and not exists (select 1 from public.kl_stream_waits t where t.user_id = p.id) and not exists (select 1 from public.kl_notif_prefs t where t.user_id = p.id)
      and not exists (select 1 from public.kl_notif_sends t where t.user_id = p.id) order by p.id limit 2) z;
  if coalesce(cardinality(s), 0) < 2 then raise exception 'STREAMS TEST: needs 2 students without a phone'; end if;
  u := s[1];
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u::text, true);
  update public.profiles set speciality_id = (select speciality_id from public.kl_bac_streams where code = 'SE') where id = any(s);
  -- real waiting lines and phones stay out of this test
  update public.kl_stream_waits set pushed_at = now() where pushed_at is null;
  update public.app_config set value = value || '{"mode": "on", "budget": 2, "gap_min": 60}'::jsonb where key = 'notif_v2';
  update public.app_config set value = '{}'::jsonb where key = 'notif_v2_held';
  -- T1: 6 streams with icon and name, in the server's order
  r := public.get_onboarding_options() #> '{bac,streams}';
  if jsonb_array_length(r) < 6 or exists (select 1 from jsonb_array_elements(r) x where x ->> 'icon' is null and x ->> 'code' in ('SE', 'M', 'MTM', 'GE', 'LP', 'LE'))
     or array(select x ->> 'code' from jsonb_array_elements(r) with ordinality q(x, o) order by o) <> array(select code from public.kl_bac_streams order by position) then raise exception 'STREAMS TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;
  -- T2: each stream opened, then closed: the answer for the phone follows at once
  for c in select code from public.kl_bac_streams order by position loop
    update public.kl_offers set enabled = true where year = '3AS' and speciality_id = (select speciality_id from public.kl_bac_streams where code = c);
    insert into public.kl_offers (speciality_id, year, enabled) select b.speciality_id, '3AS', true from public.kl_bac_streams b
     where b.code = c and not exists (select 1 from public.kl_offers o where o.speciality_id = b.speciality_id and o.year = '3AS');
    if not exists (select 1 from jsonb_array_elements(public.get_onboarding_options() #> '{bac,streams}') x where x ->> 'code' = c and (x ->> 'active')::boolean) then raise exception 'STREAMS TEST T2 FAILED: % does not open', c; end if;
    update public.kl_offers set enabled = false where year = '3AS' and speciality_id = (select speciality_id from public.kl_bac_streams where code = c);
    if exists (select 1 from jsonb_array_elements(public.get_onboarding_options() #> '{bac,streams}') x where x ->> 'code' = c and (x ->> 'active')::boolean) then raise exception 'STREAMS TEST T2 FAILED: % does not close', c; end if;
  end loop;
  v_ok := v_ok + 1;
  -- T3: order and icon change on the server only
  update public.kl_bac_streams set position = 0, icon = 'star' where code = 'LE';
  r := public.get_onboarding_options() #> '{bac,streams,0}';
  if r ->> 'code' <> 'LE' or r ->> 'icon' <> 'star' then raise exception 'STREAMS TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;
  -- T4: the student waits for GE, then starts with another stream (the kl_waitlist line goes away): still waiting for GE
  insert into public.kl_waitlist (user_id, speciality_id, year) values (u, ge, '3AS');
  delete from public.kl_waitlist where user_id = u;
  if not exists (select 1 from jsonb_array_elements(public.get_onboarding_options() #> '{bac,streams}') x where x ->> 'code' = 'GE' and (x ->> 'waiting')::boolean) then raise exception 'STREAMS TEST T4 FAILED: the wait is lost'; end if;
  v_ok := v_ok + 1;
  -- a good minute (not quiet) within the next day, and a night minute
  select g into at from generate_series(date_trunc('hour', now()), now() + interval '40 hours', interval '10 minutes') g
   where not public._social_quiet(g at time zone 'Africa/Algiers') and not public._social_quiet((g + interval '65 minutes') at time zone 'Africa/Algiers')
     and ((g + interval '65 minutes') at time zone 'Africa/Algiers')::date = (g at time zone 'Africa/Algiers')::date order by g limit 1;
  if at is null then raise exception 'STREAMS TEST T5 FAILED: no allowed minute found'; end if;
  d := (at at time zone 'Africa/Algiers')::date;
  insert into public.push_tokens (token, user_id, notif_v, notif_perm, app_build, lang) values ('zz_test_233_' || repeat('x', 30), u, 3, true, 21, 'fr');
  -- T5: closed stream = no push; open stream but old app build = no push, the line waits
  if jsonb_array_length(public.stream_open_due(at) -> 'sends') <> 0 then raise exception 'STREAMS TEST T5 FAILED: push for a closed stream'; end if;
  update public.kl_offers set enabled = true where speciality_id = ge and year = '3AS';
  if jsonb_array_length(public.stream_open_due(at) -> 'sends') <> 0 or not exists (select 1 from public.kl_stream_waits where user_id = u and pushed_at is null) then raise exception 'STREAMS TEST T5 FAILED: old build'; end if;
  update public.push_tokens set app_build = 22 where user_id = u;
  v_ok := v_ok + 1;
  -- T6: never at night, not with Announcements off, not after 2 pushes that day
  if jsonb_array_length(public.stream_open_due(((d + 1)::timestamp - interval '1 hour') at time zone 'Africa/Algiers') -> 'sends') <> 0 then raise exception 'STREAMS TEST T6 FAILED: push at 23:00'; end if;
  insert into public.kl_notif_prefs (user_id, announcements) values (u, false);
  if jsonb_array_length(public.stream_open_due(at) -> 'sends') <> 0 then raise exception 'STREAMS TEST T6 FAILED: switch off'; end if;
  update public.kl_notif_prefs set announcements = true where user_id = u;
  insert into public.kl_notif_sends (user_id, day, kind, seq, status, queued_at) values (u, d, 'study', 1, 'sent', at - interval '5 hours'), (u, d, 'channels', 1, 'sent', at - interval '4 hours');
  if jsonb_array_length(public.stream_open_due(at) -> 'sends') <> 0 then raise exception 'STREAMS TEST T6 FAILED: third push of the day'; end if;
  update public.kl_notif_sends set status = 'skipped' where user_id = u and kind = 'channels';
  v_ok := v_ok + 1;
  -- T7: exactly one push, right text, never a second one (also after close and open again)
  j := public.stream_open_due(at) -> 'sends';
  if jsonb_array_length(j) <> 1 or j #>> '{0,broadcast,body,fr}' not like 'La filière % est maintenant ouverte.' or j #>> '{0,u}' <> u::text
     or (select count(*) from public.kl_notif_sends where user_id = u and kind = 'broadcast' and form = 'stream_open' and status = 'queued') <> 1 then raise exception 'STREAMS TEST T7 FAILED: %', j; end if;
  update public.kl_notif_sends set status = 'skipped' where user_id = u;
  update public.kl_offers set enabled = false where speciality_id = ge; update public.kl_offers set enabled = true where speciality_id = ge and year = '3AS';
  if jsonb_array_length(public.stream_open_due(at + interval '65 minutes') -> 'sends') <> 0 then raise exception 'STREAMS TEST T7 FAILED: a second push'; end if;
  v_ok := v_ok + 1;
  -- T8: a student who already is in the stream gets nothing
  insert into public.kl_waitlist (user_id, speciality_id, year) values (s[2], ge, '3AS');
  insert into public.push_tokens (token, user_id, notif_v, notif_perm, app_build, lang) values ('zz_test_233b_' || repeat('x', 30), s[2], 3, true, 22, 'ar');
  update public.profiles set speciality_id = ge where id = s[2];
  if jsonb_array_length(public.stream_open_due(at) -> 'sends') <> 0 then raise exception 'STREAMS TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T9: students can neither read the waiting list nor call the push function
  if has_table_privilege('authenticated', 'public.kl_stream_waits', 'select') or has_table_privilege('anon', 'public.kl_stream_waits', 'select')
     or has_function_privilege('authenticated', 'public.stream_open_due(timestamptz)', 'execute') or has_function_privilege('anon', 'public.stream_open_due(timestamptz)', 'execute') then raise exception 'STREAMS TEST T9 FAILED'; end if;
  v_ok := v_ok + 1;
  raise exception 'STREAMS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

## ROLLBACK 233 (only if the advisor says so)
```sql
-- 233_ROLLBACK_STREAMS_FROM_SERVER.sql : ONLY if the advisor asks. Safe to run twice. Deletes nothing.
-- The stream list is the one of file 50 again; no more copies to kl_stream_waits; the push function is closed.
-- Kept on purpose: the icon column, kl_stream_waits and its lines (nobody reads them any more).
begin;
CREATE OR REPLACE FUNCTION public.get_onboarding_options()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'universities', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'name', u.name, 'city', u.city, 'wilaya_id', u.wilaya_id) order by u.name)
                                from public.universities u), '[]'::jsonb),
    'specialities', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id, 'name', public._speciality_name(s.id), 'year_system', s.year_system, 'learn_enabled', s.learn_enabled,
        'levels', (select jsonb_agg(jsonb_build_object('year', l.year, 'position', l.position,
                                   'semesters', to_jsonb(l.semesters), 'label', l.label) order by l.position)
                     from public._levels_for(s.id) l
                     where exists (select 1 from public.kl_offers o where o.speciality_id = s.id and o.year = l.year and o.enabled)))
        order by public._speciality_name(s.id))
      from public.specialities s
      where s.year_system <> 'bac'
        and exists (select 1 from public.kl_offers o join public._levels_for(s.id) l on l.year = o.year
                    where o.speciality_id = s.id and o.enabled)), '[]'::jsonb),
    'other_specialities', coalesce((
      select jsonb_agg(jsonb_build_object('id', s.id, 'name', public._speciality_name(s.id)) order by public._speciality_name(s.id))
      from public.specialities s
      where s.year_system <> 'bac'
        and not exists (select 1 from public.kl_offers o where o.speciality_id = s.id and o.enabled)), '[]'::jsonb),
    'waitlisted', exists (select 1 from public.kl_waitlist w where w.user_id = auth.uid()),
    -- BAC-1: the bac branch (separate from universities; old apps ignore this key)
    'bac', jsonb_build_object(
      'streams', coalesce((select jsonb_agg(jsonb_build_object(
          'code', b.code, 'id', b.speciality_id, 'position', b.position,
          'name', public._speciality_name(b.speciality_id),
          'name_i18n', coalesce(sm.name_i18n, '{}'::jsonb),
          'active', public._is_offered(b.speciality_id, '3AS')) order by b.position)
        from public.kl_bac_streams b left join public.kl_speciality_meta sm on sm.speciality_id = b.speciality_id), '[]'::jsonb),
      'years', coalesce((select jsonb_agg(jsonb_build_object('year', l.year, 'position', l.position, 'label', l.label) order by l.position)
        from public.kl_study_levels l where l.year_system = 'bac'), '[]'::jsonb)))
$function$;
do $r$ begin
  if exists (select 1 from pg_trigger where tgname = 'trg_stream_wait_copy' and tgrelid = 'public.kl_waitlist'::regclass) then
    alter table public.kl_waitlist disable trigger trg_stream_wait_copy; end if;
  if to_regprocedure('public.stream_open_due(timestamptz)') is not null then
    revoke all on function public.stream_open_due(timestamptz) from public, anon, authenticated, service_role; end if;
end $r$;
commit;
select (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_onboarding_options') = 'e4fb3ba92eafbb30ee0e61bbe9a6c283' as list_restored;
```

