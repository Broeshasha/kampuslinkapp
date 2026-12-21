-- 190_ROLLBACK_GOD_APP_SEEN_CAP.sql - puts back app_seen EXACTLY as 184 wrote it (advisor only; the founder never
-- runs a rollback). Same md5 guard as 190. Safe to run twice.
begin;

do $g$
declare m text;
begin
  if to_regprocedure('public.app_seen(integer, jsonb)') is null then
    raise exception 'STOP: app_seen is missing. Run 184 first.';
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into m from pg_proc p where p.oid = 'public.app_seen(integer, jsonb)'::regprocedure;
  if m not in ('6e3db82792cd8c4a545d73ac5cf1b656', '10e144ce10c291c2ca2438e6b4db1c1b') then
    raise exception 'STOP: app_seen is not the 184 or 190 text (md5 %). Tell the engineer.', m;
  end if;
end $g$;

create or replace function public.app_seen(p_build integer, p_flags jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  v_day date := public.algiers_today();
  f jsonb := '{}'::jsonb;
  k text;
  v jsonb;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_build is null or p_build < 1 or p_build > 99999 then return jsonb_build_object('ok', false, 'error', 'bad_build'); end if;
  if not exists (select 1 from public.profiles p where p.id = uid) then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  if p_flags is not null and jsonb_typeof(p_flags) = 'object' then
    for k, v in select e.key, e.value from jsonb_each(p_flags) e loop
      if k = any (array['plan_start', 'plan_done', 'placement', 'offline_prep', 'solid', 'reels',
                        'challenge_sent', 'challenge_played']) and jsonb_typeof(v) = 'number' then
        f := f || jsonb_build_object(k, least(greatest(floor((v #>> '{}')::numeric)::int, 0), 999));
      end if;
    end loop;
  end if;
  insert into public.kl_app_seen as s (user_id, day, build, flags) values (uid, v_day, p_build, f)
  on conflict (user_id, day) do update
     set build = greatest(s.build, excluded.build),
         flags = (select coalesce(jsonb_object_agg(x.key, x.n), '{}'::jsonb)
                    from (select e.key, max((e.value #>> '{}')::int) as n
                            from (select * from jsonb_each(s.flags) union all select * from jsonb_each(excluded.flags)) e
                           group by e.key) x),
         updated_at = now();
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.app_seen(integer, jsonb) from public, anon;
grant execute on function public.app_seen(integer, jsonb) to authenticated;

commit;

select md5(replace(p.prosrc, chr(13), '')) = '6e3db82792cd8c4a545d73ac5cf1b656' as is_184_text
  from pg_proc p where p.oid = 'public.app_seen(integer, jsonb)'::regprocedure;
