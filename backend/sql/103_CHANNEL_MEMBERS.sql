-- 103_CHANNEL_MEMBERS.sql  (launch job 5: in-app channels)
--
-- Which channels a student joined, and whether they want that channel's pushes (a separate switch: joining never
-- turns pushes on). Posts, reactions and polls are NOT here (CDN + Cloudflare); this is one small row per
-- (student, channel), written only when the student taps Join / Leave / the bell.
--   kl_channel_members (user_id, channel_id, joined, push, joined_at, updated_at)   no delete: leaving = joined false
--   set_channel(p_channel, p_join, p_push)   -> the student's row (push is forced off when not joined)
--   get_my_channels()                        -> [{channel, push}] joined only
-- Guests may join (nothing here is seen by other students).
--
-- New table + 2 functions only. Safe to run twice. No DROP, no delete. Test: 104_TEST_CHANNEL_MEMBERS.sql.
-- Expected result (last select): ready = true.

begin;

create table if not exists public.kl_channel_members (
  user_id    uuid not null references public.profiles(id) on delete cascade,
  channel_id text not null check (channel_id ~ '^[a-z0-9-]{2,40}$'),
  joined     boolean not null default true,
  push       boolean not null default false,
  joined_at  timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, channel_id)
);
alter table public.kl_channel_members enable row level security;   -- no policy: only the functions below
revoke all on public.kl_channel_members from anon, authenticated;
create index if not exists kl_channel_members_push on public.kl_channel_members (channel_id) where joined and push;

create or replace function public.set_channel(p_channel text, p_join boolean, p_push boolean default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare uid uuid := auth.uid(); r public.kl_channel_members;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if p_channel is null or p_channel !~ '^[a-z0-9-]{2,40}$' then raise exception 'invalid_channel'; end if;
  if (select count(*) from public.kl_channel_members where user_id = uid and joined) >= 30
     and not exists (select 1 from public.kl_channel_members where user_id = uid and channel_id = p_channel and joined)
     and coalesce(p_join, false) then
    raise exception 'too_many_channels';
  end if;
  insert into public.kl_channel_members as m (user_id, channel_id, joined, push)
  values (uid, p_channel, coalesce(p_join, true), coalesce(p_join, true) and coalesce(p_push, false))
  on conflict (user_id, channel_id) do update
    set joined = coalesce(p_join, m.joined),
        push = coalesce(p_join, m.joined) and coalesce(p_push, case when p_join is false then false else m.push end),
        joined_at = case when p_join and not m.joined then now() else m.joined_at end,
        updated_at = now()
  returning * into r;
  return jsonb_build_object('channel', r.channel_id, 'joined', r.joined, 'push', r.push);
end $$;

create or replace function public.get_my_channels()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('channel', m.channel_id, 'push', m.push) order by m.joined_at), '[]'::jsonb)
    from public.kl_channel_members m
   where m.user_id = auth.uid() and m.joined
$$;

revoke all on function public.set_channel(text, boolean, boolean) from public, anon;
revoke all on function public.get_my_channels() from public, anon;
grant execute on function public.set_channel(text, boolean, boolean) to authenticated;
grant execute on function public.get_my_channels() to authenticated;

commit;

-- Check (read only)
select to_regprocedure('public.set_channel(text,boolean,boolean)') is not null
   and to_regprocedure('public.get_my_channels()') is not null as ready;
