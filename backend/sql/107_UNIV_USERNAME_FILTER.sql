-- 107_UNIV_USERNAME_FILTER.sql  (founder's open item: university usernames skipped the bad-word filter)
--
-- The university sign-up form (complete_onboarding) now refuses the same bad usernames as the bac form (file 89):
-- same word lists, same answer 'username_not_allowed'. One line added; everything else in the function is as before.
-- Students already signed up keep their username (nothing is renamed or deleted).
--
-- Guarded: STOPS, changing nothing, if complete_onboarding is not the version file 50 put live, or if file 89 (the
-- word filter) is missing. Safe to run twice. No DROP, no delete. Test: 108_TEST_UNIV_USERNAME_FILTER.sql.
-- Expected result (last select): ready = true.
begin;

do $g$
declare h text;
begin
  if to_regprocedure('public._username_blocked(text)') is null then
    raise exception '107 STOPPED: file 89 (usernames) is missing. Nothing changed.';
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = 'complete_onboarding' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from 'f2da6bb31e7b6db6c268275dd29be1ad' and h is distinct from 'e6342b33117db79eb3a83666885287c9' then
    raise exception '107 STOPPED: complete_onboarding is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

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
  if public._username_blocked(uname) then raise exception 'username_not_allowed'; end if;   -- 107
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

select position('_username_blocked' in (select prosrc from pg_proc where proname = 'complete_onboarding'
                                         and pronamespace = 'public'::regnamespace)) > 0 as ready;
