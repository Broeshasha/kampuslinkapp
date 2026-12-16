-- 139_CONTENT_V2_SCHEMA.sql  (Content V2 upload, founder decisions 9 + 16 Dec 2026; advisor answers in BASELINE_138.md)
--
-- INSERT-ONLY design: the new lesson content ("V2") goes into the SAME tables as NEW rows next to the old ones.
-- A V2 row is marked by the new column v2_state ('v2_draft' -> 'v2'; 'v2_removed' = hidden). Its status stays
-- 'draft', NEVER 'published'. Every reader of the Play app 1.4.0 filters status = 'published', so 1.4.0 never sees a
-- V2 row. No status CHECK is widened (not needed). Nothing is deleted, no old row is changed, no DROP.
--
-- What it does:
--   1) New NULLABLE columns (null = an old V1 row, which therefore behaves exactly as today):
--        learn_lessons   ref, v2_state, v1_id
--        learn_cards     ref, skill_id, qtype, v2_state, v1_id         learn_card_i18n  explanation
--        learn_questions ref, skill_id, qtype, tgroup, expected_time_s, v2_state, v1_id
--      ref = the content file id ("v2/chapter_02/ep1", "q_e01"); v1_id = the old row with the same file id
--      (progress carry-over map: student progress stays on the old rows, nothing is moved).
--      Unique keys on (module_id, ref) / (lesson_id, ref): old rows have ref = null, so they are not affected.
--   2) New tables (RLS on, no student access; read through functions only):
--        content_v2_releases  one row per module: rev counter, state draft/live/off, later the v2/ CDN path
--        content_v2_items     sets, practice, exams, glossary of V2 (own table: the sets/practice/exam tables have a
--                             trigger we do not have the text of, so V2 never writes into them)
--        learn_skills         skills per (module, skill) (3004/3014 share ids, 3015 reuses M-* ids)
--        content_v2_settings  'percent' = 0 (nobody gets V2), content_v2_testers = the founder's test accounts
--        content_v2_log       what 143/145 added (their rollbacks remove only that)
--   3) The version trigger trg_bump_module_version: one more rule, "skip V2 rows", so a V2 insert never bumps
--      module_content_versions (1.4.0 phones keep their CDN copy, no re-download). For old rows it does exactly the
--      same as today (test 140 proves it).
--
-- STOPS (changes nothing) if a lesson table or a column the V2 importer writes is missing, or if the trigger function
-- is not the expected version (md5 of 138). Safe to run twice. Run at a quiet hour (short table locks while columns
-- are added). Test: 140_TEST_CONTENT_V2_SCHEMA.sql. Rollback: 139_ROLLBACK_CONTENT_V2_SCHEMA.sql.
-- Expected result (last select): columns_15 = 15 | tables_6 = 6 | trigger_v2 = true | percent = 0 | ready = true

begin;

do $chk$
declare h text; v_missing text;
begin
  select string_agg(t, ', ') into v_missing from unnest(array['learn_lessons','learn_lesson_i18n','learn_cards',
    'learn_card_i18n','learn_questions','learn_question_i18n','study_modules','module_content_versions','profiles']) t
   where to_regclass('public.' || t) is null;
  if v_missing is not null then raise exception '139 STOPPED: table(s) missing: %. Nothing changed.', v_missing; end if;
  -- the columns the V2 import writes (same as the old importer wrote): all must exist
  select string_agg(x, ', ') into v_missing from unnest(array[
      'learn_lessons.module_id','learn_lessons.position','learn_lessons.status','learn_lessons.source_lang',
      'learn_lessons.generated_by','learn_lessons.needs_review','learn_lessons.rights_status','learn_lessons.chapter_ref',
      'learn_lessons.unit_number','learn_lessons.unit_title','learn_lessons.estimated_minutes',
      'learn_lesson_i18n.title','learn_lesson_i18n.summary','learn_lesson_i18n.body_md','learn_lesson_i18n.key_terms',
      'learn_lesson_i18n.blocks','learn_cards.position','learn_cards.concept','learn_cards.difficulty','learn_cards.card_kind',
      'learn_cards.figure','learn_cards.source','learn_cards.based_on','learn_cards.hidden','learn_card_i18n.front',
      'learn_card_i18n.back','learn_questions.kind','learn_questions.correct_index','learn_questions.position',
      'learn_questions.concept','learn_questions.difficulty','learn_questions.figure','learn_questions.option_figures',
      'learn_questions.source','learn_questions.based_on','learn_questions.hidden','learn_question_i18n.prompt',
      'learn_question_i18n.options','learn_question_i18n.explanation']) x
   where not exists (select 1 from information_schema.columns c where c.table_schema = 'public'
                       and c.table_name = split_part(x, '.', 1) and c.column_name = split_part(x, '.', 2));
  if v_missing is not null then raise exception '139 STOPPED: column(s) missing: %. Nothing changed. Send this line to Claude.', v_missing; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = 'trg_bump_module_version' and p.pronamespace = 'public'::regnamespace;
  -- 5b8f... = production on 9 Dec (138); the other = this file already ran
  if h is distinct from '5b8f3ea70a975377662ccffba54b8bac' and h is distinct from '7c47be1ffbe4a6614b41c555194f96e5' then
    raise exception '139 STOPPED: trg_bump_module_version is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $chk$;

