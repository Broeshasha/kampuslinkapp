"""Builds backend/sql/111_BAC_TM_OPEN.sql (+ rollback). Founder 4 Dec decisions:

- Open TM (MTM = speciality 76) with physics 3012 + chemistry 3013 (same paper as M), HG 3005, Arabic 3008,
  French 3009 (linked by 109). English 3007 only after the TM paper check.
- NO coefficient screens for TM, also in today's app (1.4.0): get_my_catalog() now sends a bac student only
  their OWN stream's bac_subjects (the app read every stream's list, so TM would have shown M's physics bar).
  SE and M see exactly what they saw before (their bars only ever matched their own modules).
- TM Daily 5 with the subjects mixed equally: new app_config key daily5_only_subjects (coef 1 each), read by
  daily5_sources() like bac_subjects but never by the readiness bars.
  python tools/sqlgen/make_111.py
"""
import hashlib
import re
from pathlib import Path

root = Path(__file__).resolve().parents[2]
sql = root / 'backend/sql'


def fn(text, name):
    m = re.search(r'(create or replace function public\.' + name + r'\(\).*?as )(\$\$|\$function\$)(.*?)\2;',
                  text, flags=re.S | re.I)
    assert m, name
    return m.group(1), m.group(2), m.group(3)


def patch(b, anchor, new):
    assert b.count(anchor) == 1, anchor
    return b.replace(anchor, new)


def md5(s):
    return hashlib.md5(s.encode('utf-8')).hexdigest()


# daily5_sources: the version of file 99 (live since 2 Dec)
d_head, d_q, d_body = fn((sql / '99_BAC_M_SHARED_SUBJECTS.sql').read_text(encoding='utf-8'), 'daily5_sources')
d_new = patch(d_body, """    where c.key = 'bac_subjects'
  ),""", """    where c.key in ('bac_subjects', 'daily5_only_subjects')   -- 111: streams without verified coefficients
  ),""")

# get_my_catalog: the version of file 50
c_head, c_q, c_body = fn((sql / '50_BAC1_CATALOG.sql').read_text(encoding='utf-8'), 'get_my_catalog')
c_new = patch(c_body,
    """    'config', coalesce((select jsonb_object_agg(c.key, c.value) from public.app_config c), '{}'::jsonb),""",
    """    -- 111: a bac student gets only their own stream's bac_subjects (readiness bars, coefficients)
    'config', coalesce((select jsonb_object_agg(c.key, case
                          when c.key = 'bac_subjects' and p.track = 'bac'
                            then jsonb_build_object(lower(coalesce(p.bac_stream, '')),
                                                    coalesce(c.value -> lower(coalesce(p.bac_stream, '')), '[]'::jsonb))
                          else c.value end) from public.app_config c), '{}'::jsonb),""")

d_old_md5, d_new_md5 = md5(d_body), md5(d_new)
c_old_md5, c_new_md5 = md5(c_body), md5(c_new)

