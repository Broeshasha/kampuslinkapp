-- 93_GUEST_GUARDS.sql  (1.5.0, launch job 2: guest mode - server side, BEFORE anonymous sign-ins are switched on)
--
-- Guests = Supabase anonymous users (no Google account). They get the same database role as everyone, so today
-- nothing on the server can tell them apart. This file adds that, without changing any existing function:
--
--   1) public._is_guest(): true when the caller signed in anonymously (the "is_anonymous" flag of the login).
--   2) Small triggers (same idea as file 53 "no bac chat") that refuse, for GUESTS ONLY, anything other students
--      could see and a moderator would need to review:
--        - module chat messages            (module_chat_messages)
--        - card comments                   (learn_card_comments)
--        - library files / links           (study_resources)
--        - reports that hide story posts   (kl_story_post_reports: cheap guest accounts could hide posts)
--      Guests keep everything else: lessons, quizzes, Daily 5, streak, reminders, pushes, content "this is wrong"
--      reports and safety reports (only admins see those).
--   3) A guest who picks a username through the university form gets the same bad-word filter as the bac form
--      (file 89). Google accounts are not touched by this trigger.
--
-- Nothing changes for today's students: they are never guests. Anonymous sign-ins stay OFF in Supabase until the
-- founder's phone test passes.
-- No DROP, no delete. Not the Kampus Store, not handle_new_user.
-- Safe to run twice. Test: 94_TEST_GUEST_GUARDS.sql (changes nothing).
-- Expected result (last select): 4 guest_block triggers, guest_username_trigger true.

begin;

do $chk$
begin
  if to_regprocedure('public._username_blocked(text)') is null then
    raise exception 'GUEST GUARDS STOPPED: file 89 (usernames) is not on this database';
  end if;
end $chk$;

-- 1) who is a guest
create or replace function public._is_guest() returns boolean
language sql stable
set search_path = public
as $$
  select coalesce((nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'is_anonymous')::boolean, false)
$$;
revoke all on function public._is_guest() from public, anon;
grant execute on function public._is_guest() to authenticated, service_role;

-- 2) guests cannot write what others see
create or replace function public._guest_block() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public._is_guest() then
    raise exception 'guest_not_allowed' using hint = 'Save your progress with Google first';
  end if;
  return new;
end $$;
revoke all on function public._guest_block() from public, anon, authenticated;

do $b$
declare v_tbl text;
begin
  foreach v_tbl in array array['module_chat_messages', 'learn_card_comments', 'study_resources', 'kl_story_post_reports'] loop
    if to_regclass('public.' || v_tbl) is null then
      raise notice 'guest block: % does not exist here, skipped', v_tbl;
      continue;
    end if;
    execute format('create or replace trigger trg_guest_block before insert on public.%I for each row execute function public._guest_block()', v_tbl);
    raise notice 'guest block on %', v_tbl;
  end loop;
end $b$;

-- 3) guest usernames: always through the bad-word filter (whatever function sets them)
create or replace function public._guest_username_check() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public._is_guest()
     and new.username is not null
     and new.username is distinct from old.username
     and public._username_blocked(new.username) then
    raise exception 'username_not_allowed';
  end if;
  return new;
end $$;
revoke all on function public._guest_username_check() from public, anon, authenticated;

create or replace trigger trg_guest_username before update of username on public.profiles
  for each row execute function public._guest_username_check();

commit;

-- Check (read only)
select
  (select count(*) from pg_trigger where tgname = 'trg_guest_block') as guest_block_triggers,
  exists (select 1 from pg_trigger where tgname = 'trg_guest_username') as guest_username_trigger;
