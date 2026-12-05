-- 107_ROLLBACK_UNIV_USERNAME_FILTER.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- complete_onboarding back to the file-50 text (no bad-word filter). No DROP, nothing deleted.
begin;
CREATE OR REPLACE FUNCTION public.complete_onboarding(p_username text, p_university_id integer, p_speciality_id integer, p_academic_year text, p_language text DEFAULT 'en'::text, p_section text DEFAULT NULL::text, p_group text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid := auth.uid();
  uname text := lower(trim(coalesce(p_username, '')));
  sems smallint[];
  mon int := extract(month from public.algiers_today())::int;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if uname !~ '^[a-z0-9_.]{3,20}$' then raise exception 'invalid_username'; end if;
  if exists (select 1 from public.profiles x where lower(x.username) = uname and x.id <> uid) then raise exception 'username_taken'; end if;
  if not exists (select 1 from public.universities where id = p_university_id) then raise exception 'invalid_university'; end if;
  if not public._is_univ_speciality(p_speciality_id) then raise exception 'invalid_speciality'; end if;
  if p_language is null or p_language not in ('ar','fr','en') then raise exception 'invalid_language'; end if;
  select l.semesters into sems from public._levels_for(p_speciality_id) l where l.year = p_academic_year;
  if sems is null then raise exception 'invalid_year'; end if;
  if not public._is_offered(p_speciality_id, p_academic_year) then raise exception 'not_offered'; end if;
  insert into public.profiles (id, username) values (uid, uname) on conflict (id) do nothing;
  update public.profiles
     set username = uname, university_id = p_university_id, speciality_id = p_speciality_id,
         academic_year = p_academic_year, preferred_language = p_language,
         section = nullif(left(trim(coalesce(p_section, '')), 20), ''),
         group_name = nullif(left(trim(coalesce(p_group, '')), 20), ''),
         onboarding_complete = true, onboarding_version = 1,
         track = 'univ', bac_stream = null, bac_year = null, wilaya_code = null,
         current_semester = case when cardinality(sems) = 0 then null
                                 when current_semester = any(sems) then current_semester
                                 when mon between 2 and 6 and cardinality(sems) >= 2 then sems[2]
                                 else sems[1] end,
         pinned_semesters = '{}', year_confirmed_for = public._year_question_key()
   where id = uid;
  if not found then raise exception 'profile_missing'; end if;
  delete from public.kl_waitlist where user_id = uid;
  insert into public.study_stats (user_id) values (uid) on conflict (user_id) do nothing;
  insert into public.user_reminder_state (user_id, last_active_at) values (uid, now()) on conflict (user_id) do nothing;
  return public.get_me();
end
$function$;

commit;
select md5(replace(prosrc, chr(13), '')) = 'f2da6bb31e7b6db6c268275dd29be1ad' as back_to_50
  from pg_proc where proname = 'complete_onboarding' and pronamespace = 'public'::regnamespace;
