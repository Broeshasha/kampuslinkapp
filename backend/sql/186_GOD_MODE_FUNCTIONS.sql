-- 186_GOD_MODE_FUNCTIONS.sql  (FHEMT GOD MODE phase 1, 21 Dec 2026) - NEW functions only. Needs 184.
-- Changes NO existing function, table, switch or row. The 1.4.0 app never calls any of this.
-- Privacy (users are minors): every function returns TOTALS only. No id, name, username, e-mail or wilaya.
--   A count of students from 1 to 9 is returned as "<10". A percentage is only given when at least 10 students
--   are behind it (else null). 0 stays 0 (it shows a job is broken and names nobody).
-- Who can call:
--   god_today(), god_days(int), god_system(), god_switches(), god_set_switch(text, jsonb, text),
--   god_set_manual(text, jsonb), god_refresh(date): signed-in ADMIN only (profiles.is_admin). Everyone else gets
--   the error "not_admin" (students too). anon cannot call them at all.
--   god_compute_day(date, boolean): the daily job only (service role). Writes one god_daily row.
-- Switches: ONLY the keys and values in _god_switch_defs() can be set. stage4_models "auto" and videos "on" are NOT
--   settable here. brain_mode, content_v2_percent and notif_v2_mode need p_confirm = 'YES'. Every change = one
--   god_switch_audit row (admin id, time, old value, new value). notif_v2_mode does exactly what 157 (on) and
--   157_ROLLBACK (off) do: on = V2 on + old NB server reminder off; off = V2 off + old NB server reminder on.
-- STOPS (changes nothing) if 184 has not run. Safe to run twice.
-- Test: 187_TEST_GOD_MODE_FUNCTIONS.sql. Rollback: 186_ROLLBACK_GOD_MODE_FUNCTIONS.sql (revokes; deletes nothing).
-- Expected result (last select): functions = 15 | students_can_call = false | anon_can_call = false |
--   admin_role_can_call = true | job_can_compute = true | ready = true

begin;

do $chk$
begin
  if to_regclass('public.god_daily') is null or to_regclass('public.god_switch_audit') is null
     or to_regclass('public.god_manual') is null or to_regclass('public.kl_app_seen') is null then
    raise exception 'STOP: run 184_GOD_MODE_SCHEMA.sql first, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

-- ---------------------------------------------------------------------------------------------------- helpers
create or replace function public._god_k(n bigint)
returns jsonb language sql immutable set search_path = public as $$
  select case when n is null then 'null'::jsonb when n between 1 and 9 then '"<10"'::jsonb else to_jsonb(n) end
$$;

create or replace function public._god_pct(num bigint, den bigint)
returns jsonb language sql immutable set search_path = public as $$
  select case when den is null or den < 10 then 'null'::jsonb else to_jsonb(round(100.0 * coalesce(num, 0) / den, 1)) end
$$;

create or replace function public._god_guard()
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
end $$;

-- start of an Algiers day as a timestamptz
create or replace function public._god_t0(d date)
returns timestamptz language sql immutable set search_path = public as $$
  select (d::timestamp at time zone 'Africa/Algiers')
$$;

-- (user, day) pairs with at least one learning action: study time or cards (sync), a Daily 5, a quiz answer.
-- Missing tables are skipped. Callers use distinct.
create or replace function public._god_active(p_from date, p_to date)
returns table (user_id uuid, day date)
language plpgsql stable security definer set search_path = public as $$
begin
  if to_regclass('public.study_daily') is not null then
    return query execute 'select s.user_id, s.day from public.study_daily s
      where s.day between $1 and $2 and (s.active_seconds > 0 or s.cards_reviewed > 0)' using p_from, p_to;
  end if;
  if to_regclass('public.kl_daily5_results') is not null then
    return query execute 'select r.user_id, r.day from public.kl_daily5_results r where r.day between $1 and $2'
      using p_from, p_to;
  end if;
  if to_regclass('public.learn_quiz_attempts') is not null then
    return query execute 'select distinct a.user_id, (a.created_at at time zone ''Africa/Algiers'')::date
      from public.learn_quiz_attempts a where a.created_at >= $1 and a.created_at < $2'
      using public._god_t0(p_from), public._god_t0(p_to + 1);
  end if;
end $$;

