-- =====================================================================
-- 89_ONBOARDING_USERNAMES.sql  (1.5.0: new onboarding = stream + username, PLAN_1.5.0 order 2)
--   * set_bac_profile: wilaya OPTIONAL (null = keep what is there; new students: none). A given wilaya is still
--     checked (1-58). Old apps keep sending it: nothing changes for them. Usernames with a bad or reserved word
--     are refused (username_not_allowed).
--   * kl_bad_words: server-only list (latin letters only: usernames are a-z 0-9 _ .), "contains" for clear words,
--     "token" for short ones that are also parts of normal words (no false refusals like "nike" for "nik").
--   * check_username(p_name): {ok, reason} while the student types (format / taken / not_allowed).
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
  if h is distinct from '4656d45157f786f6420b881ba3950b8b' and h is distinct from '4086eef3aba404ebedcd8279136de940' then
    raise exception '89 STOPPED: the live set_bac_profile is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

-- Word lists for 89 (server only). Usernames: a-z 0-9 _ . only, so every word is in latin letters.
create table if not exists public.kl_bad_words (
  word  text primary key check (word ~ '^[a-z0-9@]{2,20}$'),
  match text not null default 'contains' check (match in ('contains', 'token')),
  why   text not null default 'rude' check (why in ('rude', 'hate', 'sexual', 'religion', 'reserved', 'drugs'))
);
alter table public.kl_bad_words enable row level security;
revoke all on public.kl_bad_words from anon, authenticated;

-- "contains": refused anywhere in the name. "token": refused only as a whole part between _ and . (trailing digits
-- ignored), because it is also a piece of normal words. Add rows any time: insert into kl_bad_words ...
insert into public.kl_bad_words (word, match, why) values
  -- English
  ('fuck', 'contains', 'rude'), ('fuk', 'contains', 'rude'), ('shit', 'contains', 'rude'), ('bitch', 'contains', 'rude'),
  ('cunt', 'contains', 'rude'), ('asshole', 'contains', 'rude'), ('dick', 'token', 'sexual'), ('cock', 'token', 'sexual'),
  ('pussy', 'contains', 'sexual'), ('porn', 'contains', 'sexual'), ('sex', 'token', 'sexual'), ('sexy', 'contains', 'sexual'),
  ('slut', 'contains', 'sexual'), ('whore', 'contains', 'sexual'), ('rape', 'token', 'sexual'), ('rapist', 'token', 'sexual'),
  ('nigg', 'contains', 'hate'), ('nazi', 'contains', 'hate'), ('hitler', 'contains', 'hate'), ('kkk', 'contains', 'hate'),
  ('fag', 'token', 'hate'), ('faggot', 'contains', 'hate'), ('retard', 'contains', 'hate'), ('isis', 'token', 'hate'),
  ('daesh', 'contains', 'hate'), ('weed', 'token', 'drugs'), ('cocaine', 'contains', 'drugs'), ('drug', 'token', 'drugs'),
  -- French
  ('pute', 'contains', 'rude'), ('putain', 'contains', 'rude'), ('salope', 'contains', 'sexual'), ('connard', 'contains', 'rude'),
  ('connasse', 'contains', 'rude'), ('encule', 'contains', 'rude'), ('merde', 'contains', 'rude'), ('bite', 'token', 'sexual'),
  ('couille', 'contains', 'rude'), ('nique', 'contains', 'rude'), ('niquer', 'contains', 'rude'), ('ntm', 'token', 'rude'),
  ('fdp', 'token', 'rude'), ('batard', 'contains', 'rude'), ('pd', 'token', 'hate'), ('bouffon', 'contains', 'rude'),
  ('chienne', 'contains', 'rude'), ('branleur', 'contains', 'rude'), ('suce', 'token', 'sexual'), ('bordel', 'contains', 'rude'),
  -- Darija in latin letters (arabizi: 3, 7, 9 are letters)
  ('zebi', 'contains', 'sexual'), ('zabi', 'contains', 'sexual'), ('zeb', 'token', 'sexual'), ('zab', 'token', 'sexual'),
  ('nik', 'token', 'rude'), ('nikmok', 'contains', 'rude'), ('nikomok', 'contains', 'rude'), ('nikmouk', 'contains', 'rude'),
  ('qahba', 'contains', 'rude'), ('9ahba', 'contains', 'rude'), ('kahba', 'contains', 'rude'), ('9a7ba', 'contains', 'rude'),
  ('qa7ba', 'contains', 'rude'), ('t9ahbin', 'contains', 'rude'), ('tqahbin', 'contains', 'rude'), ('tabon', 'contains', 'sexual'),
  ('taboun', 'contains', 'sexual'), ('tabboun', 'contains', 'sexual'), ('zamel', 'contains', 'hate'), ('zemel', 'contains', 'hate'),
  ('zemla', 'contains', 'hate'), ('mnayek', 'contains', 'rude'), ('nayek', 'contains', 'rude'), ('3asba', 'contains', 'rude'),
  ('kelb', 'token', 'rude'), ('hmar', 'token', 'rude'), ('7mar', 'token', 'rude'), ('khra', 'token', 'rude'), ('5ra', 'token', 'rude'),
  -- religion (no religious names used as a joke) and names of the app staff roles (reserved)
  ('allah', 'contains', 'religion'), ('rasoul', 'contains', 'religion'), ('rassoul', 'contains', 'religion'),
  ('nabi', 'token', 'religion'), ('quran', 'contains', 'religion'), ('coran', 'contains', 'religion'),
  ('admin', 'contains', 'reserved'), ('moderat', 'contains', 'reserved'), ('support', 'contains', 'reserved'),
  ('fhemt', 'contains', 'reserved'), ('kampus', 'contains', 'reserved'), ('official', 'contains', 'reserved'),
  ('officiel', 'contains', 'reserved'), ('ministere', 'contains', 'reserved'), ('onec', 'token', 'reserved'),
  ('bot', 'token', 'reserved'), ('robot', 'token', 'reserved')
