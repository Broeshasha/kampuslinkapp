# All SQL for the advisor, 25 Dec 2026

**Nothing here has run on production.** The founder runs nothing before your OK. Order of running: a, b, c, d, e, f, g, h. Only 214 to 224 need the
earlier file of the same letter; the letters do not depend on each other, except that c, d, e and f need Content V2 (139-146, already live).

Tested on a throw-away Postgres 18 that looks like production (not a copy): test before (must fail), run twice, test twice, rollback twice, run
again, test again. After c to f the V1 content and the V1 progress functions gave exactly the same answers as before. No DROP, and nothing is
deleted by a run file. Every test ends with a red error on purpose: that is its good result.

## Please decide or confirm
1. **c, my_module_ids():** is the extra condition safe and fast enough? It is checked only for ids 3016-3019.
2. **e, old builds:** builds 18 to 21 can read V2 only from Supabase. So the 5 % starts **with build 22**, and French, TM maths, technology and
   TM / GE philosophy reach students only then. OK?
3. **f, 14 days with two right numbers:** the server grades by the NUMBER of the option. After a re-order, a phone with the old file sends the old
   number. For 14 days both numbers count, so a right answer is never punished. The cost: some wrong answers count as right on the server
   (the phone still shows "wrong"). OK?
4. **d, History-Geography 3005 for GE:** GE has its own exam paper on the same topics. A teacher should confirm before GE opens.
5. **GE reform:** confirmed on the ministry's site (signed decision no. 36 of 9 Sept 2026): article 1 cancels decision no. 20 of 28 July 2026, article 3
   keeps decision no. 186 of 23 March 2006 in force. French and philosophy stay in GE. https://www.education.gov.dz/wp-content/uploads/2026/09/com-10.09.2026-scaled.jpg
   I could not open the bulletin issue itself; article 4 says the decision is published there.

---

# a) SQL 212: read-only checks

Changes nothing. Gives the live numbers for the content and Brain reports.

## 212_CHECK_CONTENT_AND_BRAIN.sql
Good answer: `one table; a line "error" is fine`

```sql
-- 212_CHECK_CONTENT_AND_BRAIN.sql  (founder order 25 Dec 2026) - READ ONLY. Changes nothing. No rollback needed.
-- Totals only: no student id, no name, no school. Two reports use it: the content upload and the Brain health check.
--   A. content: per bac module, what students have (V1 published), what testers have (V2), CDN version, release state
--   B. Brain: switches, nightly runs, how many students / answers / skill estimates, do the estimates change
--   C. notifications of the last 7 days: rules_v1 times against the time the Brain would have used
--   D. study per day, 21 days: students the Brain knows, and the others (before / after home_ranker)
--   E. usernames that are the same when capitals are ignored
-- One single command, no helper table (25 Dec: the first version needed one and stopped with "_chk does not exist").
-- A missing table gives a line "error: missing ...".
-- Result: ONE table (section, item, detail). Send all of it to Claude (copy as JSON).
with checks as (
  select c.s, c.i from unnest(array[
  -- A
  $q$select 'A module', m.id::text, jsonb_build_object('name', m.name, 'speciality', m.speciality_id,
      'v1_published', (select count(*) from public.learn_lessons l where l.module_id = m.id and l.v2_state is null and l.status = 'published'),
      'v1_draft', (select count(*) from public.learn_lessons l where l.module_id = m.id and l.v2_state is null and l.status = 'draft'),
      'v2', (select jsonb_object_agg(x.s, x.k) from (select l.v2_state s, count(*) k from public.learn_lessons l
              where l.module_id = m.id and l.v2_state is not null group by 1) x),
      'v2_questions', (select count(*) from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
              where l.module_id = m.id and l.v2_state is not null),
      'v1_questions', (select count(*) from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
              where l.module_id = m.id and l.v2_state is null),
      'exams', (select count(*) from public.learn_exam_papers e where e.module_id = m.id),
      'version', (select v.version from public.module_content_versions v where v.module_id = m.id),
      'cdn_version', (select v.cdn_version from public.module_content_versions v where v.module_id = m.id),
      'release', (select r.state || ' rev ' || r.rev from public.content_v2_releases r where r.module_id = m.id))::text
     from public.study_modules m where m.id between 3001 and 3099 order by m.id$q$,
  $q$select 'A links', l.module_id::text, string_agg(l.speciality_id::text, ', ' order by l.speciality_id)
     from public.kl_module_links l where l.module_id between 3001 and 3099 group by l.module_id order by l.module_id$q$,
  $q$select 'A setting', s.key, s.value::text from public.content_v2_settings s order by s.key$q$,
  $q$select 'A testers', 'count', count(*)::text from public.content_v2_testers$q$,
  $q$select 'A size', 'database', pg_size_pretty(pg_database_size(current_database()))$q$,
  $q$select 'A stream', s.code, (select count(*) from public.profiles p where p.speciality_id = s.speciality_id)::text || ' students'
     from public.kl_bac_streams s order by s.speciality_id$q$,
  -- B
  $q$select 'B switch', s.key, left(s.value::text, 300) || ' | set ' || to_char(s.updated_at at time zone 'Africa/Algiers', 'YYYY-MM-DD HH24:MI')
     from public.brain_settings s where s.key in ('mode', 'home_ranker', 'notif_planner', 'stage4_models') order by s.key$q$,
  $q$select 'B night', to_char(r.ran_at at time zone 'Africa/Algiers', 'YYYY-MM-DD HH24:MI'), left(r.summary::text, 260)
     from public.brain_nightly_runs r order by r.id desc limit 10$q$,
  $q$select 'B skills', 'totals', jsonb_build_object('students', count(distinct b.user_id), 'student_modules', count(*),
      'skill_estimates', sum((select count(*) from jsonb_each(coalesce(b.state -> 's', '{}')))),
      'answers_in_estimates', round(sum((select coalesce(sum((e.value ->> 1)::numeric), 0) from jsonb_each(coalesce(b.state -> 's', '{}')) e))),
      'saves_average', round(avg(b.rev), 1), 'saved_more_than_once', count(*) filter (where b.rev > 1),
      'first_row_day', min((b.updated_at at time zone 'Africa/Algiers')::date), 'updated_last_24h', count(*) filter (where b.updated_at > now() - interval '24 hours'))::text
     from public.brain_skill_state b$q$,
  $q$select 'B skills by answers', x.g, jsonb_build_object('estimates', count(*), 'average_level', round(avg(x.t), 3), 'spread', round(coalesce(stddev_pop(x.t), 0), 3))::text
     from (select (e.value ->> 0)::numeric t, case when (e.value ->> 1)::numeric < 3 then '1) under 3 answers' when (e.value ->> 1)::numeric < 10 then '2) 3 to 9 answers'
             when (e.value ->> 1)::numeric < 30 then '3) 10 to 29 answers' else '4) 30 answers or more' end g
           from public.brain_skill_state b, jsonb_each(coalesce(b.state -> 's', '{}')) e) x group by x.g order by x.g$q$,
  $q$select 'B cards', 'totals', jsonb_build_object('students', count(distinct c.user_id), 'cards', sum(c.cards))::text from public.brain_card_memory c$q$,
  $q$select 'B hints', 'totals', jsonb_build_object('students', count(*), 'with_a_study_time', count(*) filter (where h.hint ? 'm'),
      'updated_last_36h', count(*) filter (where h.updated_at > now() - interval '36 hours'))::text from public.brain_notif_hints h$q$,
  -- C
  $q$select 'C pushes', s.day::text || ' ' || s.kind || ' ' || s.planner || ' ' || s.status, jsonb_build_object('n', count(*), 'opened', count(s.opened_at),
      'studied_2h', count(*) filter (where s.studied_2h))::text
     from public.kl_notif_sends s where not s.test and s.day >= (now() at time zone 'Africa/Algiers')::date - 7
     group by s.day, s.kind, s.planner, s.status order by s.day, s.kind, s.planner, s.status$q$,
  -- the first answer of the day = the start of study. The push is best 0 to 120 minutes BEFORE it.
  -- brain time = rules time moved toward the hint, 30 minutes at most (the planner's own limit). Today's hint is used for past days.
  $q$with st as (select a.user_id, (a.created_at at time zone 'Africa/Algiers')::date d,
                    min(extract(hour from a.created_at at time zone 'Africa/Algiers') * 60 + extract(minute from a.created_at at time zone 'Africa/Algiers')) m
               from public.learn_quiz_attempts a where a.created_at > now() - interval '9 days' group by 1, 2),
          p as (select s.user_id, s.day, s.planned_minute r, (h.hint ->> 'm')::int hm, st.m
                  from public.kl_notif_sends s join public.brain_notif_hints h on h.user_id = s.user_id and h.hint ? 'm'
                  left join st on st.user_id = s.user_id and st.d = s.day
                 where s.kind = 'study' and not s.test and s.planned_minute is not null and s.status in ('sent', 'planned', 'queued')
                   and s.day >= (now() at time zone 'Africa/Algiers')::date - 7 and s.day < (now() at time zone 'Africa/Algiers')::date),
          q as (select p.*, p.r + greatest(-30, least(30, p.hm - p.r)) b from p)
     select 'C planner', 'study pushes with a hint', jsonb_build_object('pushes', count(*), 'students', count(distinct user_id),
       'brain_would_move_10_min_or_more', count(*) filter (where abs(b - r) >= 10), 'average_move_min', round(avg(abs(b - r)), 1),
       'studied_that_day', count(m), 'rules_0_to_120_min_before_study', count(*) filter (where m - r between 0 and 120),
       'brain_0_to_120_min_before_study', count(*) filter (where m - b between 0 and 120),
       'rules_after_study_started', count(*) filter (where m < r), 'brain_after_study_started', count(*) filter (where m < b),
       'rules_middle_distance_min', percentile_cont(0.5) within group (order by abs(m - r)),
       'brain_middle_distance_min', percentile_cont(0.5) within group (order by abs(m - b)))::text from q$q$,
  -- D
  $q$select 'D study per day', d.day::text || case when d.b then ' brain students' else ' other students' end,
       jsonb_build_object('students', count(*), 'minutes_each', round(avg(d.active_seconds) / 60.0, 1), 'cards_each', round(avg(d.cards_reviewed), 1))::text
     from (select s.*, exists (select 1 from public.brain_skill_state b where b.user_id = s.user_id) b from public.study_daily s
            where s.day >= (now() at time zone 'Africa/Algiers')::date - 21 and (s.active_seconds > 0 or s.cards_reviewed > 0)) d
     group by d.day, d.b order by d.day, d.b$q$,
  $q$select 'D daily 5 per day', r.day::text, count(*)::text from public.kl_daily5_results r
     where r.day >= (now() at time zone 'Africa/Algiers')::date - 21 group by r.day order by r.day$q$,
  $q$select 'D answers per day', x.d::text, jsonb_build_object('answers', count(*), 'students', count(distinct x.user_id))::text
     from (select a.user_id, (a.created_at at time zone 'Africa/Algiers')::date d from public.learn_quiz_attempts a
            where a.created_at > now() - interval '21 days') x group by x.d order by x.d$q$,
  $q$select 'D app builds', x.build::text, count(*)::text || ' students, last 7 days' from (select distinct on (s.user_id) s.user_id, s.build
       from public.kl_app_seen s where s.day >= (now() at time zone 'Africa/Algiers')::date - 7 order by s.user_id, s.day desc) x group by x.build order by x.build$q$,
  -- E
  $q$select 'E usernames', 'same name if capitals are ignored', jsonb_build_object('names', count(*), 'accounts', coalesce(sum(x.k), 0))::text
     from (select count(*) k from public.profiles p where p.username is not null group by lower(p.username) having count(*) > 1) x$q$,
  $q$select 'E username rules', i.indexname, i.indexdef from pg_indexes i where i.schemaname = 'public' and i.tablename = 'profiles' and i.indexdef ilike '%username%'$q$
  ]::text[]) with ordinality c(s, i)),
ready as (   -- a check runs only if all its tables exist
  select k.s, k.i, (select string_agg(distinct t.m[1], ', ') from regexp_matches(k.s, 'public\.(\w+)', 'g') t(m) where to_regclass('public.' || t.m[1]) is null) as missing
    from checks k),
ran as (
  select r.i, r.missing, r.s, case when r.missing is null then
    query_to_xml('select * from (' || r.s || ') z(section, item, detail)', true, false, '') end as x
    from ready r)
select f.section, f.item, f.detail from (
  select r.i, t.n, t.section, t.item, t.detail from ran r, xmltable('/table/row' passing r.x
         columns n for ordinality, section text path 'section', item text path 'item', detail text path 'detail') t
  union all
  select r.i, 1, left(split_part(r.s, '''', 2), 40), 'error', 'missing: ' || r.missing from ran r where r.missing is not null) f
order by f.i, f.n;
```

---

# b) SQL 210 + 211: private notes only

The server refuses public notes (switch social_notes_public, OFF). Needed for +22. After 210, never run 205 or 209 again.

## 210_PRIVATE_NOTES.sql
Good answer: `switches_off = true, functions = 10, rights_ok = true, table_closed = true`

