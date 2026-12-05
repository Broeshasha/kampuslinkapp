"""Builds backend/sql/89_ONBOARDING_USERNAMES.sql and its rollback (PLAN_1.5.0 order 2).
set_bac_profile = the text of 50_BAC1_CATALOG.sql (the only file that ever defined it); md5-guarded, CR-insensitive.

  python tools/sqlgen/make_89.py
"""
import hashlib
import re
from pathlib import Path

root = Path(__file__).resolve().parents[2]
s50 = (root / 'backend/sql/50_BAC1_CATALOG.sql').read_text(encoding='utf-8')
m = re.search(r'(create or replace function public\.set_bac_profile\(.*?\nas )\$\$(.*?)\$\$;', s50, flags=re.S)
head, body = m.group(1), m.group(2)
WORDS = (root / 'tools/sqlgen/username_words.sql').read_text(encoding='utf-8')


def md5_nocr(s):
    return hashlib.md5(s.replace('\r', '').encode('utf-8')).hexdigest()


def patch(b, anchor, new):
    assert b.count(anchor) == 1, anchor
    return b.replace(anchor, new)


nb = patch(body, "  if p_wilaya is null or p_wilaya not between 1 and 58 then raise exception 'invalid_wilaya'; end if;\n",
           "  -- 89: wilaya optional (1.5.0 asks it only at the first wilaya battle); a given wilaya is still checked\n"
           "  if p_wilaya is not null and p_wilaya not between 1 and 58 then raise exception 'invalid_wilaya'; end if;\n")
nb = patch(nb, "    if v_name !~ '^[a-z0-9_.]{3,20}$' then raise exception 'invalid_username'; end if;\n",
           "    if v_name !~ '^[a-z0-9_.]{3,20}$' then raise exception 'invalid_username'; end if;\n"
           "    if public._username_blocked(v_name) then raise exception 'username_not_allowed'; end if;   -- 89\n")
nb = patch(nb, "     set track = 'bac', bac_stream = p_stream, bac_year = p_year, wilaya_code = p_wilaya,\n",
           "     set track = 'bac', bac_stream = p_stream, bac_year = p_year, wilaya_code = coalesce(p_wilaya, wilaya_code),   -- 89\n")

