-- 160_BRAIN_V1_SCHEMA.sql  (Brain V1 stage 1, design docs/claude/BRAIN_V1_DESIGN.md sections 3.2, 3.3, 5, 8; approved 16 Dec 2026)
--
-- What it does (only NEW things; nothing deleted, no DROP, no existing function or table changed):
--   1) Two new tables, the phone brain's BACKUP (the phone is the master; these restore a new phone):
--        brain_skill_state  one row per student x module: skill ratings, plan settings, placement (compact jsonb)
--        brain_card_memory  one row per student x module: FSRS memory of the cards (packed text)
--      Each row is capped at 64 KB. RLS on, no policy, no grants: students reach them only through the 161 functions.
--      A deleted account takes its rows with it (on delete cascade from profiles).
--   2) The switch: new table brain_settings, key 'mode' = "off": no phone uses the brain until the founder
--      switches it (off -> testers -> on). Never overwritten later. (Not in app_config: app_config goes to every
--      app version inside the catalog, and 1.4.0 must see exactly what it sees today.)
-- Raw events are NOT stored here (they go to R2 through the kl-brain Worker). Old app versions are not affected.
-- Safe to run twice. Test: 162_TEST_BRAIN_V1_SCHEMA.sql. Rollback: 160_ROLLBACK_BRAIN_V1_SCHEMA.sql.
-- Expected result (last select): tables = 2 | rls_on = 2 | students_can_read_tables = false | mode = off | ready = true

begin;

do $chk$
begin
  if to_regclass('public.profiles') is null or to_regclass('public.content_v2_testers') is null then
    raise exception 'STOP: a table 160 needs is missing (profiles / content_v2_testers), send this line to Claude. Nothing changed.';
  end if;
  -- a table with the same name but another shape would be skipped silently by "create table if not exists"
  if exists (select 1 from information_schema.tables t where t.table_schema = 'public'
              and t.table_name in ('brain_skill_state', 'brain_card_memory'))
     and (select count(*) from information_schema.columns c where c.table_schema = 'public'
           and (c.table_name, c.column_name, c.data_type) in
               (('brain_skill_state', 'state', 'jsonb'), ('brain_skill_state', 'rev', 'integer'),
                ('brain_card_memory', 'mem', 'text'), ('brain_card_memory', 'rev', 'integer'))) <> 4 then
    raise exception 'STOP: a brain table already exists with another shape, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

create table if not exists public.brain_skill_state (
  user_id    uuid    not null references public.profiles(id) on delete cascade,
  module_id  bigint  not null,
  state      jsonb   not null,
  rev        integer not null default 0 check (rev >= 0),
  app_build  integer,
  updated_at timestamptz not null default now(),
  primary key (user_id, module_id),
  constraint brain_skill_state_object check (jsonb_typeof(state) = 'object'),
  constraint brain_skill_state_size check (pg_column_size(state) <= 65536)
);

create table if not exists public.brain_card_memory (
  user_id    uuid     not null references public.profiles(id) on delete cascade,
  module_id  bigint   not null,
  mem        text     not null,
  format     smallint not null default 1 check (format between 1 and 9),
  cards      integer  not null default 0 check (cards >= 0),
  rev        integer  not null default 0 check (rev >= 0),
  app_build  integer,
  updated_at timestamptz not null default now(),
  primary key (user_id, module_id),
  constraint brain_card_memory_b64 check (mem ~ '^[A-Za-z0-9+/=]*$'),
  constraint brain_card_memory_size check (octet_length(mem) <= 65536)
);

-- for the nightly job (stage 4): "rows changed since yesterday"
create index if not exists brain_skill_state_updated on public.brain_skill_state (updated_at);
create index if not exists brain_card_memory_updated on public.brain_card_memory (updated_at);

alter table public.brain_skill_state enable row level security;
alter table public.brain_card_memory enable row level security;
revoke all on table public.brain_skill_state from public, anon, authenticated;
revoke all on table public.brain_card_memory from public, anon, authenticated;
grant all on table public.brain_skill_state to service_role;
grant all on table public.brain_card_memory to service_role;

create table if not exists public.brain_settings (
  key        text primary key,
  value      jsonb not null,
  updated_at timestamptz not null default now()
);
alter table public.brain_settings enable row level security;
revoke all on table public.brain_settings from public, anon, authenticated;
grant all on table public.brain_settings to service_role;
insert into public.brain_settings (key, value) values ('mode', '"off"'::jsonb) on conflict (key) do nothing;

commit;

-- Check (read only)
select
  (select count(*) from pg_class where oid in (to_regclass('public.brain_skill_state'), to_regclass('public.brain_card_memory'))) as tables,
  (select count(*) from pg_class where oid in (to_regclass('public.brain_skill_state'), to_regclass('public.brain_card_memory')) and relrowsecurity) as rls_on,
  (has_table_privilege('authenticated', 'public.brain_skill_state', 'select')
     or has_table_privilege('authenticated', 'public.brain_card_memory', 'select')
     or has_table_privilege('anon', 'public.brain_skill_state', 'select')
     or has_table_privilege('anon', 'public.brain_card_memory', 'select')) as students_can_read_tables,
  (select value #>> '{}' from public.brain_settings where key = 'mode') as mode,
  (select count(*) from pg_class where oid in (to_regclass('public.brain_skill_state'), to_regclass('public.brain_card_memory')) and relrowsecurity) = 2
    and not has_table_privilege('authenticated', 'public.brain_skill_state', 'select')
    and not has_table_privilege('authenticated', 'public.brain_card_memory', 'select')
    and not has_table_privilege('authenticated', 'public.brain_settings', 'select')
    and (select value #>> '{}' from public.brain_settings where key = 'mode') is not null as ready;