-- 1) new nullable columns (adding a nullable column fires no row trigger and changes no old row)
alter table public.learn_lessons   add column if not exists ref text, add column if not exists v2_state text,
                                   add column if not exists v1_id bigint;
alter table public.learn_cards     add column if not exists ref text, add column if not exists skill_id text,
                                   add column if not exists qtype text, add column if not exists v2_state text,
                                   add column if not exists v1_id bigint;
alter table public.learn_card_i18n add column if not exists explanation text;
alter table public.learn_questions add column if not exists ref text, add column if not exists skill_id text,
                                   add column if not exists qtype text, add column if not exists tgroup text,
                                   add column if not exists expected_time_s integer, add column if not exists v2_state text,
                                   add column if not exists v1_id bigint;

do $c$
declare t text;
begin
  foreach t in array array['learn_lessons','learn_cards','learn_questions'] loop
    if not exists (select 1 from pg_constraint where conname = t || '_v2_state_check') then
      execute format($f$alter table public.%I add constraint %I check (v2_state in ('v2_draft','v2','v2_removed'))$f$,
                     t, t || '_v2_state_check');
    end if;
  end loop;
  foreach t in array array['learn_cards','learn_questions'] loop
    if not exists (select 1 from pg_constraint where conname = t || '_qtype_check') then
      execute format($f$alter table public.%I add constraint %I check (qtype in ('mcq','true_false','numeric','flashcard'))$f$,
                     t, t || '_qtype_check');
    end if;
  end loop;
end $c$;

-- one V2 row per file id (old rows: ref is null, never in conflict)
create unique index if not exists learn_lessons_v2_ref_uidx   on public.learn_lessons (module_id, ref);
create unique index if not exists learn_cards_v2_ref_uidx     on public.learn_cards (lesson_id, ref);
create unique index if not exists learn_questions_v2_ref_uidx on public.learn_questions (lesson_id, ref);

