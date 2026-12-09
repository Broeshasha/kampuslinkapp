-- 89_ROLLBACK_ONBOARDING_USERNAMES.sql - ONLY if 89 causes a problem. Puts set_bac_profile back as file 50 left it
-- (wilaya required again, no word filter) and switches the 2 new RPCs off. The word lists stay (no DROP, no delete).
begin;
create or replace function public.set_bac_profile(p_stream text, p_year text, p_wilaya smallint, p_language text default 'ar',
                                                   p_username text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  v_spec int;
  v_name text;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select speciality_id into v_spec from public.kl_bac_streams where code = p_stream;
  if v_spec is null then raise exception 'invalid_stream'; end if;
  if not exists (select 1 from public.kl_study_levels where year_system = 'bac' and year = p_year) then raise exception 'invalid_year'; end if;
  if not public._is_offered(v_spec, p_year) then raise exception 'not_offered'; end if;
  if p_wilaya is null or p_wilaya not between 1 and 58 then raise exception 'invalid_wilaya'; end if;
  if p_language is null or p_language not in ('ar','fr','en') then raise exception 'invalid_language'; end if;
  insert into public.profiles (id) values (uid) on conflict (id) do nothing;
  -- founder decision: bac students choose their username (same rule as university); empty = generated
  v_name := lower(trim(coalesce(p_username, '')));
  if v_name <> '' then
    if v_name !~ '^[a-z0-9_.]{3,20}$' then raise exception 'invalid_username'; end if;
    if exists (select 1 from public.profiles x where lower(x.username) = v_name and x.id <> uid) then
      raise exception 'username_taken'; end if;
  else
    select username into v_name from public.profiles where id = uid;
  end if;
  if v_name is null or v_name !~ '^[a-z0-9_.]{3,20}$' then
    loop
      v_name := 'bac_' || lpad((floor(random() * 1000000))::int::text, 6, '0');
      exit when not exists (select 1 from public.profiles where lower(username) = v_name);
    end loop;
  end if;
  update public.profiles
     set track = 'bac', bac_stream = p_stream, bac_year = p_year, wilaya_code = p_wilaya,
         username = v_name, university_id = null, speciality_id = v_spec, academic_year = p_year,
         current_semester = null, pinned_semesters = '{}', preferred_language = p_language,
         onboarding_complete = true, onboarding_version = 1, year_confirmed_for = public._year_question_key()
   where id = uid;
  delete from public.kl_waitlist where user_id = uid;
  insert into public.study_stats (user_id) values (uid) on conflict (user_id) do nothing;
  insert into public.user_reminder_state (user_id, last_active_at) values (uid, now()) on conflict (user_id) do nothing;
  return public.get_me();
end $$;
do $r$
declare f text;
begin
  foreach f in array array['public.check_username(text)', 'public.suggest_usernames()'] loop
    if to_regprocedure(f) is not null then
      execute 'revoke all on function ' || f || ' from public, anon, authenticated';
    end if;
  end loop;
end $r$;
commit;

select md5(replace(prosrc, chr(13), '')) = '4656d45157f786f6420b881ba3950b8b' as set_bac_profile_back_to_file_50
  from pg_proc where proname = 'set_bac_profile' and pronamespace = 'public'::regnamespace;
