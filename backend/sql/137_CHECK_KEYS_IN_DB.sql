-- 137_CHECK_KEYS_IN_DB.sql  (Supabase key migration, founder 9 Dec 2026) - READ ONLY. Changes nothing.
-- Question: does anything INSIDE the database call a URL with a Supabase key (cron jobs, pg_net, vault secrets,
-- function bodies, triggers)? If yes, it must switch to the new keys before the legacy keys are turned off.
-- It NEVER shows a key: only names, counts and the KIND of key found (legacy_jwt / sb_publishable / sb_secret).
-- Missing extensions (pg_cron, pg_net, vault) are reported as 'not installed', never an error.
-- Expected result: one table, one row per check. 'found = 0' everywhere = nothing in the database uses a key.
begin;
create temp table _keycheck (check_name text, found int, detail text) on commit drop;

do $$
declare n int; d text;
begin
  -- 1. pg_cron jobs whose command calls a URL or holds a key
  if to_regclass('cron.job') is not null then
    execute $q$select count(*), string_agg(distinct jobname || ' (' ||
        case when command ~ 'eyJ[A-Za-z0-9_-]{10,}' then 'legacy_jwt'
             when command ~ 'sb_secret_' then 'sb_secret'
             when command ~ 'sb_publishable_' then 'sb_publishable'
             else 'url/no key text' end || ')', ', ')
      from cron.job
      where command ~* '(net\.http_|http_post|http_get|apikey|authorization|eyJ[A-Za-z0-9_-]{10,}|sb_secret_|sb_publishable_|vault\.)'$q$
      into n, d;
    insert into _keycheck values ('1 cron jobs calling a URL / with a key', n, coalesce(d, '-'));
  else
    insert into _keycheck values ('1 cron jobs calling a URL / with a key', 0, 'pg_cron not installed');
  end if;

  -- 2. pg_net: requests in the last days (who still calls out)
  if to_regclass('net._http_response') is not null then
    execute $q$select count(*), 'last: ' || coalesce(max(created)::text, '-') from net._http_response$q$ into n, d;
    insert into _keycheck values ('2 pg_net responses kept (recent calls out)', n, d);
  else
    insert into _keycheck values ('2 pg_net responses kept (recent calls out)', 0, 'pg_net not installed');
  end if;

  -- 3. vault secrets: names only (never decrypted)
  if to_regclass('vault.secrets') is not null then
    execute $q$select count(*), coalesce(string_agg(name, ', ' order by name), '-') from vault.secrets$q$ into n, d;
    insert into _keycheck values ('3 vault secrets (names only)', n, d);
  else
    insert into _keycheck values ('3 vault secrets (names only)', 0, 'vault not installed');
  end if;

  -- 4. our functions whose body calls a URL or holds a key
  select count(*), coalesce(string_agg(p.proname || ' (' ||
        case when p.prosrc ~ 'eyJ[A-Za-z0-9_-]{10,}' then 'legacy_jwt'
             when p.prosrc ~ 'sb_secret_' then 'sb_secret'
             when p.prosrc ~ 'sb_publishable_' then 'sb_publishable'
             when p.prosrc ~* 'vault\.' then 'reads vault'
             else 'url, no key text' end || ')', ', ' order by p.proname), '-')
    into n, d
    from pg_proc p join pg_namespace s on s.oid = p.pronamespace
   where s.nspname in ('public')
     and p.prosrc ~* '(net\.http_|http_post|http_get|eyJ[A-Za-z0-9_-]{10,}|sb_secret_|sb_publishable_|decrypted_secrets)';
  insert into _keycheck values ('4 public functions calling a URL / with a key', n, d);

  -- 5. database webhooks (supabase_functions.hooks) if that schema exists
  if to_regclass('supabase_functions.hooks') is not null then
    execute $q$select count(*), '-' from supabase_functions.hooks$q$ into n, d;
    insert into _keycheck values ('5 database webhooks (history rows)', n, d);
  else
    insert into _keycheck values ('5 database webhooks (history rows)', 0, 'not installed');
  end if;

  -- 6. triggers that call supabase_functions.http_request (webhooks)
  select count(*), coalesce(string_agg(t.tgname || ' on ' || c.relname, ', '), '-') into n, d
    from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_proc p on p.oid = t.tgfoid
   where not t.tgisinternal and p.proname = 'http_request';
  insert into _keycheck values ('6 webhook triggers', n, d);
end $$;

select check_name, found, detail from _keycheck order by check_name;
rollback;  -- read only: the temp table goes away, nothing is kept