-- The ONLY switches God mode can set. danger = the founder must type YES. back = the safe value (way back).
create or replace function public._god_switch_defs()
returns jsonb language sql immutable set search_path = public as $$
  select '[
    {"key": "content_v2_percent", "values": [0, 1, 5, 10, 25, 50, 75, 100], "danger": true,  "back": 0},
    {"key": "brain_mode",         "values": ["off", "testers", "on"],        "danger": true,  "back": "off"},
    {"key": "home_ranker",        "values": ["off", "on"],                   "danger": false, "back": "off"},
    {"key": "notif_planner",      "values": ["rules_v1", "shadow", "brain_v1"], "danger": false, "back": "shadow"},
    {"key": "stage4_models",      "values": ["all_shadow"],                  "danger": false, "back": "all_shadow"},
    {"key": "notif_v2_mode",      "values": ["off", "on"],                   "danger": true,  "back": "off"},
    {"key": "play_rollout",       "values": [0, 1, 2, 5, 10, 20, 50, 100],   "danger": false, "back": null}
  ]'::jsonb
$$;

-- current value of one switch (null = not set / table missing)
create or replace function public._god_switch_value(p_key text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb;
begin
  begin
    case p_key
      when 'content_v2_percent' then
        execute 'select s.value from public.content_v2_settings s where s.key = ''percent''' into v;
      when 'brain_mode' then
        execute 'select s.value from public.brain_settings s where s.key = ''mode''' into v;
      when 'home_ranker' then
        execute 'select s.value from public.brain_settings s where s.key = ''home_ranker''' into v;
      when 'notif_planner' then
        execute 'select s.value from public.brain_settings s where s.key = ''notif_planner''' into v;
      when 'stage4_models' then
        execute 'select s.value from public.brain_settings s where s.key = ''stage4_models''' into v;
      when 'notif_v2_mode' then
        select c.value -> 'mode' into v from public.app_config c where c.key = 'notif_v2';
      when 'nb_server_reminder' then
        select c.value -> 'enabled' into v from public.app_config c where c.key = 'nb_server_reminder';
      when 'play_rollout' then
        select m.value into v from public.god_manual m where m.key = 'play_rollout';
      else v := null;
    end case;
  exception when undefined_table or undefined_column then v := null;
  end;
  return v;
end $$;

-- ---------------------------------------------------------------------------------------------------- reads
-- The 4 live tiles (light; the app keeps them 5 minutes). "before" = the same thing one week earlier.
create or replace function public.god_today()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  t date := public.algiers_today();
  r jsonb := jsonb_build_object('ok', true, 'v', 1, 'day', t, 'at', now());
  a bigint; b bigint; ca bigint; cb bigint;
begin
  perform public._god_guard();
  -- 1 new students today (so far) vs the same day last week up to the same time
  begin
    execute 'select count(*) filter (where p.created_at >= $1), count(*) filter (where p.created_at >= $2 and p.created_at < $3)
               from public.profiles p where p.created_at >= $2'
      into a, b using public._god_t0(t), public._god_t0(t - 7), now() - interval '7 days';
    r := r || jsonb_build_object('new_today', jsonb_build_object('now', public._god_k(a), 'before', public._god_k(b),
               'trend', case when a >= 10 and b >= 10 then sign(a - b) end));
  exception when others then r := r || jsonb_build_object('new_today', jsonb_build_object('error', 'missing'));
  end;
  -- 2 active today vs the full same weekday last week
  begin
    select count(distinct x.user_id) filter (where x.day = t), count(distinct x.user_id) filter (where x.day = t - 7)
      into a, b from public._god_active(t - 7, t) x where x.day in (t, t - 7);
    r := r || jsonb_build_object('active_today', jsonb_build_object('now', public._god_k(a), 'before', public._god_k(b),
               'trend', case when a >= 10 and b >= 10 then sign(a - b) end));
  exception when others then r := r || jsonb_build_object('active_today', jsonb_build_object('error', 'missing'));
  end;
  -- 3 active in the last 7 days vs the 7 days before
  begin
    select count(distinct x.user_id) filter (where x.day > t - 7), count(distinct x.user_id) filter (where x.day <= t - 7)
      into a, b from public._god_active(t - 13, t) x;
    r := r || jsonb_build_object('active_week', jsonb_build_object('now', public._god_k(a), 'before', public._god_k(b),
               'trend', case when a >= 10 and b >= 10 then sign(a - b) end));
  exception when others then r := r || jsonb_build_object('active_week', jsonb_build_object('error', 'missing'));
  end;
  -- 4 came back after 7 days: of the students who signed up 7-13 days ago, how many learned in the last 7 days
  --   (before = sign-ups 14-20 days ago, active 7-13 days ago)
  begin
    execute 'with c as (select p.id, (p.created_at at time zone ''Africa/Algiers'')::date as d from public.profiles p
                          where p.created_at >= $1 and p.created_at < $2),
                  act as (select distinct x.user_id, x.day from public._god_active($3, $4) x)
             select count(*) filter (where c.d between $4 - 13 and $4 - 7),
                    count(*) filter (where c.d between $4 - 13 and $4 - 7
                                     and exists (select 1 from act where act.user_id = c.id and act.day > $4 - 7)),
                    count(*) filter (where c.d between $4 - 20 and $4 - 14),
                    count(*) filter (where c.d between $4 - 20 and $4 - 14
                                     and exists (select 1 from act where act.user_id = c.id and act.day between $4 - 13 and $4 - 7))
               from c'
      into ca, a, cb, b using public._god_t0(t - 20), public._god_t0(t - 6), t - 13, t;
    r := r || jsonb_build_object('d7', jsonb_build_object('cohort', public._god_k(ca), 'came_back', public._god_k(a),
               'pct', public._god_pct(a, ca), 'before_cohort', public._god_k(cb), 'before_pct', public._god_pct(b, cb),
               'trend', case when ca >= 10 and cb >= 10 then sign(round(100.0 * a / ca) - round(100.0 * b / cb)) end));
  exception when others then r := r || jsonb_build_object('d7', jsonb_build_object('error', 'missing'));
  end;
  return r;
