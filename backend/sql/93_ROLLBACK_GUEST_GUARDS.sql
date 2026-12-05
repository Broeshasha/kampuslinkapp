-- 93_ROLLBACK_GUEST_GUARDS.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- Turns the guest guards off (no DROP, no data touched): the trigger functions let everything through.
-- Only do this while anonymous sign-ins are OFF.
begin;
create or replace function public._guest_block() returns trigger
language plpgsql security definer set search_path = public as $$ begin return new; end $$;
create or replace function public._guest_username_check() returns trigger
language plpgsql security definer set search_path = public as $$ begin return new; end $$;
commit;
select 'guest guards off' as result;
