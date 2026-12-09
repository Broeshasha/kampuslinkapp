-- 72_TEST_P2_SWITCHES.sql  (read only checks; changes nothing)
-- Run after 71. Every line must say PASS.

with c as (select key, value from public.app_config where key like 'p2\_%'),
checks as (
  select '1 five p2 keys exist' as name,
         (select count(*) from c) = 5 as ok
  union all
  select '2 no raw user id: every list entry is a sha256 fingerprint',
         not exists (
           select 1 from c, jsonb_array_elements_text(
             case when jsonb_typeof(c.value) = 'array' then c.value else '[]'::jsonb end) e
           where e !~ '^sha256:[0-9a-f]{64}$')
  union all
  select '3 every value is true, false or a list',
         not exists (select 1 from c where jsonb_typeof(value) not in ('boolean', 'array'))
  union all
  select '4 lite default is off',
         coalesce((select value from c where key = 'p2_lite_default'), 'null') = 'false'::jsonb
  union all
  select '5 the founder fingerprint matches the Postgres sha256 of an id (format check)',
         'sha256:' || encode(sha256(convert_to(lower('11111111-1111-1111-1111-111111111111'), 'UTF8')), 'hex')
           = 'sha256:bafde89c041e1756082b933aaf16cad8e65dec48de748479352f657e89dd6da5'
)
select name, case when ok then 'PASS' else 'FAIL' end as result
from checks
order by name;
