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