up = f"""-- =====================================================================
-- 89_ONBOARDING_USERNAMES.sql  (1.5.0: new onboarding = stream + username, PLAN_1.5.0 order 2)
--   * set_bac_profile: wilaya OPTIONAL (null = keep what is there; new students: none). A given wilaya is still
--     checked (1-58). Old apps keep sending it: nothing changes for them. Usernames with a bad or reserved word
--     are refused (username_not_allowed).
--   * kl_bad_words: server-only list (latin letters only: usernames are a-z 0-9 _ .), "contains" for clear words,
--     "token" for short ones that are also parts of normal words (no false refusals like "nike" for "nik").
--   * check_username(p_name): {{ok, reason}} while the student types (format / taken / not_allowed).
--   * suggest_usernames(): 3 free names like "swift_comet42" from neutral word lists (never a person's name).
-- Guarded: stops, changing nothing, if set_bac_profile is not the text of file 50. Bac M is NOT in this file
-- (its coefficients still need your check). Safe to run twice. No DROP, no delete. Test: 90_TEST_ONBOARDING_USERNAMES.sql.
-- =====================================================================
begin;

do $g$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = 'set_bac_profile' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '{md5_nocr(body)}' and h is distinct from '{md5_nocr(nb)}' then
    raise exception '89 STOPPED: the live set_bac_profile is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

{WORDS}
create or replace function public._username_blocked(p_name text)
returns boolean language sql stable security definer set search_path = public as $$
  -- raw (arabizi keeps its digits: 3, 7, 9 are letters) and "leet" (0->o 1->i 3->e 4->a 5->s 7->t 8->b @->a)
  with n as (
    select regexp_replace(lower(coalesce(p_name, '')), '[_.]', '', 'g') as raw,
           translate(regexp_replace(lower(coalesce(p_name, '')), '[_.]', '', 'g'), '01345789@', 'oieastgba') as leet
  ), t as (
    select regexp_replace(x, '[0-9]+$', '') as tok from n, regexp_split_to_table(lower(coalesce(p_name, '')), '[_.]') x
  )
  select exists (select 1 from public.kl_bad_words w, n
                  where w.match = 'contains' and (position(w.word in n.raw) > 0 or position(w.word in n.leet) > 0))
      or exists (select 1 from public.kl_bad_words w, t
                  where w.match = 'token' and (t.tok = w.word or translate(t.tok, '01345789@', 'oieastgba') = w.word))
$$;
revoke all on function public._username_blocked(text) from public, anon, authenticated;

create or replace function public.check_username(p_name text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare uid uuid := auth.uid(); v text := lower(trim(coalesce(p_name, '')));
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if v !~ '^[a-z0-9_.]{{3,20}}$' then return jsonb_build_object('ok', false, 'reason', 'format'); end if;
  if public._username_blocked(v) then return jsonb_build_object('ok', false, 'reason', 'not_allowed'); end if;
  if exists (select 1 from public.profiles x where lower(x.username) = v and x.id <> uid) then
    return jsonb_build_object('ok', false, 'reason', 'taken');
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.check_username(text) from public, anon;
grant execute on function public.check_username(text) to authenticated;

create or replace function public.suggest_usernames()
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  adj text[] := array(select w from public.kl_username_words where kind = 'adj');
  noun text[] := array(select w from public.kl_username_words where kind = 'noun');
  out text[] := '{{}}'; v text; tries int := 0;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  while cardinality(out) < 3 and tries < 60 loop
    tries := tries + 1;
    v := adj[1 + floor(random() * cardinality(adj))::int] || '_' || noun[1 + floor(random() * cardinality(noun))::int]
         || lpad(floor(random() * 100)::int::text, 2, '0');
    if length(v) <= 20 and not (v = any(out)) and not public._username_blocked(v)
       and not exists (select 1 from public.profiles x where lower(x.username) = v) then
      out := out || v;
    end if;
  end loop;
  return to_jsonb(out);
end $$;
revoke all on function public.suggest_usernames() from public, anon;
grant execute on function public.suggest_usernames() to authenticated;

{head}$${nb}$$;
commit;

select '89 onboarding usernames ready' as result,
       (select count(*) from public.kl_bad_words) as bad_words,
       (select count(*) from public.kl_username_words) as name_words,
       has_function_privilege('authenticated', 'public.suggest_usernames()', 'execute') as students_can_get_names;
"""

down = f"""-- 89_ROLLBACK_ONBOARDING_USERNAMES.sql - ONLY if 89 causes a problem. Puts set_bac_profile back as file 50 left it
-- (wilaya required again, no word filter) and switches the 2 new RPCs off. The word lists stay (no DROP, no delete).
begin;
{head}$${body}$$;
do $r$
declare f text;
begin
  foreach f in array array['public.check_username(text)', 'public.suggest_usernames()'] loop
    if to_regprocedure(f) is not null then
      execute 'revoke all on function ' || f || ' from public, anon, authenticated';
    end if;
  end loop;
end $r$;
commit;

select md5(replace(prosrc, chr(13), '')) = '{md5_nocr(body)}' as set_bac_profile_back_to_file_50
  from pg_proc where proname = 'set_bac_profile' and pronamespace = 'public'::regnamespace;
"""

(root / 'backend/sql/89_ONBOARDING_USERNAMES.sql').write_text(up, encoding='utf-8', newline='\n')
(root / 'backend/sql/89_ROLLBACK_ONBOARDING_USERNAMES.sql').write_text(down, encoding='utf-8', newline='\n')
print('set_bac_profile', md5_nocr(body), md5_nocr(nb))