```sql
-- 210_PRIVATE_NOTES.sql  (Social, +22: Buddy + PRIVATE notes; public notes stay closed; HANDOVER_SOCIAL.md)
-- Run AFTER 200, 202, 204 and 208. 206 (Desk) may run before or after: 210 changes no function that 206 changes (tested in both orders).
--
-- What it does (no DROP, no row deleted):
--   1) app_config: social_notes_public = false, social_check_private = false (only if the key does not exist yet).
--   2) While social_notes_public is false the SERVER keeps every note private:
--        note_begin and note_set_public refuse public ("public_off"); note_publish saves an older public draft as private;
--        feed_notes and notes_home answer "off"; _note_visible hides notes that were public before (the owner still sees them).
--        Making a note private is always possible.
--   3) report_item: a report from an account younger than 3 days (at the moment of the report) is stored and listed for the admin, but does
--        not count toward "3 reports = hidden". Guests could not report before and still cannot.
--   4) social_check_private (OFF; founder decision B is open): when it is turned on, the 15-minute round of kl-media also gets private photos,
--        for NUDITY ONLY. New table kl_private_checks (RLS on, no policy) keeps the answer per photo: clean or flagged (nudity / unsure).
--        A flagged private photo: the answer is written down, nothing else. The student keeps it and is not told, nobody else sees it,
--        nobody gets a message, nothing is deleted. The daily report shows how many, never whose.
--        A separate table on purpose: an answer about nudity only can never count as the full check that makes a note public.
-- 10 functions get a new text. Each is the live text of 204 + the lines marked 210. STOPS if a live text is not the text of 204.
-- Safe to run twice. Test: 211_TEST_PRIVATE_NOTES.sql. Rollback: 210_ROLLBACK_PRIVATE_NOTES.sql (only if the advisor asks).
-- Expected result (last select): switches_off = true | functions = 10 | rights_ok = true | table_closed = true

begin;
set local lock_timeout = '5s';

do $chk$
declare c record; b text;
begin
  if to_regclass('public.kl_notes') is null or to_regclass('public.kl_photo_checks') is null or to_regclass('public.kl_user_reports') is null then
    raise exception 'STOP: run 204 and 208 first. Nothing changed.'; end if;
  for c in select * from (values
      ('_note_visible', '92800656266f33b168792cdf10daf6b8'),
      ('note_begin', '6524833887241d09f4f841407cc30729'),
      ('note_publish', 'be705fa3fe5deb40a966166b56a1bef9'),
      ('note_set_public', '365a2fb8699bef0d62718c052a105a52'),
      ('feed_notes', 'af04f0d0a1d2fbd569bd5f173500d37b'),
      ('notes_home', '43b30ee1f418235cf6c2f541b078ba0a'),
      ('report_item', 'b81c931f7803833be4e0843ca85a408e'),
      ('media_check_claim', '7ca8d65060bbd4d1030f37c1ce9a5eb8'),
      ('media_check_done', 'd597c1876e60f83b0c7733c32763555f'),
      ('media_check_report', 'c7f3c34d25a2935bd7e4e1d61b2c6819')) v(f, h) loop
    select replace(p.prosrc, chr(13), '') into b from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = c.f;
    if b is null or (md5(b) <> c.h and position('210' in b) = 0) then
      raise exception 'STOP: the live text of % is not the text of 204, send this line to Claude. Nothing changed.', c.f; end if;
  end loop;
end $chk$;

insert into public.app_config (key, value) values ('social_notes_public', 'false'::jsonb), ('social_check_private', 'false'::jsonb)
on conflict (key) do nothing;

create table if not exists public.kl_private_checks (   -- one row per PRIVATE photo that was asked about nudity; empty while the switch is off
  id         uuid primary key references public.kl_note_pages(id) on delete cascade,
  item_id    uuid not null,
  owner      uuid not null references public.profiles(id) on delete cascade,
  state      text not null default 'waiting' check (state in ('waiting', 'clean', 'flagged', 'stopped')),
  why        text[],                                  -- nudity | unsure
  tries      smallint not null default 0,
  next_at    timestamptz not null default now(),
  day        date,
  reserved   numeric not null default 0,
  created_at timestamptz not null default now(),
  checked_at timestamptz
);
create index if not exists kl_private_checks_next on public.kl_private_checks (next_at) where state = 'waiting';
create index if not exists kl_private_checks_owner on public.kl_private_checks (owner);
alter table public.kl_private_checks enable row level security;
revoke all on public.kl_private_checks from public, anon, authenticated;

create or replace function public._note_visible(p_user uuid, p_owner uuid, p_public boolean, p_state text)
returns boolean language sql stable security definer set search_path = public as $f$
  -- THE one rule for reading a note. Private = owner only. 210: others see a public note only while social_notes_public is on.
  select case when p_owner = p_user then p_state in ('live', 'hidden')
              else p_public and p_state = 'live' and public._social_on('social_notes_public', p_user) and not public._social_blocked(p_user, p_owner) end
$f$;

create or replace function public.note_begin(p_note uuid, p_subject text, p_public boolean, p_pages jsonb,
  p_chapter text default null, p_chapter_no int default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- p_pages = [[width, height], ...] in order. Answers one upload id per page. The same p_note again = the same answer.
-- p_public = the wish of the student: nobody sees the note before the check of the photos.
declare uid uuid := auth.uid(); e text := public._note_gate(); n public.kl_notes; c int; v_ch text := nullif(trim(p_chapter), ''); i int;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if p_note is null or p_public is null or p_subject is null or jsonb_typeof(p_pages) is distinct from 'array' then
    return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  c := jsonb_array_length(p_pages);
  if c < 1 or c > 10 then return jsonb_build_object('ok', false, 'error', 'bad_pages'); end if;
  if p_subject not in ('svt', 'physics', 'chemistry', 'maths', 'historyGeo', 'philosophy', 'english', 'arabic', 'french',
                       'islamic', 'tamazight', 'general')
     or length(v_ch) > 80 or v_ch ~ '[0-9]{5}|@|https?:|www\.' or p_chapter_no not between 1 and 99
     or exists (select 1 from jsonb_array_elements(p_pages) x
                 where not coalesce(jsonb_typeof(x) = 'array' and jsonb_array_length(x) = 2
                        and jsonb_typeof(x -> 0) = 'number' and jsonb_typeof(x -> 1) = 'number'
                        and (x ->> 0)::numeric between 1 and 1280 and (x ->> 1)::numeric between 1 and 1280, false)) then
    return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  if p_public and not public._social_on('social_notes_public', uid) then return jsonb_build_object('ok', false, 'error', 'public_off'); end if;   -- 210
  perform pg_advisory_xact_lock(hashtextextended('kl_note:' || uid::text, 0));
  select * into n from public.kl_notes where id = p_note;
  if n.id is not null then
    if n.owner <> uid or n.state <> 'draft' or n.pages <> c then return jsonb_build_object('ok', false, 'error', 'bad_id'); end if;
  else
    if not public._terms_ok(uid) then return jsonb_build_object('ok', false, 'error', 'terms'); end if;
    if p_public then
      e := public._public_problem(uid);
      if e is null and public._note_public_today(uid) >= 10 then e := 'daily_limit'; end if;
      if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
    end if;
    if (select count(*) from public.kl_notes where owner = uid and state in ('live', 'hidden')) >= 200 then
      return jsonb_build_object('ok', false, 'error', 'full'); end if;
    -- unfinished posts too: nobody can fill the storage with drafts
    if (select count(*) from public.kl_notes where owner = uid and created_at > now() - interval '24 hours') >= 40 then
      return jsonb_build_object('ok', false, 'error', 'daily_limit'); end if;
    insert into public.kl_notes (id, owner, subject, chapter, chapter_no, wants_public, pages)
    values (p_note, uid, p_subject, v_ch, p_chapter_no, p_public, c);
    for i in 1..c loop
      insert into public.kl_note_pages (note_id, position, file_key, width, height)
      values (p_note, i, 'social/notes/' || uid || '/' || gen_random_uuid() || '.jpg',
              (p_pages -> (i - 1) ->> 0)::numeric::int, (p_pages -> (i - 1) ->> 1)::numeric::int);
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'note', p_note, 'uploads', (select jsonb_agg(jsonb_build_object('id', g.id,
    'position', g.position, 'done', g.state = 'stored') order by g.position) from public.kl_note_pages g where g.note_id = p_note));
end
$f$;

create or replace function public.note_publish(p_note uuid)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- the draft becomes a real note once every page is stored. For "public" it asks for the check. Call it again to know the answer:
-- check = none (private) | pending | clean (public now) | blocked (stays private, page = the first bad page)
declare uid uuid := auth.uid(); e text := public._note_gate(); n public.kl_notes;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_note:' || uid::text, 0));
  select * into n from public.kl_notes where id = p_note and owner = uid for update;
  if n.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if n.state = 'live' then return public._note_answer(p_note); end if;
  if n.state <> 'draft' then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if (select count(*) from public.kl_note_pages where note_id = p_note and state = 'stored') < n.pages then
    return jsonb_build_object('ok', false, 'error', 'pages_missing'); end if;
  if n.wants_public and not public._social_on('social_notes_public', uid) then      -- 210: closed since the draft was made: it is saved private
    update public.kl_notes set wants_public = false where id = p_note; n.wants_public := false;
  end if;
  if n.wants_public then
    e := public._public_problem(uid);
    if e is null and public._note_public_today(uid) >= 10 then e := 'daily_limit'; end if;
    if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  end if;
  update public.kl_notes set state = 'live', published_at = now() where id = p_note;
  if n.wants_public then perform public._note_check_start(p_note); end if;
  return (select public._note_answer(p_note));
end
$f$;

create or replace function public.note_set_public(p_note uuid, p_public boolean)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); e text := public._note_gate(); n public.kl_notes;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if p_public is null then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_note:' || uid::text, 0));
  select * into n from public.kl_notes where id = p_note and owner = uid and state in ('draft', 'live', 'hidden') for update;
  if n.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if n.state = 'hidden' then
    if n.is_public = p_public then return public._note_answer(p_note); end if;
    return jsonb_build_object('ok', false, 'error', 'hidden');                       -- under review: no change
  end if;
  if not p_public then
    update public.kl_notes set wants_public = false, is_public = false,
           check_state = case when check_state = 'pending' then 'none' else check_state end where id = p_note;
    perform public._check_stop(p_note);
    return public._note_answer(p_note);
  end if;
  if not public._social_on('social_notes_public', uid) then return jsonb_build_object('ok', false, 'error', 'public_off'); end if;   -- 210
  if n.is_public or (n.wants_public and n.check_state = 'pending') then return public._note_answer(p_note); end if;
  if n.check_state = 'blocked' then return jsonb_build_object('ok', false, 'error', 'blocked', 'page', n.bad_page); end if;
  e := case when not public._terms_ok(uid) then 'terms' else public._public_problem(uid) end;
  if e is null and n.public_at is null and public._note_public_today(uid) >= 10 then e := 'daily_limit'; end if;
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if n.state = 'draft' then update public.kl_notes set wants_public = true where id = p_note;      -- checked when it is finished
  else perform public._note_check_start(p_note); end if;
  return (select public._note_answer(p_note));
end
$f$;

create or replace function public.feed_notes(p_filter text default 'all', p_subject text default null, p_cursor jsonb default null)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- 10 public notes: people I follow, then my stream, then the others; newest first inside each.
-- p_filter: all | following | stream. p_cursor = "next" of the page before. My own notes are not in the feed.
declare uid uuid := auth.uid(); e text := public._note_gate(); v_spec int; r record; a jsonb := '[]'::jsonb; nx jsonb; k int := 0;
  c_t int; c_at timestamptz; c_id uuid;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if not public._social_on('social_notes_public', uid) then return jsonb_build_object('ok', false, 'error', 'off'); end if;   -- 210
  if coalesce(p_filter, 'all') not in ('all', 'following', 'stream') then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  if jsonb_typeof(p_cursor) = 'object' then
    begin c_t := (p_cursor ->> 't')::int; c_at := (p_cursor ->> 'at')::timestamptz; c_id := (p_cursor ->> 'id')::uuid;
    exception when others then return jsonb_build_object('ok', false, 'error', 'bad_input'); end;
  end if;
  select speciality_id into v_spec from public.profiles where id = uid;
  for r in
    select n as note, x.t from public.kl_notes n join public.profiles p on p.id = n.owner,
      lateral (select case when exists (select 1 from public.kl_follows f where f.follower = uid and f.followee = n.owner and f.ended_at is null) then 0
                           when p.speciality_id = v_spec then 1 else 2 end as t) x
     where n.state = 'live' and n.is_public and n.owner <> uid and nullif(p.username, '') is not null
       and (p_subject is null or n.subject = p_subject)
       and case coalesce(p_filter, 'all') when 'following' then x.t = 0 when 'stream' then p.speciality_id = v_spec else true end
       and (c_t is null or x.t > c_t or (x.t = c_t and (n.published_at, n.id) < (c_at, c_id)))
       and not public._social_blocked(uid, n.owner)
     order by x.t, n.published_at desc, n.id desc limit 11 loop
    k := k + 1;
    if k > 10 then return jsonb_build_object('ok', true, 'notes', a, 'next', nx); end if;
    a := a || public._note_card(r.note, uid);
    nx := jsonb_build_object('t', r.t, 'at', (r.note).published_at, 'id', (r.note).id);
  end loop;
  return jsonb_build_object('ok', true, 'notes', a, 'next', null);
end
$f$;

create or replace function public.notes_home()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- Home shelf: the 3 subjects of MY stream with the most public notes of the last 30 days
declare uid uuid := auth.uid(); e text := public._note_gate();
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if not public._social_on('social_notes_public', uid) then return jsonb_build_object('ok', false, 'error', 'off'); end if;   -- 210
  return jsonb_build_object('ok', true, 'folders', coalesce((select jsonb_agg(jsonb_build_object('subject', z.subject, 'n', z.n) order by z.n desc, z.subject)
    from (select n.subject, count(*)::int as n from public.kl_notes n join public.profiles p on p.id = n.owner
           where n.state = 'live' and n.is_public and n.owner <> uid and n.published_at > now() - interval '30 days'
             and p.speciality_id = (select speciality_id from public.profiles where id = uid)
             and not public._social_blocked(uid, n.owner)
           group by n.subject order by count(*) desc, n.subject limit 3) z), '[]'::jsonb));
end
$f$;

create or replace function public.report_item(p_kind text, p_item uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 3 different students = hidden at once + one Telegram line to the founder. The reporter is never shown to anyone.
-- 210: a report sent by an account younger than 3 days is stored and shown to the admin, but does not count toward the 3. Guests cannot report.
declare uid uuid := auth.uid(); e text := public._social_gate(case p_kind when 'desk' then 'social_desk' else 'social_notes' end); o uuid; n int;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if coalesce(p_reason, '') not in ('face', 'name', 'school', 'insult', 'shocking', 'other') then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_report:' || p_item::text, 0));
  if exists (select 1 from public.kl_reports where item_kind = p_kind and item_id = p_item and reporter = uid) then
    return jsonb_build_object('ok', true, 'again', true); end if;
  o := public._item_owner(uid, p_kind, p_item);
  if o is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if o = uid then return jsonb_build_object('ok', false, 'error', 'self'); end if;
  if (select count(*) from public.kl_reports where reporter = uid and created_at > now() - interval '24 hours') >= 20 then
    return jsonb_build_object('ok', false, 'error', 'daily_limit'); end if;
  insert into public.kl_reports (item_kind, item_id, reporter, reason) values (p_kind, p_item, uid, p_reason);
  select count(*) into n from public.kl_reports q join public.profiles p on p.id = q.reporter
   where q.item_kind = p_kind and q.item_id = p_item and q.resolved_at is null and q.created_at >= p.created_at + interval '3 days';
  if n >= 3 and public._item_hide(p_kind, p_item) then
    insert into public.kl_social_alerts (item_kind, item_id, reports) values (p_kind, p_item, n);
  end if;
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public.media_check_claim(p_user uuid default null, p_item uuid default null, p_limit int default 5)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 210: the round also gives PRIVATE photos ("only": "nudity") while social_check_private is on, after the photos that others wait for.
-- photos to check now, oldest first. p_item + p_user = only this item of this student (just posted); both null = the 15-minute round.
-- The neurons are set aside BEFORE the call, so many calls at once can never pass the limit of the day.
declare v_day date := (now() at time zone 'UTC')::date; d public.kl_photo_check_days; v_max numeric; v_cost numeric; n int; c record; k text; a jsonb := '[]'::jsonb; m int;
begin
  if (p_item is null) <> (p_user is null) then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric end into v_max from public.app_config where key = 'social.ai_day_limit';
  select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric end into v_cost from public.app_config where key = 'social.ai_check_cost';
  v_max := coalesce(v_max, 9000); v_cost := greatest(coalesce(v_cost, 10), 1);
  insert into public.kl_photo_check_days (day) values (v_day) on conflict (day) do nothing;
  select * into d from public.kl_photo_check_days where day = v_day for update;
  n := least(greatest(coalesce(p_limit, 5), 1), 10, greatest(floor((v_max - d.neurons) / v_cost), 0)::int);
  if d.stopped or n < 1 then return jsonb_build_object('ok', true, 'stop', 'budget', 'files', a); end if;
  for c in select q.* from public.kl_photo_checks q
            where q.state = 'waiting' and q.next_at <= now() and (p_item is null or (q.item_id = p_item and q.owner = p_user))
              and public._social_on(case q.item_kind when 'desk' then 'social_desk' else 'social_notes' end, q.owner)
            order by q.next_at, q.created_at, q.id limit n for update skip locked loop
    k := public._check_key(c.item_kind, c.id);
    if k is null then update public.kl_photo_checks set state = 'stopped' where id = c.id; continue; end if;
    update public.kl_photo_checks set tries = least(c.tries + 1, 1000), next_at = now() + interval '5 minutes' * (2 ^ least(c.tries, 5)),
           day = v_day, reserved = v_cost where id = c.id;
    update public.kl_photo_check_days set neurons = neurons + v_cost, calls = calls + 1 where day = v_day;
    a := a || jsonb_build_object('id', c.id, 'key', k);
  end loop;
  if p_item is not null or not exists (select 1 from public.app_config where key = 'social_check_private' and value not in ('false'::jsonb, 'null'::jsonb)) then
    return jsonb_build_object('ok', true, 'files', a); end if;
  -- private photos: with what is left. While something public is open they stop at half of the day, so public photos never wait for them.
  if exists (select 1 from public.app_config where key in ('social_notes_public', 'social_desk') and value not in ('false'::jsonb, 'null'::jsonb)) then v_max := v_max / 2; end if;
  select neurons into d.neurons from public.kl_photo_check_days where day = v_day;
  m := least(n - jsonb_array_length(a), greatest(floor((v_max - d.neurons) / v_cost), 0)::int);
  if m < 1 then return jsonb_build_object('ok', true, 'files', a); end if;
  insert into public.kl_private_checks (id, item_id, owner)      -- also the notes made before the switch was turned on
  select g.id, x.id, x.owner from public.kl_notes x join public.kl_note_pages g on g.note_id = x.id
   where x.state = 'live' and not x.is_public and not x.wants_public and g.state = 'stored'
     and not exists (select 1 from public.kl_private_checks q where q.id = g.id and q.state <> 'stopped')
     and not exists (select 1 from public.kl_photo_checks q where q.id = g.id and q.state <> 'stopped')      -- the full check has its answer
     and public._social_on('social_notes', x.owner) and public._social_on('social_check_private', x.owner)
   order by x.published_at, g.position limit m
  on conflict (id) do update set state = 'waiting', next_at = now() where kl_private_checks.state = 'stopped';
  for c in select q.* from public.kl_private_checks q
            where q.state = 'waiting' and q.next_at <= now() and public._social_on('social_notes', q.owner) and public._social_on('social_check_private', q.owner)
            order by q.next_at, q.created_at, q.id limit m for update skip locked loop
    select g.file_key into k from public.kl_note_pages g join public.kl_notes x on x.id = g.note_id
     where g.id = c.id and g.state = 'stored' and x.state = 'live' and not x.is_public and not x.wants_public;
    if k is null then update public.kl_private_checks set state = 'stopped' where id = c.id; continue; end if;   -- deleted, or it gets the full check
    update public.kl_private_checks set tries = least(c.tries + 1, 1000), next_at = now() + interval '5 minutes' * (2 ^ least(c.tries, 5)),
           day = v_day, reserved = v_cost where id = c.id;
    update public.kl_photo_check_days set neurons = neurons + v_cost, calls = calls + 1 where day = v_day;
    a := a || jsonb_build_object('id', c.id, 'key', k, 'only', 'nudity');
  end loop;
  return jsonb_build_object('ok', true, 'files', a);
end
$f$;

create or replace function public.media_check_done(p_results jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- p_results = [{"id", "nudity", "face", "personal_info", "unsure", "neurons"}] or [{"id", "error": "failed" | "quota"}].
-- 210: {"id", "only": "nudity", "nudity", "unsure", "neurons"} = a private photo. The answer is only written down: nothing is hidden, sent or deleted.
-- Clean only if all four are exactly false. Anything missing, null or not true/false = unsure = blocked. An error = still waiting.
declare x jsonb; c public.kl_photo_checks; p public.kl_private_checks; w text[]; k text; v_real numeric; out jsonb := '[]'::jsonb; it record; seen uuid[] := '{}'; kinds text[] := '{}'; i int;
begin
  if jsonb_typeof(p_results) is distinct from 'array' or jsonb_array_length(p_results) > 20 then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  for x in select e from jsonb_array_elements(p_results) e order by e ->> 'id' loop
    if coalesce(x ->> 'id', '') !~ '^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$' then continue; end if;
    if x ? 'only' then
      select * into p from public.kl_private_checks where id = (x ->> 'id')::uuid and state = 'waiting' and tries > 0 for update;
      if p.id is null or x ->> 'only' is distinct from 'nudity' then continue; end if;
      if x ? 'error' then
        update public.kl_photo_check_days set errors = errors + 1, stopped = stopped or x ->> 'error' = 'quota' where day = p.day;
        update public.kl_private_checks set reserved = 0 where id = p.id;
        continue;
      end if;
      w := case when x -> 'nudity' = 'true'::jsonb then array['nudity']
                when x -> 'nudity' = 'false'::jsonb and x -> 'unsure' = 'false'::jsonb then null else array['unsure'] end;
      v_real := case when jsonb_typeof(x -> 'neurons') = 'number' and (x ->> 'neurons')::numeric between 0 and 1000 then (x ->> 'neurons')::numeric else p.reserved end;
      update public.kl_private_checks set state = case when w is null then 'clean' else 'flagged' end, why = w, reserved = 0, checked_at = now() where id = p.id;
      update public.kl_photo_check_days set neurons = greatest(neurons - p.reserved + v_real, 0) where day = p.day;
      continue;
    end if;
    select * into c from public.kl_photo_checks where id = (x ->> 'id')::uuid for update;
    if c.id is null or c.tries = 0 or c.state not in ('waiting', 'stopped') then continue; end if;
    if x ? 'error' then
      update public.kl_photo_check_days set errors = errors + 1, stopped = stopped or x ->> 'error' = 'quota' where day = c.day;
      update public.kl_photo_checks set reserved = 0 where id = c.id;                 -- the neurons set aside stay counted
      continue;
    end if;
    w := '{}';
    foreach k in array array['nudity', 'face', 'personal_info', 'unsure'] loop
      if jsonb_typeof(x -> k) is distinct from 'boolean' then w := w || 'unsure'::text; elsif x -> k = 'true'::jsonb then w := w || k; end if;
    end loop;
    select array_agg(distinct z) into w from unnest(w) z;
    v_real := case when jsonb_typeof(x -> 'neurons') = 'number' and (x ->> 'neurons')::numeric between 0 and 1000 then (x ->> 'neurons')::numeric else c.reserved end;
    update public.kl_photo_checks set state = case when w is null then 'clean' else 'blocked' end, why = w, reserved = 0, checked_at = now() where id = c.id;
    update public.kl_photo_check_days set neurons = greatest(neurons - c.reserved + v_real, 0),
           clean = clean + case when w is null then 1 else 0 end, blocked = blocked + case when w is null then 0 else 1 end where day = c.day;
    if not c.item_id = any(seen) then seen := seen || c.item_id; kinds := kinds || c.item_kind; end if;
  end loop;
  for i in 1..cardinality(seen) loop perform public._item_checked(kinds[i], seen[i]); end loop;
  return jsonb_build_object('ok', true, 'items', cardinality(seen));
end
$f$;

create or replace function public.media_check_report()
returns jsonb language sql stable security definer set search_path = public as $f$
  -- for the founder's daily report: numbers only. 210: private = the private photos (never which one, never whose). today / yesterday = UTC days (the day of the free neurons).
  select jsonb_build_object('limit', (select value from public.app_config where key = 'social.ai_day_limit'),
    'waiting', (select count(*) from public.kl_photo_checks where state = 'waiting'),
    'oldest_waiting_min', (select floor(extract(epoch from now() - min(created_at)) / 60) from public.kl_photo_checks where state = 'waiting'),
    'today', coalesce((select to_jsonb(d) from public.kl_photo_check_days d where d.day = (now() at time zone 'UTC')::date), '{}'::jsonb),
    'yesterday', coalesce((select to_jsonb(d) from public.kl_photo_check_days d where d.day = (now() at time zone 'UTC')::date - 1), '{}'::jsonb),
    'private', (select jsonb_build_object('waiting', count(*) filter (where q.state = 'waiting'), 'clean', count(*) filter (where q.state = 'clean'),
                       'nudity', count(*) filter (where q.why @> array['nudity']), 'unsure', count(*) filter (where q.why @> array['unsure'])) from public.kl_private_checks q))
$f$;

commit;

select
  (select count(*) from public.app_config where key in ('social_notes_public', 'social_check_private') and value = 'false'::jsonb) = 2 as switches_off,
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and position('210' in p.prosrc) > 0
     and p.proname in ('_note_visible', 'note_begin', 'note_publish', 'note_set_public', 'feed_notes', 'notes_home', 'report_item', 'media_check_claim', 'media_check_done', 'media_check_report')) as functions,
  (select bool_and(not has_function_privilege('anon', p.oid, 'execute')
     and has_function_privilege('authenticated', p.oid, 'execute') = (p.proname in ('note_begin', 'note_publish', 'note_set_public', 'feed_notes', 'notes_home', 'report_item'))
     and (p.proname not like 'media%' or has_function_privilege('service_role', p.oid, 'execute')))
     from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('_note_visible', 'note_begin', 'note_publish', 'note_set_public', 'feed_notes', 'notes_home', 'report_item', 'media_check_claim', 'media_check_done', 'media_check_report')) as rights_ok,
  (select c.relrowsecurity and not has_table_privilege('authenticated', c.oid, 'select') and not has_table_privilege('anon', c.oid, 'select')
     from pg_class c where c.oid = 'public.kl_private_checks'::regclass) as table_closed;
```

## 211_TEST_PRIVATE_NOTES.sql
Good answer: `ALL 12 PASSED`

