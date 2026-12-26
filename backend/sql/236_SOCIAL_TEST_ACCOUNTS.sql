-- 236_SOCIAL_TEST_ACCOUNTS.sql (26 Dec 2026): Buddy + PRIVATE notes open for the founder's test accounts ONLY.
-- BEFORE RUNNING: put the two test e-mails between the quotes. Do not save this file with real e-mails in it.
-- app_config goes to every phone, so it stores only a fingerprint of the account, never the e-mail or the id.
-- Public notes, desk, following stay OFF. Everyone else sees no change.
-- Close again:
--   update public.app_config set value = 'false'::jsonb where key in ('social_buddy','social_notes');
-- Expected result: buddy_accounts = 2 | notes_accounts = 2 | public_notes_off = true | ready = true
do $$
declare
  emails text[] := array['FIRST-TEST-EMAIL', 'SECOND-TEST-EMAIL'];
  fps jsonb;
begin
  select jsonb_agg(distinct 'sha256:' || encode(sha256(convert_to(lower(u.id::text), 'UTF8')), 'hex')) into fps
    from auth.users u where lower(u.email) in (select lower(trim(e)) from unnest(emails) e);
  if coalesce(jsonb_array_length(fps), 0) <> 2 then
    raise exception 'STOP: found % account(s), need 2. Check the two e-mails. Nothing was changed.', coalesce(jsonb_array_length(fps), 0);
  end if;
  if exists (select 1 from public.app_config where key in ('social_buddy','social_notes') and value = 'true'::jsonb) then
    raise exception 'STOP: already open for everyone. Nothing was changed.';
  end if;
  insert into public.app_config (key, value) values ('social_buddy', fps), ('social_notes', fps)
    on conflict (key) do update set value = excluded.value;
end $$;

select b as buddy_accounts, n as notes_accounts, p as public_notes_off, (b = 2 and n = 2 and p) as ready from (select
  (select jsonb_array_length(value) from public.app_config where key = 'social_buddy') as b,
  (select jsonb_array_length(value) from public.app_config where key = 'social_notes') as n,
  not exists (select 1 from public.app_config where key in ('social_notes_public','social_desk','social_follow') and value <> 'false'::jsonb) as p) x;
