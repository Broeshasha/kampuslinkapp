"""Builds backend/sql/107_UNIV_USERNAME_FILTER.sql and its rollback.

complete_onboarding (the university form; text from 50, md5-guarded) gets the same bad-word filter as the bac form
(set_bac_profile, SQL 89): _username_blocked(name) -> 'username_not_allowed'. Nothing else changes.
  python tools/sqlgen/make_107.py
"""
import hashlib
from pathlib import Path

root = Path(__file__).resolve().parents[2]
s50 = (root / 'backend/sql/50_BAC1_CATALOG.sql').read_bytes().decode('utf-8')
i = s50.index('CREATE OR REPLACE FUNCTION public.complete_onboarding')
head, rest = s50[i:].split('AS $function$', 1)
body = rest.split('$function$;', 1)[0]
nl = '\r\n' if '\r\n' in body else '\n'


def md5_nocr(s):
    return hashlib.md5(s.replace('\r', '').encode('utf-8')).hexdigest()


anchor = "then raise exception 'username_taken'; end if;" + nl
assert body.count(anchor) == 1
nb = body.replace(anchor, anchor + "  if public._username_blocked(uname) then raise exception 'username_not_allowed'; end if;   -- 107"
                  + nl)


def fn(b):
    return head + 'AS $function$' + b + '$function$;\n'


up = f"""-- 107_UNIV_USERNAME_FILTER.sql  (founder's open item: university usernames skipped the bad-word filter)
--
-- The university sign-up form (complete_onboarding) now refuses the same bad usernames as the bac form (file 89):
-- same word lists, same answer 'username_not_allowed'. One line added; everything else in the function is as before.
-- Students already signed up keep their username (nothing is renamed or deleted).
--
-- Guarded: STOPS, changing nothing, if complete_onboarding is not the version file 50 put live, or if file 89 (the
-- word filter) is missing. Safe to run twice. No DROP, no delete. Test: 108_TEST_UNIV_USERNAME_FILTER.sql.
-- Expected result (last select): ready = true.
begin;

do $g$
declare h text;
begin
  if to_regprocedure('public._username_blocked(text)') is null then
    raise exception '107 STOPPED: file 89 (usernames) is missing. Nothing changed.';
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = 'complete_onboarding' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '{md5_nocr(body)}' and h is distinct from '{md5_nocr(nb)}' then
    raise exception '107 STOPPED: complete_onboarding is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

{fn(nb)}
commit;

select position('_username_blocked' in (select prosrc from pg_proc where proname = 'complete_onboarding'
                                         and pronamespace = 'public'::regnamespace)) > 0 as ready;
"""
down = f"""-- 107_ROLLBACK_UNIV_USERNAME_FILTER.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- complete_onboarding back to the file-50 text (no bad-word filter). No DROP, nothing deleted.
begin;
{fn(body)}
commit;
select md5(replace(prosrc, chr(13), '')) = '{md5_nocr(body)}' as back_to_50
  from pg_proc where proname = 'complete_onboarding' and pronamespace = 'public'::regnamespace;
"""
(root / 'backend/sql/107_UNIV_USERNAME_FILTER.sql').write_text(up, encoding='utf-8', newline='\n')
(root / 'backend/sql/107_ROLLBACK_UNIV_USERNAME_FILTER.sql').write_text(down, encoding='utf-8', newline='\n')
print('50', md5_nocr(body), '107', md5_nocr(nb))
