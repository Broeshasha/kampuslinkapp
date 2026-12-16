-- 139_ROLLBACK_CONTENT_V2_SCHEMA.sql  (undo of 139). Run 141_ROLLBACK first if 141 ran.
-- Puts back the EXACT old text of trg_bump_module_version (file 02 = production md5 5b8f3ea7... of 138) and switches
-- V2 off for everybody (percent 0, every release 'off'). No DROP on production: the new nullable columns, indexes and
-- the new tables stay (empty or V2-only, nobody reads them while V2 is off). No row of any old table is touched.
-- STOPS if the trigger function is neither the 139 version nor the old one. Safe to run twice.
-- Expected result: trigger_old = true | percent = 0
begin;

do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = 'trg_bump_module_version' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '5b8f3ea70a975377662ccffba54b8bac' and h is distinct from '7c47be1ffbe4a6614b41c555194f96e5' then
    raise exception '139 ROLLBACK STOPPED: trg_bump_module_version is an unknown version (md5 %). Nothing changed.', h;
  end if;
end $chk$;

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
    mid := r.module_id;
  elsif tg_table_name in ('learn_lesson_i18n', 'learn_cards', 'learn_questions') then
    select l.module_id into mid from public.learn_lessons l where l.id = r.lesson_id;
  elsif tg_table_name = 'learn_card_i18n' then
    select l.module_id into mid
    from public.learn_cards c join public.learn_lessons l on l.id = c.lesson_id
    where c.id = r.card_id;
  elsif tg_table_name = 'learn_question_i18n' then
    select l.module_id into mid
    from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
    where q.id = r.question_id;
  end if;

  if mid is not null then
    insert into public.module_content_versions (module_id, version, updated_at)
    values (mid, 1, now())
    on conflict (module_id) do update
      set version = public.module_content_versions.version + 1, updated_at = now();
  end if;
  return null;
end $$;

do $off$ begin
  if to_regclass('public.content_v2_settings') is not null then
    update public.content_v2_settings set value = '0'::jsonb, updated_at = now() where key = 'percent';
  end if;
  if to_regclass('public.content_v2_releases') is not null then
    update public.content_v2_releases set state = 'off', updated_at = now() where state <> 'off';
  end if;
end $off$;

commit;

select (select md5(replace(prosrc, chr(13), '')) = '5b8f3ea70a975377662ccffba54b8bac' from pg_proc
         where proname = 'trg_bump_module_version' and pronamespace = 'public'::regnamespace) as trigger_old,
       (select value from public.content_v2_settings where key = 'percent') as percent;
