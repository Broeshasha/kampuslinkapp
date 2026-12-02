-- LOCAL TEST ONLY (throw-away Postgres): what set_bac_profile (file 50) needs, for 89/90. Never on Supabase.
alter table public.profiles add column if not exists username text, add column if not exists track text,
  add column if not exists bac_stream text, add column if not exists bac_year text, add column if not exists wilaya_code smallint,
  add column if not exists university_id int, add column if not exists speciality_id int, add column if not exists academic_year text,
  add column if not exists current_semester smallint, add column if not exists pinned_semesters smallint[] default '{}',
  add column if not exists preferred_language text, add column if not exists onboarding_complete boolean default false,
  add column if not exists onboarding_version int, add column if not exists year_confirmed_for text;
update public.profiles set username = 'taken_name' where id = '00000000-0000-0000-0000-000000000002';
create table public.kl_bac_streams (code text primary key, speciality_id int not null);
insert into public.kl_bac_streams values ('SE', 74); -- live codes are upper case
create table public.kl_study_levels (year_system text, year text);
insert into public.kl_study_levels values ('bac', '3AS');
create table public.kl_waitlist (user_id uuid primary key);
create or replace function public._is_offered(p_spec int, p_year text) returns boolean language sql stable as $$ select true $$;
create or replace function public._year_question_key() returns text language sql stable as $$ select '2026' $$;
create or replace function public.get_me() returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', auth.uid()) $$;

-- file 50 text of set_bac_profile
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
revoke all on function public.set_bac_profile(text, text, smallint, text, text) from public, anon;
grant execute on function public.set_bac_profile(text, text, smallint, text, text) to authenticated, service_role;
