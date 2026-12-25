-- 221_ROLLBACK_BUILD22_COUNTERS.sql  (only if the advisor says so). Clips OFF, app_seen back to the text of 190, the new functions
-- closed. The two totals tables stay (nothing is deleted). Expected result: lesson_clips = false | app_seen_190 = true | students_can_send = false
begin;
do $chk$ declare h text; begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'app_seen';
  if h is distinct from '10e144ce10c291c2ca2438e6b4db1c1b' and h is distinct from '3b301b06005d7111e4fb22005c6b52a2' then raise exception '221 ROLLBACK STOPPED: app_seen has another text (md5 %). Nothing changed.', h; end if;
end $chk$;
update public.app_config set value = 'false'::jsonb where key = 'lesson_clips';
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
        f := f || jsonb_build_object(k, least(greatest(floor((v #>> '{}')::numeric), 0), 999)::int);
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
do $r$ begin
  if to_regprocedure('public.lesson_clip_counts(integer, jsonb)') is not null then
    revoke execute on function public.lesson_clip_counts(integer, jsonb), public.lesson_clip_report(integer) from authenticated;
    revoke execute on function public.brain_shadow_save(date, text, jsonb, integer) from service_role; end if;
end $r$;
commit;
select (select value from public.app_config where key = 'lesson_clips') as lesson_clips,
  (select md5(replace(prosrc, chr(13), '')) = '10e144ce10c291c2ca2438e6b4db1c1b' from pg_proc where proname = 'app_seen' and pronamespace = 'public'::regnamespace) as app_seen_190,
  has_function_privilege('authenticated', 'public.lesson_clip_counts(integer, jsonb)', 'execute') as students_can_send;