on conflict (word) do nothing;

-- Neutral words for suggest_usernames(): science and nature things, never a person's name.
create table if not exists public.kl_username_words (
  w    text primary key check (w ~ '^[a-z]{3,9}$'),
  kind text not null check (kind in ('adj', 'noun'))
);
alter table public.kl_username_words enable row level security;
revoke all on public.kl_username_words from anon, authenticated;
insert into public.kl_username_words (w, kind) values
  ('swift', 'adj'), ('bright', 'adj'), ('calm', 'adj'), ('bold', 'adj'), ('brave', 'adj'), ('clever', 'adj'),
  ('cosmic', 'adj'), ('golden', 'adj'), ('lunar', 'adj'), ('solar', 'adj'), ('rapid', 'adj'), ('sharp', 'adj'),
  ('silent', 'adj'), ('steady', 'adj'), ('quick', 'adj'), ('keen', 'adj'), ('blue', 'adj'), ('green', 'adj'),
  ('polar', 'adj'), ('stellar', 'adj'), ('wild', 'adj'), ('smart', 'adj'), ('fresh', 'adj'), ('prime', 'adj'),
  ('atom', 'noun'), ('orbit', 'noun'), ('comet', 'noun'), ('prism', 'noun'), ('vector', 'noun'), ('delta', 'noun'),
  ('sigma', 'noun'), ('quark', 'noun'), ('photon', 'noun'), ('nebula', 'noun'), ('cosmos', 'noun'), ('pixel', 'noun'),
  ('cipher', 'noun'), ('fractal', 'noun'), ('helix', 'noun'), ('laser', 'noun'), ('magnet', 'noun'), ('neuron', 'noun'),
  ('pulsar', 'noun'), ('radar', 'noun'), ('spark', 'noun'), ('cedar', 'noun'), ('falcon', 'noun'), ('dune', 'noun'),
  ('oasis', 'noun'), ('atlas', 'noun'), ('summit', 'noun'), ('river', 'noun'), ('meteor', 'noun'), ('crystal', 'noun'),
  ('vertex', 'noun'), ('matrix', 'noun'), ('proton', 'noun'), ('enzyme', 'noun'), ('genome', 'noun'), ('fossil', 'noun'),
  ('glacier', 'noun'), ('canyon', 'noun'), ('compass', 'noun'), ('rocket', 'noun'), ('domino', 'noun'), ('origami', 'noun')
on conflict (w) do nothing;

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
  if v !~ '^[a-z0-9_.]{3,20}$' then return jsonb_build_object('ok', false, 'reason', 'format'); end if;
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
  out text[] := '{}'; v text; tries int := 0;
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

create or replace function public.set_bac_profile(p_stream text, p_year text, p_wilaya smallint, p_language text default 'ar',
                                                   p_username text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  v_spec int;
  v_name text;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select speciality_id into v_spec from public.kl_bac_streams where code = p_stream;
  if v_spec is null then raise exception 'invalid_stream'; end if;
  if not exists (select 1 from public.kl_study_levels where year_system = 'bac' and year = p_year) then raise exception 'invalid_year'; end if;
  if not public._is_offered(v_spec, p_year) then raise exception 'not_offered'; end if;
  -- 89: wilaya optional (1.5.0 asks it only at the first wilaya battle); a given wilaya is still checked
  if p_wilaya is not null and p_wilaya not between 1 and 58 then raise exception 'invalid_wilaya'; end if;
  if p_language is null or p_language not in ('ar','fr','en') then raise exception 'invalid_language'; end if;
  insert into public.profiles (id) values (uid) on conflict (id) do nothing;
  -- founder decision: bac students choose their username (same rule as university); empty = generated
  v_name := lower(trim(coalesce(p_username, '')));
  if v_name <> '' then
    if v_name !~ '^[a-z0-9_.]{3,20}$' then raise exception 'invalid_username'; end if;
    if public._username_blocked(v_name) then raise exception 'username_not_allowed'; end if;   -- 89
    if exists (select 1 from public.profiles x where lower(x.username) = v_name and x.id <> uid) then
      raise exception 'username_taken'; end if;
  else
    select username into v_name from public.profiles where id = uid;
  end if;
  if v_name is null or v_name !~ '^[a-z0-9_.]{3,20}$' then
    loop
      v_name := 'bac_' || lpad((floor(random() * 1000000))::int::text, 6, '0');
      exit when not exists (select 1 from public.profiles where lower(username) = v_name);
    end loop;
  end if;
  update public.profiles
     set track = 'bac', bac_stream = p_stream, bac_year = p_year, wilaya_code = coalesce(p_wilaya, wilaya_code),   -- 89
         username = v_name, university_id = null, speciality_id = v_spec, academic_year = p_year,
         current_semester = null, pinned_semesters = '{}', preferred_language = p_language,
         onboarding_complete = true, onboarding_version = 1, year_confirmed_for = public._year_question_key()
   where id = uid;
  delete from public.kl_waitlist where user_id = uid;
  insert into public.study_stats (user_id) values (uid) on conflict (user_id) do nothing;
  insert into public.user_reminder_state (user_id, last_active_at) values (uid, now()) on conflict (user_id) do nothing;
  return public.get_me();
end $$;
commit;

select '89 onboarding usernames ready' as result,
       (select count(*) from public.kl_bad_words) as bad_words,
       (select count(*) from public.kl_username_words) as name_words,
       has_function_privilege('authenticated', 'public.suggest_usernames()', 'execute') as students_can_get_names;