end $$;

-- The saved daily rows (heavy numbers), newest first, + the hand-typed Play numbers + the last 20 switch changes.
create or replace function public.god_days(p_days integer default 90)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare n int := least(greatest(coalesce(p_days, 90), 1), 400);
begin
  perform public._god_guard();
  return jsonb_build_object('ok', true, 'v', 1, 'today', public.algiers_today(),
    'days', coalesce((select jsonb_agg(jsonb_build_object('day', g.day, 'computed_at', g.computed_at, 'data', g.data) order by g.day desc)
                        from public.god_daily g where g.day > public.algiers_today() - n), '[]'::jsonb),
    'manual', coalesce((select jsonb_object_agg(m.key, m.value) from public.god_manual m), '{}'::jsonb),
    'audit', coalesce((select jsonb_agg(jsonb_build_object('at', a.at, 'key', a.key, 'old', a.old_value, 'new', a.new_value) order by a.at desc)
                         from (select * from public.god_switch_audit order by at desc limit 20) a), '[]'::jsonb));
end $$;

-- System facts the database can see (the app adds the CDN facts: kl-push heartbeat, 09:00 check, Daily 5 and
-- Night Battle horizons, Telegram state, videos switch).
create or replace function public.god_system()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  t date := public.algiers_today();
  r jsonb := jsonb_build_object('ok', true, 'v', 1, 'day', t, 'at', now());
  v jsonb; ts timestamptz; d date; n bigint; m bigint;
