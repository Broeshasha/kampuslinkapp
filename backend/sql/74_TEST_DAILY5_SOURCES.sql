-- 74_TEST_DAILY5_SOURCES.sql  (read only checks; changes nothing)
-- Run after 73. Every line must say PASS.

with r as (select public.daily5_sources() as j),
mods as (
  select s.key as stream, m
  from r, jsonb_each(r.j->'streams') s, jsonb_array_elements(s.value) m
),
checks as (
  select '1 returns a streams object' as name,
         jsonb_typeof((select j->'streams' from r)) = 'object' as ok
  union all
  select '2 every module has a manifest path in the v1/m/ format',
         not exists (select 1 from mods
                     where (m->>'cdn_path') !~ '^v1/m/[0-9]+/[0-9]+-[0-9a-f]{16}/manifest\.json$')
  union all
  select '3 every module has a subject and a positive coefficient',
         not exists (select 1 from mods
                     where coalesce(m->>'subject', '') = '' or coalesce((m->>'coef')::numeric, 0) <= 0)
  union all
  select '4 only current versions (cdn_version = version)',
         not exists (select 1 from mods x
                     join public.module_content_versions v on v.module_id = (x.m->>'module_id')::int
                     where v.cdn_version is distinct from v.version)
  union all
  select '5 anon can call it, and it changes nothing (stable)',
         has_function_privilege('anon', 'public.daily5_sources()', 'execute')
         and (select provolatile from pg_proc where proname = 'daily5_sources') = 's'
)
select name, case when ok then 'PASS' else 'FAIL' end as result
from checks
order by name;
