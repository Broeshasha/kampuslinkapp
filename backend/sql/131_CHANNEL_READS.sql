-- 131_CHANNEL_READS.sql  (Channels like WhatsApp, founder brief 8 Dec 2026: read position per channel)
--
-- Where each student stopped reading in each channel, so a new phone / a reinstall opens the channel at the first
-- unread post. The phone keeps its own copy offline and sends its marks later (batched outbox): Supabase gets
-- one small call now and then, never one per post.
--   kl_channel_reads (user_id, channel_id, read_at, post_id, updated_at)   one row per (student, channel)
--   set_channel_reads(p_reads jsonb)  [{channel, read_at, post}] max 50 -> only moves FORWARD (older marks ignored)
--   get_channel_reads()               -> [{channel, read_at, post}] the student's own rows
-- No counts, nothing seen by other students. Guests may use it (own rows only).
--
-- New table + 2 functions only. Safe to run twice. No DROP, no delete. Test: 132_TEST_CHANNEL_READS.sql.
-- Rollback: 131_ROLLBACK_CHANNEL_READS.sql. Expected result (last select): ready = true.

begin;

create table if not exists public.kl_channel_reads (
  user_id    uuid not null references public.profiles(id) on delete cascade,
  channel_id text not null check (channel_id ~ '^[a-z0-9-]{2,40}$'),
  read_at    timestamptz not null,
  post_id    text check (post_id is null or length(post_id) <= 80),
  updated_at timestamptz not null default now(),
  primary key (user_id, channel_id)
);
alter table public.kl_channel_reads enable row level security;   -- no policy: only the functions below
revoke all on public.kl_channel_reads from anon, authenticated;

create or replace function public.set_channel_reads(p_reads jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare uid uuid := auth.uid(); e jsonb; v_ch text; v_at timestamptz; v_post text; n int := 0;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if p_reads is null or jsonb_typeof(p_reads) <> 'array' then raise exception 'invalid_reads'; end if;
  if jsonb_array_length(p_reads) > 50 then raise exception 'too_many_reads'; end if;
  -- a signed-in student whose profile row is not created yet (mid-onboarding): nothing saved, no error (the app retries)
  if not exists (select 1 from public.profiles where id = uid) then
    return jsonb_build_object('ok', false, 'reason', 'no_profile');
  end if;
  for e in select * from jsonb_array_elements(p_reads) loop
    v_ch := e ->> 'channel';
    if v_ch is null or v_ch !~ '^[a-z0-9-]{2,40}$' then continue; end if;
    begin
      v_at := (e ->> 'read_at')::timestamptz;
    exception when others then
      continue;
    end;
    if v_at is null then continue; end if;
    v_at := least(v_at, now() + interval '5 minutes');   -- a wrong phone clock never marks the future as read
    v_post := left(e ->> 'post', 80);
    insert into public.kl_channel_reads as r (user_id, channel_id, read_at, post_id)
    values (uid, v_ch, v_at, v_post)
    on conflict (user_id, channel_id) do update
      set read_at = excluded.read_at, post_id = excluded.post_id, updated_at = now()
      where excluded.read_at > r.read_at;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'seen', n);
end $$;

create or replace function public.get_channel_reads()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('channel', r.channel_id, 'read_at', r.read_at, 'post', r.post_id)
                            order by r.channel_id), '[]'::jsonb)
    from public.kl_channel_reads r
   where r.user_id = auth.uid()
$$;

revoke all on function public.set_channel_reads(jsonb) from public, anon;
revoke all on function public.get_channel_reads() from public, anon;
grant execute on function public.set_channel_reads(jsonb) to authenticated;
grant execute on function public.get_channel_reads() to authenticated;

commit;

-- Check (read only)
select to_regprocedure('public.set_channel_reads(jsonb)') is not null
   and to_regprocedure('public.get_channel_reads()') is not null as ready;
