-- 188_GOD_JOURNEY.sql  (FHEMT GOD MODE phase 1.5, 21 Dec 2026) - NEW tables + NEW functions only. Needs 184 + 186.
-- "Building Fhemt" journey (build in public) + the founder's decision log. Changes NO existing function, table,
-- switch or row. The 1.4.0 app never sees any of this.
-- What leaves God mode: ONLY what the founder ticked "public", and only through god_journey_public(p_key) with the
--   journey key (JOURNEY_KEY, typed by the founder; only its sha256 is stored). Weekly totals, "<10" for 1-9 students,
--   every item dated. No ids, no names, no security details, no internal costs, no brain internals.
-- Off switch: journey "enabled" = false (the default) -> {"ok": false, "error": "off"}.
-- Decisions: the marketing agent proposes 2-3 Monday questions (god_decision_propose); the founder presses a Telegram
--   button; the agent forwards it (god_decision_answer: journey key + the founder's chat id). The answer is only
--   written in the log: it never changes the app.
-- Admin-only (profiles.is_admin; "not_admin" for everybody else): god_journey_admin(), god_journey_set(text, jsonb),
--   god_milestone_save(bigint, text, integer, text), god_decision_save(jsonb).
-- Key-only (anon may call; wrong key / off = {"ok": false}): god_journey_public(text), god_decision_propose(text, date, jsonb),
--   god_decision_answer(text, text, integer, bigint).
-- STOPS (changes nothing) if 184/186 have not run. Safe to run twice.
-- Test: 189_TEST_GOD_JOURNEY.sql. Rollback: 188_ROLLBACK_GOD_JOURNEY.sql (revokes; deletes nothing).
-- Expected result (last select): tables = 5 | enabled = false | public_items = 0 | anon_can_read_tables = false |
--   anon_can_call_public = true | students_can_call_admin_guarded = true | ready = true

begin;

do $chk$
begin
  if to_regprocedure('public._god_guard()') is null or to_regprocedure('public._god_active(date, date)') is null
     or to_regclass('public.god_switch_audit') is null then
    raise exception 'STOP: run 184 and 186 first, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

create table if not exists public.god_journey_settings (
  key        text primary key check (key in ('enabled', 'key_hash', 'founder_chat_id', 'start')),
  value      jsonb not null,
  updated_at timestamptz not null default now()
);
insert into public.god_journey_settings (key, value) values ('enabled', 'false'), ('start', '"2026-12-07"')
on conflict (key) do nothing;

-- what may leave God mode: numbers + sections, each with the founder's tick (all OFF at the start)
create table if not exists public.god_journey_items (
  id         text primary key check (id ~ '^[a-z0-9_]{1,40}$'),
  kind       text not null check (kind in ('number', 'section')),
  label      text not null check (length(label) <= 80),
  unit       text not null default '' check (length(unit) <= 10),
  public     boolean not null default false,
  updated_at timestamptz not null default now()
);
insert into public.god_journey_items (id, kind, label, unit) values
  ('weekly_active',  'number',  'Students active this week', ''),
  ('new_students',   'number',  'New students this week', ''),
  ('came_back_d7',   'number',  'New students who came back after 7 days', '%'),
  ('daily5_done',    'number',  'Daily 5 done this week', ''),
  ('nb_players',     'number',  'Night Battle players this week', ''),
  ('plans_finished', 'number',  'Study plans finished this week', ''),
  ('play_installs',  'number',  'Play installs this week', ''),
  ('modules_v2',     'number',  'Subjects with the new lessons', ''),
  ('milestones',     'section', 'Milestones reached', ''),
  ('decisions',      'section', 'Decisions', ''),
  ('problems_fixed', 'section', 'Problems fixed', ''),
  ('switches_changed', 'section', 'Changes switched on or off', '')
on conflict (id) do nothing;

-- one row per finished week (Monday): the totals of the numbers above (already "<10"-safe)
create table if not exists public.god_journey_weeks (
  week_start  date primary key check (extract(isodow from week_start) = 1),
  numbers     jsonb not null check (jsonb_typeof(numbers) = 'object' and octet_length(numbers::text) <= 4000),
  computed_at timestamptz not null default now()
);

create table if not exists public.god_milestones (
  id         bigint generated always as identity primary key,
  metric     text not null references public.god_journey_items(id),
  threshold  integer not null check (threshold between 1 and 100000000),
  title      text not null check (length(title) between 1 and 120),
  reached_on date,
  created_at timestamptz not null default now()
);

create table if not exists public.god_decisions (
  id          text primary key check (id ~ '^[A-Za-z0-9_-]{1,40}$'),
  week        date,
  source      text not null default 'founder' check (source in ('founder', 'ai')),
  question    text not null check (length(question) between 1 and 300),
  options     jsonb not null check (jsonb_typeof(options) = 'array' and jsonb_array_length(options) between 0 and 3),
  why_asked   text check (why_asked is null or length(why_asked) <= 300),
  choice      smallint check (choice is null or choice between 0 and 2),
  chosen_at   timestamptz,
  why         text check (why is null or length(why) <= 300),
  metric      text references public.god_journey_items(id),
  metric_before jsonb,
  outcome     text check (outcome is null or length(outcome) <= 300),
  outcome_at  timestamptz,
  public      boolean not null default false,
  created_at  timestamptz not null default now()
);
create index if not exists god_decisions_week on public.god_decisions (week);

do $g$
declare t text;
begin
  foreach t in array array['god_journey_settings', 'god_journey_items', 'god_journey_weeks', 'god_milestones', 'god_decisions'] loop
    execute format('alter table public.%I enable row level security', t);       -- no policy: functions only
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute format('grant all on table public.%I to service_role', t);
    end if;
  end loop;
end $g$;

-- ---------------------------------------------------------------------------------------------------- helpers
create or replace function public._god_jset(k text)
returns jsonb language sql stable security definer set search_path = public as $$
  select s.value from public.god_journey_settings s where s.key = k
$$;

-- the journey key is right (and set). Constant work: sha256 of the given key vs the stored hex.
create or replace function public._god_key_ok(p_key text)
returns boolean language sql stable security definer set search_path = public as $$
  select p_key is not null and length(p_key) between 24 and 200
     and coalesce(public._god_jset('key_hash') #>> '{}', '') = encode(sha256(convert_to(p_key, 'UTF8')), 'hex')
$$;

-- the totals of one finished week (Monday..Sunday). Counts of students go through _god_k ("<10").
create or replace function public._god_week_numbers(w date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb := '{}'::jsonb; n bigint; c bigint; d jsonb;
begin
  select count(distinct x.user_id) into n from public._god_active(w, w + 6) x;
  r := r || jsonb_build_object('weekly_active', public._god_k(n));
  begin
    execute 'select count(*) from public.profiles p where p.created_at >= $1 and p.created_at < $2'
      into n using public._god_t0(w), public._god_t0(w + 7);
    r := r || jsonb_build_object('new_students', public._god_k(n));
  exception when others then null;
  end;
  -- came back: sign-ups of the week before, learned on day 7-13 after their sign-up
  begin
    execute 'with c as (select p.id, (p.created_at at time zone ''Africa/Algiers'')::date d from public.profiles p
                         where p.created_at >= $1 and p.created_at < $2),
                  act as (select distinct x.user_id, x.day from public._god_active($3, $4) x)
             select count(*), count(*) filter (where exists (select 1 from act where act.user_id = c.id
                                                               and act.day between c.d + 7 and c.d + 13)) from c'
      into c, n using public._god_t0(w - 7), public._god_t0(w), w, w + 6;
    r := r || jsonb_build_object('came_back_d7', public._god_pct(n, c));
  exception when others then null;
  end;
  begin
    execute 'select count(*) from public.kl_daily5_results where day between $1 and $2' into n using w, w + 6;
    r := r || jsonb_build_object('daily5_done', public._god_k(n));
  exception when others then null;
  end;
  begin
    execute 'select count(distinct r.user_id) from public.live_results r join public.kl_live_games g on g.game_id = r.game_id
              where g.finished_at >= $1 and g.finished_at < $2' into n using public._god_t0(w), public._god_t0(w + 7);
    r := r || jsonb_build_object('nb_players', public._god_k(n));
  exception when others then null;
  end;
  select coalesce(sum((s.flags ->> 'plan_done')::int), 0), count(distinct s.user_id) filter (where (s.flags ->> 'plan_done')::int > 0)
    into n, c from public.kl_app_seen s where s.day between w and w + 6;
  r := r || jsonb_build_object('plans_finished', case when c >= 10 then to_jsonb(n) else public._god_k(c) end);
  select m.value into d from public.god_manual m where m.key = 'play_installs:' || w;
  if d is not null then r := r || jsonb_build_object('play_installs', d); end if;
  begin
    execute 'select count(*) from public.content_v2_releases where state = ''live''' into n;
    r := r || jsonb_build_object('modules_v2', n);
  exception when others then null;
  end;
  return r;
end $$;

-- the saved totals of a finished week (computed once; the current week is never published)
create or replace function public._god_week(w date)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare v jsonb; m record;
begin
  if w + 6 >= public.algiers_today() then return null; end if;
  select g.numbers into v from public.god_journey_weeks g where g.week_start = w;
  if v is null then
    v := public._god_week_numbers(w);
    insert into public.god_journey_weeks (week_start, numbers) values (w, v) on conflict (week_start) do nothing;
    -- milestones the week reached (a "<10" never reaches a threshold)
    for m in select * from public.god_milestones where reached_on is null loop
      if jsonb_typeof(v -> m.metric) = 'number' and (v ->> m.metric)::numeric >= m.threshold then
        update public.god_milestones set reached_on = w + 6 where id = m.id;
      end if;
    end loop;
  end if;
  return v;
end $$;

-- safe public titles (never the alert text; unknown kinds are never published)
create or replace function public._god_problem_title(k text)
returns text language sql immutable set search_path = public as $$
  select case
    when k like 'tg\_%' then 'A Telegram post was late; it was retried automatically'
    when k like 'daily5\_%' then 'A Daily 5 file was missing; backup questions were used'
    when k = 'horizon_short' then 'Content preparation fell behind and caught up automatically'
    when k = 'check_failed' then 'A daily content check failed and was fixed'
    when k = 'home_down' then 'The Home service had a short outage; the app showed the saved Home'
    when k = 'pushes_zero' then 'Reminder pushes stopped for a day and were fixed'
  end
$$;

create or replace function public._god_switch_title(k text, v jsonb)
returns text language sql immutable set search_path = public as $$
  select case k
    when 'content_v2_percent' then 'New lessons for ' || (v #>> '{}') || '% of students'
    when 'brain_mode' then 'Study plan: ' || case v #>> '{}' when 'on' then 'on for everybody' when 'testers' then 'test accounts only' else 'off' end
    when 'home_ranker' then 'Personal Home order: ' || (v #>> '{}')
    when 'notif_planner' then 'Smarter reminder times: ' || case v #>> '{}' when 'brain_v1' then 'on' else 'off' end
    when 'notif_v2_mode' then 'New notifications: ' || (v #>> '{}')
  end
$$;

-- automatic "what happened" for a decision with a metric: 14+ days after the choice, before vs the last finished week
create or replace function public._god_decision_auto(p_id text)
returns void language plpgsql volatile security definer set search_path = public as $$
declare d record; w date; v jsonb;
begin
  select * into d from public.god_decisions where id = p_id;
  if d.id is null or d.metric is null or d.chosen_at is null or d.outcome is not null
     or d.chosen_at > now() - interval '14 days' then return; end if;
  w := date_trunc('week', public.algiers_today())::date - 7;
  v := public._god_week(w) -> d.metric;
  if v is null then return; end if;
  update public.god_decisions
     set outcome = (select label from public.god_journey_items where id = d.metric) || ': '
                   || coalesce(d.metric_before #>> '{}', '?') || ' before, ' || (v #>> '{}') || ' in the week of ' || w
                   || ' (automatic check)',
         outcome_at = now()
   where id = p_id;
end $$;

-- ---------------------------------------------------------------------------------------------------- key-only (anon)
create or replace function public.god_journey_public(p_key text)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  t date := public.algiers_today();
  w date := date_trunc('week', t)::date - 7;          -- the last finished week
  v_start date := coalesce((public._god_jset('start') #>> '{}')::date, date '2026-12-07');
  cur jsonb; prev jsonb; nums jsonb := '[]'::jsonb; hist jsonb := '[]'::jsonb; it record; i int; v jsonb; h jsonb;
  pub text[];
begin
  if coalesce(public._god_jset('enabled'), 'false'::jsonb) <> 'true'::jsonb then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  if not public._god_key_ok(p_key) then return jsonb_build_object('ok', false); end if;
  select coalesce(array_agg(id), '{}') into pub from public.god_journey_items where public;
  cur := coalesce(public._god_week(w), '{}'::jsonb);
  prev := coalesce(public._god_week(w - 7), '{}'::jsonb);
  for it in select * from public.god_journey_items where public and kind = 'number' order by id loop
    if cur ? it.id then
      nums := nums || jsonb_build_array(jsonb_build_object('id', it.id, 'label', it.label, 'value', cur -> it.id,
                'prev', prev -> it.id, 'unit', it.unit));
    end if;
  end loop;
  for i in 1..12 loop
    h := public._god_week(w - 7 * (i - 1));
    if h is null then continue; end if;
    for it in select * from public.god_journey_items where public and kind = 'number' loop
      if h ? it.id then
        hist := hist || jsonb_build_array(jsonb_build_object('week_start', w - 7 * (i - 1), 'id', it.id, 'value', h -> it.id));
      end if;
    end loop;
  end loop;
  return jsonb_build_object('ok', true, 'week_start', w, 'week_number', greatest(1, (w - date_trunc('week', v_start)::date) / 7 + 1),
    'numbers', nums, 'history', hist,
    'milestones', case when 'milestones' = any (pub) then coalesce((select jsonb_agg(jsonb_build_object('date', m.reached_on, 'title', m.title)
        order by m.reached_on desc) from public.god_milestones m where m.reached_on is not null and m.reached_on > w - 84), '[]') else '[]' end,
    'decisions', case when 'decisions' = any (pub) then coalesce((select jsonb_agg(jsonb_build_object(
        'date', (d.chosen_at at time zone 'Africa/Algiers')::date,
        'title', d.question || ' -> ' || coalesce(d.options ->> d.choice::int, ''),
        'why', coalesce(d.why, ''), 'outcome', coalesce(d.outcome, '')) order by d.chosen_at desc)
        from public.god_decisions d where d.public and d.choice is not null and d.chosen_at > now() - interval '84 days'), '[]') else '[]' end,
    'problems_fixed', case when 'problems_fixed' = any (pub) then coalesce((select jsonb_agg(jsonb_build_object('date', x.day, 'title', x.title)
        order by x.day desc) from (select max(a.day) as day, public._god_problem_title(a.key) as title from public.kl_autopilot_alerts a
         where a.fixed and a.day between w - 77 and w + 6 and public._god_problem_title(a.key) is not null
         group by 2, date_trunc('week', a.day)) x), '[]') else '[]' end,
    'switches_changed', case when 'switches_changed' = any (pub) then coalesce((select jsonb_agg(jsonb_build_object(
        'date', (s.at at time zone 'Africa/Algiers')::date, 'title', public._god_switch_title(s.key, s.new_value)) order by s.at desc)
        from public.god_switch_audit s where s.at > now() - interval '84 days' and public._god_switch_title(s.key, s.new_value) is not null), '[]') else '[]' end);
end $$;

create or replace function public.god_decision_propose(p_key text, p_week date, p_questions jsonb)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare q jsonb; ids jsonb := '[]'::jsonb; v_qid text; o jsonb;
begin
  if coalesce(public._god_jset('enabled'), 'false'::jsonb) <> 'true'::jsonb then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  if not public._god_key_ok(p_key) then return jsonb_build_object('ok', false); end if;
  if p_week is null or extract(isodow from p_week) <> 1 or p_week > public.algiers_today() + 7 or p_week < public.algiers_today() - 14 then
    return jsonb_build_object('ok', false, 'error', 'bad_week');
  end if;
  -- the same week again: the ids already made (idempotent)
  if exists (select 1 from public.god_decisions where week = p_week and source = 'ai') then
    return jsonb_build_object('ok', true, 'ids', (select jsonb_agg(d.id order by d.created_at, d.id) from public.god_decisions d
                                                  where d.week = p_week and d.source = 'ai'));
  end if;
  if p_questions is null or jsonb_typeof(p_questions) <> 'array' or jsonb_array_length(p_questions) not between 1 and 3 then
    return jsonb_build_object('ok', false, 'error', 'bad_questions');
  end if;
  for q in select e.value from jsonb_array_elements(p_questions) with ordinality e order by e.ordinality loop
    o := q -> 'options';
    if jsonb_typeof(q -> 'question') <> 'string' or length(q ->> 'question') not between 1 and 300
       or jsonb_typeof(o) <> 'array' or jsonb_array_length(o) not between 2 and 3
       or exists (select 1 from jsonb_array_elements(o) x where jsonb_typeof(x.value) <> 'string' or length(x.value #>> '{}') not between 1 and 80)
       or length(coalesce(q ->> 'why', '')) > 300 then
      return jsonb_build_object('ok', false, 'error', 'bad_questions');
    end if;
  end loop;
  for q in select e.value from jsonb_array_elements(p_questions) with ordinality e order by e.ordinality loop
    v_qid := 'q_' || substr(md5(random()::text || clock_timestamp()::text), 1, 10);
    insert into public.god_decisions (id, week, source, question, options, why_asked, created_at)
      values (v_qid, p_week, 'ai', q ->> 'question', q -> 'options', nullif(q ->> 'why', ''), clock_timestamp());
    ids := ids || to_jsonb(v_qid);
  end loop;
  return jsonb_build_object('ok', true, 'ids', ids);
end $$;

create or replace function public.god_decision_answer(p_key text, p_id text, p_option integer, p_from_id bigint)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare d record;
begin
  if coalesce(public._god_jset('enabled'), 'false'::jsonb) <> 'true'::jsonb then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  if not public._god_key_ok(p_key) then return jsonb_build_object('ok', false); end if;
  if p_from_id is null or (public._god_jset('founder_chat_id') #>> '{}') is distinct from p_from_id::text then
    return jsonb_build_object('ok', false, 'error', 'not_founder');
  end if;
  select * into d from public.god_decisions where id = p_id;
  if d.id is null then return jsonb_build_object('ok', false, 'error', 'unknown_id'); end if;
  if p_option is null or p_option < 0 or p_option >= jsonb_array_length(d.options) then
    return jsonb_build_object('ok', false, 'error', 'bad_option');
  end if;
  update public.god_decisions set choice = p_option, chosen_at = now(),
         metric_before = case when metric is not null then public._god_week(date_trunc('week', public.algiers_today())::date - 7) -> metric end
   where id = p_id;
  return jsonb_build_object('ok', true, 'id', p_id, 'option', d.options ->> p_option);
end $$;

-- ---------------------------------------------------------------------------------------------------- admin
create or replace function public.god_journey_admin()
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare d record;
begin
  perform public._god_guard();
  for d in select id from public.god_decisions where outcome is null and metric is not null and chosen_at < now() - interval '14 days' loop
    perform public._god_decision_auto(d.id);
  end loop;
  return jsonb_build_object('ok', true,
    'enabled', coalesce(public._god_jset('enabled'), 'false'::jsonb),
    'has_key', public._god_jset('key_hash') is not null,
    'has_chat', public._god_jset('founder_chat_id') is not null,
    'start', public._god_jset('start'),
    'items', (select jsonb_agg(jsonb_build_object('id', i.id, 'kind', i.kind, 'label', i.label, 'unit', i.unit, 'public', i.public)
                order by i.kind, i.id) from public.god_journey_items i),
    'last_week', (select jsonb_build_object('week_start', g.week_start, 'numbers', g.numbers) from public.god_journey_weeks g
                   order by g.week_start desc limit 1),
    'milestones', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'metric', m.metric, 'threshold', m.threshold,
                    'title', m.title, 'reached_on', m.reached_on) order by m.id) from public.god_milestones m), '[]'),
    'decisions', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'week', x.week, 'source', x.source, 'question', x.question,
                    'options', x.options, 'why_asked', x.why_asked, 'choice', x.choice, 'chosen_at', x.chosen_at, 'why', x.why,
                    'metric', x.metric, 'outcome', x.outcome, 'public', x.public, 'created_at', x.created_at) order by x.created_at desc)
                  from (select * from public.god_decisions order by created_at desc limit 60) x), '[]'));
end $$;

-- p_what: enabled (true/false) | key (text, 24-200 chars, only its sha256 is kept) | founder_chat_id (a number) |
--         start (a Monday) | tick:<item id> (true/false)
create or replace function public.god_journey_set(p_what text, p_value jsonb)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare v_old jsonb; v_new jsonb;
begin
  perform public._god_guard();
  if p_what = 'enabled' and jsonb_typeof(p_value) = 'boolean' then
    v_old := public._god_jset('enabled'); v_new := p_value;
    insert into public.god_journey_settings (key, value) values ('enabled', p_value)
      on conflict (key) do update set value = excluded.value, updated_at = now();
  elsif p_what = 'key' and jsonb_typeof(p_value) = 'string' and length(p_value #>> '{}') between 24 and 200 then
    v_old := case when public._god_jset('key_hash') is null then null else '"(set)"'::jsonb end; v_new := '"(new key)"';
    insert into public.god_journey_settings (key, value)
      values ('key_hash', to_jsonb(encode(sha256(convert_to(p_value #>> '{}', 'UTF8')), 'hex')))
      on conflict (key) do update set value = excluded.value, updated_at = now();
  elsif p_what = 'founder_chat_id' and jsonb_typeof(p_value) = 'number' and (p_value #>> '{}') ~ '^-?[0-9]{1,20}$' then
    v_old := case when public._god_jset('founder_chat_id') is null then null else '"(set)"'::jsonb end; v_new := '"(set)"';
    insert into public.god_journey_settings (key, value) values ('founder_chat_id', to_jsonb(p_value #>> '{}'))
      on conflict (key) do update set value = excluded.value, updated_at = now();
  elsif p_what = 'start' and jsonb_typeof(p_value) = 'string' and (p_value #>> '{}') ~ '^\d{4}-\d{2}-\d{2}$'
        and extract(isodow from (p_value #>> '{}')::date) = 1 then
    v_old := public._god_jset('start'); v_new := p_value;
    insert into public.god_journey_settings (key, value) values ('start', p_value)
      on conflict (key) do update set value = excluded.value, updated_at = now();
  elsif p_what like 'tick:%' and jsonb_typeof(p_value) = 'boolean'
        and exists (select 1 from public.god_journey_items where id = substr(p_what, 6)) then
    select to_jsonb(public) into v_old from public.god_journey_items where id = substr(p_what, 6);
    v_new := p_value;
    update public.god_journey_items set public = (p_value = 'true'::jsonb), updated_at = now() where id = substr(p_what, 6);
  else
    return jsonb_build_object('ok', false, 'error', 'bad_value');
  end if;
  insert into public.god_switch_audit (admin_id, key, old_value, new_value, note)
    values (auth.uid(), left('journey:' || p_what, 60), v_old, v_new, 'journey');
  return jsonb_build_object('ok', true);
end $$;

-- add (p_id null) / change / remove (p_threshold null) a milestone
create or replace function public.god_milestone_save(p_id bigint, p_metric text, p_threshold integer, p_title text)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
begin
  perform public._god_guard();
  if p_id is not null and p_threshold is null then
    delete from public.god_milestones where id = p_id;
    return jsonb_build_object('ok', true);
  end if;
  if not exists (select 1 from public.god_journey_items where id = p_metric and kind = 'number')
     or p_threshold is null or p_threshold < 1 or p_threshold > 100000000
     or p_title is null or length(trim(p_title)) not between 1 and 120 then
    return jsonb_build_object('ok', false, 'error', 'bad_value');
  end if;
  if p_id is null then
    insert into public.god_milestones (metric, threshold, title) values (p_metric, p_threshold, trim(p_title));
  else
    update public.god_milestones set metric = p_metric, threshold = p_threshold, title = trim(p_title), reached_on = null where id = p_id;
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- the founder writes / edits a decision: p = {id?, question, options[], choice?, why?, metric?, outcome?, public?}
create or replace function public.god_decision_save(p jsonb)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare v_id text := p ->> 'id'; d record; ch int;
begin
  perform public._god_guard();
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'error', 'bad_value'); end if;
  if v_id is not null then
    select * into d from public.god_decisions where id = v_id;
    if d.id is null then return jsonb_build_object('ok', false, 'error', 'unknown_id'); end if;
  end if;
  if (p ? 'question' and (jsonb_typeof(p -> 'question') <> 'string' or length(p ->> 'question') not between 1 and 300))
     or (p ? 'options' and (jsonb_typeof(p -> 'options') <> 'array' or jsonb_array_length(p -> 'options') > 3
         or exists (select 1 from jsonb_array_elements(p -> 'options') x where jsonb_typeof(x.value) <> 'string' or length(x.value #>> '{}') not between 1 and 80)))
     or (p ? 'why' and length(coalesce(p ->> 'why', '')) > 300) or (p ? 'outcome' and length(coalesce(p ->> 'outcome', '')) > 300)
     or (p ? 'metric' and p ->> 'metric' is not null and not exists (select 1 from public.god_journey_items where id = p ->> 'metric' and kind = 'number'))
     or (p ? 'public' and jsonb_typeof(p -> 'public') <> 'boolean') then
    return jsonb_build_object('ok', false, 'error', 'bad_value');
  end if;
  if v_id is null then
    if not (p ? 'question') then return jsonb_build_object('ok', false, 'error', 'bad_value'); end if;
    v_id := 'f_' || substr(md5(random()::text || clock_timestamp()::text), 1, 10);
    insert into public.god_decisions (id, week, source, question, options)
      values (v_id, date_trunc('week', public.algiers_today())::date, 'founder', p ->> 'question', coalesce(p -> 'options', '[]'));
    select * into d from public.god_decisions where id = v_id;
  end if;
  ch := case when p ? 'choice' and jsonb_typeof(p -> 'choice') = 'number' then (p ->> 'choice')::int end;
  if ch is not null and (ch < 0 or ch >= jsonb_array_length(coalesce(p -> 'options', d.options))) then
    return jsonb_build_object('ok', false, 'error', 'bad_option');
  end if;
  update public.god_decisions set
    question = coalesce(p ->> 'question', question),
    options = coalesce(p -> 'options', options),
    choice = case when p ? 'choice' then ch else choice end,
    chosen_at = case when p ? 'choice' and ch is not null and ch is distinct from choice then now()
                     when p ? 'choice' and ch is null then null else chosen_at end,
    why = case when p ? 'why' then nullif(p ->> 'why', '') else why end,
    metric = case when p ? 'metric' then p ->> 'metric' else metric end,
    outcome = case when p ? 'outcome' then nullif(p ->> 'outcome', '') else outcome end,
    outcome_at = case when p ? 'outcome' then now() else outcome_at end,
    public = case when p ? 'public' then (p -> 'public') = 'true'::jsonb else public end
  where id = v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

-- grants
do $g$
declare f text;
begin
  foreach f in array array['public._god_jset(text)', 'public._god_key_ok(text)', 'public._god_week_numbers(date)', 'public._god_week(date)',
                           'public._god_problem_title(text)', 'public._god_switch_title(text, jsonb)', 'public._god_decision_auto(text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['public.god_journey_public(text)', 'public.god_decision_propose(text, date, jsonb)',
                           'public.god_decision_answer(text, text, integer, bigint)'] loop
    -- service_role ONLY (advisor, 21 Dec): the marketing job calls them with SUPABASE_SECRET_KEY; the key hash and
    -- the founder chat id inside stay as a second lock
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
  foreach f in array array['public.god_journey_admin()', 'public.god_journey_set(text, jsonb)',
                           'public.god_milestone_save(bigint, text, integer, text)', 'public.god_decision_save(jsonb)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;

commit;

select (select count(*) from pg_tables where schemaname = 'public' and tablename in
         ('god_journey_settings', 'god_journey_items', 'god_journey_weeks', 'god_milestones', 'god_decisions')) as tables,
  public._god_jset('enabled') as enabled,
  (select count(*) from public.god_journey_items where public) as public_items,
  has_table_privilege('anon', 'public.god_decisions', 'select') or has_table_privilege('anon', 'public.god_journey_settings', 'select') as anon_can_read_tables,
  (has_function_privilege('anon', 'public.god_journey_public(text)', 'execute')
   or has_function_privilege('authenticated', 'public.god_journey_public(text)', 'execute')) as apps_can_call_public,
  has_function_privilege('service_role', 'public.god_journey_public(text)', 'execute') as service_can_call_public,
  has_function_privilege('authenticated', 'public.god_journey_admin()', 'execute') as students_can_call_admin_guarded,
  (to_regprocedure('public.god_decision_save(jsonb)') is not null
   and not has_function_privilege('anon', 'public.god_journey_admin()', 'execute')
   and not has_function_privilege('anon', 'public.god_decision_answer(text, text, integer, bigint)', 'execute')
   and not has_function_privilege('authenticated', 'public.god_decision_answer(text, text, integer, bigint)', 'execute')
   and has_function_privilege('service_role', 'public.god_decision_answer(text, text, integer, bigint)', 'execute')
   and not has_function_privilege('anon', 'public._god_week(date)', 'execute')) as ready;
