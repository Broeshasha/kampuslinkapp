-- KAMPUSLINK FILE 68: LIVE backend (LIVE_DESIGN.md sections 7, 10, 13). Safe to run twice.
-- Changes no existing function or table. Kampus Store not touched. No DROP, no delete of existing rows.
-- Supabase stays light: the kl-live Worker (Cloudflare) does the game; Supabase gets
--   * live_player(uid)          once per player per day (the Worker caches it): can this student play?
--   * live_finish(game, n, rows) ONE call per game: results + XP (idempotent: a retry never pays twice)
--   * live_week_finish(...)      ONE call per week: divisions (and season results)
-- All three: SECRET key only (service_role). Students only read their OWN rows (get_live_profile()).
-- XP: through _touch_activity (same daily cap as studying, file 48/59). Amounts: app_config 'live_xp'.
-- Minors: no real names. The wilaya goes to the Worker only for wilaya TEAM totals, never next to a username.
-- Bots / load tests: games "test-..." never call Supabase (Worker rule); rows whose user id is not a real
-- profile are skipped here anyway.

insert into public.app_config (key, value) values
  ('live_xp', '{"play":20,"top10":30,"top3":50,"golden":10}'::jsonb)
on conflict (key) do nothing;

create table if not exists public.kl_live_games (
  game_id     text primary key,
  n           int not null default 0,
  rows_saved  int not null default 0,
  xp_total    int not null default 0,
  finished_at timestamptz not null default now()
);
alter table public.kl_live_games enable row level security;           -- no policy: server only
revoke all on table public.kl_live_games from public, anon, authenticated;

create table if not exists public.live_results (
  game_id       text not null references public.kl_live_games(game_id),
  user_id       uuid not null references public.profiles(id) on delete cascade,
  score         int not null default 0,
  rank          int not null,
  n             int not null,
  correct_count int not null default 0,
  golden_ok     boolean not null default false,
  xp            int not null default 0,
  created_at    timestamptz not null default now(),
  primary key (game_id, user_id)
);
create index if not exists live_results_user_idx on public.live_results (user_id, created_at desc);
alter table public.live_results enable row level security;
revoke all on table public.live_results from public, anon, authenticated;
do $p$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'live_results' and policyname = 'live results own read') then
    create policy "live results own read" on public.live_results for select to authenticated using (user_id = auth.uid());
  end if;
end $p$;
grant select on table public.live_results to authenticated;

create table if not exists public.kl_live_profile (
  user_id       uuid primary key references public.profiles(id) on delete cascade,
  division      text not null default 'bronze',
  best_division text not null default 'bronze',
  last_move     smallint,
  last_week     text,
  games         int not null default 0,
  best_rank     int,
  last_game_id  text,
  updated_at    timestamptz not null default now()
);
alter table public.kl_live_profile enable row level security;
revoke all on table public.kl_live_profile from public, anon, authenticated;
do $p$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'kl_live_profile' and policyname = 'live profile own read') then
    create policy "live profile own read" on public.kl_live_profile for select to authenticated using (user_id = auth.uid());
  end if;
end $p$;
grant select on table public.kl_live_profile to authenticated;

create table if not exists public.kl_live_season_results (
  season   text not null,
  user_id  uuid not null references public.profiles(id) on delete cascade,
  division text not null,
  primary key (season, user_id)
);
alter table public.kl_live_season_results enable row level security;
revoke all on table public.kl_live_season_results from public, anon, authenticated;
do $p$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'kl_live_season_results' and policyname = 'live season own read') then
    create policy "live season own read" on public.kl_live_season_results for select to authenticated using (user_id = auth.uid());
  end if;
end $p$;
grant select on table public.kl_live_season_results to authenticated;

