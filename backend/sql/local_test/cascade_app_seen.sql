-- LOCAL ONLY (never Supabase): proof that delete_my_account removes the student's kl_app_seen rows (advisor point 4a).
-- delete_my_account below = the text of 03_V1_FUNCTIONS.sql byte for byte (md5 of its body a71198d1a3bbb114f96c5cbd639405bf); the stub tables are
-- only what it touches, empty, in the throw-away test database. Run after 184 (+190). Ends with an error on purpose.
create schema if not exists auth;
create table if not exists auth.users (id uuid primary key);
create table if not exists public.study_resource_upvotes (user_id uuid);
create table if not exists public.study_bookmarks (user_id uuid);
create table if not exists public.study_stats (user_id uuid);
alter table public.study_resources add column if not exists uploader_id uuid;
create table if not exists public.blocked_users (blocker_id uuid, blocked_id uuid);
create table if not exists public.kampus_store_orders (student_id uuid, called_by uuid);
create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = public as $$
declare target_user uuid := auth.uid();
begin
  if target_user is null then raise exception 'Not authenticated'; end if;

  delete from public.study_resource_upvotes where user_id = target_user;
  delete from public.study_bookmarks         where user_id = target_user;
  delete from public.study_stats             where user_id = target_user;
  update public.study_resources set uploader_id = null where uploader_id = target_user;

  delete from public.blocked_users where blocker_id = target_user or blocked_id = target_user;
  delete from public.reports       where reporter_id = target_user;

  -- Kampus Store: keep the orders for accounting, detach them from the person
  update public.kampus_store_orders set student_id = null where student_id = target_user;
  update public.kampus_store_orders set called_by  = null where called_by  = target_user;

  delete from public.profiles where id = target_user;     -- cascades to the rest
  delete from auth.users      where id = target_user;
end $$;

do $t$
declare v_uid uuid; n int; m text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into m from pg_proc p where p.oid = 'public.delete_my_account()'::regprocedure;
  if m <> 'a71198d1a3bbb114f96c5cbd639405bf' then raise exception 'CASCADE PROOF FAILED (not the 03 text: %)', m; end if;
  select p.id into v_uid from public.profiles p where not coalesce(p.is_admin, false)
     and exists (select 1 from public.study_daily d where d.user_id = p.id) order by p.id limit 1;
  insert into auth.users (id) values (v_uid) on conflict do nothing;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid)::text, true);
  perform public.app_seen(21, '{"plan_start": 1, "reels": 3}');
  insert into public.kl_app_seen (user_id, day, build, flags) values (v_uid, public.algiers_today() - 5, 21, '{}')
    on conflict do nothing;
  select count(*) into n from public.kl_app_seen where user_id = v_uid;
  if n < 2 then raise exception 'CASCADE PROOF FAILED (setup: % rows)', n; end if;
  perform public.delete_my_account();
  if exists (select 1 from public.profiles where id = v_uid) then raise exception 'CASCADE PROOF FAILED: the profile row is still there'; end if;
  select count(*) into n from public.kl_app_seen where user_id = v_uid;
  if n <> 0 then raise exception 'CASCADE PROOF FAILED: % kl_app_seen rows left', n; end if;
  raise exception 'CASCADE PROOF PASSED: profile deleted, kl_app_seen rows 2 -> 0 (rolled back on purpose)';
end $t$;