```sql
-- 211_TEST_PRIVATE_NOTES.sql - run AFTER 210, before or after 206/207. Changes nothing: it ends with an error on purpose, everything is rolled back.
-- Uses 7 students with a username who have no note, no report and no block.
-- Expected last line: "PRIVATE NOTES TEST: ALL 12 PASSED (rolled back on purpose)".
do $t$
declare
  s uuid[]; adm uuid; r jsonb; r2 jsonb; v_ok int := 0; i int; n int; one jsonb := '[[800, 1100]]'; k text; e text;
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); y uuid; pg uuid; dels int; alerts int; v_day date := (now() at time zone 'UTC')::date;
begin
  if to_regclass('public.kl_private_checks') is null or not exists (select 1 from pg_proc p where p.oid = 'public.note_begin(uuid, text, boolean, jsonb, text, int)'::regprocedure
       and position('social_notes_public' in p.prosrc) > 0) then raise exception 'PRIVATE NOTES TEST: 210 has not run (or was rolled back)'; end if;
  select array_agg(z.id order by z.id) into s from (select p.id from public.profiles p
    where nullif(p.username, '') is not null and not p.is_admin
      and not exists (select 1 from public.kl_notes q where q.owner = p.id)
      and not exists (select 1 from public.kl_reports q where q.reporter = p.id)
      and not exists (select 1 from public.kl_social_standing q where q.user_id = p.id)
      and not exists (select 1 from public.blocked_users q where p.id in (q.blocker_id, q.blocked_id)) order by p.id limit 7) z;
  if coalesce(cardinality(s), 0) < 7 then raise exception 'PRIVATE NOTES TEST: needs 7 free students'; end if;
  select id into adm from public.profiles where is_admin order by id limit 1;
  if adm is null then raise exception 'PRIVATE NOTES TEST: needs one admin account'; end if;
  update public.profiles set created_at = now() - interval '30 days' where id = any(s);
  execute $f$create function pg_temp.act(p uuid, p_guest boolean default false) returns void language plpgsql as
    'begin perform set_config(''request.jwt.claims'', json_build_object(''sub'', p, ''role'', ''authenticated'', ''is_anonymous'', p_guest)::text, true);
           perform set_config(''request.jwt.claim.sub'', p::text, true); end'$f$;
  -- the photos of a draft arrive (test only, without the Worker)
  execute $f$create function pg_temp.up(p uuid, p_note uuid) returns void language plpgsql as
    'declare g record; h text; begin
       for g in select id from public.kl_note_pages where note_id = p_note loop h := encode(sha256(convert_to(g.id::text, ''UTF8'')), ''hex'');
         perform public.media_claim(p, g.id, h, 1000); perform public.media_stored(p, g.id, h); end loop; end'$f$;
  -- the 15-minute round, only the photos of the test students
  execute $f$create function pg_temp.round(p uuid[]) returns jsonb language sql as
    'select coalesce(jsonb_agg(f), ''[]'') from jsonb_array_elements(public.media_check_claim(null, null, 10) -> ''files'') f
      where exists (select 1 from public.kl_note_pages g join public.kl_notes n on n.id = g.note_id where g.id = (f ->> ''id'')::uuid and n.owner = any(p))'$f$;
  update public.app_config set value = '1000000'::jsonb where key = 'social.ai_day_limit';
  update public.kl_photo_check_days set stopped = false;
  update public.kl_photo_checks set next_at = now() + interval '1 day' where state = 'waiting';
  update public.kl_private_checks set next_at = now() + interval '1 day' where state = 'waiting';
  update public.app_config set value = 'true'::jsonb where key = 'social_notes';
  update public.app_config set value = 'false'::jsonb where key in ('social_notes_public', 'social_check_private', 'social_desk');

  -- T1: the rules must still be accepted before the first PRIVATE note
  update public.app_config set value = to_jsonb(public._terms_version() + 1) where key = 'social.terms_version';
  perform pg_temp.act(s[1]);
  if public.note_begin(a, 'svt', false, one) ->> 'error' is distinct from 'terms' then raise exception 'PRIVATE NOTES TEST T1 FAILED'; end if;
  insert into public.kl_social_terms (user_id, version) select q.id, public._terms_version() from unnest(s) q(id) on conflict do nothing;
  v_ok := v_ok + 1;

  -- T2: closed: the server refuses public, for a new note and for an old one, called by a real student role
  execute 'set local role authenticated';
  r := public.note_begin(a, 'svt', true, one); r2 := public.note_begin(a, 'svt', false, one);
  execute 'reset role';
  if r ->> 'error' is distinct from 'public_off' or not (r2 ->> 'ok')::boolean then raise exception 'PRIVATE NOTES TEST T2 FAILED: % %', r, r2; end if;
  if public.note_set_public(a, true) ->> 'error' is distinct from 'public_off' then raise exception 'PRIVATE NOTES TEST T2 FAILED: draft'; end if;
  perform pg_temp.up(s[1], a); r := public.note_publish(a);
  if r is distinct from '{"ok": true, "public": false, "check": "none", "page": null}'::jsonb then raise exception 'PRIVATE NOTES TEST T2 FAILED: %', r; end if;
  if public.note_set_public(a, true) ->> 'error' is distinct from 'public_off' or not (public.note_set_public(a, false) ->> 'ok')::boolean
     or exists (select 1 from public.kl_photo_checks where item_id = a) then raise exception 'PRIVATE NOTES TEST T2 FAILED: live'; end if;
  v_ok := v_ok + 1;

  -- T3: my library works; the photo is mine only, not even for the admin
  r := public.notes_folders(); r2 := public.notes_folder('svt');
  if (r ->> 'total')::int is distinct from 1 or r2 #>> '{notes,0,id}' is distinct from a::text or public.media_read(s[1], jsonb_build_array(jsonb_build_object('k', 'note', 'id', a, 'p', 1))) = '[null]'::jsonb
     or public.media_read(s[2], jsonb_build_array(jsonb_build_object('k', 'note', 'id', a, 'p', 1))) is distinct from '[null]'::jsonb
     or public.media_read(adm, jsonb_build_array(jsonb_build_object('k', 'note', 'id', a, 'p', 1))) is distinct from '[null]'::jsonb then raise exception 'PRIVATE NOTES TEST T3 FAILED: % %', r, r2; end if;
  if public.feed_notes() ->> 'error' is distinct from 'off' or public.notes_home() ->> 'error' is distinct from 'off' then raise exception 'PRIVATE NOTES TEST T3 FAILED: feed'; end if;
  v_ok := v_ok + 1;

  -- T4: a public draft made while it was open is saved private after closing
  update public.app_config set value = 'true'::jsonb where key = 'social_notes_public';
  y := gen_random_uuid(); r := public.note_begin(y, 'maths', true, one); perform pg_temp.up(s[1], y);
  update public.app_config set value = 'false'::jsonb where key = 'social_notes_public';
  r2 := public.note_publish(y);
  if not (r ->> 'ok')::boolean or r2 ->> 'check' is distinct from 'none' or (r2 ->> 'public')::boolean or exists (select 1 from public.kl_photo_checks where item_id = y) then
    raise exception 'PRIVATE NOTES TEST T4 FAILED: % %', r, r2; end if;
  v_ok := v_ok + 1;

  -- T5: open: public works like in 204 (after the full check); closing hides it from the others at once, the owner keeps it; opening shows it again
  update public.app_config set value = 'true'::jsonb where key = 'social_notes_public';
  perform pg_temp.act(s[2]); r := public.note_begin(b, 'svt', true, one); perform pg_temp.up(s[2], b); r := public.note_publish(b);
  if r ->> 'check' is distinct from 'pending' then raise exception 'PRIVATE NOTES TEST T5 FAILED: %', r; end if;
  r := public.media_check_claim(s[2], b, 10);
  if jsonb_array_length(r -> 'files') is distinct from 1 or r #> '{files,0}' ? 'only' then raise exception 'PRIVATE NOTES TEST T5 FAILED: claim'; end if;
  perform public.media_check_done(jsonb_build_array(jsonb_build_object('id', r #>> '{files,0,id}', 'nudity', false, 'face', false, 'personal_info', false, 'unsure', false, 'neurons', 5)));
  perform pg_temp.act(s[3]);
  if not (public.note_open(b) ->> 'ok')::boolean then raise exception 'PRIVATE NOTES TEST T5 FAILED: open'; end if;
  update public.app_config set value = 'false'::jsonb where key = 'social_notes_public';
  if public.note_open(b) ->> 'error' is distinct from 'not_found' or public.react_item('note', b, 'fire') ->> 'error' is distinct from 'not_found'
     or public.media_read(s[3], jsonb_build_array(jsonb_build_object('k', 'note', 'id', b, 'p', 1))) is distinct from '[null]'::jsonb then raise exception 'PRIVATE NOTES TEST T5 FAILED: closed'; end if;
  perform pg_temp.act(s[2]);
  if not (public.note_open(b) ->> 'ok')::boolean then raise exception 'PRIVATE NOTES TEST T5 FAILED: owner'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'social_notes_public';
  perform pg_temp.act(s[3]);
  if not (public.note_open(b) ->> 'ok')::boolean then raise exception 'PRIVATE NOTES TEST T5 FAILED: open again'; end if;
  v_ok := v_ok + 1;

  -- T6: reports of accounts younger than 3 days (and of guests) never hide a note; they are stored and the admin sees them
  update public.profiles set created_at = now() - interval '2 days 23 hours' where id in (s[3], s[4], s[5]);
  foreach y in array array[s[3], s[4], s[5]] loop perform pg_temp.act(y); r := public.report_item('note', b, 'face');
    if not (r ->> 'ok')::boolean then raise exception 'PRIVATE NOTES TEST T6 FAILED: %', r; end if; end loop;
  perform pg_temp.act(s[6], true);
  if public.report_item('note', b, 'face') ->> 'error' is distinct from 'guest' then raise exception 'PRIVATE NOTES TEST T6 FAILED: guest'; end if;
  select count(*) into alerts from public.kl_social_alerts where item_id = b;
  if (select count(*) from public.kl_reports where item_id = b) <> 3 or (select state from public.kl_notes where id = b) is distinct from 'live' or alerts <> 0 then
    raise exception 'PRIVATE NOTES TEST T6 FAILED: hidden by new accounts'; end if;
  perform pg_temp.act(adm); r := public.admin_reports_list();
  if not exists (select 1 from jsonb_array_elements(r -> 'items') q where q ->> 'id' = b::text and (q ->> 'reports')::int = 3) then raise exception 'PRIVATE NOTES TEST T6 FAILED: list'; end if;
  v_ok := v_ok + 1;

  -- T7: they do not count later either (their age at the moment of the report decides); 3 older accounts hide it
  update public.profiles set created_at = now() - interval '30 days' where id in (s[6], s[7], s[1]);
  foreach y in array array[s[6], s[7]] loop perform pg_temp.act(y); perform public.report_item('note', b, 'name'); end loop;
  if (select state from public.kl_notes where id = b) is distinct from 'live' then raise exception 'PRIVATE NOTES TEST T7 FAILED: 2 of 3'; end if;
  perform pg_temp.act(s[1]); perform public.report_item('note', b, 'name');
  if (select state from public.kl_notes where id = b) is distinct from 'hidden' or (select max(reports) from public.kl_social_alerts where item_id = b) is distinct from 3 then
    raise exception 'PRIVATE NOTES TEST T7 FAILED: third'; end if;
  v_ok := v_ok + 1;
  update public.app_config set value = 'false'::jsonb where key = 'social_notes_public';

  update public.profiles set created_at = now() - interval '30 days' where id = s[4];

  -- T8: the check of private photos is OFF: nothing private is asked, nothing is written
  r := pg_temp.round(s);
  if r <> '[]'::jsonb or exists (select 1 from public.kl_private_checks where owner = any(s)) then raise exception 'PRIVATE NOTES TEST T8 FAILED: %', r; end if;
  if has_table_privilege('authenticated', 'public.kl_private_checks', 'select, insert, update, delete') or has_table_privilege('anon', 'public.kl_private_checks', 'select')
     or has_function_privilege('authenticated', 'public.media_check_claim(uuid, uuid, int)', 'execute') then raise exception 'PRIVATE NOTES TEST T8 FAILED: rights'; end if;
  v_ok := v_ok + 1;

  -- T9: ON (here only for test students): 5 private photos are asked, each once and only about nudity
  update public.app_config set value = jsonb_build_array(s[4]::text) where key = 'social_check_private';
  perform pg_temp.act(s[4]); y := gen_random_uuid(); perform public.note_begin(y, 'svt', false, '[[8, 8], [8, 8], [8, 8], [8, 8], [8, 8]]'); perform pg_temp.up(s[4], y); perform public.note_publish(y);
  r := pg_temp.round(s); r2 := pg_temp.round(s);
  if jsonb_array_length(r) <> 5 or exists (select 1 from jsonb_array_elements(r) q where q ->> 'only' is distinct from 'nudity' or q ->> 'key' not like 'social/notes/%') or r2 <> '[]'::jsonb
     or exists (select 1 from public.kl_private_checks where owner = s[1]) then raise exception 'PRIVATE NOTES TEST T9 FAILED: % %', r, r2; end if;
  v_ok := v_ok + 1;

  -- T10: clean, nudity, unsure, half an answer, no answer. A flagged photo stays with the student: nothing hidden, sent or deleted
  select count(*) into dels from public.kl_media_deletes; select count(*) into alerts from public.kl_social_alerts;
  perform public.media_check_done(jsonb_build_array(
    jsonb_build_object('id', r #>> '{0,id}', 'only', 'nudity', 'nudity', false, 'unsure', false, 'neurons', 5),
    jsonb_build_object('id', r #>> '{1,id}', 'only', 'nudity', 'nudity', true, 'unsure', false, 'neurons', 5),
    jsonb_build_object('id', r #>> '{2,id}', 'only', 'nudity', 'nudity', false, 'unsure', true, 'neurons', 5),
    jsonb_build_object('id', r #>> '{3,id}', 'only', 'nudity', 'nudity', false, 'neurons', 5),
    jsonb_build_object('id', r #>> '{4,id}', 'only', 'nudity', 'error', 'failed')));
  select string_agg(q.state || ':' || coalesce(array_to_string(q.why, ','), '-'), ' ' order by x.ord) into e
    from jsonb_array_elements(r) with ordinality x(v, ord) join public.kl_private_checks q on q.id = (x.v ->> 'id')::uuid;
  if e is distinct from 'clean:- flagged:nudity flagged:unsure flagged:unsure waiting:-' then raise exception 'PRIVATE NOTES TEST T10 FAILED: %', e; end if;
  r2 := public.note_open(y);
  if not (r2 ->> 'ok')::boolean or r2 #>> '{note,check}' is distinct from 'none' or r2::text ~ 'nudity|flagged' or (select state from public.kl_notes where id = y) is distinct from 'live'
     or (select count(*) from jsonb_array_elements(public.media_read(s[4], (select jsonb_agg(jsonb_build_object('k', 'note', 'id', y, 'p', q)) from generate_series(1, 5) q))) f where f <> 'null'::jsonb) <> 5
     or (select count(*) from public.kl_media_deletes) <> dels or (select count(*) from public.kl_social_alerts) <> alerts then raise exception 'PRIVATE NOTES TEST T10 FAILED: touched'; end if;
  r2 := public.media_check_report() -> 'private';
  if (r2 ->> 'nudity')::int < 1 or (r2 ->> 'unsure')::int < 2 or (r2 ->> 'waiting')::int < 1 then raise exception 'PRIVATE NOTES TEST T10 FAILED: report %', r2; end if;
  v_ok := v_ok + 1;

  -- T11: an answer about nudity only is NEVER the full check. All pages "clean" for nudity: public still waits for the four questions
  y := gen_random_uuid(); perform public.note_begin(y, 'maths', false, one); perform pg_temp.up(s[4], y); perform public.note_publish(y);
  r := pg_temp.round(s); select id into pg from public.kl_note_pages where note_id = y;
  perform public.media_check_done(jsonb_build_array(jsonb_build_object('id', pg, 'only', 'nudity', 'nudity', false, 'unsure', false, 'neurons', 5)));
  if (select state from public.kl_private_checks where id = pg) is distinct from 'clean' then raise exception 'PRIVATE NOTES TEST T11 FAILED: private'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'social_notes_public';
  r := public.note_set_public(y, true);
  if r ->> 'check' is distinct from 'pending' or (r ->> 'public')::boolean then raise exception 'PRIVATE NOTES TEST T11 FAILED: %', r; end if;
  r2 := public.media_check_claim(s[4], y, 10);
  perform public.media_check_done(jsonb_build_array(jsonb_build_object('id', pg, 'only', 'nudity', 'nudity', false, 'unsure', false, 'neurons', 5)));
  if (select is_public from public.kl_notes where id = y) or r2 #> '{files,0}' ? 'only' then raise exception 'PRIVATE NOTES TEST T11 FAILED: public without the full check'; end if;
  perform public.media_check_done(jsonb_build_array(jsonb_build_object('id', pg, 'nudity', false, 'face', false, 'personal_info', false, 'unsure', false, 'neurons', 5)));
  if not (select is_public from public.kl_notes where id = y) then raise exception 'PRIVATE NOTES TEST T11 FAILED: full check'; end if;
  update public.app_config set value = 'false'::jsonb where key = 'social_notes_public';
  v_ok := v_ok + 1;

  -- T12: a deleted note is not asked any more; the limit of the day holds; a deleted page takes its answer with it
  y := gen_random_uuid(); perform public.note_begin(y, 'english', false, one); perform pg_temp.up(s[4], y); perform public.note_publish(y);
  select id into pg from public.kl_note_pages where note_id = y;
  update public.app_config set value = '0'::jsonb where key = 'social.ai_day_limit';
  if pg_temp.round(s) <> '[]'::jsonb then raise exception 'PRIVATE NOTES TEST T12 FAILED: limit'; end if;
  -- while something public is open, private photos stop at half of the day: 60 of 100 used = none; closed = asked
  update public.app_config set value = '100'::jsonb where key = 'social.ai_day_limit';
  update public.kl_photo_check_days set neurons = 60 where day = v_day;
  update public.app_config set value = 'true'::jsonb where key = 'social_notes_public';
  if pg_temp.round(s) <> '[]'::jsonb then raise exception 'PRIVATE NOTES TEST T12 FAILED: half'; end if;
  update public.app_config set value = 'false'::jsonb where key = 'social_notes_public';
  if not exists (select 1 from jsonb_array_elements(pg_temp.round(s)) q where q ->> 'id' = pg::text) then raise exception 'PRIVATE NOTES TEST T12 FAILED: rest'; end if;
  update public.kl_private_checks set next_at = now() where id = pg;
  update public.app_config set value = '1000000'::jsonb where key = 'social.ai_day_limit';
  insert into public.kl_private_checks (id, item_id, owner) values (pg, y, s[4]) on conflict do nothing;
  perform public.note_delete(y);
  r := pg_temp.round(s);          -- own statement: the next one must see the change
  if exists (select 1 from jsonb_array_elements(r) q where q ->> 'id' = pg::text) or (select state from public.kl_private_checks where id = pg) is distinct from 'stopped' then
    raise exception 'PRIVATE NOTES TEST T12 FAILED: deleted'; end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.kl_private_checks'::regclass and contype = 'f' and confdeltype = 'c' and confrelid = 'public.kl_note_pages'::regclass) then
    raise exception 'PRIVATE NOTES TEST T12 FAILED: cascade'; end if;
  v_ok := v_ok + 1;
  raise exception 'PRIVATE NOTES TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

---

# c) SQL 213 + 214: TM technology 3016-3019, option asked once

Creates the 4 modules and stores the one option of each TM student. It changes my_module_ids(), which decides the subjects of EVERY student: one extra condition, only about ids 3016-3019. Please look at that function first.

## 213_TM_TECHNOLOGY.sql
Good answer: `modules = 4, names = 4, rights_ok = true, list_updated = true, ready = true`

```sql
-- 213_TM_TECHNOLOGY.sql  (founder 25 Dec 2026; advisor: ask the option once)
--
-- What it does (no DROP, nothing deleted, no lesson touched):
--   1) study_modules 3016 civil, 3017 electrical, 3018 mechanical, 3019 process: owned by TM (speciality 76), same
--      domain / year / semester as TM maths 3015 (file 143 kept these ids free), and their names in kl_module_meta.
--   2) New closed table kl_tech_options: the option each TM student chose (one row per student; deleted with the account).
--   3) get_my_tech_option() / set_my_tech_option(option): the app asks ONCE; the student can change it later in settings.
--   4) my_module_ids(): ONE extra condition. 3016-3019 are in a student's list only when it is the option they chose.
--      Test accounts (content_v2_testers) see all four. Every other module: exactly as today.
-- Students see NOTHING yet: the modules have no published lesson, and V2 lessons are read by test accounts only.
-- STOPS (changes nothing) if 143 has not run, MTM is not 76, an id 3016-3019 is used by something else, or
-- my_module_ids() is not the known text. Safe to run twice.
-- Test: 214_TEST_TM_TECHNOLOGY.sql. Rollback: 213_ROLLBACK_TM_TECHNOLOGY.sql.
-- Expected result: modules = 4 | names = 4 | rights_ok = true | list_updated = true | ready = true
begin;
set local lock_timeout = '5s';

do $chk$
declare h text; v_bad text;
begin
  if to_regclass('public.content_v2_log') is null or to_regclass('public.content_v2_testers') is null
     or not exists (select 1 from public.study_modules where id = 3015 and speciality_id = 76) then
    raise exception '213 STOPPED: run 139 to 143 first. Nothing changed.'; end if;
  if (select speciality_id from public.kl_bac_streams where code = 'MTM') is distinct from 76 then
    raise exception '213 STOPPED: stream MTM is not speciality 76. Nothing changed. Send this line to Claude.'; end if;
  select string_agg(m.id || ' = "' || coalesce(m.name, '') || '"', ', ') into v_bad from public.study_modules m
   where m.id between 3016 and 3019 and not (m.speciality_id = 76 and m.university_id is null and m.name like 'TECH%');
  if v_bad is not null then raise exception '213 STOPPED: id already used in production (%). Nothing changed. Send this line to Claude.', v_bad; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids';
  if h is distinct from 'fa6b73dde95ffdf8495d22c8daf17beb' and h is distinct from 'f47468e5c5c237afbefd40813eb05137' then
    raise exception '213 STOPPED: my_module_ids is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;

create table if not exists public.kl_tech_options (
  user_id    uuid primary key references public.profiles(id) on delete cascade,
  option     text not null check (option in ('civil', 'electrical', 'mechanical', 'process')),
  module_id  bigint not null references public.study_modules(id),
  chosen_at  timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.kl_tech_options enable row level security;      -- no policy: functions only
revoke all on public.kl_tech_options from public, anon, authenticated;
grant all on public.kl_tech_options to service_role;

do $m$
declare r record; n int;
begin
  for r in select * from (values
      (3016::bigint, 'TECH_CIVIL',      '{"ar":"التكنولوجيا: هندسة مدنية","fr":"Technologie : génie civil","en":"Technology: civil engineering"}'::jsonb),
      (3017::bigint, 'TECH_ELECTRICAL', '{"ar":"التكنولوجيا: هندسة كهربائية","fr":"Technologie : génie électrique","en":"Technology: electrical engineering"}'::jsonb),
      (3018::bigint, 'TECH_MECHANICAL', '{"ar":"التكنولوجيا: هندسة ميكانيكية","fr":"Technologie : génie mécanique","en":"Technology: mechanical engineering"}'::jsonb),
      (3019::bigint, 'TECH_PROCESS',    '{"ar":"التكنولوجيا: هندسة الطرائق","fr":"Technologie : génie des procédés","en":"Technology: process engineering"}'::jsonb)) as t(id, code, names) loop
    insert into public.study_modules (id, domain_id, speciality_id, university_id, academic_year, semester, ue_category, name)
    select r.id, s.domain_id, 76, null, s.academic_year, s.semester, s.ue_category, r.code from public.study_modules s where s.id = 3015
    on conflict (id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail) values ('213', 'study_module', jsonb_build_object('module_id', r.id)); end if;
    insert into public.kl_module_meta (module_id, name_i18n, display_name, icon, color)
    values (r.id, r.names, r.names ->> 'fr', null, '#5F7A1A') on conflict (module_id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail) values ('213', 'module_meta', jsonb_build_object('module_id', r.id)); end if;
  end loop;
end $m$;

create or replace function public.my_module_ids()
 returns setof bigint
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select m.id
  from public.profiles p
  join public.specialities s on s.id = p.speciality_id
  join public.study_modules m
    on m.academic_year = p.academic_year
   and (m.speciality_id = p.speciality_id
        or (m.speciality_id is null and m.domain_id = s.domain_id)
        or exists (select 1 from public.kl_module_links ml where ml.module_id = m.id and ml.speciality_id = p.speciality_id))
   and (m.university_id is null or m.university_id = p.university_id)
  where p.id = auth.uid()
    and not exists (select 1 from public.kl_module_hidden h where h.module_id = m.id)
    -- 213: technology 3016-3019 = only the option the student chose (test accounts see all four)
    and (m.id not between 3016 and 3019
         or exists (select 1 from public.kl_tech_options o where o.user_id = p.id and o.module_id = m.id)
         or exists (select 1 from public.content_v2_testers t where t.user_id = p.id))
$function$;

create or replace function public.get_my_tech_option()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare uid uuid := auth.uid(); v_tm boolean; v_opt text;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  v_tm := exists (select 1 from public.profiles p where p.id = uid and p.speciality_id = 76 and p.academic_year = '3AS');
  if v_tm then select o.option into v_opt from public.kl_tech_options o where o.user_id = uid; end if;
  -- asked only when at least one technology module is really open for students
  return jsonb_build_object('tm', v_tm, 'option', v_opt, 'options', jsonb_build_array('civil', 'electrical', 'mechanical', 'process'),
    'needed', v_tm and v_opt is null and (
       exists (select 1 from public.content_v2_releases r where r.module_id between 3016 and 3019 and r.state = 'live')
       or exists (select 1 from public.content_v2_testers t where t.user_id = uid)));
end $f$;

create or replace function public.set_my_tech_option(p_option text)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); v_mod bigint;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  v_mod := case p_option when 'civil' then 3016 when 'electrical' then 3017 when 'mechanical' then 3018 when 'process' then 3019 end;
  if v_mod is null then return jsonb_build_object('ok', false, 'error', 'bad_option'); end if;
  if not exists (select 1 from public.profiles p where p.id = uid and p.speciality_id = 76 and p.academic_year = '3AS') then
    return jsonb_build_object('ok', false, 'error', 'not_tm'); end if;
  insert into public.kl_tech_options (user_id, option, module_id) values (uid, p_option, v_mod)
  on conflict (user_id) do update set option = excluded.option, module_id = excluded.module_id, updated_at = now();
  return jsonb_build_object('ok', true, 'option', p_option);
end $f$;
revoke all on function public.get_my_tech_option(), public.set_my_tech_option(text) from public, anon;
grant execute on function public.get_my_tech_option(), public.set_my_tech_option(text) to authenticated;

commit;

select x.*, (x.modules = 4 and x.names = 4 and x.rights_ok and x.list_updated) as ready from (select
  (select count(*) from public.study_modules where id between 3016 and 3019 and speciality_id = 76) as modules,
  (select count(*) from public.kl_module_meta where module_id between 3016 and 3019) as names,
  (not has_table_privilege('authenticated', 'public.kl_tech_options', 'select')
   and has_function_privilege('authenticated', 'public.set_my_tech_option(text)', 'execute')
   and not has_function_privilege('anon', 'public.set_my_tech_option(text)', 'execute')) as rights_ok,
  (select md5(replace(prosrc, chr(13), '')) = 'f47468e5c5c237afbefd40813eb05137' from pg_proc where proname = 'my_module_ids' and pronamespace = 'public'::regnamespace) as list_updated) x;
