"""Builds backend/sql/99_BAC_M_SHARED_SUBJECTS.sql and its rollback.

Founder 2 Dec (job 1): M students also get History-Geography (3005), Philosophy (3006) and English (3007).
Same bac paper for SE and M (philosophy SE+M, HG SE+M+TM, English: one paper for the scientific streams,
checked on the 2022/2023/2024 papers). One module, several streams: link rows in kl_module_links (the live
my_module_ids() already reads them), no copied content.

Daily 5: these subjects join the M mix through a NEW app_config key daily5_mix_subjects (coefficients not
verified officially -> NOT in bac_subjects, which drives the readiness bars). daily5_sources() (text from 73,
md5-guarded) adds them with "mix_only": true; the picker keeps them out of the first match.
  python tools/sqlgen/make_99.py
"""
import hashlib
import re
from pathlib import Path

root = Path(__file__).resolve().parents[2]
s73 = (root / 'backend/sql/73_DAILY5_SOURCES.sql').read_text(encoding='utf-8')
m = re.search(r'(create or replace function public\.daily5_sources\(\).*?as )\$\$(.*?)\$\$;', s73, flags=re.S)
head, body = m.group(1), m.group(2)
old_md5 = hashlib.md5(body.encode('utf-8')).hexdigest()


def patch(b, anchor, new):
    assert b.count(anchor) == 1, anchor
    return b.replace(anchor, new)


nb = patch(body, """  subj as (
    select st.stream,
           x->>'key' as subject,
           coalesce((x->>'coef')::numeric, 1) as coef,
           (m.value)::int as module_id
    from streams st,
         jsonb_array_elements(st.subjects) x,
         jsonb_array_elements_text(coalesce(x->'modules', '[]'::jsonb)) m
  )""", """  mix as (   -- 99: subjects only for the Daily 5 mix (shared subjects, coefficients not verified officially)
    select s.key as stream, s.value as subjects
    from public.app_config c,
         jsonb_each(coalesce(c.value, '{}'::jsonb)) s
    where c.key = 'daily5_mix_subjects'
  ),
  subj as (
    select st.stream,
           x->>'key' as subject,
           coalesce((x->>'coef')::numeric, 1) as coef,
           (m.value)::int as module_id,
           false as mix_only
    from streams st,
         jsonb_array_elements(st.subjects) x,
         jsonb_array_elements_text(coalesce(x->'modules', '[]'::jsonb)) m
    union all
    select mx.stream,
           x->>'key',
           coalesce((x->>'coef')::numeric, 1),
           (m.value)::int,
           true
    from mix mx,
         jsonb_array_elements(mx.subjects) x,
         jsonb_array_elements_text(coalesce(x->'modules', '[]'::jsonb)) m
  )""")
nb = patch(nb, """             'coef', s.coef,
             'cdn_path', v.cdn_path""", """             'coef', s.coef,
             'mix_only', s.mix_only,
             'cdn_path', v.cdn_path""")
new_md5 = hashlib.md5(nb.encode('utf-8')).hexdigest()

run = f"""-- 99_BAC_M_SHARED_SUBJECTS.sql  (launch job 1: Bac M also gets History-Geography, Philosophy, English)
--
-- 1) M students see the SE modules History-Geography (3005), Philosophy (3006) and English (3007): same bac paper
--    (philosophy SE+M, HG SE+M+TM, English one paper for the scientific streams: 2022, 2023, 2024 papers).
--    One module, several streams: one link row per module (kl_module_links, already used by the live
--    my_module_ids()). Nothing is copied, no lesson is touched. SE students see no change.
-- 2) The Daily 5 of M students mixes these subjects in. Their M coefficients are NOT verified officially yet, so
--    they go to a new setting daily5_mix_subjects (Daily 5 mix only) and NOT to bac_subjects (readiness bars).
--    daily5_sources() (file 73) reads it. Guarded: STOPS if daily5_sources is not the expected version.
--
-- STOPS (changes nothing) if: stream M missing, a module missing or not published on the CDN, kl_module_links
-- missing its columns. Safe to run twice. No DROP, no delete.
-- Test: 100_TEST_BAC_M_SHARED_SUBJECTS.sql (changes nothing).
-- Expected result (last select): m_links = 3, m_daily5_modules = 7, se_daily5_modules unchanged.

begin;

do $chk$
declare v_m int; v_bad text; h text;
begin
  select speciality_id into v_m from public.kl_bac_streams where code = 'M';
  if v_m is null then raise exception '99 STOPPED: stream M missing'; end if;
  if (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'kl_module_links'
        and column_name in ('module_id', 'speciality_id')) <> 2 then
    raise exception '99 STOPPED: kl_module_links (module_id, speciality_id) not found. Send this line to Claude.';
  end if;
  select string_agg(x::text, ', ') into v_bad from unnest(array[3005, 3006, 3007]) x
   where not exists (select 1 from public.study_modules m where m.id = x)
      or not exists (select 1 from public.module_content_versions v
                      where v.module_id = x and v.cdn_path is not null and v.cdn_version = v.version);
  if v_bad is not null then raise exception '99 STOPPED: module(s) % missing or not published', v_bad; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p   -- line ends: the SQL editor may store CRLF
   where p.proname = 'daily5_sources' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '{old_md5}' and h is distinct from '{new_md5}' then
    raise exception '99 STOPPED: daily5_sources is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $chk$;

-- 1) link rows (M = the speciality of stream M)
insert into public.kl_module_links (module_id, speciality_id)
select x, b.speciality_id
  from unnest(array[3005, 3006, 3007]) x, public.kl_bac_streams b
 where b.code = 'M'
   and not exists (select 1 from public.kl_module_links l where l.module_id = x and l.speciality_id = b.speciality_id);

-- 2) Daily 5 mix for M (coefficient 2 each: old system as commonly published, NOT verified -> mix only)
insert into public.app_config (key, value) values
  ('daily5_mix_subjects', '{{"m":[{{"key":"hg","modules":[3005],"coef":2}},
                                {{"key":"philo","modules":[3006],"coef":2}},
                                {{"key":"eng","modules":[3007],"coef":2}}]}}'::jsonb)
on conflict (key) do nothing;

{head}$${nb}$$;

commit;

-- Check (read only)
select
  (select count(*) from public.kl_module_links l join public.kl_bac_streams b on b.speciality_id = l.speciality_id
    where b.code = 'M' and l.module_id in (3005, 3006, 3007)) as m_links,
  (select jsonb_array_length(public.daily5_sources() -> 'streams' -> 'm')) as m_daily5_modules,
  (select jsonb_array_length(public.daily5_sources() -> 'streams' -> 'se')) as se_daily5_modules;
"""

rollback = f"""-- 99_ROLLBACK_BAC_M_SHARED_SUBJECTS.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- daily5_sources back to the file-73 text; the M Daily 5 mix emptied. The 3 link rows are NOT content; removing
-- them needs the founder's OK and is not done here (no delete): M students keep seeing the 3 modules.
begin;
update public.app_config set value = '{{}}'::jsonb where key = 'daily5_mix_subjects';
{head}$${body}$$;
commit;
select 'daily5_sources back to 73' as result;
"""
(root / 'backend/sql/99_BAC_M_SHARED_SUBJECTS.sql').write_text(run, encoding='utf-8', newline='\n')
(root / 'backend/sql/99_ROLLBACK_BAC_M_SHARED_SUBJECTS.sql').write_text(rollback, encoding='utf-8', newline='\n')
print('old', old_md5, 'new', new_md5)