run = f"""-- 111_BAC_TM_OPEN.sql  (founder 4 Dec: open the TM stream "Techniques mathématiques", speciality 76)
--
-- What it does (nothing deleted, no DROP, no lesson touched, nothing copied):
--   1) TM students also get physics 3012 + chemistry 3013 (same paper as M) and History-Geography 3005.
--      Arabic 3008 + French 3009 are already linked to TM (file 109). English 3007 is NOT linked (paper check first).
--   2) kl_offers: TM, year 3AS, enabled -> TM can be picked in onboarding, ALSO in today's app (1.4.0).
--   3) No coefficient screens for TM: get_my_catalog() sends each bac student only their OWN stream's subject list
--      (bac_subjects). TM has none -> no readiness bars, no coefficients, in the new app and in 1.4.0.
--      SE and M see exactly what they see today.
--   4) TM Daily 5: new setting daily5_only_subjects, TM subjects mixed equally (coefficient 1 each). Read by
--      daily5_sources() only (the weekly Daily 5 job then writes the TM files). Arabic and French join by themselves
--      once their lessons are published.
--
-- STOPS (changes nothing) if: TM (MTM) is not speciality 76, file 109 has not run, one of 3005/3012/3013 is missing
-- or not published, or daily5_sources / get_my_catalog are not the expected versions.
-- Safe to run twice. Test: 112_TEST_BAC_TM_OPEN.sql (changes nothing).
-- Expected result (last select): tm_offered = true | tm_links = 5 | tm_daily5_subjects >= 2 | ready = true

begin;

do $chk$
declare v_tm int; v_bad text; h text;
begin
  select speciality_id into v_tm from public.kl_bac_streams where code = 'MTM';
  if v_tm is distinct from 76 then
    raise exception '111 STOPPED: stream TM (MTM) is speciality %, expected 76. Nothing changed. Send this line to Claude.', v_tm;
  end if;
  if (select count(*) from public.kl_module_links where module_id in (3008, 3009) and speciality_id = v_tm) <> 2 then
    raise exception '111 STOPPED: run 109_BAC_LANG_MODULES.sql first. Nothing changed.';
  end if;
  select string_agg(x::text, ', ') into v_bad from unnest(array[3005, 3012, 3013]) x
   where not exists (select 1 from public.study_modules m where m.id = x)
      or not exists (select 1 from public.module_content_versions v
                      where v.module_id = x and v.cdn_path is not null and v.cdn_version = v.version);
  if v_bad is not null then raise exception '111 STOPPED: module(s) % missing or not published', v_bad; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p   -- line ends: the SQL editor may store CRLF
   where p.proname = 'daily5_sources' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '{d_old_md5}' and h is distinct from '{d_new_md5}' then
    raise exception '111 STOPPED: daily5_sources is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = 'get_my_catalog' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '{c_old_md5}' and h is distinct from '{c_new_md5}' then
    raise exception '111 STOPPED: get_my_catalog is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $chk$;

-- 1) links
insert into public.kl_module_links (module_id, speciality_id)
select x, 76 from unnest(array[3005, 3012, 3013]) x
 where not exists (select 1 from public.kl_module_links l where l.module_id = x and l.speciality_id = 76);

-- 2) the offer
update public.kl_offers set enabled = true where speciality_id = 76 and year = '3AS' and not enabled;
insert into public.kl_offers (speciality_id, year, enabled)
select 76, '3AS', true
 where not exists (select 1 from public.kl_offers where speciality_id = 76 and year = '3AS');

-- 3) each bac student gets only their own stream's subject list
{c_head}{c_q}{c_new}{c_q};

-- 4) TM Daily 5: equal mix (no official coefficients yet)
insert into public.app_config (key, value) values
  ('daily5_only_subjects', '{{"mtm":[{{"key":"phys","modules":[3012,3013],"coef":1}},
                                 {{"key":"hg","modules":[3005],"coef":1}},
                                 {{"key":"arabic","modules":[3008],"coef":1}},
                                 {{"key":"french","modules":[3009],"coef":1}}]}}'::jsonb)
on conflict (key) do nothing;

{d_head}{d_q}{d_new}{d_q};

commit;

-- Check (read only)
select
  (select enabled from public.kl_offers where speciality_id = 76 and year = '3AS') as tm_offered,
  (select count(*) from public.kl_module_links where speciality_id = 76
     and module_id in (3005, 3008, 3009, 3012, 3013)) as tm_links,
  (select count(distinct x ->> 'subject') from jsonb_array_elements(public.daily5_sources() -> 'streams' -> 'mtm') x)
    as tm_daily5_subjects,
  coalesce((select enabled from public.kl_offers where speciality_id = 76 and year = '3AS'), false)
    and (select count(*) from public.kl_module_links where speciality_id = 76
           and module_id in (3005, 3008, 3009, 3012, 3013)) = 5
    and (select count(distinct x ->> 'subject') from jsonb_array_elements(public.daily5_sources() -> 'streams' -> 'mtm') x) >= 2
    as ready;
"""

rollback = f"""-- 111_ROLLBACK_BAC_TM_OPEN.sql - ONLY if the engineer asks. Never part of a hand-off.
-- Closes TM again (students who picked TM keep their profile), functions back to 99 / 50, TM Daily 5 emptied.
begin;
update public.kl_offers set enabled = false where speciality_id = 76 and year = '3AS';
update public.app_config set value = '{{}}'::jsonb where key = 'daily5_only_subjects';
{c_head}{c_q}{c_body}{c_q};
{d_head}{d_q}{d_body}{d_q};
commit;
"""

(sql / '111_BAC_TM_OPEN.sql').write_text(run, encoding='utf-8', newline='\n')
(sql / '111_ROLLBACK_BAC_TM_OPEN.sql').write_text(rollback, encoding='utf-8', newline='\n')
print('daily5_sources', d_old_md5, '->', d_new_md5)
print('get_my_catalog', c_old_md5, '->', c_new_md5)