```

## 214_TEST_TM_TECHNOLOGY.sql
Good answer: `ALL 9 PASSED`

```sql
-- 214_TEST_TM_TECHNOLOGY.sql - run AFTER 213. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "TM TECHNOLOGY TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u_tm uuid; u_se uuid; r jsonb; a bigint[]; b bigint[]; blocked boolean;
begin
  if (select count(*) from public.study_modules where id between 3016 and 3019 and speciality_id = 76 and university_id is null) <> 4
     or (select count(*) from public.kl_module_meta where module_id between 3016 and 3019) <> 4 then
    raise exception 'TM TECHNOLOGY TEST T1 FAILED: 213 has not run'; end if;
  v_ok := v_ok + 1;
  select id into u_tm from public.profiles where speciality_id = 76 and academic_year = '3AS'
     and not exists (select 1 from public.content_v2_testers t where t.user_id = profiles.id) order by id limit 1;
  if u_tm is null then
    select id into u_tm from public.profiles where not exists (select 1 from public.content_v2_testers t where t.user_id = profiles.id) order by id limit 1;
    update public.profiles set speciality_id = 76, academic_year = '3AS' where id = u_tm;
  end if;
  delete from public.kl_tech_options where user_id = u_tm;   -- inside this rolled-back test only
  perform set_config('request.jwt.claims', json_build_object('sub', u_tm, 'role', 'authenticated')::text, true);
  a := array(select public.my_module_ids() order by 1);
  if exists (select 1 from unnest(a) x where x between 3016 and 3019) then raise exception 'TM TECHNOLOGY TEST T2 FAILED: option shown before the choice'; end if;
  if not (3015 = any(a)) then raise exception 'TM TECHNOLOGY TEST T2 FAILED: TM maths missing'; end if;
  v_ok := v_ok + 1;
  -- the app asks only when a technology module is open for students
  update public.content_v2_releases set state = 'draft' where module_id between 3016 and 3019;
  if (public.get_my_tech_option() ->> 'needed')::boolean then raise exception 'TM TECHNOLOGY TEST T3 FAILED: asked before anything is open'; end if;
  insert into public.content_v2_releases (module_id, state) values (3017, 'live') on conflict (module_id) do update set state = 'live';
  if not (public.get_my_tech_option() ->> 'needed')::boolean then raise exception 'TM TECHNOLOGY TEST T3 FAILED: not asked'; end if;
  v_ok := v_ok + 1;
  r := public.set_my_tech_option('electrical');
  b := array(select public.my_module_ids() order by 1);
  if r ->> 'ok' <> 'true' or b is distinct from array(select x from unnest(a || 3017::bigint) x order by 1) then raise exception 'TM TECHNOLOGY TEST T4 FAILED: % %', r, b; end if;
  if (public.get_my_tech_option() ->> 'needed')::boolean then raise exception 'TM TECHNOLOGY TEST T4 FAILED: asked twice'; end if;
  v_ok := v_ok + 1;
  perform public.set_my_tech_option('process');
  b := array(select public.my_module_ids() order by 1);
  if 3017 = any(b) or not (3019 = any(b)) or (select count(*) from public.kl_tech_options where user_id = u_tm) <> 1 then raise exception 'TM TECHNOLOGY TEST T5 FAILED: change'; end if;
  v_ok := v_ok + 1;
  if public.set_my_tech_option('chemistry') ->> 'error' <> 'bad_option' or public.set_my_tech_option(null) ->> 'error' <> 'bad_option' then raise exception 'TM TECHNOLOGY TEST T6 FAILED'; end if;
  v_ok := v_ok + 1;
  -- another stream: nothing changes, and it cannot choose
  select id into u_se from public.profiles where speciality_id = 74 and academic_year = '3AS' and id <> u_tm
     and not exists (select 1 from public.content_v2_testers t where t.user_id = profiles.id) order by id limit 1;
  if u_se is not null then
    perform set_config('request.jwt.claims', json_build_object('sub', u_se, 'role', 'authenticated')::text, true);
    if public.set_my_tech_option('civil') ->> 'error' <> 'not_tm' or (public.get_my_tech_option() ->> 'needed')::boolean
       or exists (select 1 from public.my_module_ids() x where x between 3016 and 3019) or not (3004 in (select public.my_module_ids())) then
      raise exception 'TM TECHNOLOGY TEST T7 FAILED'; end if;
  end if;
  v_ok := v_ok + 1;
  -- a test account sees all four without choosing
  perform set_config('request.jwt.claims', json_build_object('sub', u_tm, 'role', 'authenticated')::text, true);
  delete from public.kl_tech_options where user_id = u_tm;
  insert into public.content_v2_testers (user_id, note) values (u_tm, 'test 214');
  if (select count(*) from public.my_module_ids() x where x between 3016 and 3019) <> 4 then raise exception 'TM TECHNOLOGY TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;
  blocked := false;
  begin set local role authenticated; perform 1 from public.kl_tech_options limit 1;
  exception when insufficient_privilege then blocked := true; end;
  reset role;
  if not blocked then raise exception 'TM TECHNOLOGY TEST T9 FAILED: a student can read the choices'; end if;
  v_ok := v_ok + 1;
  raise exception 'TM TECHNOLOGY TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

---

# d) SQL 215 + 216: GE prepared, hidden

Creates 3021 accounting, 3022 economics, 3023 maths, 3024 law and links the shared subjects. GE stays "coming soon".

## 215_GE_HIDDEN.sql
Good answer: `modules = 4, names = 4, shared_links = 5, ge_open = false, ready = true`

```sql
-- 215_GE_HIDDEN.sql  (founder 25 Dec 2026: GE prepared, HIDDEN as "coming soon")
--
-- What it does (no DROP, nothing deleted, no lesson touched):
--   1) study_modules 3021 accounting, 3022 economics, 3023 maths, 3024 law: owned by GE (speciality 77), same domain /
--      year / semester as SE maths 3004, and their names in kl_module_meta.
--   2) Links the shared subjects to GE: History-Geography 3005 and English 3007.
--      Already linked before: Arabic 3008 + French 3009 (file 145), philosophy 3020 (file 143).
--   3) kl_offers: makes sure a GE line exists and is OFF. GE stays "Soon" in onboarding: nobody can pick it.
--   4) The id sequence moves to at least 3024.
-- Opening GE later = its own small file (kl_offers on), only when the founder says so.
-- French and philosophy stay in GE: ministry decision no. 36 of 9 Sept 2026 cancelled decision no. 20 of 28 July 2026.
-- STOPS (changes nothing) if 143 / 145 have not run, GE is not 77, GE is already open, or an id 3021-3024 is used.
-- Safe to run twice. Test: 216_TEST_GE_HIDDEN.sql. Rollback: 215_ROLLBACK_GE_HIDDEN.sql.
-- Expected result: modules = 4 | names = 4 | shared_links = 5 | ge_open = false | ready = true (ge_accounts = information)
begin;
set local lock_timeout = '5s';

do $chk$
declare v_bad text;
begin
  if to_regclass('public.content_v2_log') is null then raise exception '215 STOPPED: run 139 first. Nothing changed.'; end if;
  if (select speciality_id from public.kl_bac_streams where code = 'GE') is distinct from 77 then
    raise exception '215 STOPPED: stream GE is not speciality 77. Nothing changed. Send this line to Claude.'; end if;
  if (select count(*) from public.kl_module_links where speciality_id = 77 and module_id in (3008, 3009, 3020)) <> 3 then
    raise exception '215 STOPPED: run 143 and 145 first. Nothing changed.'; end if;
  if (select count(*) from public.study_modules where id in (3004, 3005, 3007)) <> 3 then
    raise exception '215 STOPPED: module 3004, 3005 or 3007 missing. Nothing changed.'; end if;
  if exists (select 1 from public.kl_offers where speciality_id = 77 and enabled) then
    raise exception '215 STOPPED: GE is already open in onboarding. Nothing changed. Send this line to Claude.'; end if;
  select string_agg(m.id || ' = "' || coalesce(m.name, '') || '"', ', ') into v_bad from public.study_modules m
   where m.id between 3021 and 3024 and not (m.speciality_id = 77 and m.university_id is null and m.name like 'GE\_%');
  if v_bad is not null then raise exception '215 STOPPED: id already used in production (%). Nothing changed. Send this line to Claude.', v_bad; end if;
end $chk$;

do $m$
declare r record; n int; x bigint;
begin
  for r in select * from (values
      (3021::bigint, 'GE_ACCOUNTING', '{"ar":"التسيير المحاسبي والمالي","fr":"Gestion comptable et financière","en":"Accounting and finance"}'::jsonb, '#1F7A5C'),
      (3022::bigint, 'GE_ECONOMICS',  '{"ar":"الاقتصاد والمناجمنت","fr":"Économie et management","en":"Economics and management"}'::jsonb, '#B5651D'),
      (3023::bigint, 'GE_MATH',       '{"ar":"الرياضيات","fr":"Mathématiques","en":"Mathematics"}'::jsonb, null),
      (3024::bigint, 'GE_LAW',        '{"ar":"القانون","fr":"Droit","en":"Law"}'::jsonb, '#7A3B4F')) as t(id, code, names, color) loop
    insert into public.study_modules (id, domain_id, speciality_id, university_id, academic_year, semester, ue_category, name)
    select r.id, s.domain_id, 77, null, s.academic_year, s.semester, s.ue_category, r.code from public.study_modules s where s.id = 3004
    on conflict (id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail) values ('215', 'study_module', jsonb_build_object('module_id', r.id)); end if;
    insert into public.kl_module_meta (module_id, name_i18n, display_name, icon, color)
    select r.id, r.names, r.names ->> 'fr', case when r.id = 3023 then mm.icon end, coalesce(r.color, mm.color)
      from (select 1) one left join public.kl_module_meta mm on mm.module_id = 3004
    on conflict (module_id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail) values ('215', 'module_meta', jsonb_build_object('module_id', r.id)); end if;
  end loop;
  foreach x in array array[3005, 3007]::bigint[] loop
    if not exists (select 1 from public.kl_module_links where module_id = x and speciality_id = 77) then
      insert into public.kl_module_links (module_id, speciality_id) values (x, 77);
      insert into public.content_v2_log (file, action, detail) values ('215', 'module_link', jsonb_build_object('module_id', x, 'speciality_id', 77));
    end if;
  end loop;
  insert into public.kl_offers (speciality_id, year, enabled)
  select 77, '3AS', false where not exists (select 1 from public.kl_offers where speciality_id = 77 and year = '3AS');
  perform setval(pg_get_serial_sequence('public.study_modules', 'id'), greatest((select max(id) from public.study_modules), 3024,
                 (select last_value from public.study_modules_id_seq)));
end $m$;

commit;

select x.*, (x.modules = 4 and x.names = 4 and x.shared_links = 5 and not x.ge_open) as ready from (select
  (select count(*) from public.study_modules where id between 3021 and 3024 and speciality_id = 77) as modules,
  (select count(*) from public.kl_module_meta where module_id between 3021 and 3024) as names,
  (select count(*) from public.kl_module_links where speciality_id = 77 and module_id in (3005, 3007, 3008, 3009, 3020)) as shared_links,
  exists (select 1 from public.kl_offers where speciality_id = 77 and enabled) as ge_open,
  (select count(*) from public.profiles where speciality_id = 77) as ge_accounts) x;
```

## 216_TEST_GE_HIDDEN.sql
Good answer: `ALL 5 PASSED`

```sql
-- 216_TEST_GE_HIDDEN.sql - run AFTER 215. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "GE HIDDEN TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u_ge uuid; u_se uuid; a bigint[]; r jsonb;
begin
  if (select count(*) from public.study_modules where id between 3021 and 3024 and speciality_id = 77 and university_id is null) <> 4
     or (select count(*) from public.kl_module_meta where module_id between 3021 and 3024 and name_i18n ? 'ar' and name_i18n ? 'fr') <> 4
     or (select last_value from public.study_modules_id_seq) < 3024 then raise exception 'GE HIDDEN TEST T1 FAILED: 215 has not run'; end if;
  v_ok := v_ok + 1;
  if exists (select 1 from public.kl_offers where speciality_id = 77 and enabled)
     or not exists (select 1 from public.kl_offers where speciality_id = 77 and year = '3AS') then raise exception 'GE HIDDEN TEST T2 FAILED: GE is open'; end if;
  v_ok := v_ok + 1;
  select id into u_ge from public.profiles where speciality_id = 77 and academic_year = '3AS' order by id limit 1;
  if u_ge is null then
    select id into u_ge from public.profiles order by id limit 1;
    update public.profiles set speciality_id = 77, academic_year = '3AS', track = 'bac', bac_stream = 'ge' where id = u_ge;   -- rolled back
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u_ge, 'role', 'authenticated')::text, true);
  a := array(select public.my_module_ids());
  if not (a @> array[3005, 3007, 3008, 3009, 3020, 3021, 3022, 3023, 3024]::bigint[]) or 3004 = any(a) or 3006 = any(a) then
    raise exception 'GE HIDDEN TEST T3 FAILED: GE list %', a; end if;
  v_ok := v_ok + 1;
  r := public.get_my_catalog();
  if exists (select 1 from jsonb_array_elements(r -> 'modules') x where (x ->> 'id')::bigint between 3021 and 3024)
     and not exists (select 1 from public.learn_lessons where module_id between 3021 and 3024 and status = 'published') then
    raise exception 'GE HIDDEN TEST T4 FAILED: an empty GE subject is shown'; end if;
  v_ok := v_ok + 1;
  select id into u_se from public.profiles where speciality_id = 74 and academic_year = '3AS' and id <> u_ge order by id limit 1;
  if u_se is not null then
    perform set_config('request.jwt.claims', json_build_object('sub', u_se, 'role', 'authenticated')::text, true);
    if exists (select 1 from public.my_module_ids() x where x between 3020 and 3024) then raise exception 'GE HIDDEN TEST T5 FAILED: SE sees GE'; end if;
  end if;
  v_ok := v_ok + 1;
  raise exception 'GE HIDDEN TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

---

# e) SQL 217 + 218: Content V2 from the CDN, 0 / 5 / 25 / 100 %

Opens nothing: the percent stays 0. Later the founder runs ONE line per step: select public.content_v2_rollout(5); then 25, then 100. To close at once: select public.content_v2_rollout(0);

## 217_V2_CDN_ROLLOUT.sql
Good answer: `functions = 5, rights_ok = true, cdn_percent = 0, cdn_min_build = 22, old_percent = 0, ready = true`

```sql
-- 217_V2_CDN_ROLLOUT.sql  (founder + advisor 25 Dec 2026: Content V2 from the CDN, then 5 % -> 25 % -> 100 %)
--
-- Why: today V2 chapters are read from Supabase (0.1 to 1.4 MB each). For many students they must come from Cloudflare.
-- What it does (no DROP, nothing deleted, no lesson touched, NOTHING opens: the percent stays 0):
--   1) Two settings: cdn_percent = 0, cdn_min_build = 22 (only build 22+ can read V2 files from the CDN).
--   2) For our publish script only (service_role):
--        content_v2_export(module)            = list of chapters;  content_v2_export(module, chapter) = one chapter, the same
--                                               JSON as get_my_content_v2 gives a phone
--        content_v2_cdn_set(module, rev, path) = "the files of this version are online and checked"; 'null' path = off
--        content_v2_rollout(percent)           = 0, 5, 25 or 100 only; written in content_v2_log
--   3) For the app (build 22+): content_v2_index(build) = the modules this student may read, each with its CDN path.
--      A student gets a module only if: percent reached (same student always in the same group: 5 % stay inside 25 %),
--      build >= cdn_min_build, module state 'live', and its files are online. Test accounts always get everything.
-- get_my_content_v2 (builds 18 to 21) is NOT changed and its own percent stays 0: those builds keep V1 for students.
-- STOPS (changes nothing) if 139 / 141 have not run or get_my_content_v2 is not the known text. Safe to run twice (a percent
-- that was already raised is kept). Test: 218_TEST_V2_CDN_ROLLOUT.sql. Rollback: 217_ROLLBACK_V2_CDN_ROLLOUT.sql.
-- Expected result: functions = 5 | rights_ok = true | cdn_percent = 0 | cdn_min_build = 22 | old_percent = 0 | ready = true
begin;
set local lock_timeout = '5s';
do $chk$
declare h text;
begin
  if to_regclass('public.content_v2_releases') is null then raise exception '217 STOPPED: run 139 and 141 first. Nothing changed.'; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_content_v2';
  if h is distinct from 'd8c697d4f0fa9af50a6660b5f520e593' then
    raise exception '217 STOPPED: get_my_content_v2 is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;

insert into public.content_v2_settings (key, value) values ('cdn_percent', '0'::jsonb), ('cdn_min_build', '22'::jsonb) on conflict (key) do nothing;

-- one chapter, the same JSON as get_my_content_v2(module, chapter): text copied from file 141
create or replace function public._content_v2_chapter(p_module bigint, p_chapter text, p_rev integer, p_states text[])
returns jsonb language plpgsql stable security definer set search_path = public as $f$
begin
  return jsonb_build_object(
    'enabled', true, 'module_id', p_module, 'rev', p_rev, 'chapter', p_chapter,
    'lessons', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', l.id, 'ref', l.ref, 'v1_id', l.v1_id, 'position', l.position, 'state', l.v2_state,
        'unit', jsonb_build_object('ref', l.chapter_ref, 'number', l.unit_number, 'title', l.unit_title),
        'estimated_minutes', l.estimated_minutes,
        'i18n', coalesce((select jsonb_object_agg(li.lang, jsonb_build_object('title', li.title, 'summary', li.summary,
                                                                               'blocks', li.blocks))
                            from public.learn_lesson_i18n li where li.lesson_id = l.id), '{}'::jsonb),
        'cards', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', c.id, 'ref', c.ref, 'v1_id', c.v1_id, 'position', c.position, 'concept', c.concept,
            'difficulty', c.difficulty, 'card_kind', c.card_kind, 'skill_id', c.skill_id, 'qtype', c.qtype, 'figure', c.figure,
            'i18n', coalesce((select jsonb_object_agg(ci.lang, jsonb_build_object('front', ci.front, 'back', ci.back,
                                                                                   'explanation', ci.explanation))
                                from public.learn_card_i18n ci where ci.card_id = c.id), '{}'::jsonb))
            || jsonb_strip_nulls(jsonb_build_object('source', c.source, 'based_on', c.based_on))
            order by c.position, c.id)
          from public.learn_cards c where c.lesson_id = l.id and not c.hidden and c.v2_state <> 'v2_removed'), '[]'::jsonb),
        'questions', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', q.id, 'ref', q.ref, 'v1_id', q.v1_id, 'kind', q.kind, 'correct_index', q.correct_index,
            'position', q.position, 'concept', q.concept, 'difficulty', q.difficulty, 'skill_id', q.skill_id,
            'qtype', q.qtype, 'tgroup', q.tgroup, 'expected_time_s', q.expected_time_s,
            'figure', q.figure, 'option_figures', q.option_figures,
            'i18n', coalesce((select jsonb_object_agg(qi.lang, jsonb_build_object('prompt', qi.prompt, 'options', qi.options,
                                                                                   'explanation', qi.explanation))
                                from public.learn_question_i18n qi where qi.question_id = q.id), '{}'::jsonb))
            || jsonb_strip_nulls(jsonb_build_object('source', q.source, 'based_on', q.based_on))
            order by q.position, q.id)
          from public.learn_questions q where q.lesson_id = l.id and not q.hidden and q.v2_state <> 'v2_removed'), '[]'::jsonb)
      ) order by l.position, l.id)
      from public.learn_lessons l
      where l.module_id = p_module and l.chapter_ref = p_chapter and l.v2_state = any(p_states)), '[]'::jsonb),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object('kind', i.kind, 'ref', i.ref, 'v1_id', i.v1_id, 'position', i.position,
                                          'skill_id', i.skill_id, 'body', i.body) order by i.kind, i.position, i.ref)
      from public.content_v2_items i
      where i.module_id = p_module and i.chapter_ref = p_chapter and i.v2_state = any(p_states)), '[]'::jsonb),
    'skills', coalesce((
      select jsonb_agg(jsonb_build_object('skill_id', s.skill_id, 'position', s.position, 'name', s.name,
                                          'short_title', s.short_title, 'description', s.description,
                                          'prerequisites', to_jsonb(s.prerequisites), 'streams', to_jsonb(s.streams),
                                          'bac_priority', s.bac_priority) order by s.position, s.skill_id)
      from public.learn_skills s where s.module_id = p_module and s.chapter_ref = p_chapter), '[]'::jsonb));
end $f$;