-- 2) new tables
create table if not exists public.content_v2_releases (
  module_id  bigint primary key references public.study_modules(id),
  rev        integer not null default 0,                 -- +1 per import run that added rows
  state      text not null default 'draft' check (state in ('draft','live','off')),
  cdn_path   text check (cdn_path is null or cdn_path ~ '^v2/m/[0-9]+/[0-9]+-[0-9a-f]{16}/manifest\.json$'),
  cdn_rev    integer,
  counts     jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.content_v2_items (
  module_id   bigint not null references public.study_modules(id),
  kind        text not null check (kind in ('set','practice','exam','glossary')),
  ref         text not null,                             -- same ref as the V1 row (chapter_02/set_04), exams: paper id
  chapter_ref text,
  position    integer,
  v1_id       bigint,                                    -- the V1 set / practice / exam row with the same ref (progress)
  skill_id    text,
  body        jsonb not null,
  v2_state    text not null default 'v2_draft' check (v2_state in ('v2_draft','v2','v2_removed')),
  created_at  timestamptz not null default now(),
  primary key (module_id, kind, ref)
);
create table if not exists public.learn_skills (
  module_id     bigint not null references public.study_modules(id),
  skill_id      text not null,
  chapter_ref   text,
  position      integer,
  name          jsonb not null default '{}'::jsonb,
  short_title   jsonb,
  description   jsonb,
  prerequisites text[] not null default '{}',
  streams       text[] not null default '{}',
  bac_priority  text,
  created_at    timestamptz not null default now(),
  primary key (module_id, skill_id)
);
create table if not exists public.content_v2_settings (key text primary key, value jsonb not null,
  updated_at timestamptz not null default now());
create table if not exists public.content_v2_testers (user_id uuid primary key references public.profiles(id) on delete cascade,
  note text, added_at timestamptz not null default now());
create table if not exists public.content_v2_log (id bigint generated always as identity primary key, file text not null,
  action text not null, detail jsonb not null default '{}'::jsonb, at timestamptz not null default now());
insert into public.content_v2_settings (key, value) values ('percent', '0'::jsonb) on conflict (key) do nothing;

do $g$
declare t text;
begin
  foreach t in array array['content_v2_releases','content_v2_items','learn_skills','content_v2_settings',
                           'content_v2_testers','content_v2_log'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant all on public.%I to service_role', t);
  end loop;
end $g$;

-- 3) the version trigger: same as today + "V2 rows never bump the version" (the two added lines are marked 139)
create or replace function public.trg_bump_module_version()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  mid bigint;
  r   record;
begin
  if tg_op = 'DELETE' then r := old; else r := new; end if;

  if tg_table_name in ('learn_lessons', 'study_resources') then
    if tg_table_name = 'learn_lessons' then
      if r.v2_state is not null then return null; end if;                                    -- 139: V2 row
    end if;
    mid := r.module_id;
  elsif tg_table_name in ('learn_lesson_i18n', 'learn_cards', 'learn_questions') then
    select l.module_id into mid from public.learn_lessons l where l.id = r.lesson_id
       and l.v2_state is null;                                                              -- 139: V2 row
  elsif tg_table_name = 'learn_card_i18n' then
    select l.module_id into mid
    from public.learn_cards c join public.learn_lessons l on l.id = c.lesson_id
    where c.id = r.card_id and l.v2_state is null;                                          -- 139: V2 row
  elsif tg_table_name = 'learn_question_i18n' then
    select l.module_id into mid
    from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
    where q.id = r.question_id and l.v2_state is null;                                      -- 139: V2 row
  end if;

  if mid is not null then
    insert into public.module_content_versions (module_id, version, updated_at)
    values (mid, 1, now())
    on conflict (module_id) do update
      set version = public.module_content_versions.version + 1, updated_at = now();
  end if;
  return null;
end $$;

commit;

-- Check (read only)
select
  (select count(*) from information_schema.columns where table_schema = 'public' and (table_name, column_name) in
     (('learn_lessons','ref'),('learn_lessons','v2_state'),('learn_lessons','v1_id'),('learn_cards','ref'),
      ('learn_cards','skill_id'),('learn_cards','qtype'),('learn_cards','v2_state'),('learn_cards','v1_id'),
      ('learn_card_i18n','explanation'),('learn_questions','ref'),('learn_questions','skill_id'),('learn_questions','qtype'),
      ('learn_questions','tgroup'),('learn_questions','expected_time_s'),('learn_questions','v2_state'))) as columns_15,
  (select count(*) from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and relname in
     ('content_v2_releases','content_v2_items','learn_skills','content_v2_settings','content_v2_testers','content_v2_log')) as tables_6,
  (select md5(replace(prosrc, chr(13), '')) = '7c47be1ffbe4a6614b41c555194f96e5' from pg_proc
    where proname = 'trg_bump_module_version' and pronamespace = 'public'::regnamespace) as trigger_v2,
  (select value from public.content_v2_settings where key = 'percent') as percent,
  (select md5(replace(prosrc, chr(13), '')) = '7c47be1ffbe4a6614b41c555194f96e5' from pg_proc
    where proname = 'trg_bump_module_version' and pronamespace = 'public'::regnamespace)
    and (select value from public.content_v2_settings where key = 'percent') = '0'::jsonb as ready;