begin
  perform public._god_guard();
  r := r || jsonb_build_object('db_bytes', pg_database_size(current_database()));
  -- the last 20 Telegram alerts kl-push / the jobs tried to send (system text only)
  begin
    execute 'select coalesce(jsonb_agg(jsonb_build_object(''key'', a.key, ''day'', a.day, ''text'', left(a.text, 300),
               ''fixed'', a.fixed, ''at'', a.created_at) order by a.created_at desc), ''[]''::jsonb)
               from (select * from public.kl_autopilot_alerts order by created_at desc limit 20) a' into v;
    r := r || jsonb_build_object('alerts', v);
  exception when others then r := r || jsonb_build_object('alerts', 'null'::jsonb);
  end;
  -- brain nightly: last run + undo flag (counts only)
  begin
    execute 'select ran_at, summary from public.brain_nightly_runs order by id desc limit 1' into ts, v;
    r := r || jsonb_build_object('brain_last_run', ts, 'brain_undo', coalesce((v #>> '{gate,undo}')::int, (v ->> 'undo')::int, 0),
      'brain_mode', public._god_switch_value('brain_mode'));
  exception when others then r := r || jsonb_build_object('brain_last_run', null);
  end;
  -- notifications today: rows per status (counts of pushes, not students)
  begin
    execute 'select coalesce(jsonb_object_agg(status, n), ''{}''::jsonb) from (select status, count(*) n
               from public.kl_notif_sends where day = $1 group by status) x' into v using t;
    r := r || jsonb_build_object('notif_today', v, 'notif_mode', public._god_switch_value('notif_v2_mode'));
  exception when others then r := r || jsonb_build_object('notif_today', null);
  end;
  -- old reminder pushes today (push_batch path)
  begin
    execute 'select count(*) from public.kl_push_log where day = $1' into n using t;
    r := r || jsonb_build_object('old_pushes_today', n);
  exception when others then null;
  end;
  -- Daily 5: last day with a result + results today
  begin
    execute 'select max(day), count(*) filter (where day = $1) from public.kl_daily5_results where day > $1 - 30' into d, n using t;
    r := r || jsonb_build_object('daily5_last_day', d, 'daily5_today', public._god_k(n));
  exception when others then null;
  end;
  -- Night Battle: last finished game (kl-live writes it)
  begin
    execute 'select max(finished_at) from public.kl_live_games' into ts;
    r := r || jsonb_build_object('nb_last_game', ts);
  exception when others then null;
  end;
  -- channel pushes (Telegram-style daily posts in the app)
  begin
    execute 'select max(day) from public.kl_channel_push_log' into d;
    r := r || jsonb_build_object('channel_last_day', d);
  exception when others then null;
  end;
  -- the daily God mode job itself
  select max(g.day), max(g.computed_at) into d, ts from public.god_daily g;
  r := r || jsonb_build_object('god_last_day', d, 'god_last_at', ts);
  -- new app reports today (how many phones run build 21+)
  select count(*), count(*) filter (where s.updated_at > now() - interval '1 hour') into n, m from public.kl_app_seen s where s.day = t;
  r := r || jsonb_build_object('seen_today', public._god_k(n));
  return r;
end $$;

-- Every switch with its current value, the allowed values, danger flag and the way back.
create or replace function public.god_switches()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d jsonb; res jsonb := '[]'::jsonb;
begin
  perform public._god_guard();
  for d in select * from jsonb_array_elements(public._god_switch_defs()) loop
    res := res || jsonb_build_array(d || jsonb_build_object('value', public._god_switch_value(d ->> 'key')));
  end loop;
  return jsonb_build_object('ok', true, 'v', 1, 'switches', res,
    'nb_server_reminder', public._god_switch_value('nb_server_reminder'));
end $$;

-- ---------------------------------------------------------------------------------------------------- writes
create or replace function public.god_set_switch(p_key text, p_value jsonb, p_confirm text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  d jsonb; v_old jsonb; v_new jsonb := p_value; v_nb_old jsonb; uid uuid := auth.uid();
begin
  perform public._god_guard();
  select e.value into d from jsonb_array_elements(public._god_switch_defs()) e where e.value ->> 'key' = p_key;
  if d is null then return jsonb_build_object('ok', false, 'error', 'unknown_key'); end if;
  if p_value is null or not exists (select 1 from jsonb_array_elements(d -> 'values') x where x.value = p_value) then
    return jsonb_build_object('ok', false, 'error', 'bad_value');
  end if;
  if (d ->> 'danger')::boolean and p_confirm is distinct from 'YES' then
    return jsonb_build_object('ok', false, 'error', 'type_yes');
  end if;
  v_old := public._god_switch_value(p_key);

  case p_key
    when 'content_v2_percent' then
      if to_regclass('public.content_v2_settings') is null then return jsonb_build_object('ok', false, 'error', 'missing'); end if;
      execute 'update public.content_v2_settings set value = $1, updated_at = now() where key = ''percent''' using p_value;
      if to_regclass('public.content_v2_log') is not null then
        execute 'insert into public.content_v2_log (file, action, detail) values (''god_mode'', ''percent'', $1)'
          using jsonb_build_object('old', v_old, 'new', p_value);
      end if;
    when 'brain_mode', 'home_ranker', 'notif_planner' then
      if to_regclass('public.brain_settings') is null then return jsonb_build_object('ok', false, 'error', 'missing'); end if;
      execute 'update public.brain_settings set value = $1, updated_at = now() where key = $2'
        using p_value, case p_key when 'brain_mode' then 'mode' else p_key end;
    when 'stage4_models' then
      if to_regclass('public.brain_settings') is null then return jsonb_build_object('ok', false, 'error', 'missing'); end if;
      v_new := '{"calibration": "shadow", "fsrs": "shadow", "bandit": "shadow", "dropout": "shadow"}'::jsonb;
      execute 'update public.brain_settings set value = $1, updated_at = now() where key = ''stage4_models''' using v_new;
    when 'notif_v2_mode' then
      -- exactly 157 (on) / 157_ROLLBACK = the emergency line (off)
      if not exists (select 1 from public.app_config where key = 'notif_v2')
         or not exists (select 1 from public.app_config where key = 'nb_server_reminder') then
        return jsonb_build_object('ok', false, 'error', 'missing');
      end if;
      v_nb_old := public._god_switch_value('nb_server_reminder');
      update public.app_config set value = value || jsonb_build_object('mode', p_value), updated_at = now() where key = 'notif_v2';
      update public.app_config set value = (case when jsonb_typeof(value) = 'object' then value else '{}'::jsonb end)
             || jsonb_build_object('enabled', p_value = '"off"'::jsonb), updated_at = now() where key = 'nb_server_reminder';
      insert into public.god_switch_audit (admin_id, key, old_value, new_value, note)
        values (uid, 'nb_server_reminder', v_nb_old, to_jsonb(p_value = '"off"'::jsonb), 'with notif_v2_mode');
    when 'play_rollout' then
      insert into public.god_manual (key, value) values ('play_rollout', p_value)
        on conflict (key) do update set value = excluded.value, updated_at = now();
  end case;

  insert into public.god_switch_audit (admin_id, key, old_value, new_value) values (uid, p_key, v_old, v_new);
  return jsonb_build_object('ok', true, 'key', p_key, 'old', v_old, 'new', public._god_switch_value(p_key));
end $$;

-- Numbers the founder types: play_installs:<monday YYYY-MM-DD> = whole number 0..10 000 000.
create or replace function public.god_set_manual(p_key text, p_value jsonb)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare v_old jsonb; wk date;
begin
  perform public._god_guard();
  if p_key is null or p_key !~ '^play_installs:\d{4}-\d{2}-\d{2}$' then return jsonb_build_object('ok', false, 'error', 'unknown_key'); end if;
  begin wk := substr(p_key, 15)::date; exception when others then return jsonb_build_object('ok', false, 'error', 'bad_key'); end;
  if extract(isodow from wk) <> 1 or wk > public.algiers_today() then return jsonb_build_object('ok', false, 'error', 'bad_week'); end if;
  if p_value is null or jsonb_typeof(p_value) <> 'number' or (p_value #>> '{}')::numeric <> floor((p_value #>> '{}')::numeric)
     or (p_value #>> '{}')::numeric < 0 or (p_value #>> '{}')::numeric > 10000000 then
    return jsonb_build_object('ok', false, 'error', 'bad_value');
  end if;
  select m.value into v_old from public.god_manual m where m.key = p_key;
  insert into public.god_manual (key, value) values (p_key, p_value)
    on conflict (key) do update set value = excluded.value, updated_at = now();
  insert into public.god_switch_audit (admin_id, key, old_value, new_value) values (auth.uid(), p_key, v_old, p_value);
  return jsonb_build_object('ok', true, 'key', p_key, 'old', v_old, 'new', p_value);
end $$;

-- ---------------------------------------------------------------------------------------------------- the daily job
-- Computes one Algiers day (totals only) into god_daily. p_snapshot = also the "now" lists (retention table, top 10
-- lists, version split, notifications 7 days): the job sets it for yesterday and today only.
create or replace function public.god_compute_day(p_day date default null, p_snapshot boolean default true, p_by text default 'job')
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  t date := coalesce(p_day, public.algiers_today() - 1);
  res jsonb := jsonb_build_object('v', 1, 'day', t);
  snap jsonb := '{}'::jsonb;
  v jsonb; n bigint; m bigint; k bigint;
begin
  if t > public.algiers_today() or t < public.algiers_today() - 400 then
    return jsonb_build_object('ok', false, 'error', 'bad_day');
  end if;

  -- sign-ups by stream (bac stream, else track)
  begin
    execute 'select coalesce(jsonb_object_agg(s, public._god_k(n)), ''{}''::jsonb), coalesce(sum(n), 0)
               from (select coalesce(nullif(p.bac_stream, ''''), p.track, ''other'') s, count(*) n from public.profiles p
                      where p.created_at >= $1 and p.created_at < $2 group by 1) x'
      into v, n using public._god_t0(t), public._god_t0(t + 1);
    res := res || jsonb_build_object('signups', public._god_k(n), 'signups_by_stream', v);
  exception when others then res := res || jsonb_build_object('signups', null);
  end;
  -- active that day
  select count(distinct x.user_id) into n from public._god_active(t, t) x;
  res := res || jsonb_build_object('active', public._god_k(n));
  -- Daily 5 done
  begin
    execute 'select count(*) from public.kl_daily5_results where day = $1' into n using t;
    res := res || jsonb_build_object('daily5', public._god_k(n));
  exception when others then null;
  end;
  -- Night Battle players (games that finished that day)
  begin
    execute 'select count(distinct r.user_id) from public.live_results r join public.kl_live_games g on g.game_id = r.game_id
              where g.finished_at >= $1 and g.finished_at < $2' into n using public._god_t0(t), public._god_t0(t + 1);
    res := res || jsonb_build_object('nb_players', public._god_k(n));
  exception when others then null;
  end;
  -- "Report a mistake" that day: CONTENT reports only (public.content_reports, the 7 content kinds). Reports about
  -- people or chat (public.reports) are never read. Reports, not students; reporters are never shown.
  begin
    execute 'select count(*) from public.content_reports where created_at >= $1 and created_at < $2
              and target_type in (''card'', ''question'', ''set'', ''lesson'', ''block'', ''practice'', ''exam'')'
      into n using public._god_t0(t), public._god_t0(t + 1);
    res := res || jsonb_build_object('reports', public._god_k(n));
  exception when others then null;
  end;
  -- quiz answers + success that day (needs 10 students)
  begin
    execute 'select count(*), count(*) filter (where is_correct), count(distinct user_id) from public.learn_quiz_attempts
              where created_at >= $1 and created_at < $2' into n, m, k using public._god_t0(t), public._god_t0(t + 1);
    res := res || jsonb_build_object('answers', public._god_k(n), 'success_pct',
                    case when k >= 10 then public._god_pct(m, n) else 'null'::jsonb end);
  exception when others then null;
  end;
  -- the new app's day counters: students (with the thing > 0) and totals
  select jsonb_build_object(
      'seen', public._god_k(count(*)),
      'plan_start', public._god_k(count(*) filter (where (s.flags ->> 'plan_start')::int > 0)),
      'plan_done', public._god_k(count(*) filter (where (s.flags ->> 'plan_done')::int > 0)),
      'placement', public._god_k(count(*) filter (where (s.flags ->> 'placement')::int > 0)),
      'offline_prep', public._god_k(count(*) filter (where (s.flags ->> 'offline_prep')::int > 0)),
      'solid_students', public._god_k(count(*) filter (where (s.flags ->> 'solid')::int > 0)),
      'solid_total', case when count(*) filter (where (s.flags ->> 'solid')::int > 0) >= 10
                          then to_jsonb(coalesce(sum((s.flags ->> 'solid')::int), 0)) else public._god_k(count(*) filter (where (s.flags ->> 'solid')::int > 0)) end,
      'reels_students', public._god_k(count(*) filter (where (s.flags ->> 'reels')::int > 0)),
      'reels_cards', case when count(*) filter (where (s.flags ->> 'reels')::int > 0) >= 10
                          then to_jsonb(coalesce(sum((s.flags ->> 'reels')::int), 0)) else public._god_k(count(*) filter (where (s.flags ->> 'reels')::int > 0)) end,
      'challenge_sent', public._god_k(count(*) filter (where (s.flags ->> 'challenge_sent')::int > 0)),
      'challenge_played', public._god_k(count(*) filter (where (s.flags ->> 'challenge_played')::int > 0)))
    into v from public.kl_app_seen s where s.day = t;
  res := res || jsonb_build_object('app', v);
  -- notifications that day per kind (pushes, not students)
  begin
    execute 'select coalesce(jsonb_object_agg(kind, jsonb_build_object(''sent'', public._god_k(sent), ''opened'', public._god_k(opened),
               ''studied_2h'', public._god_k(studied), ''failed'', public._god_k(failed))), ''{}''::jsonb)
               from (select kind, sum(n) filter (where status = ''sent'') sent, sum(opened) filter (where status = ''sent'') opened,
                            sum(studied_2h) filter (where status = ''sent'') studied, sum(n) filter (where status = ''failed'') failed
                       from public.kl_notif_daily_stats where day = $1 and not test group by kind) x' into v using t;
    res := res || jsonb_build_object('notif', v);
  exception when others then null;
  end;

  if p_snapshot then
    -- retention by sign-up week (Monday): D1 = learned the next day, D7 = learned on day 7-13, D30 = on day 30-36
    begin
      execute 'with c as (select p.id, (p.created_at at time zone ''Africa/Algiers'')::date d from public.profiles p
                           where p.created_at >= $1 and p.created_at < $2),
                    act as (select distinct x.user_id, x.day from public._god_active($3, $4) x),
                    w as (select date_trunc(''week'', c.d)::date wk, c.id, c.d,
                                 exists (select 1 from act where act.user_id = c.id and act.day = c.d + 1) r1,
                                 exists (select 1 from act where act.user_id = c.id and act.day between c.d + 7 and c.d + 13) r7,
                                 exists (select 1 from act where act.user_id = c.id and act.day between c.d + 30 and c.d + 36) r30
                            from c)
               select coalesce(jsonb_agg(jsonb_build_object(''week'', wk, ''signups'', public._god_k(n),
                        ''d1'', case when last_d + 1 <= $4 then public._god_pct(n1, n) end,
                        ''d7'', case when last_d + 13 <= $4 then public._god_pct(n7, n) end,
                        ''d30'', case when last_d + 36 <= $4 then public._god_pct(n30, n) end) order by wk desc), ''[]''::jsonb)
                 from (select wk, count(*) n, count(*) filter (where r1) n1, count(*) filter (where r7) n7,
                              count(*) filter (where r30) n30, max(d) last_d from w group by wk) g'
        into v using public._god_t0(date_trunc('week', t)::date - 84), public._god_t0(t + 1),
                     date_trunc('week', t)::date - 84, t;
      snap := snap || jsonb_build_object('retention', v);
    exception when others then snap := snap || jsonb_build_object('retention', null);
    end;
    -- app versions over the last 7 days: build reported by the new app; the rest = older app (1.4.0 / +20)
    select coalesce(jsonb_object_agg(y.b, public._god_k(y.cnt)), '{}'::jsonb) into v
      from (select x.b, count(*) cnt from (select s.user_id, max(s.build) b from public.kl_app_seen s
                                          where s.day > t - 7 and s.day <= t group by s.user_id) x group by x.b) y;
    select count(distinct x.user_id) into n from public._god_active(t - 6, t) x
     where not exists (select 1 from public.kl_app_seen s where s.user_id = x.user_id and s.day > t - 7 and s.day <= t);
    snap := snap || jsonb_build_object('versions_7d', v, 'older_app_7d', public._god_k(n));
    -- top 10 chapters where students struggle (last 30 days, >= 10 students each, lowest success)
    begin
      execute 'select coalesce(jsonb_agg(jsonb_build_object(''module'', module, ''chapter'', chapter, ''students'', public._god_k(st),
                 ''success'', public._god_pct(ok, n)) order by ok::numeric / n, n desc), ''[]''::jsonb)
                 from (select m.name module,
                              coalesce(l.unit_title ->> ''fr'', l.unit_title ->> ''ar'', l.chapter_ref, ''lesson '' || l.id) chapter,
                              count(*) n, count(*) filter (where a.is_correct) ok, count(distinct a.user_id) st
                         from public.learn_quiz_attempts a join public.learn_lessons l on l.id = a.lesson_id
                         join public.study_modules m on m.id = l.module_id
                        where a.created_at >= $1 and a.created_at < $2
                        group by 1, 2 having count(distinct a.user_id) >= 10
                        order by count(*) filter (where a.is_correct)::numeric / count(*), count(*) desc limit 10) x'
        into v using public._god_t0(t - 29), public._god_t0(t + 1);
      snap := snap || jsonb_build_object('struggle', v);
    exception when others then snap := snap || jsonb_build_object('struggle', null);
    end;
    -- 10 questions most often answered wrong (first answers, >= 10 students; kl_question_stats)
    begin
      execute 'select coalesce(jsonb_agg(jsonb_build_object(''module'', module, ''question'', question, ''students'', public._god_k(n),
                 ''wrong_pct'', public._god_pct(wrong, n)) order by wrong::numeric / n desc), ''[]''::jsonb)
                 from (select m.name module, left(coalesce((select i.prompt from public.learn_question_i18n i
                                where i.question_id = q.id order by (i.lang = ''fr'') desc, i.lang limit 1), ''question '' || q.id), 120) question,
                              qs.n, qs.wrong
                         from public.kl_question_stats qs join public.learn_questions q on q.id = qs.question_id
                         join public.learn_lessons l on l.id = q.lesson_id join public.study_modules m on m.id = l.module_id
                        where qs.n >= 10 order by qs.wrong::numeric / qs.n desc, qs.n desc limit 10) x' into v;
      snap := snap || jsonb_build_object('wrong_questions', v);
    exception when others then snap := snap || jsonb_build_object('wrong_questions', null);
    end;
    -- 10 most-reported CONTENT items (last 30 days): kind + item number + students who reported + the most common
    -- reason. Only the 7 content kinds (never a user, a post, a comment or anything a student wrote). The reason only
    -- from the app's fixed list (anything else = "other"); the free-text note is never read.
    begin
      execute 'select coalesce(jsonb_agg(jsonb_build_object(''kind'', target_type, ''item'', target_id, ''students'', public._god_k(st),
                 ''reason'', reason) order by st desc, target_id), ''[]''::jsonb)
                 from (select r.target_type, r.target_id::text target_id, count(distinct r.user_id) st,
                              mode() within group (order by case when r.reason in (''wrong_answer'', ''typo'', ''unclear'', ''translation'')
                                                                 then r.reason else ''other'' end) reason
                         from public.content_reports r where r.created_at >= $1
                          and r.target_type in (''card'', ''question'', ''set'', ''lesson'', ''block'', ''practice'', ''exam'')
                        group by 1, 2 order by count(distinct r.user_id) desc, 2 limit 10) x'
        into v using public._god_t0(t - 29);
      snap := snap || jsonb_build_object('top_reported', v);
    exception when others then snap := snap || jsonb_build_object('top_reported', null);
    end;
    -- modules live in V2
    begin
      execute 'select jsonb_build_object(''count'', count(*), ''modules'', coalesce(jsonb_agg(m.name order by m.name), ''[]''::jsonb))
                 from public.content_v2_releases r join public.study_modules m on m.id = r.module_id where r.state = ''live''' into v;
      snap := snap || jsonb_build_object('v2_live', v);
    exception when others then snap := snap || jsonb_build_object('v2_live', null);
    end;
    -- notifications, last 7 days per kind (pushes)
    begin
      execute 'select coalesce(jsonb_object_agg(kind, jsonb_build_object(''sent'', public._god_k(sent), ''opened'', public._god_k(opened),
                 ''studied_2h'', public._god_k(studied), ''failed'', public._god_k(failed),
                 ''open_pct'', public._god_pct(opened, sent), ''studied_pct'', public._god_pct(studied, sent))), ''{}''::jsonb)
                 from (select kind, coalesce(sum(n) filter (where status = ''sent''), 0) sent,
                              coalesce(sum(opened) filter (where status = ''sent''), 0) opened,
                              coalesce(sum(studied_2h) filter (where status = ''sent''), 0) studied,
                              coalesce(sum(n) filter (where status = ''failed''), 0) failed
                         from public.kl_notif_daily_stats where day > $1 - 7 and day <= $1 and not test group by kind) x'
        into v using t;
      snap := snap || jsonb_build_object('notif_7d', v);
    exception when others then snap := snap || jsonb_build_object('notif_7d', null);
    end;
    snap := snap || jsonb_build_object('paused',
      jsonb_build_object('notif_v2_held', (select c.value from public.app_config c where c.key = 'notif_v2_held'),
                         'push_paused_kinds', (select c.value from public.app_config c where c.key = 'push_paused_kinds')));
    res := res || jsonb_build_object('snapshot', snap);
  end if;

  insert into public.god_daily (day, data, computed_at, computed_by)
    values (t, res, now(), case when p_by = 'founder' then 'founder' else 'job' end)
    on conflict (day) do update set data = excluded.data, computed_at = now(), computed_by = excluded.computed_by;
  -- housekeeping: the new app's day rows live 60 days
  delete from public.kl_app_seen where day < public.algiers_today() - 60;
  return jsonb_build_object('ok', true, 'day', t, 'bytes', octet_length(res::text));
end $$;

-- Founder button "Compute now": today + yesterday (with lists), max once every 10 minutes.
create or replace function public.god_refresh(p_day date default null)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare last timestamptz; t date := public.algiers_today();
begin
  perform public._god_guard();
  select max(g.computed_at) into last from public.god_daily g where g.day = t and g.computed_by = 'founder';
  if last > now() - interval '10 minutes' then return jsonb_build_object('ok', false, 'error', 'too_soon'); end if;
  perform public.god_compute_day(t - 1, true, 'founder');
  return public.god_compute_day(t, true, 'founder');
end $$;

-- grants: admin functions to authenticated (the guard inside refuses students); the job function to service_role
do $g$
declare f text;
begin
  foreach f in array array['public._god_k(bigint)', 'public._god_pct(bigint, bigint)', 'public._god_guard()', 'public._god_t0(date)',
                           'public._god_active(date, date)', 'public._god_switch_defs()', 'public._god_switch_value(text)',
                           'public.god_compute_day(date, boolean, text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['public.god_today()', 'public.god_days(integer)', 'public.god_system()', 'public.god_switches()',
                           'public.god_set_switch(text, jsonb, text)', 'public.god_set_manual(text, jsonb)',
                           'public.god_refresh(date)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function public.god_compute_day(date, boolean, text) to service_role';
  end if;
end $g$;

commit;

select (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and (proname like 'god\_%' or proname like '\_god\_%')) as functions,
  has_function_privilege('authenticated', 'public.god_compute_day(date, boolean, text)', 'execute') as students_can_call,
  has_function_privilege('anon', 'public.god_today()', 'execute') or has_function_privilege('anon', 'public.god_set_switch(text, jsonb, text)', 'execute') as anon_can_call,
  has_function_privilege('authenticated', 'public.god_today()', 'execute') as admin_role_can_call,
  (not exists (select 1 from pg_roles where rolname = 'service_role')
   or has_function_privilege('service_role', 'public.god_compute_day(date, boolean, text)', 'execute')) as job_can_compute,
  (to_regprocedure('public.god_set_switch(text, jsonb, text)') is not null
   and not has_function_privilege('anon', 'public.god_today()', 'execute')
   and not has_function_privilege('authenticated', 'public.god_compute_day(date, boolean, text)', 'execute')) as ready;