create or replace function public.content_v2_export(p_module bigint, p_chapter text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare r public.content_v2_releases; v_states text[] := array['v2'];
begin
  select * into r from public.content_v2_releases x where x.module_id = p_module;
  if r.module_id is null then raise exception 'no_v2_release %', p_module; end if;
  if r.state = 'draft' then v_states := array['v2_draft', 'v2']; end if;
  if p_chapter is not null then return public._content_v2_chapter(p_module, p_chapter, r.rev, v_states); end if;
  return jsonb_build_object('module_id', p_module, 'rev', r.rev, 'state', r.state, 'counts', r.counts, 'chapters', coalesce((
    select jsonb_agg(c.ref order by c.ref) from (
      select l.chapter_ref as ref from public.learn_lessons l where l.module_id = p_module and l.v2_state = any(v_states)
      union select i.chapter_ref from public.content_v2_items i where i.module_id = p_module and i.v2_state = any(v_states)) c
     where c.ref is not null), '[]'::jsonb));
end $f$;

create or replace function public.content_v2_cdn_set(p_module bigint, p_rev integer, p_path text)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare r public.content_v2_releases;
begin
  select * into r from public.content_v2_releases x where x.module_id = p_module for update;
  if r.module_id is null then raise exception 'no_v2_release %', p_module; end if;
  if p_path is not null and p_rev is distinct from r.rev then raise exception 'rev_changed: files %, database %', p_rev, r.rev; end if;
  if p_path is not null and p_path not like 'v2/m/' || p_module || '/' || p_rev || '-%' then raise exception 'bad_path %', p_path; end if;
  update public.content_v2_releases set cdn_path = p_path, cdn_rev = case when p_path is null then null else p_rev end, updated_at = now() where module_id = p_module;
  insert into public.content_v2_log (file, action, detail) values ('217', 'cdn_set', jsonb_build_object('module_id', p_module, 'rev', p_rev, 'path', p_path, 'before', r.cdn_path));
  return jsonb_build_object('ok', true, 'module_id', p_module, 'path', p_path, 'before', r.cdn_path);
end $f$;

create or replace function public.content_v2_rollout(p_percent integer)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare v_old jsonb;
begin
  if p_percent is null or p_percent not in (0, 5, 25, 100) then raise exception 'percent must be 0, 5, 25 or 100'; end if;
  select value into v_old from public.content_v2_settings where key = 'cdn_percent' for update;
  update public.content_v2_settings set value = to_jsonb(p_percent), updated_at = now() where key = 'cdn_percent';
  insert into public.content_v2_log (file, action, detail) values ('217', 'rollout', jsonb_build_object('from', v_old, 'to', p_percent));
  return jsonb_build_object('ok', true, 'from', v_old, 'to', p_percent, 'modules_ready',
    (select count(*) from public.content_v2_releases where state = 'live' and cdn_path is not null));
end $f$;

create or replace function public.content_v2_index(p_build integer)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare
  uid uuid := auth.uid(); v_tester boolean; v_pct int; v_min int; v_states text[]; v_mods bigint[];
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  v_tester := exists (select 1 from public.content_v2_testers t where t.user_id = uid);
  v_pct := coalesce((select (s.value #>> '{}')::int from public.content_v2_settings s where s.key = 'cdn_percent'), 0);
  v_min := coalesce((select (s.value #>> '{}')::int from public.content_v2_settings s where s.key = 'cdn_min_build'), 22);
  if not v_tester and (v_pct <= 0 or coalesce(p_build, 0) < v_min
       or ((hashtext(uid::text)::bigint % 100) + 100) % 100 >= v_pct) then
    return jsonb_build_object('enabled', false);
  end if;
  v_states := case when v_tester then array['v2_draft', 'v2'] else array['v2'] end;
  v_mods := array(select public.my_module_ids());
  return jsonb_build_object('enabled', true, 'tester', v_tester, 'art_manifest', 'v2/art/manifest.json',
    'modules', coalesce((
      select jsonb_object_agg(r.module_id::text, jsonb_build_object(
        -- a student reads the version that is online; a test account also gets a newer one that is not online yet (cdn_path null)
        'rev', case when v_tester then r.rev else r.cdn_rev end, 'state', r.state,
        'cdn_path', case when not v_tester or r.cdn_rev = r.rev then r.cdn_path end, 'counts', r.counts,
        'exams', exists (select 1 from public.content_v2_items i where i.module_id = r.module_id and i.kind = 'exam' and i.v2_state = any(v_states)),
        'chapters', coalesce((
          select jsonb_agg(jsonb_build_object('ref', z.chapter_ref, 'number', z.unit_number, 'title', z.unit_title, 'lessons', z.n)
                           order by z.unit_number, z.chapter_ref)
            from (select l.chapter_ref, min(l.unit_number) as unit_number, (array_agg(l.unit_title order by l.position))[1] as unit_title, count(*)::int as n
                    from public.learn_lessons l where l.module_id = r.module_id and l.v2_state = any(v_states) group by l.chapter_ref) z), '[]'::jsonb)))
        from public.content_v2_releases r
       where r.module_id = any(v_mods)
         and ((r.state = 'live' and r.cdn_path is not null) or (v_tester and r.state in ('draft', 'live')))), '{}'::jsonb));
end $f$;

revoke all on function public._content_v2_chapter(bigint, text, integer, text[]), public.content_v2_export(bigint, text),
  public.content_v2_cdn_set(bigint, integer, text), public.content_v2_rollout(integer), public.content_v2_index(integer) from public, anon, authenticated;
grant execute on function public.content_v2_export(bigint, text), public.content_v2_cdn_set(bigint, integer, text), public.content_v2_rollout(integer) to service_role;
grant execute on function public.content_v2_index(integer) to authenticated;
commit;

select x.*, (x.functions = 5 and x.rights_ok and x.old_percent = '0'::jsonb) as ready from (select
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('_content_v2_chapter', 'content_v2_export', 'content_v2_cdn_set', 'content_v2_rollout', 'content_v2_index')) as functions,
  (has_function_privilege('authenticated', 'public.content_v2_index(integer)', 'execute') and not has_function_privilege('anon', 'public.content_v2_index(integer)', 'execute')
   and not has_function_privilege('authenticated', 'public.content_v2_rollout(integer)', 'execute') and not has_function_privilege('authenticated', 'public.content_v2_export(bigint, text)', 'execute')
   and not has_function_privilege('authenticated', 'public.content_v2_cdn_set(bigint, integer, text)', 'execute')) as rights_ok,
  (select value from public.content_v2_settings where key = 'cdn_percent') as cdn_percent,
  (select value from public.content_v2_settings where key = 'cdn_min_build') as cdn_min_build,
  (select value from public.content_v2_settings where key = 'percent') as old_percent) x;
```

## 218_TEST_V2_CDN_ROLLOUT.sql
Good answer: `ALL 10 PASSED`

```sql
-- 218_TEST_V2_CDN_ROLLOUT.sql - run AFTER 217. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "V2 CDN TEST: ALL 10 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; m bigint; ch text; r public.content_v2_releases; a jsonb; b jsonb; n5 int; n25 int; bad int; blocked boolean; p text;
begin
  if to_regprocedure('public.content_v2_index(integer)') is null then raise exception 'V2 CDN TEST T1 FAILED: 217 has not run'; end if;
  -- a module with V2 lessons, and a student of its stream who is not a test account
  select x.* into r from public.content_v2_releases x join public.study_modules s on s.id = x.module_id
   where x.state = 'live' and exists (select 1 from public.learn_lessons l where l.module_id = x.module_id and l.v2_state = 'v2')
     and x.module_id not between 3016 and 3019 order by x.module_id limit 1;
  if r.module_id is null then raise exception 'V2 CDN TEST T1 FAILED: no live V2 module'; end if;
  m := r.module_id;
  select p1.id into u from public.profiles p1 join public.study_modules s on s.id = m
   where p1.speciality_id = s.speciality_id and p1.academic_year = s.academic_year
     and not exists (select 1 from public.content_v2_testers t where t.user_id = p1.id) order by p1.id limit 1;
  if u is null then raise exception 'V2 CDN TEST T1 FAILED: no student for module %', m; end if;
  v_ok := v_ok + 1;
  p := 'v2/m/' || m || '/' || r.rev || '-0123456789abcdef/manifest.json';
  update public.content_v2_releases set cdn_path = null, cdn_rev = null;                  -- rolled back
  update public.content_v2_settings set value = '0'::jsonb where key in ('cdn_percent', 'percent');
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  if public.content_v2_index(22) is distinct from '{"enabled": false}'::jsonb then raise exception 'V2 CDN TEST T2 FAILED: open at 0 percent'; end if;
  v_ok := v_ok + 1;
  perform public.content_v2_rollout(100);
  if (public.content_v2_index(22) -> 'modules') ? m::text then raise exception 'V2 CDN TEST T3 FAILED: shown without files online'; end if;
  v_ok := v_ok + 1;
  perform public.content_v2_cdn_set(m, r.rev, p);
  a := public.content_v2_index(22);
  if a -> 'modules' -> m::text ->> 'cdn_path' is distinct from p or (a -> 'modules' -> m::text ->> 'rev')::int <> r.rev
     or jsonb_array_length(a -> 'modules' -> m::text -> 'chapters') < 1 then raise exception 'V2 CDN TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;
  if public.content_v2_index(21) ->> 'enabled' <> 'false' or public.content_v2_index(null) ->> 'enabled' <> 'false'
     or public.get_my_content_v2(null, null) ->> 'enabled' <> 'false' then raise exception 'V2 CDN TEST T5 FAILED: an old build gets V2'; end if;
  v_ok := v_ok + 1;
  -- the exported chapter = what a phone gets today (compared through a test account)
  ch := a -> 'modules' -> m::text -> 'chapters' -> 0 ->> 'ref';
  b := public.content_v2_export(m, ch);
  insert into public.content_v2_testers (user_id, note) values (u, 'test 218');
  if b is distinct from public.get_my_content_v2(m, ch) or jsonb_array_length(b -> 'lessons') < 1 then raise exception 'V2 CDN TEST T6 FAILED: chapter differs'; end if;
  if not (public.content_v2_export(m) -> 'chapters' ? ch) then raise exception 'V2 CDN TEST T6 FAILED: list'; end if;
  v_ok := v_ok + 1;
  -- new version not online yet: a test account gets it from the database, a student keeps the version that is online
  update public.content_v2_releases set rev = rev + 1 where module_id = m;
  if public.content_v2_index(22) -> 'modules' -> m::text ->> 'cdn_path' is not null then raise exception 'V2 CDN TEST T7 FAILED: tester'; end if;
  delete from public.content_v2_testers where user_id = u;
  if public.content_v2_index(22) -> 'modules' -> m::text ->> 'cdn_path' is distinct from p
     or (public.content_v2_index(22) -> 'modules' -> m::text ->> 'rev')::int <> r.rev then raise exception 'V2 CDN TEST T7 FAILED: student'; end if;
  v_ok := v_ok + 1;
  bad := 0;
  begin perform public.content_v2_rollout(50); exception when others then bad := bad + 1; end;
  begin perform public.content_v2_cdn_set(m, r.rev, p); exception when others then bad := bad + 1; end;      -- old rev
  begin perform public.content_v2_cdn_set(m, r.rev + 1, 'v2/m/1/1-0123456789abcdef/manifest.json'); exception when others then bad := bad + 1; end;
  if bad <> 3 then raise exception 'V2 CDN TEST T8 FAILED: % of 3 refused', bad; end if;
  v_ok := v_ok + 1;
  -- groups: everybody in the 5 percent group is also in the 25 percent group; sizes are about right
  select count(*) filter (where g < 5), count(*) filter (where g < 25) into n5, n25
    from (select ((hashtext(md5(i::text)::uuid::text)::bigint % 100) + 100) % 100 as g from generate_series(1, 20000) i) z;
  if n5 not between 700 and 1300 or n25 not between 4500 and 5500 then raise exception 'V2 CDN TEST T9 FAILED: % %', n5, n25; end if;
  perform public.content_v2_rollout(0);
  if public.content_v2_index(22) ->> 'enabled' <> 'false' then raise exception 'V2 CDN TEST T9 FAILED: 0 does not close'; end if;
  v_ok := v_ok + 1;
  blocked := false;
  begin set local role authenticated; perform public.content_v2_rollout(100); exception when insufficient_privilege then blocked := true; end;
  reset role;
  if not blocked then raise exception 'V2 CDN TEST T10 FAILED: a student can change the percent'; end if;
  v_ok := v_ok + 1;
  raise exception 'V2 CDN TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

---

# f) SQL 219 + 220: safe re-order of answer options

Needed before the live questions are shuffled. It changes submit_answer(), used at every quiz answer: please look at that function first.

## 219_OPTION_ORDER.sql
Good answer: `table_closed = true, rights_ok = true, grading_updated = true, ready = true`

```sql
-- 219_OPTION_ORDER.sql  (founder 25 Dec 2026: the right answer must not always be the first one)
--
-- Why: in many modules the right answer is the first option far too often. We re-order the options of existing questions.
-- The danger: a phone sends the NUMBER of the option it showed. A phone that still has the old file (offline, or not synced)
-- would send an old number, and a right answer would be graded wrong. This file makes the change safe.
-- What it does (no DROP, nothing deleted, NO question is changed by this file):
--   1) New closed table learn_option_orders: for each re-ordered question its old right number, when, and until when both count.
--   2) content_reorder_options(payload): our script's only way to re-order (service_role). One module per call, all or nothing.
--      For every question it checks that the options in the database are exactly the ones we expect (fingerprint before), moves
--      the options of EVERY language and their pictures together, moves the right number with them, and checks the result
--      (fingerprint after). Texts are never written, only moved. A second run changes nothing. Works for V1 and V2 rows and sets.
--   3) submit_answer(): ONE addition. A re-ordered question accepts the old number for answers given before the change, and
--      both numbers for 14 days after it. All other questions: exactly as today.
-- Effect of the 14 days: a student with the new file who taps the option that has the old number gets "right" on the server
-- although the phone shows "wrong". The phone always shows the true result. We prefer this to punishing a right answer.
-- STOPS (changes nothing) if submit_answer is not the text of file 141. Safe to run twice.
-- Test: 220_TEST_OPTION_ORDER.sql. Rollback: 219_ROLLBACK_OPTION_ORDER.sql.
-- Expected result: table_closed = true | rights_ok = true | grading_updated = true | ready = true
begin;
set local lock_timeout = '5s';
do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'submit_answer';
  if h is distinct from 'f450754724a2743bb502a0c0972576ea' and h is distinct from '6b8bbec6a47836b3babce675887b821f' then
    raise exception '219 STOPPED: submit_answer is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h; end if;
  if to_regclass('public.content_v2_items') is null then raise exception '219 STOPPED: run 139 and 141 first. Nothing changed.'; end if;
end $chk$;

create table if not exists public.learn_option_orders (
  question_id bigint primary key references public.learn_questions(id) on delete cascade,
  old_index   integer not null,
  new_index   integer not null,
  changed_at  timestamptz not null default now(),
  grace_until timestamptz not null default now() + interval '14 days'
);
alter table public.learn_option_orders enable row level security;      -- no policy: functions only
revoke all on public.learn_option_orders from public, anon, authenticated;
grant all on public.learn_option_orders to service_role;

-- options of one question as one fingerprint; options are texts, or {"ar": ..., "en": ...} in card sets (p_lang then picks one)
create or replace function public._opt_md5(p jsonb, p_lang text default null)
returns text language sql immutable set search_path = public as $f$
  select md5(string_agg(case when jsonb_typeof(e.v) = 'object' then coalesce(e.v ->> p_lang, '') else e.v #>> '{}' end, chr(31) order by e.i))
    from jsonb_array_elements(p) with ordinality e(v, i) $f$;
create or replace function public._opt_move(p jsonb, p_perm integer[])
returns jsonb language sql immutable set search_path = public as $f$
  select jsonb_agg(p -> x.o order by x.i) from unnest(p_perm) with ordinality x(o, i) $f$;

-- payload: {"module_id": 3004, "v2": false, "questions": [Q...], "sets": [{"ref": "chapter_01/set_01", "slides": [Q + "i": slide number from 0]}]}
-- Q = {"id": 123} or {"chapter": "chapter_01", "ref": "q_001"} + {"lang": "ar", "perm": [2,0,1] (old numbers in the new order),
--      "before": md5, "after": md5, "old": right number now, "new": right number after}
create or replace function public.content_reorder_options(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_mod bigint := (p ->> 'module_id')::bigint; v_v2 boolean := coalesce((p ->> 'v2')::boolean, false);
  j jsonb; s jsonb; x jsonb; sl jsonb; v_slides jsonb; v_id bigint; v_n int; v_perm int[]; v_opts jsonb; v_ci int; v_figs jsonb; v_h text;
  v_set bigint; v_changed boolean; n_done int := 0; n_same int := 0; n_slides int := 0; n_bad int;
begin
  if v_mod is null or not exists (select 1 from public.study_modules where id = v_mod) then raise exception 'module_not_found'; end if;
  for j in select e.value from jsonb_array_elements(coalesce(p -> 'questions', '[]'::jsonb)) e loop
    select array(select t.v::int from jsonb_array_elements_text(j -> 'perm') with ordinality t(v, i) order by t.i) into v_perm;
    v_n := cardinality(v_perm);
    if v_n < 2 or array(select t from unnest(v_perm) t order by t) is distinct from array(select generate_series(0, v_n - 1))
       or v_perm[(j ->> 'new')::int + 1] is distinct from (j ->> 'old')::int then raise exception 'bad_perm %', j; end if;
    v_id := null;
    if v_v2 then
      select q.id into strict v_id from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
       where l.module_id = v_mod and l.v2_state is not null and l.chapter_ref = j ->> 'chapter' and q.ref = j ->> 'ref';
    else
      select q.id into strict v_id from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
       where l.module_id = v_mod and l.v2_state is null and q.id = (j ->> 'id')::bigint;
    end if;
    select q.correct_index, q.option_figures into v_ci, v_figs from public.learn_questions q where q.id = v_id for update;
    select i.options into v_opts from public.learn_question_i18n i where i.question_id = v_id and i.lang = j ->> 'lang';
    v_h := public._opt_md5(v_opts);
    if v_h = j ->> 'after' and v_ci = (j ->> 'new')::int then n_same := n_same + 1; continue; end if;
    if v_h is distinct from j ->> 'before' or v_ci is distinct from (j ->> 'old')::int then
      raise exception 'options_changed: question % is not the version we expect. Nothing changed.', v_id; end if;
    select count(*) into n_bad from public.learn_question_i18n i where i.question_id = v_id and jsonb_array_length(i.options) <> v_n;
    if n_bad > 0 then raise exception 'option_count: question %', v_id; end if;
    if jsonb_typeof(v_figs) = 'array' and jsonb_array_length(v_figs) <> v_n or coalesce(jsonb_typeof(v_figs), 'null') not in ('array', 'null') then
      raise exception 'option_figures: question %', v_id; end if;
    update public.learn_question_i18n i set options = public._opt_move(i.options, v_perm) where i.question_id = v_id;
    update public.learn_questions q set correct_index = (j ->> 'new')::int,
           option_figures = case when jsonb_typeof(q.option_figures) = 'array' then public._opt_move(q.option_figures, v_perm) else q.option_figures end
     where q.id = v_id;
    if public._opt_md5((select i.options from public.learn_question_i18n i where i.question_id = v_id and i.lang = j ->> 'lang')) is distinct from j ->> 'after' then
      raise exception 'after_check: question %. Nothing changed.', v_id; end if;
    insert into public.learn_option_orders as o (question_id, old_index, new_index) values (v_id, (j ->> 'old')::int, (j ->> 'new')::int)
    on conflict (question_id) do update set old_index = excluded.old_index, new_index = excluded.new_index, changed_at = now(), grace_until = now() + interval '14 days';
    n_done := n_done + 1;
  end loop;

  for s in select e.value from jsonb_array_elements(coalesce(p -> 'sets', '[]'::jsonb)) e loop
    if v_v2 then select i.body -> 'slides' into strict v_slides from public.content_v2_items i where i.module_id = v_mod and i.kind = 'set' and i.ref = s ->> 'ref' for update;
    else select c.id, c.slides into strict v_set, v_slides from public.learn_card_sets c where c.module_id = v_mod and c.ref = s ->> 'ref' for update; end if;
    v_changed := false;
    for x in select e.value from jsonb_array_elements(s -> 'slides') e loop
      sl := v_slides -> (x ->> 'i')::int;
      select array(select t.v::int from jsonb_array_elements_text(x -> 'perm') with ordinality t(v, i) order by t.i) into v_perm;
      v_n := cardinality(v_perm);
      if array(select t from unnest(v_perm) t order by t) is distinct from array(select generate_series(0, v_n - 1))
         or v_perm[(x ->> 'new')::int + 1] is distinct from (x ->> 'old')::int then raise exception 'bad_perm set % %', s ->> 'ref', x; end if;
      v_h := public._opt_md5(sl -> 'options', x ->> 'lang');
      if v_h = x ->> 'after' and (sl ->> 'correct_index')::int = (x ->> 'new')::int then n_same := n_same + 1; continue; end if;
      if v_h is distinct from x ->> 'before' or (sl ->> 'correct_index')::int is distinct from (x ->> 'old')::int
         or jsonb_array_length(sl -> 'options') <> v_n then raise exception 'options_changed: set % slide %. Nothing changed.', s ->> 'ref', x ->> 'i'; end if;
      sl := sl || jsonb_build_object('options', public._opt_move(sl -> 'options', v_perm), 'correct_index', (x ->> 'new')::int);
      if jsonb_typeof(sl -> 'option_figures') = 'array' then sl := sl || jsonb_build_object('option_figures', public._opt_move(sl -> 'option_figures', v_perm)); end if;
      if public._opt_md5(sl -> 'options', x ->> 'lang') is distinct from x ->> 'after' then raise exception 'after_check: set % slide %', s ->> 'ref', x ->> 'i'; end if;
      v_slides := jsonb_set(v_slides, array[x ->> 'i'], sl); v_changed := true; n_slides := n_slides + 1;
    end loop;
    if v_changed and v_v2 then update public.content_v2_items i set body = jsonb_set(i.body, '{slides}', v_slides) where i.module_id = v_mod and i.kind = 'set' and i.ref = s ->> 'ref';
    elsif v_changed then update public.learn_card_sets c set slides = v_slides where c.id = v_set; end if;
  end loop;

  if n_done + n_slides > 0 then
    if v_v2 then update public.content_v2_releases set rev = rev + 1, updated_at = now() where module_id = v_mod; end if;
    insert into public.content_v2_log (file, action, detail) values ('219', 'reorder_options',
      jsonb_build_object('module_id', v_mod, 'v2', v_v2, 'questions', n_done, 'slides', n_slides));
  end if;
  return jsonb_build_object('module_id', v_mod, 'v2', v_v2, 'questions', n_done, 'slides', n_slides, 'already', n_same);
end $f$;
revoke all on function public.content_reorder_options(jsonb), public._opt_md5(jsonb, text), public._opt_move(jsonb, integer[]) from public, anon, authenticated;
grant execute on function public.content_reorder_options(jsonb), public._opt_md5(jsonb, text), public._opt_move(jsonb, integer[]) to service_role;

CREATE OR REPLACE FUNCTION public.submit_answer(p_question bigint, p_choice integer, p_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid := auth.uid();
  q   public.learn_questions;
  les public.learn_lessons;
  ok  boolean;
  v_at    timestamptz := public._clamp_at(p_at);
  v_day   date := (v_at at time zone 'Africa/Algiers')::date;
  v_since timestamptz := (v_day::timestamp at time zone 'Africa/Algiers');
  v_tried boolean;
  v_right boolean;
  v_old   integer;   -- 219
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into q from public.learn_questions where id = p_question;
  if q.id is null then raise exception 'question_not_found'; end if;
  select * into les from public.learn_lessons where id = q.lesson_id and (status = 'published' or v2_state = 'v2');   -- 141: V2
  if les.id is null or not public.user_in_module(les.module_id) then
    raise exception 'not_available';
  end if;

  select count(*) > 0, coalesce(bool_or(a.is_correct), false) into v_tried, v_right
    from public.learn_quiz_attempts a
   where a.user_id = uid and a.question_id = q.id and a.created_at >= v_since
     and a.created_at < v_since + interval '1 day';

  ok := (p_choice = q.correct_index);
  -- 219: the options of this question were re-ordered. An answer given before the change is graded with the old number;
  -- during the following days a phone may still hold the old file, so both numbers count.
  select o.old_index into v_old from public.learn_option_orders o
   where o.question_id = q.id and now() < o.changed_at + interval '21 days'
     and (v_at < o.changed_at or v_at < o.grace_until);
  if found then
    ok := (p_choice = v_old) or (ok and v_at >= (select o.changed_at from public.learn_option_orders o where o.question_id = q.id));
  end if;
  insert into public.learn_quiz_attempts (user_id, lesson_id, question_id, chosen_index, is_correct, created_at)
  values (uid, les.id, q.id, p_choice, ok, v_at);

  if not ok then
    -- founder decision B10/3: only cards without progress go to box 1; existing boxes are kept.
    insert into public.learn_card_progress (user_id, card_id, box, due_at)
    select uid, c.id, 1, v_at from public.learn_cards c where c.lesson_id = les.id
    on conflict (user_id, card_id) do nothing;
  end if;

  if not v_tried then   -- 77: distinct questions answered that day (streak rule: 5 answers)
    insert into public.study_daily (user_id, day, answers) values (uid, v_day, 1)
    on conflict (user_id, day) do update set answers = public.study_daily.answers + 1;
  end if;

  perform public._touch_activity(uid, case when ok and not v_right then 3
                                           when not ok and not v_tried then 1
                                           else 0 end, v_day);
  return jsonb_build_object('correct', ok, 'correct_index', q.correct_index);
end $function$;

commit;

select x.*, (x.table_closed and x.rights_ok and x.grading_updated) as ready from (select
  (not has_table_privilege('authenticated', 'public.learn_option_orders', 'select') and not has_table_privilege('anon', 'public.learn_option_orders', 'select')) as table_closed,
  (not has_function_privilege('authenticated', 'public.content_reorder_options(jsonb)', 'execute') and has_function_privilege('service_role', 'public.content_reorder_options(jsonb)', 'execute')
   and has_function_privilege('authenticated', 'public.submit_answer(bigint, integer, timestamptz)', 'execute')) as rights_ok,
  (select md5(replace(prosrc, chr(13), '')) = '6b8bbec6a47836b3babce675887b821f' from pg_proc where proname = 'submit_answer' and pronamespace = 'public'::regnamespace) as grading_updated) x;
```

## 220_TEST_OPTION_ORDER.sql
Good answer: `ALL 9 PASSED`

```sql
-- 220_TEST_OPTION_ORDER.sql - run AFTER 219. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- It re-orders ONE real question inside the test, answers it as a student, and undoes everything.
-- Expected last line: "OPTION ORDER TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; q record; o jsonb; b text; a text; pay jsonb; r jsonb; bad int := 0; before_all jsonb; n int; perm jsonb; blocked boolean; q2 record; s record;
begin
  if to_regprocedure('public.content_reorder_options(jsonb)') is null then raise exception 'OPTION ORDER TEST T1 FAILED: 219 has not run'; end if;
  -- a published question with 3 options and a student who has its module
  select x.id, x.correct_index, l.module_id, i.lang, i.options, p.id as uid into q
    from public.learn_questions x join public.learn_lessons l on l.id = x.lesson_id
    join public.learn_question_i18n i on i.question_id = x.id
    join public.study_modules m on m.id = l.module_id
    join public.profiles p on p.speciality_id = m.speciality_id and p.academic_year = m.academic_year
   where l.status = 'published' and l.v2_state is null and x.kind = 'mcq' and jsonb_array_length(i.options) = 3 and x.option_figures is null
     and l.module_id between 3001 and 3014 and not exists (select 1 from public.learn_option_orders k where k.question_id = x.id)
   order by x.id, i.lang limit 1;
  if q.id is null then raise exception 'OPTION ORDER TEST T1 FAILED: no question to test with'; end if;
  u := q.uid; v_ok := v_ok + 1;
  perm := '[1, 2, 0]'::jsonb;                                -- old numbers in the new order: old 0 -> 2, 1 -> 0, 2 -> 1
  o := jsonb_build_array(q.options -> 1, q.options -> 2, q.options -> 0);
  b := public._opt_md5(q.options); a := public._opt_md5(o);
  n := (array[2, 0, 1])[q.correct_index + 1];
  pay := jsonb_build_object('module_id', q.module_id, 'v2', false, 'questions', jsonb_build_array(jsonb_build_object('id', q.id, 'lang', q.lang,
         'perm', perm, 'before', b, 'after', a, 'old', q.correct_index, 'new', n)));
  select jsonb_object_agg(i.lang, i.options -> q.correct_index) into before_all from public.learn_question_i18n i where i.question_id = q.id;
  r := public.content_reorder_options(pay);
  if (r ->> 'questions')::int <> 1 or (select correct_index from public.learn_questions where id = q.id) <> n
     or (select options from public.learn_question_i18n where question_id = q.id and lang = q.lang) is distinct from o then raise exception 'OPTION ORDER TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;
  -- the text of the right answer is the same in every language
  if (select jsonb_object_agg(i.lang, i.options -> n) from public.learn_question_i18n i where i.question_id = q.id) is distinct from before_all then raise exception 'OPTION ORDER TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;
  r := public.content_reorder_options(pay);
  if (r ->> 'questions')::int <> 0 or (r ->> 'already')::int <> 1 then raise exception 'OPTION ORDER TEST T4 FAILED: second run %', r; end if;
  v_ok := v_ok + 1;
  begin perform public.content_reorder_options(jsonb_set(pay, '{questions,0,after}', '"x"')); exception when others then bad := bad + 1; end;
  begin perform public.content_reorder_options(jsonb_set(pay, '{questions,0,perm}', '[0, 0, 1]')); exception when others then bad := bad + 1; end;
  begin perform public.content_reorder_options(jsonb_set(pay, '{questions,0,new}', to_jsonb((n + 1) % 3))); exception when others then bad := bad + 1; end;
  begin perform public.content_reorder_options(jsonb_set(pay, '{module_id}', '3015')); exception when others then bad := bad + 1; end;
  if bad <> 4 then raise exception 'OPTION ORDER TEST T5 FAILED: % of 4 refused', bad; end if;
  v_ok := v_ok + 1;
  -- grading: the change was one hour ago
  update public.learn_option_orders set changed_at = now() - interval '1 hour' where question_id = q.id;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  if not (public.submit_answer(q.id, q.correct_index, now() - interval '2 hours') ->> 'correct')::boolean     -- offline, before the change
     or (public.submit_answer(q.id, n, now() - interval '2 hours') ->> 'correct')::boolean                       -- the new number did not exist then
     or not (public.submit_answer(q.id, n, now()) ->> 'correct')::boolean                                        -- new file
     or not (public.submit_answer(q.id, q.correct_index, now()) ->> 'correct')::boolean                          -- old file, still accepted
     or (public.submit_answer(q.id, 3 - n - q.correct_index, now()) ->> 'correct')::boolean                      -- wrong in both
  then raise exception 'OPTION ORDER TEST T6 FAILED'; end if;
  v_ok := v_ok + 1;
  update public.learn_option_orders set changed_at = now() - interval '15 days', grace_until = now() - interval '1 day' where question_id = q.id;
  if (public.submit_answer(q.id, q.correct_index, now()) ->> 'correct')::boolean or not (public.submit_answer(q.id, n, now()) ->> 'correct')::boolean then
    raise exception 'OPTION ORDER TEST T7 FAILED: after the 14 days'; end if;
  v_ok := v_ok + 1;
  -- a question that was never re-ordered is graded as before
  select x.id, x.correct_index into q2 from public.learn_questions x join public.learn_lessons l on l.id = x.lesson_id
   where l.module_id = q.module_id and l.status = 'published' and l.v2_state is null and x.id <> q.id
     and not exists (select 1 from public.learn_option_orders k where k.question_id = x.id) order by x.id limit 1;
  if not (public.submit_answer(q2.id, q2.correct_index, null) ->> 'correct')::boolean or (public.submit_answer(q2.id, q2.correct_index + 1, null) ->> 'correct')::boolean then
    raise exception 'OPTION ORDER TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;
  blocked := false;
  begin set local role authenticated; perform public.content_reorder_options(pay); exception when insufficient_privilege then blocked := true; end;
  reset role;
  if not blocked then raise exception 'OPTION ORDER TEST T9 FAILED: a student can re-order'; end if;
  v_ok := v_ok + 1;
  raise exception 'OPTION ORDER TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

---

# g) SQL 221 + 222: counters of build 22

Clip switch (OFF) and clip totals, the "first Home card" counter, the Brain comparison totals. No student id in the new tables.

## 221_BUILD22_COUNTERS.sql
Good answer: `tables = 2, tables_closed = true, rights_ok = true, home_counter = true, lesson_clips = false, ready = true`

```sql
-- 221_BUILD22_COUNTERS.sql  (founder 25 Dec 2026, for build 22). Totals only: no student id is stored in the new tables.
--
-- What it does (no DROP, nothing deleted):
--   1) app_config lesson_clips = false: the short silent clips inside lessons stay OFF until the founder opens them.
--   2) lesson_clip_totals: per day and clip: shown, played, replayed, lessons finished, answers to that section's questions
--      (total + right). lesson_clip_counts(build, rows): the app sends its small totals once a day; big or strange values are cut.
--      lesson_clip_report(days): admin only.
--   3) app_seen(): ONE more allowed counter, 'home_first' = "tapped the first Home card". Everything else is the text of file 190.
--   4) brain_shadow_totals + brain_shadow_save(day, totals): our notification Worker (service_role) keeps the daily comparison
--      "rules time against Brain time" in the database. Until now it was only in the Worker's own memory.
-- STOPS (changes nothing) if app_seen is not the text of 190. Safe to run twice (a switch that was already changed is kept).
-- Test: 222_TEST_BUILD22_COUNTERS.sql. Rollback: 221_ROLLBACK_BUILD22_COUNTERS.sql.
-- Expected result: tables = 2 | tables_closed = true | rights_ok = true | home_counter = true | lesson_clips = false | ready = true
begin;
set local lock_timeout = '5s';
do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'app_seen';
  if h is distinct from '10e144ce10c291c2ca2438e6b4db1c1b' and h is distinct from '3b301b06005d7111e4fb22005c6b52a2' then
    raise exception '221 STOPPED: app_seen is not the 190 text (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;

insert into public.app_config (key, value) values ('lesson_clips', 'false'::jsonb) on conflict (key) do nothing;

create table if not exists public.lesson_clip_totals (
  day date not null, clip text not null check (clip ~ '^[A-Z0-9]{2,8}-[A-Z0-9]{1,8}$'),
  shown integer not null default 0, played integer not null default 0, replayed integer not null default 0,
  finished integer not null default 0, q_total integer not null default 0, q_right integer not null default 0,
  primary key (day, clip));
create table if not exists public.brain_shadow_totals (
  day date primary key, mode text not null, totals jsonb not null, errors integer not null default 0, updated_at timestamptz not null default now());
do $g$ declare t text; begin
  foreach t in array array['lesson_clip_totals', 'brain_shadow_totals'] loop
    execute format('alter table public.%I enable row level security', t);          -- no policy: functions only
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant all on public.%I to service_role', t);
  end loop; end $g$;

create or replace function public.lesson_clip_counts(p_build integer, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); r jsonb; n int := 0; v int[]; k text; i int;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if coalesce(p_build, 0) < 22 then return jsonb_build_object('ok', false, 'error', 'bad_build'); end if;
  if not exists (select 1 from public.app_config where key = 'lesson_clips' and value = 'true'::jsonb) then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 100 then return jsonb_build_object('ok', false, 'error', 'bad_rows'); end if;
  -- sorted, so two phones sending at the same time never block each other
  for r in select e.value from jsonb_array_elements(p_rows) e where jsonb_typeof(e.value) = 'object' order by e.value ->> 'clip' loop
    if coalesce(r ->> 'clip', '') !~ '^[A-Z0-9]{2,8}-[A-Z0-9]{1,8}$' then continue; end if;
    v := '{}'; i := 0;
    foreach k in array array['shown', 'played', 'replayed', 'finished', 'q_total', 'q_right'] loop
      i := i + 1;
      v[i] := case when jsonb_typeof(r -> k) = 'number' then least(greatest(floor((r ->> k)::numeric), 0), 50)::int else 0 end;
    end loop;
    insert into public.lesson_clip_totals as t (day, clip, shown, played, replayed, finished, q_total, q_right)
    values (public.algiers_today(), r ->> 'clip', v[1], v[2], v[3], v[4], v[5], least(v[6], v[5]))
    on conflict (day, clip) do update set shown = t.shown + excluded.shown, played = t.played + excluded.played, replayed = t.replayed + excluded.replayed,
      finished = t.finished + excluded.finished, q_total = t.q_total + excluded.q_total, q_right = t.q_right + excluded.q_right;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'rows', n);
end $f$;

create or replace function public.lesson_clip_report(p_days integer default 14)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
begin
  if not coalesce(public.is_admin(), false) then return jsonb_build_object('ok', false, 'error', 'not_admin'); end if;
  return jsonb_build_object('ok', true, 'clips', coalesce((select jsonb_agg(to_jsonb(x) order by x.shown desc, x.clip) from (
    select t.clip, sum(t.shown) as shown, sum(t.played) as played, sum(t.replayed) as replayed, sum(t.finished) as finished,
           sum(t.q_total) as q_total, sum(t.q_right) as q_right
      from public.lesson_clip_totals t where t.day > public.algiers_today() - least(greatest(coalesce(p_days, 14), 1), 90) group by t.clip) x), '[]'::jsonb));
end $f$;

create or replace function public.brain_shadow_save(p_day date, p_mode text, p_totals jsonb, p_errors integer default 0)
returns jsonb language plpgsql security definer set search_path = public as $f$
begin
  if p_day is null or p_mode not in ('shadow', 'brain_v1') or jsonb_typeof(p_totals) is distinct from 'object' or length(p_totals::text) > 4000 then
    raise exception 'bad_totals'; end if;
  insert into public.brain_shadow_totals as t (day, mode, totals, errors) values (p_day, p_mode, p_totals, greatest(coalesce(p_errors, 0), 0))
  on conflict (day) do update set mode = excluded.mode, totals = excluded.totals, errors = excluded.errors, updated_at = now();
  return jsonb_build_object('ok', true);
end $f$;
revoke all on function public.lesson_clip_counts(integer, jsonb), public.lesson_clip_report(integer), public.brain_shadow_save(date, text, jsonb, integer) from public, anon, authenticated;
grant execute on function public.lesson_clip_counts(integer, jsonb), public.lesson_clip_report(integer) to authenticated;
grant execute on function public.brain_shadow_save(date, text, jsonb, integer) to service_role;

create or replace function public.app_seen(p_build integer, p_flags jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  v_day date := public.algiers_today();
  f jsonb := '{}'::jsonb;
  k text;
  v jsonb;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_build is null or p_build < 1 or p_build > 99999 then return jsonb_build_object('ok', false, 'error', 'bad_build'); end if;
  if not exists (select 1 from public.profiles p where p.id = uid) then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  if p_flags is not null and jsonb_typeof(p_flags) = 'object' then
    for k, v in select e.key, e.value from jsonb_each(p_flags) e loop
      if k = any (array['plan_start', 'plan_done', 'placement', 'offline_prep', 'solid', 'reels',
                        'challenge_sent', 'challenge_played', 'home_first']) and jsonb_typeof(v) = 'number' then
        f := f || jsonb_build_object(k, least(greatest(floor((v #>> '{}')::numeric), 0), 999)::int);
      end if;
    end loop;
  end if;
  insert into public.kl_app_seen as s (user_id, day, build, flags) values (uid, v_day, p_build, f)
  on conflict (user_id, day) do update
     set build = greatest(s.build, excluded.build),
         flags = (select coalesce(jsonb_object_agg(x.key, x.n), '{}'::jsonb)
                    from (select e.key, max((e.value #>> '{}')::int) as n
                            from (select * from jsonb_each(s.flags) union all select * from jsonb_each(excluded.flags)) e
                           group by e.key) x),
         updated_at = now();
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.app_seen(integer, jsonb) from public, anon;
grant execute on function public.app_seen(integer, jsonb) to authenticated;
commit;

select x.*, (x.tables = 2 and x.tables_closed and x.rights_ok and x.home_counter) as ready from (select
  (select count(*) from pg_tables where schemaname = 'public' and tablename in ('lesson_clip_totals', 'brain_shadow_totals')) as tables,
  (not has_table_privilege('authenticated', 'public.lesson_clip_totals', 'select') and not has_table_privilege('authenticated', 'public.brain_shadow_totals', 'select')) as tables_closed,
  (has_function_privilege('authenticated', 'public.lesson_clip_counts(integer, jsonb)', 'execute') and not has_function_privilege('anon', 'public.lesson_clip_counts(integer, jsonb)', 'execute')
   and not has_function_privilege('authenticated', 'public.brain_shadow_save(date, text, jsonb, integer)', 'execute')) as rights_ok,
  (select md5(replace(prosrc, chr(13), '')) = '3b301b06005d7111e4fb22005c6b52a2' from pg_proc where proname = 'app_seen' and pronamespace = 'public'::regnamespace) as home_counter,
  (select value from public.app_config where key = 'lesson_clips') as lesson_clips) x;
```

## 222_TEST_BUILD22_COUNTERS.sql
Good answer: `ALL 6 PASSED`

```sql
-- 222_TEST_BUILD22_COUNTERS.sql - run AFTER 221. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "BUILD 22 COUNTERS TEST: ALL 6 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; r jsonb; t public.lesson_clip_totals; blocked int := 0;
begin
  if to_regprocedure('public.lesson_clip_counts(integer, jsonb)') is null then raise exception 'BUILD 22 COUNTERS TEST T1 FAILED: 221 has not run'; end if;
  select id into u from public.profiles order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  update public.app_config set value = 'false'::jsonb where key = 'lesson_clips';
  if public.lesson_clip_counts(22, '[{"clip":"TST-C99","shown":1}]') ->> 'error' <> 'off' then raise exception 'BUILD 22 COUNTERS TEST T1 FAILED: counted while off'; end if;
  v_ok := v_ok + 1;
  update public.app_config set value = 'true'::jsonb where key = 'lesson_clips';
  r := public.lesson_clip_counts(22, '[{"clip":"TST-C99","shown":3,"played":2,"replayed":1,"finished":1,"q_total":4,"q_right":3},{"clip":"bad name","shown":5},{"clip":"TST-C99","shown":1e20,"played":-4,"q_total":2,"q_right":9},7]');
  select * into t from public.lesson_clip_totals where clip = 'TST-C99' and day = public.algiers_today();
  if (r ->> 'rows')::int <> 2 or (t.shown, t.played, t.replayed, t.finished, t.q_total, t.q_right) is distinct from (53, 2, 1, 1, 6, 5) then raise exception 'BUILD 22 COUNTERS TEST T2 FAILED: % %', r, t; end if;
  v_ok := v_ok + 1;
  if public.lesson_clip_counts(21, '[]') ->> 'error' <> 'bad_build' or public.lesson_clip_counts(22, '{}') ->> 'error' <> 'bad_rows'
     or public.lesson_clip_counts(22, null) ->> 'error' <> 'bad_rows' then raise exception 'BUILD 22 COUNTERS TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;
  r := public.app_seen(22, '{"home_first": 2, "other": 5}');
  if r ->> 'ok' <> 'true' or not exists (select 1 from public.kl_app_seen s where s.user_id = u and s.day = public.algiers_today()
       and (s.flags ->> 'home_first')::int >= 2 and not s.flags ? 'other') then raise exception 'BUILD 22 COUNTERS TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;
  perform public.brain_shadow_save('2000-01-01', 'shadow', '{"moved": 3}', 0);
  perform public.brain_shadow_save('2000-01-01', 'shadow', '{"moved": 4}', 1);
  if (select totals ->> 'moved' || '/' || errors from public.brain_shadow_totals where day = '2000-01-01') <> '4/1' then raise exception 'BUILD 22 COUNTERS TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;
  set local role authenticated;
  begin perform 1 from public.lesson_clip_totals; exception when insufficient_privilege then blocked := blocked + 1; end;
  begin perform 1 from public.brain_shadow_totals; exception when insufficient_privilege then blocked := blocked + 1; end;
  begin perform public.brain_shadow_save('2000-01-02', 'shadow', '{}', 0); exception when insufficient_privilege then blocked := blocked + 1; end;
  reset role;
  if blocked <> 3 then raise exception 'BUILD 22 COUNTERS TEST T6 FAILED: % of 3 closed', blocked; end if;
  v_ok := v_ok + 1;
  raise exception 'BUILD 22 COUNTERS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

---

# h) SQL 223 + 224: ask for a Play rating (build 22, switch OFF)

The app calls Google's official in-app review right after a win. No question before it, no reward, no text about stars. Google decides if the sheet
shows. The server allows it only after 3 active days and 5 finished lessons or sessions, one prompt per day across all prompts, every 60 days, 3 times
ever. Needs 197 (already run). It changes prompt_claim() (one condition) and widens the CHECK rule on the column "kind" of the two prompt tables: the
old rule is dropped and the wider one added in the same transaction, no data is touched. Brain sessions are counted on the phone, lessons on the server.
Rules read on Google's page: https://developer.android.com/guide/playcore/in-app-review


## 223_PLAY_REVIEW.sql
Good answer: `kinds_ok = true, rights_ok = true, one_per_day = true, review_prompt_on = false, ready = true`

```sql
-- 223_PLAY_REVIEW.sql  (founder 25 Dec 2026, for build 22): when may the app call Google Play's rating sheet?
--
-- The app only CALLS Google's official in-app review. Google decides if a sheet shows, and never tells us if the student rated.
-- No question before it, no reward, no text about stars.
-- What it does (no table or row is deleted):
--   1) app_config review_prompt_on = false: OFF until the founder opens it.
--   2) kl_prompts / kl_prompt_daily also accept the kind 'review' (and 'review_link' in the daily totals). For this the CHECK rule on
--      the column "kind" is replaced by a wider one (drop + add of the RULE in one transaction; no data is touched).
--   3) review_claim(build, sessions): called right after a win. Says yes only if ALL are true:
--      switch on, build 22+, active on 3 or more different days, 5 or more finished lessons + Brain sessions,
--      no other prompt today (reminder sheet, reminder card, Telegram sheet), last time 60 or more days ago, fewer than 3 times ever.
--   4) prompt_claim(): ONE change: on a day when the rating was asked, no other prompt shows. Everything else as in file 197.
--   5) review_link_tap(): counts taps on the plain link in Settings.
-- Daily totals (prompt_totals, admin only): review shown = eligible (we said yes), review accepted = the Google call was made,
-- review_link shown = taps on the Settings link. No student id in the daily totals.
-- STOPS (changes nothing) if 197 has not run or prompt_claim is not the known text. Safe to run twice (the switch is kept).
-- Test: 224_TEST_PLAY_REVIEW.sql. Rollback: 223_ROLLBACK_PLAY_REVIEW.sql.
-- To open later (one line, only after the phone test): update public.app_config set value = 'true'::jsonb where key = 'review_prompt_on';
-- Expected result: kinds_ok = true | rights_ok = true | one_per_day = true | review_prompt_on = false | ready = true
begin;
set local lock_timeout = '5s';
do $chk$
declare h text;
begin
  if to_regclass('public.kl_prompts') is null or to_regclass('public.kl_prompt_daily') is null then raise exception '223 STOPPED: run 197 first. Nothing changed.'; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'prompt_claim';
  if h is distinct from '4604a77dee02cf971148e0f124718ab1' and h is distinct from 'd7fc41a9717cf262b67e2ed149059089' then
    raise exception '223 STOPPED: prompt_claim is not the known text (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;

insert into public.app_config (key, value) values ('review_prompt_on', 'false'::jsonb) on conflict (key) do nothing;
alter table public.kl_prompts drop constraint if exists kl_prompts_kind_check;
alter table public.kl_prompts add constraint kl_prompts_kind_check check (kind in ('notif_sheet', 'notif_card', 'telegram', 'review'));
alter table public.kl_prompt_daily drop constraint if exists kl_prompt_daily_kind_check;
alter table public.kl_prompt_daily add constraint kl_prompt_daily_kind_check check (kind in ('notif_sheet', 'notif_card', 'telegram', 'review', 'review_link'));

create or replace function public.prompt_claim(p_kind text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $f$
-- 197: may this prompt be shown now? show = true is counted at once (two phones, a double tap: only one yes).
declare
  uid uuid := auth.uid();
  v_today date := public.algiers_today();
  v_first date;
  v_max int;
  v_gap int;
  v_url text;
  r public.kl_prompts;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_kind is null or p_kind not in ('notif_sheet', 'notif_card', 'telegram') then
    return jsonb_build_object('ok', false, 'error', 'bad_kind');
  end if;
  -- one claim at a time per student (the lock also makes the same-day rule between the two sheets safe)
  select (p.created_at at time zone 'Africa/Algiers')::date into v_first from public.profiles p where p.id = uid;
  if not found then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_prompts:' || uid::text, 0));

  if p_kind = 'telegram' then
    v_max := 3; v_gap := 14;
    if not exists (select 1 from public.app_config c where c.key = 'telegram_prompt_on' and c.value = 'true'::jsonb) then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'off');
    end if;
    select c.value #>> '{}' into v_url from public.app_config c where c.key = 'telegram_url';
    if v_url is null or v_url !~ '^https://t\.me/[A-Za-z0-9_+/-]{3,80}$' then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'no_url');
    end if;
    if v_first is null or v_first >= v_today then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'first_day');
    end if;
  else
    v_max := 5; v_gap := 3;
  end if;

  select * into r from public.kl_prompts k where k.user_id = uid and k.kind = p_kind;
  if found then
    if p_kind = 'telegram' and r.accepted then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'joined');
    end if;
    if p_kind = 'notif_card' and r.last_day = v_today and r.answered < r.shown then
      return jsonb_build_object('ok', true, 'show', true);        -- the same card, still on Home today: not counted again
    end if;
    if r.shown >= v_max then return jsonb_build_object('ok', true, 'show', false, 'why', 'max'); end if;
    if r.last_day > v_today - v_gap then return jsonb_build_object('ok', true, 'show', false, 'why', 'too_soon'); end if;
  end if;
  -- never the two sheets on the same day; 223: and nothing else on a day when the Play rating was asked
  if exists (select 1 from public.kl_prompts k where k.user_id = uid and k.last_day = v_today
       and (k.kind = 'review'
            or (p_kind <> 'notif_card' and k.kind = case p_kind when 'telegram' then 'notif_sheet' else 'telegram' end))) then
    return jsonb_build_object('ok', true, 'show', false, 'why', 'other_today');
  end if;

  insert into public.kl_prompts as k (user_id, kind, shown, last_day) values (uid, p_kind, 1, v_today)
  on conflict (user_id, kind) do update set shown = k.shown + 1, last_day = v_today;
  insert into public.kl_prompt_daily as d (day, kind, shown) values (v_today, p_kind, 1)
  on conflict (day, kind) do update set shown = d.shown + 1;
  return jsonb_strip_nulls(jsonb_build_object('ok', true, 'show', true, 'url', v_url));
end
$f$;

create or replace function public.review_claim(p_build integer, p_sessions integer default 0)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); v_today date := public.algiers_today(); r public.kl_prompts; v_days int; v_done int;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if not exists (select 1 from public.app_config c where c.key = 'review_prompt_on' and c.value = 'true'::jsonb) then
    return jsonb_build_object('ok', true, 'show', false, 'why', 'off'); end if;
  if coalesce(p_build, 0) < 22 then return jsonb_build_object('ok', true, 'show', false, 'why', 'build'); end if;
  if not exists (select 1 from public.profiles p where p.id = uid) then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_prompts:' || uid::text, 0));     -- the same lock as prompt_claim
  if exists (select 1 from public.kl_prompts k where k.user_id = uid and k.last_day = v_today) then
    return jsonb_build_object('ok', true, 'show', false, 'why', 'other_today'); end if;
  select * into r from public.kl_prompts k where k.user_id = uid and k.kind = 'review';
  if found then
    if r.shown >= 3 then return jsonb_build_object('ok', true, 'show', false, 'why', 'max'); end if;
    if r.last_day > v_today - 60 then return jsonb_build_object('ok', true, 'show', false, 'why', 'too_soon'); end if;
  end if;
  select count(*) into v_days from (select 1 from public.study_daily d where d.user_id = uid and d.day <= v_today
     and (d.active_seconds > 0 or d.answers > 0 or d.cards_reviewed > 0 or d.episodes > 0 or d.xp > 0) limit 3) x;
  if v_days < 3 then return jsonb_build_object('ok', true, 'show', false, 'why', 'days'); end if;
  -- finished lessons are known here; Brain sessions are counted on the phone and sent with the question
  select count(*) into v_done from (select 1 from public.learn_lesson_progress l where l.user_id = uid and l.completed_at is not null limit 5) x;
  if v_done + least(greatest(coalesce(p_sessions, 0), 0), 5) < 5 then return jsonb_build_object('ok', true, 'show', false, 'why', 'sessions'); end if;
  insert into public.kl_prompts as k (user_id, kind, shown, last_day) values (uid, 'review', 1, v_today)
  on conflict (user_id, kind) do update set shown = k.shown + 1, last_day = v_today;
  insert into public.kl_prompt_daily as d (day, kind, shown) values (v_today, 'review', 1) on conflict (day, kind) do update set shown = d.shown + 1;
  return jsonb_build_object('ok', true, 'show', true);
end $f$;

create or replace function public.review_link_tap()
returns jsonb language plpgsql security definer set search_path = public as $f$
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  insert into public.kl_prompt_daily as d (day, kind, shown) values (public.algiers_today(), 'review_link', 1) on conflict (day, kind) do update set shown = d.shown + 1;
  return jsonb_build_object('ok', true);
end $f$;
revoke all on function public.prompt_claim(text), public.review_claim(integer, integer), public.review_link_tap() from public, anon;
grant execute on function public.prompt_claim(text), public.review_claim(integer, integer), public.review_link_tap() to authenticated;
commit;

select x.*, (x.kinds_ok and x.rights_ok and x.one_per_day) as ready from (select
  (select count(*) = 2 from pg_constraint where conname in ('kl_prompts_kind_check', 'kl_prompt_daily_kind_check') and pg_get_constraintdef(oid) like '%review%') as kinds_ok,
  (has_function_privilege('authenticated', 'public.review_claim(integer, integer)', 'execute') and not has_function_privilege('anon', 'public.review_claim(integer, integer)', 'execute')
   and not has_function_privilege('anon', 'public.review_link_tap()', 'execute') and not has_table_privilege('authenticated', 'public.kl_prompts', 'select')) as rights_ok,
  (select md5(replace(prosrc, chr(13), '')) = 'd7fc41a9717cf262b67e2ed149059089' from pg_proc where proname = 'prompt_claim' and pronamespace = 'public'::regnamespace) as one_per_day,
  (select value from public.app_config where key = 'review_prompt_on') as review_prompt_on) x;
```

## 224_TEST_PLAY_REVIEW.sql
Good answer: `ALL 9 PASSED`

```sql
-- 224_TEST_PLAY_REVIEW.sql - run AFTER 223. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "PLAY REVIEW TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; d date := public.algiers_today(); r jsonb; e0 int; blocked boolean;
begin
  if to_regprocedure('public.review_claim(integer, integer)') is null then raise exception 'PLAY REVIEW TEST T1 FAILED: 223 has not run'; end if;
  select id into u from public.profiles order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  -- a clean student, inside this rolled-back test only
  delete from public.kl_prompts where user_id = u; delete from public.study_daily where user_id = u; delete from public.learn_lesson_progress where user_id = u;
  update public.profiles set created_at = now() - interval '100 days' where id = u;
  select coalesce(sum(shown), 0) into e0 from public.kl_prompt_daily where day = d and kind = 'review';
  insert into public.study_daily (user_id, day, answers) values (u, d, 5), (u, d - 1, 5), (u, d - 2, 5);
  update public.app_config set value = 'false'::jsonb where key = 'review_prompt_on';
  if public.review_claim(22, 9) ->> 'why' <> 'off' then raise exception 'PLAY REVIEW TEST T1 FAILED: asked while off'; end if;
  v_ok := v_ok + 1;
  update public.app_config set value = 'true'::jsonb where key in ('review_prompt_on', 'telegram_prompt_on');
  if public.review_claim(21, 9) ->> 'why' <> 'build' or public.review_claim(22, 4) ->> 'why' <> 'sessions' or public.review_claim(22, null) ->> 'why' <> 'sessions' then raise exception 'PLAY REVIEW TEST T2 FAILED'; end if;
  v_ok := v_ok + 1;
  delete from public.study_daily where user_id = u and day = d - 2;
  if public.review_claim(22, 9) ->> 'why' <> 'days' then raise exception 'PLAY REVIEW TEST T3 FAILED: asked after 2 days'; end if;
  insert into public.study_daily (user_id, day, answers) values (u, d - 9, 5);
  v_ok := v_ok + 1;
  insert into public.kl_prompts (user_id, kind, shown, last_day) values (u, 'notif_card', 1, d);
  if public.review_claim(22, 5) ->> 'why' <> 'other_today' then raise exception 'PLAY REVIEW TEST T4 FAILED: two prompts in one day'; end if;
  update public.kl_prompts set last_day = d - 5 where user_id = u;
  v_ok := v_ok + 1;
  r := public.review_claim(22, 5);
  if (r ->> 'show')::boolean is not true or (select shown from public.kl_prompt_daily where day = d and kind = 'review') <> e0 + 1 then raise exception 'PLAY REVIEW TEST T5 FAILED: %', r; end if;
  if (public.review_claim(22, 5) ->> 'show')::boolean then raise exception 'PLAY REVIEW TEST T5 FAILED: twice'; end if;
  v_ok := v_ok + 1;
  -- no other prompt on that day; the call to Google is counted
  if (public.prompt_claim('telegram') ->> 'show')::boolean or (public.prompt_claim('notif_sheet') ->> 'show')::boolean or (public.prompt_claim('notif_card') ->> 'show')::boolean then raise exception 'PLAY REVIEW TEST T6 FAILED: another prompt the same day'; end if;
  r := public.prompt_answer('review', 'accepted');   -- its own statement: a count read in the same statement would be the old one
  if r ->> 'ok' <> 'true' or (select accepted from public.kl_prompt_daily where day = d and kind = 'review') < 1 then raise exception 'PLAY REVIEW TEST T6 FAILED: count'; end if;
  v_ok := v_ok + 1;
  update public.kl_prompts set last_day = d - 59 where user_id = u and kind = 'review';
  if public.review_claim(22, 5) ->> 'why' <> 'too_soon' then raise exception 'PLAY REVIEW TEST T7 FAILED: 59 days'; end if;
  if (public.prompt_claim('notif_sheet') ->> 'show')::boolean is not true then raise exception 'PLAY REVIEW TEST T7 FAILED: the reminder sheet is blocked on other days'; end if;
  delete from public.kl_prompts where user_id = u and kind = 'notif_sheet';
  update public.kl_prompts set last_day = d - 60 where user_id = u and kind = 'review';
  if (public.review_claim(22, 5) ->> 'show')::boolean is not true then raise exception 'PLAY REVIEW TEST T7 FAILED: 60 days'; end if;
  update public.kl_prompts set last_day = d - 400, shown = 3 where user_id = u and kind = 'review';
  if public.review_claim(22, 5) ->> 'why' <> 'max' then raise exception 'PLAY REVIEW TEST T7 FAILED: 4th time'; end if;
  v_ok := v_ok + 1;
  r := public.review_link_tap();
  if r ->> 'ok' <> 'true' or not exists (select 1 from public.kl_prompt_daily where day = d and kind = 'review_link' and shown >= 1) then raise exception 'PLAY REVIEW TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;
  blocked := false;
  begin set local role anon; perform public.review_claim(22, 5); exception when insufficient_privilege then blocked := true; end;
  reset role;
  if not blocked then raise exception 'PLAY REVIEW TEST T9 FAILED: open without sign-in'; end if;
  v_ok := v_ok + 1;
  raise exception 'PLAY REVIEW TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

# Rollbacks (for your review only; the founder never runs these unless you say so)

## 210_ROLLBACK_PRIVATE_NOTES.sql

```sql
-- 210_ROLLBACK_PRIVATE_NOTES.sql - ONLY if the advisor asks. Puts the text of 204 back in the 10 functions and turns social_check_private off.
-- Deletes nothing: the table kl_private_checks stays (nothing reads it any more). Works with and without 206. Running 210 again brings it back.
-- CAREFUL: after this the server no longer knows social_notes_public. While social_notes is on, a modified app could post public notes again
-- (they are still checked first). So this file also closes social_notes; private notes stay saved.
-- Expected result: functions_of_204 = 10 | notes_closed = true
begin;
set local lock_timeout = '5s';
update public.app_config set value = 'false'::jsonb where key in ('social_notes', 'social_notes_public', 'social_check_private');

create or replace function public._note_visible(p_user uuid, p_owner uuid, p_public boolean, p_state text)
returns boolean language sql stable security definer set search_path = public as $f$
  -- THE one rule for reading a note. Private = owner only.
  select case when p_owner = p_user then p_state in ('live', 'hidden')
              else p_public and p_state = 'live' and not public._social_blocked(p_user, p_owner) end
$f$;

create or replace function public.note_begin(p_note uuid, p_subject text, p_public boolean, p_pages jsonb,
  p_chapter text default null, p_chapter_no int default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- p_pages = [[width, height], ...] in order. Answers one upload id per page. The same p_note again = the same answer.
-- p_public = the wish of the student: nobody sees the note before the check of the photos.
declare uid uuid := auth.uid(); e text := public._note_gate(); n public.kl_notes; c int; v_ch text := nullif(trim(p_chapter), ''); i int;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if p_note is null or p_public is null or p_subject is null or jsonb_typeof(p_pages) is distinct from 'array' then
    return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  c := jsonb_array_length(p_pages);
  if c < 1 or c > 10 then return jsonb_build_object('ok', false, 'error', 'bad_pages'); end if;
  if p_subject not in ('svt', 'physics', 'chemistry', 'maths', 'historyGeo', 'philosophy', 'english', 'arabic', 'french',
                       'islamic', 'tamazight', 'general')
     or length(v_ch) > 80 or v_ch ~ '[0-9]{5}|@|https?:|www\.' or p_chapter_no not between 1 and 99
     or exists (select 1 from jsonb_array_elements(p_pages) x
                 where not coalesce(jsonb_typeof(x) = 'array' and jsonb_array_length(x) = 2
                        and jsonb_typeof(x -> 0) = 'number' and jsonb_typeof(x -> 1) = 'number'
                        and (x ->> 0)::numeric between 1 and 1280 and (x ->> 1)::numeric between 1 and 1280, false)) then
    return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_note:' || uid::text, 0));
  select * into n from public.kl_notes where id = p_note;
  if n.id is not null then
    if n.owner <> uid or n.state <> 'draft' or n.pages <> c then return jsonb_build_object('ok', false, 'error', 'bad_id'); end if;
  else
    if not public._terms_ok(uid) then return jsonb_build_object('ok', false, 'error', 'terms'); end if;
    if p_public then
      e := public._public_problem(uid);
      if e is null and public._note_public_today(uid) >= 10 then e := 'daily_limit'; end if;
      if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
    end if;
    if (select count(*) from public.kl_notes where owner = uid and state in ('live', 'hidden')) >= 200 then
      return jsonb_build_object('ok', false, 'error', 'full'); end if;
    -- unfinished posts too: nobody can fill the storage with drafts
    if (select count(*) from public.kl_notes where owner = uid and created_at > now() - interval '24 hours') >= 40 then
      return jsonb_build_object('ok', false, 'error', 'daily_limit'); end if;
    insert into public.kl_notes (id, owner, subject, chapter, chapter_no, wants_public, pages)
    values (p_note, uid, p_subject, v_ch, p_chapter_no, p_public, c);
    for i in 1..c loop
      insert into public.kl_note_pages (note_id, position, file_key, width, height)
      values (p_note, i, 'social/notes/' || uid || '/' || gen_random_uuid() || '.jpg',
              (p_pages -> (i - 1) ->> 0)::numeric::int, (p_pages -> (i - 1) ->> 1)::numeric::int);
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'note', p_note, 'uploads', (select jsonb_agg(jsonb_build_object('id', g.id,
    'position', g.position, 'done', g.state = 'stored') order by g.position) from public.kl_note_pages g where g.note_id = p_note));
end
$f$;

create or replace function public.note_publish(p_note uuid)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- the draft becomes a real note once every page is stored. For "public" it asks for the check. Call it again to know the answer:
-- check = none (private) | pending | clean (public now) | blocked (stays private, page = the first bad page)
declare uid uuid := auth.uid(); e text := public._note_gate(); n public.kl_notes;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_note:' || uid::text, 0));
  select * into n from public.kl_notes where id = p_note and owner = uid for update;
  if n.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if n.state = 'live' then return public._note_answer(p_note); end if;
  if n.state <> 'draft' then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if (select count(*) from public.kl_note_pages where note_id = p_note and state = 'stored') < n.pages then
    return jsonb_build_object('ok', false, 'error', 'pages_missing'); end if;
  if n.wants_public then
    e := public._public_problem(uid);
    if e is null and public._note_public_today(uid) >= 10 then e := 'daily_limit'; end if;
    if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  end if;
  update public.kl_notes set state = 'live', published_at = now() where id = p_note;
  if n.wants_public then perform public._note_check_start(p_note); end if;
  return (select public._note_answer(p_note));
end
$f$;

create or replace function public.note_set_public(p_note uuid, p_public boolean)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); e text := public._note_gate(); n public.kl_notes;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if p_public is null then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_note:' || uid::text, 0));
  select * into n from public.kl_notes where id = p_note and owner = uid and state in ('draft', 'live', 'hidden') for update;
  if n.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if n.state = 'hidden' then
    if n.is_public = p_public then return public._note_answer(p_note); end if;
    return jsonb_build_object('ok', false, 'error', 'hidden');                       -- under review: no change
  end if;
  if not p_public then
    update public.kl_notes set wants_public = false, is_public = false,
           check_state = case when check_state = 'pending' then 'none' else check_state end where id = p_note;
    perform public._check_stop(p_note);
    return public._note_answer(p_note);
  end if;
  if n.is_public or (n.wants_public and n.check_state = 'pending') then return public._note_answer(p_note); end if;
  if n.check_state = 'blocked' then return jsonb_build_object('ok', false, 'error', 'blocked', 'page', n.bad_page); end if;
  e := case when not public._terms_ok(uid) then 'terms' else public._public_problem(uid) end;
  if e is null and n.public_at is null and public._note_public_today(uid) >= 10 then e := 'daily_limit'; end if;
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if n.state = 'draft' then update public.kl_notes set wants_public = true where id = p_note;      -- checked when it is finished
  else perform public._note_check_start(p_note); end if;
  return (select public._note_answer(p_note));
end
$f$;

create or replace function public.feed_notes(p_filter text default 'all', p_subject text default null, p_cursor jsonb default null)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- 10 public notes: people I follow, then my stream, then the others; newest first inside each.
-- p_filter: all | following | stream. p_cursor = "next" of the page before. My own notes are not in the feed.
declare uid uuid := auth.uid(); e text := public._note_gate(); v_spec int; r record; a jsonb := '[]'::jsonb; nx jsonb; k int := 0;
  c_t int; c_at timestamptz; c_id uuid;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if coalesce(p_filter, 'all') not in ('all', 'following', 'stream') then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  if jsonb_typeof(p_cursor) = 'object' then
    begin c_t := (p_cursor ->> 't')::int; c_at := (p_cursor ->> 'at')::timestamptz; c_id := (p_cursor ->> 'id')::uuid;
    exception when others then return jsonb_build_object('ok', false, 'error', 'bad_input'); end;
  end if;
  select speciality_id into v_spec from public.profiles where id = uid;
  for r in
    select n as note, x.t from public.kl_notes n join public.profiles p on p.id = n.owner,
      lateral (select case when exists (select 1 from public.kl_follows f where f.follower = uid and f.followee = n.owner and f.ended_at is null) then 0
                           when p.speciality_id = v_spec then 1 else 2 end as t) x
     where n.state = 'live' and n.is_public and n.owner <> uid and nullif(p.username, '') is not null
       and (p_subject is null or n.subject = p_subject)
       and case coalesce(p_filter, 'all') when 'following' then x.t = 0 when 'stream' then p.speciality_id = v_spec else true end
       and (c_t is null or x.t > c_t or (x.t = c_t and (n.published_at, n.id) < (c_at, c_id)))
       and not public._social_blocked(uid, n.owner)
     order by x.t, n.published_at desc, n.id desc limit 11 loop
    k := k + 1;
    if k > 10 then return jsonb_build_object('ok', true, 'notes', a, 'next', nx); end if;
    a := a || public._note_card(r.note, uid);
    nx := jsonb_build_object('t', r.t, 'at', (r.note).published_at, 'id', (r.note).id);
  end loop;
  return jsonb_build_object('ok', true, 'notes', a, 'next', null);
end
$f$;

create or replace function public.notes_home()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- Home shelf: the 3 subjects of MY stream with the most public notes of the last 30 days
declare uid uuid := auth.uid(); e text := public._note_gate();
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  return jsonb_build_object('ok', true, 'folders', coalesce((select jsonb_agg(jsonb_build_object('subject', z.subject, 'n', z.n) order by z.n desc, z.subject)
    from (select n.subject, count(*)::int as n from public.kl_notes n join public.profiles p on p.id = n.owner
           where n.state = 'live' and n.is_public and n.owner <> uid and n.published_at > now() - interval '30 days'
             and p.speciality_id = (select speciality_id from public.profiles where id = uid)
             and not public._social_blocked(uid, n.owner)
           group by n.subject order by count(*) desc, n.subject limit 3) z), '[]'::jsonb));
end
$f$;

create or replace function public.report_item(p_kind text, p_item uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 3 different students = hidden at once + one Telegram line to the founder. The reporter is never shown to anyone.
declare uid uuid := auth.uid(); e text := public._social_gate(case p_kind when 'desk' then 'social_desk' else 'social_notes' end); o uuid; n int;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if coalesce(p_reason, '') not in ('face', 'name', 'school', 'insult', 'shocking', 'other') then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_report:' || p_item::text, 0));
  if exists (select 1 from public.kl_reports where item_kind = p_kind and item_id = p_item and reporter = uid) then
    return jsonb_build_object('ok', true, 'again', true); end if;
  o := public._item_owner(uid, p_kind, p_item);
  if o is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if o = uid then return jsonb_build_object('ok', false, 'error', 'self'); end if;
  if (select count(*) from public.kl_reports where reporter = uid and created_at > now() - interval '24 hours') >= 20 then
    return jsonb_build_object('ok', false, 'error', 'daily_limit'); end if;
  insert into public.kl_reports (item_kind, item_id, reporter, reason) values (p_kind, p_item, uid, p_reason);
  select count(*) into n from public.kl_reports where item_kind = p_kind and item_id = p_item and resolved_at is null;
  if n >= 3 and public._item_hide(p_kind, p_item) then
    insert into public.kl_social_alerts (item_kind, item_id, reports) values (p_kind, p_item, n);
  end if;
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public.media_check_claim(p_user uuid default null, p_item uuid default null, p_limit int default 5)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- photos to check now, oldest first. p_item + p_user = only this item of this student (just posted); both null = the 15-minute round.
-- The neurons are set aside BEFORE the call, so many calls at once can never pass the limit of the day.
declare v_day date := (now() at time zone 'UTC')::date; d public.kl_photo_check_days; v_max numeric; v_cost numeric; n int; c record; k text; a jsonb := '[]'::jsonb;
begin
  if (p_item is null) <> (p_user is null) then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric end into v_max from public.app_config where key = 'social.ai_day_limit';
  select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric end into v_cost from public.app_config where key = 'social.ai_check_cost';
  v_max := coalesce(v_max, 9000); v_cost := greatest(coalesce(v_cost, 10), 1);
  insert into public.kl_photo_check_days (day) values (v_day) on conflict (day) do nothing;
  select * into d from public.kl_photo_check_days where day = v_day for update;
  n := least(greatest(coalesce(p_limit, 5), 1), 10, greatest(floor((v_max - d.neurons) / v_cost), 0)::int);
  if d.stopped or n < 1 then return jsonb_build_object('ok', true, 'stop', 'budget', 'files', a); end if;
  for c in select q.* from public.kl_photo_checks q
            where q.state = 'waiting' and q.next_at <= now() and (p_item is null or (q.item_id = p_item and q.owner = p_user))
              and public._social_on(case q.item_kind when 'desk' then 'social_desk' else 'social_notes' end, q.owner)
            order by q.next_at, q.created_at, q.id limit n for update skip locked loop
    k := public._check_key(c.item_kind, c.id);
    if k is null then update public.kl_photo_checks set state = 'stopped' where id = c.id; continue; end if;
    update public.kl_photo_checks set tries = least(c.tries + 1, 1000), next_at = now() + interval '5 minutes' * (2 ^ least(c.tries, 5)),
           day = v_day, reserved = v_cost where id = c.id;
    update public.kl_photo_check_days set neurons = neurons + v_cost, calls = calls + 1 where day = v_day;
    a := a || jsonb_build_object('id', c.id, 'key', k);
  end loop;
  return jsonb_build_object('ok', true, 'files', a);
end
$f$;

create or replace function public.media_check_done(p_results jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- p_results = [{"id", "nudity", "face", "personal_info", "unsure", "neurons"}] or [{"id", "error": "failed" | "quota"}].
-- Clean only if all four are exactly false. Anything missing, null or not true/false = unsure = blocked. An error = still waiting.
declare x jsonb; c public.kl_photo_checks; w text[]; k text; v_real numeric; out jsonb := '[]'::jsonb; it record; seen uuid[] := '{}'; kinds text[] := '{}'; i int;
begin
  if jsonb_typeof(p_results) is distinct from 'array' or jsonb_array_length(p_results) > 20 then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  for x in select e from jsonb_array_elements(p_results) e order by e ->> 'id' loop
    if coalesce(x ->> 'id', '') !~ '^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$' then continue; end if;
    select * into c from public.kl_photo_checks where id = (x ->> 'id')::uuid for update;
    if c.id is null or c.tries = 0 or c.state not in ('waiting', 'stopped') then continue; end if;
    if x ? 'error' then
      update public.kl_photo_check_days set errors = errors + 1, stopped = stopped or x ->> 'error' = 'quota' where day = c.day;
      update public.kl_photo_checks set reserved = 0 where id = c.id;                 -- the neurons set aside stay counted
      continue;
    end if;
    w := '{}';
    foreach k in array array['nudity', 'face', 'personal_info', 'unsure'] loop
      if jsonb_typeof(x -> k) is distinct from 'boolean' then w := w || 'unsure'::text; elsif x -> k = 'true'::jsonb then w := w || k; end if;
    end loop;
    select array_agg(distinct z) into w from unnest(w) z;
    v_real := case when jsonb_typeof(x -> 'neurons') = 'number' and (x ->> 'neurons')::numeric between 0 and 1000 then (x ->> 'neurons')::numeric else c.reserved end;
    update public.kl_photo_checks set state = case when w is null then 'clean' else 'blocked' end, why = w, reserved = 0, checked_at = now() where id = c.id;
    update public.kl_photo_check_days set neurons = greatest(neurons - c.reserved + v_real, 0),
           clean = clean + case when w is null then 1 else 0 end, blocked = blocked + case when w is null then 0 else 1 end where day = c.day;
    if not c.item_id = any(seen) then seen := seen || c.item_id; kinds := kinds || c.item_kind; end if;
  end loop;
  for i in 1..cardinality(seen) loop perform public._item_checked(kinds[i], seen[i]); end loop;
  return jsonb_build_object('ok', true, 'items', cardinality(seen));
end
$f$;

create or replace function public.media_check_report()
returns jsonb language sql stable security definer set search_path = public as $f$
  -- for the founder's daily report: numbers only. today / yesterday = UTC days (the day of the free neurons).
  select jsonb_build_object('limit', (select value from public.app_config where key = 'social.ai_day_limit'),
    'waiting', (select count(*) from public.kl_photo_checks where state = 'waiting'),
    'oldest_waiting_min', (select floor(extract(epoch from now() - min(created_at)) / 60) from public.kl_photo_checks where state = 'waiting'),
    'today', coalesce((select to_jsonb(d) from public.kl_photo_check_days d where d.day = (now() at time zone 'UTC')::date), '{}'::jsonb),
    'yesterday', coalesce((select to_jsonb(d) from public.kl_photo_check_days d where d.day = (now() at time zone 'UTC')::date - 1), '{}'::jsonb))
$f$;

commit;
select (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and position('210' in p.prosrc) = 0
     and p.proname in ('_note_visible', 'note_begin', 'note_publish', 'note_set_public', 'feed_notes', 'notes_home', 'report_item', 'media_check_claim', 'media_check_done', 'media_check_report')) as functions_of_204,
  not exists (select 1 from public.app_config where key in ('social_notes', 'social_notes_public', 'social_check_private') and value <> 'false'::jsonb) as notes_closed;
```

## 213_ROLLBACK_TM_TECHNOLOGY.sql

```sql
-- 213_ROLLBACK_TM_TECHNOLOGY.sql  (only if the advisor says so). Puts back the text of my_module_ids() from before 213 and
-- closes the two option functions. The module rows, names and choices STAY (nothing is deleted); 3016-3019 then show in every TM
-- student's module list, but still without any published lesson. REFUSES while a technology module is open for students.
-- Expected result: list_before_213 = true | students_can_call = false
begin;
do $chk$ declare h text; begin
  if exists (select 1 from public.content_v2_releases where module_id between 3016 and 3019 and state = 'live') then
    raise exception '213 ROLLBACK STOPPED: a technology module is live. Run content_v2_set_state(module, ''off'') first. Nothing changed.'; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids';
  if h is distinct from 'fa6b73dde95ffdf8495d22c8daf17beb' and h is distinct from 'f47468e5c5c237afbefd40813eb05137' then
    raise exception '213 ROLLBACK STOPPED: my_module_ids is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;
create or replace function public.my_module_ids()
 returns setof bigint
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select m.id
  from public.profiles p
  join public.specialities s on s.id = p.speciality_id
  join public.study_modules m
    on m.academic_year = p.academic_year
   and (m.speciality_id = p.speciality_id
        or (m.speciality_id is null and m.domain_id = s.domain_id)
        or exists (select 1 from public.kl_module_links ml where ml.module_id = m.id and ml.speciality_id = p.speciality_id))
   and (m.university_id is null or m.university_id = p.university_id)
  where p.id = auth.uid()
    and not exists (select 1 from public.kl_module_hidden h where h.module_id = m.id)
$function$;

do $r$ begin
  if to_regprocedure('public.set_my_tech_option(text)') is not null then
    revoke execute on function public.get_my_tech_option(), public.set_my_tech_option(text) from authenticated; end if;
end $r$;
commit;
select (select md5(replace(prosrc, chr(13), '')) = 'fa6b73dde95ffdf8495d22c8daf17beb' from pg_proc where proname = 'my_module_ids' and pronamespace = 'public'::regnamespace) as list_before_213,
       has_function_privilege('authenticated', 'public.set_my_tech_option(text)', 'execute') as students_can_call;
```

## 215_ROLLBACK_GE_HIDDEN.sql

```sql
-- 215_ROLLBACK_GE_HIDDEN.sql  (only if the advisor says so). Removes ONLY the links and names that 215 added and logged.
-- The module rows 3021-3024 STAY (module rows are never deleted) and the GE offer stays OFF. REFUSES if GE is open or if
-- 3021-3024 already have lessons. Safe to run twice. Expected result: links_left = 0 | names_left = 0 | ge_open = false
begin;
do $chk$ begin
  if exists (select 1 from public.learn_lessons where module_id between 3021 and 3024) or exists (select 1 from public.kl_offers where speciality_id = 77 and enabled) then
    raise exception '215 ROLLBACK STOPPED: GE has lessons or is open. Nothing changed.'; end if;
end $chk$;
delete from public.kl_module_links k using public.content_v2_log g where g.file = '215' and g.action = 'module_link'
   and k.module_id = (g.detail ->> 'module_id')::bigint and k.speciality_id = (g.detail ->> 'speciality_id')::int;
delete from public.kl_module_meta mm using public.content_v2_log g where g.file = '215' and g.action = 'module_meta' and mm.module_id = (g.detail ->> 'module_id')::bigint;
delete from public.content_v2_log where file = '215' and action in ('module_link', 'module_meta');
commit;
select (select count(*) from public.kl_module_links where speciality_id = 77 and module_id in (3005, 3007)) as links_left,
       (select count(*) from public.kl_module_meta where module_id between 3021 and 3024) as names_left,
       exists (select 1 from public.kl_offers where speciality_id = 77 and enabled) as ge_open;
```

## 217_ROLLBACK_V2_CDN_ROLLOUT.sql

```sql
-- 217_ROLLBACK_V2_CDN_ROLLOUT.sql  (only if the advisor says so). Closes V2 for students at once: percent 0, and the app can no
-- longer ask for the CDN list (build 22 then uses the old way: test accounts only). Nothing is deleted; student progress stays.
-- FASTER way to close V2 without a rollback:  select public.content_v2_rollout(0);
-- Expected result: cdn_percent = 0 | students_can_ask = false
begin;
update public.content_v2_settings set value = '0'::jsonb, updated_at = now() where key = 'cdn_percent';
do $r$ begin
  if to_regprocedure('public.content_v2_index(integer)') is not null then revoke execute on function public.content_v2_index(integer) from authenticated; end if;
end $r$;
commit;
select (select value from public.content_v2_settings where key = 'cdn_percent') as cdn_percent,
       has_function_privilege('authenticated', 'public.content_v2_index(integer)', 'execute') as students_can_ask;
```

## 219_ROLLBACK_OPTION_ORDER.sql

```sql
-- 219_ROLLBACK_OPTION_ORDER.sql  (only if the advisor says so). Puts back the submit_answer() text of file 141 and closes the
-- re-order function. Questions already re-ordered STAY re-ordered (they are correct); the table stays. REFUSES during the 14 days
-- after a re-order, because phones with an old file would then be graded wrong.
-- Expected result: grading_of_141 = true | script_can_reorder = false
begin;
do $chk$ declare h text; begin
  if exists (select 1 from public.learn_option_orders where grace_until > now()) then
    raise exception '219 ROLLBACK STOPPED: questions were re-ordered less than 14 days ago. Nothing changed.'; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'submit_answer';
  if h is distinct from 'f450754724a2743bb502a0c0972576ea' and h is distinct from '6b8bbec6a47836b3babce675887b821f' then
    raise exception '219 ROLLBACK STOPPED: submit_answer is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;
CREATE OR REPLACE FUNCTION public.submit_answer(p_question bigint, p_choice integer, p_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid := auth.uid();
  q   public.learn_questions;
  les public.learn_lessons;
  ok  boolean;
  v_at    timestamptz := public._clamp_at(p_at);
  v_day   date := (v_at at time zone 'Africa/Algiers')::date;
  v_since timestamptz := (v_day::timestamp at time zone 'Africa/Algiers');
  v_tried boolean;
  v_right boolean;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into q from public.learn_questions where id = p_question;
  if q.id is null then raise exception 'question_not_found'; end if;
  select * into les from public.learn_lessons where id = q.lesson_id and (status = 'published' or v2_state = 'v2');   -- 141: V2
  if les.id is null or not public.user_in_module(les.module_id) then
    raise exception 'not_available';
  end if;

  select count(*) > 0, coalesce(bool_or(a.is_correct), false) into v_tried, v_right
    from public.learn_quiz_attempts a
   where a.user_id = uid and a.question_id = q.id and a.created_at >= v_since
     and a.created_at < v_since + interval '1 day';

  ok := (p_choice = q.correct_index);
  insert into public.learn_quiz_attempts (user_id, lesson_id, question_id, chosen_index, is_correct, created_at)
  values (uid, les.id, q.id, p_choice, ok, v_at);

  if not ok then
    -- founder decision B10/3: only cards without progress go to box 1; existing boxes are kept.
    insert into public.learn_card_progress (user_id, card_id, box, due_at)
    select uid, c.id, 1, v_at from public.learn_cards c where c.lesson_id = les.id
    on conflict (user_id, card_id) do nothing;
  end if;

  if not v_tried then   -- 77: distinct questions answered that day (streak rule: 5 answers)
    insert into public.study_daily (user_id, day, answers) values (uid, v_day, 1)
    on conflict (user_id, day) do update set answers = public.study_daily.answers + 1;
  end if;

  perform public._touch_activity(uid, case when ok and not v_right then 3
                                           when not ok and not v_tried then 1
                                           else 0 end, v_day);
  return jsonb_build_object('correct', ok, 'correct_index', q.correct_index);
end $function$;

do $r$ begin
  if to_regprocedure('public.content_reorder_options(jsonb)') is not null then revoke execute on function public.content_reorder_options(jsonb) from service_role; end if;
end $r$;
commit;
select (select md5(replace(prosrc, chr(13), '')) = 'f450754724a2743bb502a0c0972576ea' from pg_proc where proname = 'submit_answer' and pronamespace = 'public'::regnamespace) as grading_of_141,
       has_function_privilege('service_role', 'public.content_reorder_options(jsonb)', 'execute') as script_can_reorder;
```

## 221_ROLLBACK_BUILD22_COUNTERS.sql

```sql
-- 221_ROLLBACK_BUILD22_COUNTERS.sql  (only if the advisor says so). Clips OFF, app_seen back to the text of 190, the new functions
-- closed. The two totals tables stay (nothing is deleted). Expected result: lesson_clips = false | app_seen_190 = true | students_can_send = false
begin;
do $chk$ declare h text; begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'app_seen';
  if h is distinct from '10e144ce10c291c2ca2438e6b4db1c1b' and h is distinct from '3b301b06005d7111e4fb22005c6b52a2' then raise exception '221 ROLLBACK STOPPED: app_seen has another text (md5 %). Nothing changed.', h; end if;
end $chk$;
update public.app_config set value = 'false'::jsonb where key = 'lesson_clips';
create or replace function public.app_seen(p_build integer, p_flags jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  v_day date := public.algiers_today();
  f jsonb := '{}'::jsonb;
  k text;
  v jsonb;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_build is null or p_build < 1 or p_build > 99999 then return jsonb_build_object('ok', false, 'error', 'bad_build'); end if;
  if not exists (select 1 from public.profiles p where p.id = uid) then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  if p_flags is not null and jsonb_typeof(p_flags) = 'object' then
    for k, v in select e.key, e.value from jsonb_each(p_flags) e loop
      if k = any (array['plan_start', 'plan_done', 'placement', 'offline_prep', 'solid', 'reels',
                        'challenge_sent', 'challenge_played']) and jsonb_typeof(v) = 'number' then
        f := f || jsonb_build_object(k, least(greatest(floor((v #>> '{}')::numeric), 0), 999)::int);
      end if;
    end loop;
  end if;
  insert into public.kl_app_seen as s (user_id, day, build, flags) values (uid, v_day, p_build, f)
  on conflict (user_id, day) do update
     set build = greatest(s.build, excluded.build),
         flags = (select coalesce(jsonb_object_agg(x.key, x.n), '{}'::jsonb)
                    from (select e.key, max((e.value #>> '{}')::int) as n
                            from (select * from jsonb_each(s.flags) union all select * from jsonb_each(excluded.flags)) e
                           group by e.key) x),
         updated_at = now();
  return jsonb_build_object('ok', true);
end $$;
do $r$ begin
  if to_regprocedure('public.lesson_clip_counts(integer, jsonb)') is not null then
    revoke execute on function public.lesson_clip_counts(integer, jsonb), public.lesson_clip_report(integer) from authenticated;
    revoke execute on function public.brain_shadow_save(date, text, jsonb, integer) from service_role; end if;
end $r$;
commit;
select (select value from public.app_config where key = 'lesson_clips') as lesson_clips,
  (select md5(replace(prosrc, chr(13), '')) = '10e144ce10c291c2ca2438e6b4db1c1b' from pg_proc where proname = 'app_seen' and pronamespace = 'public'::regnamespace) as app_seen_190,
  has_function_privilege('authenticated', 'public.lesson_clip_counts(integer, jsonb)', 'execute') as students_can_send;
```

## 223_ROLLBACK_PLAY_REVIEW.sql

```sql
-- 223_ROLLBACK_PLAY_REVIEW.sql  (only if the advisor says so). Switch OFF, prompt_claim back to the text of 197, the two new functions
-- closed. Nothing is deleted: the counters and the wider "kind" rule stay (they are harmless).
-- Expected result: review_prompt_on = false | prompt_claim_197 = true | students_can_ask = false
begin;
do $chk$ declare h text; begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'prompt_claim';
  if h is distinct from '4604a77dee02cf971148e0f124718ab1' and h is distinct from 'd7fc41a9717cf262b67e2ed149059089' then
    raise exception '223 ROLLBACK STOPPED: prompt_claim is not the known text (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;
update public.app_config set value = 'false'::jsonb where key = 'review_prompt_on';
create or replace function public.prompt_claim(p_kind text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $f$
-- 197: may this prompt be shown now? show = true is counted at once (two phones, a double tap: only one yes).
declare
  uid uuid := auth.uid();
  v_today date := public.algiers_today();
  v_first date;
  v_max int;
  v_gap int;
  v_url text;
  r public.kl_prompts;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_kind is null or p_kind not in ('notif_sheet', 'notif_card', 'telegram') then
    return jsonb_build_object('ok', false, 'error', 'bad_kind');
  end if;
  -- one claim at a time per student (the lock also makes the same-day rule between the two sheets safe)
  select (p.created_at at time zone 'Africa/Algiers')::date into v_first from public.profiles p where p.id = uid;
  if not found then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_prompts:' || uid::text, 0));

  if p_kind = 'telegram' then
    v_max := 3; v_gap := 14;
    if not exists (select 1 from public.app_config c where c.key = 'telegram_prompt_on' and c.value = 'true'::jsonb) then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'off');
    end if;
    select c.value #>> '{}' into v_url from public.app_config c where c.key = 'telegram_url';
    if v_url is null or v_url !~ '^https://t\.me/[A-Za-z0-9_+/-]{3,80}$' then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'no_url');
    end if;
    if v_first is null or v_first >= v_today then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'first_day');
    end if;
  else
    v_max := 5; v_gap := 3;
  end if;

  select * into r from public.kl_prompts k where k.user_id = uid and k.kind = p_kind;
  if found then
    if p_kind = 'telegram' and r.accepted then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'joined');
    end if;
    if p_kind = 'notif_card' and r.last_day = v_today and r.answered < r.shown then
      return jsonb_build_object('ok', true, 'show', true);        -- the same card, still on Home today: not counted again
    end if;
    if r.shown >= v_max then return jsonb_build_object('ok', true, 'show', false, 'why', 'max'); end if;
    if r.last_day > v_today - v_gap then return jsonb_build_object('ok', true, 'show', false, 'why', 'too_soon'); end if;
  end if;
  -- never the two sheets on the same day
  if p_kind <> 'notif_card' and exists (select 1 from public.kl_prompts k where k.user_id = uid and k.last_day = v_today
       and k.kind = case p_kind when 'telegram' then 'notif_sheet' else 'telegram' end) then
    return jsonb_build_object('ok', true, 'show', false, 'why', 'other_today');
  end if;

  insert into public.kl_prompts as k (user_id, kind, shown, last_day) values (uid, p_kind, 1, v_today)
  on conflict (user_id, kind) do update set shown = k.shown + 1, last_day = v_today;
  insert into public.kl_prompt_daily as d (day, kind, shown) values (v_today, p_kind, 1)
  on conflict (day, kind) do update set shown = d.shown + 1;
  return jsonb_strip_nulls(jsonb_build_object('ok', true, 'show', true, 'url', v_url));
end
$f$;

do $r$ begin
  if to_regprocedure('public.review_claim(integer, integer)') is not null then
    revoke execute on function public.review_claim(integer, integer), public.review_link_tap() from authenticated; end if;
end $r$;
commit;
select (select value from public.app_config where key = 'review_prompt_on') as review_prompt_on,
  (select md5(replace(prosrc, chr(13), '')) = '4604a77dee02cf971148e0f124718ab1' from pg_proc where proname = 'prompt_claim' and pronamespace = 'public'::regnamespace) as prompt_claim_197,
  has_function_privilege('authenticated', 'public.review_claim(integer, integer)', 'execute') as students_can_ask;
```
