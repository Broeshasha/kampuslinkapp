-- CHECK_USERNAMES.sql: READ ONLY, one query, changes nothing. Shows only counts, no username.
-- Question: can two students have the same username if we ignore capitals? (the repo SQL has no unique rule on it)
-- Good answer: same_name_groups = 0 and unique_rule = something like "CREATE UNIQUE INDEX ... lower(username) ...".
--   unique_rule = "(none)"     -> two students who choose the same name in the same second could both get it. Small, tell Claude.
--   same_name_groups above 0   -> tell Claude the numbers. Change nothing.
select (select count(*) from (select lower(username) from public.profiles where nullif(username, '') is not null
                               group by 1 having count(*) > 1) g)                                       as same_name_groups,
       (select count(*) from public.profiles where username <> lower(username))                         as with_capitals,
       (select count(*) from public.profiles where nullif(username, '') is not null)                    as usernames,
       (select coalesce(string_agg(pg_get_indexdef(i.indexrelid), ' ; '), '(none)') from pg_index i
         where i.indrelid = 'public.profiles'::regclass and i.indisunique and pg_get_indexdef(i.indexrelid) ilike '%username%') as unique_rule;