-- Can this student play Live v1 (bac, Sciences expérimentales)? Card for the Worker (cached 24 h there).
create or replace function public.live_player(p_uid uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $function$
  select coalesce((
    select jsonb_build_object(
      'ok', p.track = 'bac' and p.bac_stream = 'SE' and p.username is not null,
      'username', p.username,
      'avatar', (select i.item_id from public.kl_user_inventory i join public.kl_shop_items s on s.id = i.item_id
                  where i.user_id = p.id and i.equipped and s.kind = 'frame' limit 1),
      'wilaya', p.wilaya_code)
      from public.profiles p where p.id = p_uid), jsonb_build_object('ok', false))
$function$;

-- ONE call per finished game. p_rows: [{"u": uuid, "s": score, "r": rank, "c": correct, "gd": golden_ok}]
create or replace function public.live_finish(p_game_id text, p_n int, p_rows jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  cfg   jsonb := coalesce((select value from public.app_config where key = 'live_xp'),
                          '{"play":20,"top10":30,"top3":50,"golden":10}'::jsonb);
  r     record;
  v_xp  int;
  saved int := 0;
  total int := 0;
begin
  if p_game_id is null or p_game_id !~ '^[a-z0-9-]{3,64}$' or p_game_id like 'test-%' then
    return jsonb_build_object('ok', false, 'error', 'bad_game_id');
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 20000 then
    return jsonb_build_object('ok', false, 'error', 'bad_rows');
  end if;
  insert into public.kl_live_games (game_id, n) values (p_game_id, greatest(coalesce(p_n, 0), 0))
    on conflict (game_id) do nothing;
  if not found then
    return jsonb_build_object('ok', true, 'already', true);           -- Worker retry: never pay twice
  end if;
  for r in
    select x.u, greatest(coalesce(x.s, 0), 0) as s, x.r, greatest(coalesce(x.c, 0), 0) as c, coalesce(x.gd, false) as gd
      from jsonb_to_recordset(p_rows) as x(u uuid, s int, r int, c int, gd boolean)
      join public.profiles p on p.id = x.u                             -- bots / unknown ids skipped
     where x.r is not null and x.r >= 1
  loop
    v_xp := coalesce((cfg ->> 'play')::int, 0)
          + case when r.r <= 10 then coalesce((cfg ->> 'top10')::int, 0) else 0 end
          + case when r.r <= 3 then coalesce((cfg ->> 'top3')::int, 0) else 0 end
          + case when r.gd then coalesce((cfg ->> 'golden')::int, 0) else 0 end;
    insert into public.live_results (game_id, user_id, score, rank, n, correct_count, golden_ok, xp)
    values (p_game_id, r.u, r.s, r.r, greatest(coalesce(p_n, 0), 0), r.c, r.gd, v_xp)
    on conflict (game_id, user_id) do nothing;
    if found then
      perform public._touch_activity(r.u, v_xp, null);                 -- daily XP cap applies
      insert into public.kl_live_profile (user_id, games, best_rank, last_game_id)
      values (r.u, 1, r.r, p_game_id)
      on conflict (user_id) do update set games = kl_live_profile.games + 1,
        best_rank = least(coalesce(kl_live_profile.best_rank, excluded.best_rank), excluded.best_rank),
        last_game_id = excluded.last_game_id, updated_at = now();
      saved := saved + 1; total := total + v_xp;
    end if;
  end loop;
  update public.kl_live_games set rows_saved = saved, xp_total = total where game_id = p_game_id;
  return jsonb_build_object('ok', true, 'rows', saved, 'xp', total);
end
$function$;

-- ONE call per week (Monday rollover). p_rows: [{"u": uuid, "div": text, "best": text, "move": -1|0|1}]
create or replace function public.live_week_finish(p_week text, p_rows jsonb, p_season text default null,
                                                   p_season_rows jsonb default '[]'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  divs text[] := array['bronze','silver','gold','platinum','diamond','legend'];
  n1 int := 0; n2 int := 0;
begin
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 50000 then
    return jsonb_build_object('ok', false, 'error', 'bad_rows');
  end if;
  insert into public.kl_live_profile (user_id, division, best_division, last_move, last_week)
  select x.u, x.div, coalesce(x.best, x.div), greatest(least(coalesce(x.move, 0), 1), -1), left(p_week, 10)
    from jsonb_to_recordset(p_rows) as x(u uuid, div text, best text, move int)
    join public.profiles p on p.id = x.u
   where x.div = any(divs) and (x.best is null or x.best = any(divs))
  on conflict (user_id) do update set division = excluded.division, best_division = excluded.best_division,
    last_move = excluded.last_move, last_week = excluded.last_week, updated_at = now();
  get diagnostics n1 = row_count;
  if p_season is not null and jsonb_typeof(p_season_rows) = 'array' then
    insert into public.kl_live_season_results (season, user_id, division)
    select left(p_season, 40), x.u, x.div
      from jsonb_to_recordset(p_season_rows) as x(u uuid, div text)
      join public.profiles p on p.id = x.u
     where x.div = any(divs)
    on conflict (season, user_id) do update set division = excluded.division;
    get diagnostics n2 = row_count;
  end if;
  return jsonb_build_object('ok', true, 'profiles', n1, 'season_rows', n2);
end
$function$;

-- The app (later, Phase 2 UI): my Live card + my last 10 games. Own rows only.
create or replace function public.get_live_profile()
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $function$
  select jsonb_build_object(
    'profile', (select to_jsonb(lp) - 'user_id' from public.kl_live_profile lp where lp.user_id = auth.uid()),
    'last', coalesce((select jsonb_agg(to_jsonb(x) - 'user_id' order by x.created_at desc)
                        from (select * from public.live_results where user_id = auth.uid()
                               order by created_at desc limit 10) x), '[]'::jsonb))
   where auth.uid() is not null
$function$;

revoke all on function public.live_player(uuid) from public, anon, authenticated;
revoke all on function public.live_finish(text, int, jsonb) from public, anon, authenticated;
revoke all on function public.live_week_finish(text, jsonb, text, jsonb) from public, anon, authenticated;
revoke all on function public.get_live_profile() from public, anon;
grant execute on function public.live_player(uuid) to service_role;
grant execute on function public.live_finish(text, int, jsonb) to service_role;
grant execute on function public.live_week_finish(text, jsonb, text, jsonb) to service_role;
grant execute on function public.get_live_profile() to authenticated;
