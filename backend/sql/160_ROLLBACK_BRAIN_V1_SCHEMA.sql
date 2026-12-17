-- 160_ROLLBACK_BRAIN_V1_SCHEMA.sql - ONLY if Claude asks. Undoes 160 without deleting anything (no DROP):
-- brain mode = off (no phone uses the brain). The two brain tables stay (students cannot read them anyway;
-- empty or a backup only, harmless). Nothing else was changed by 160. Safe to run twice.
-- Expected result: mode_off = true | students_can_read_tables = false
begin;
do $r$ begin
  if to_regclass('public.brain_settings') is not null then
    update public.brain_settings set value = '"off"'::jsonb, updated_at = now() where key = 'mode';
  end if;
  if to_regclass('public.brain_skill_state') is not null then
    revoke all on table public.brain_skill_state from public, anon, authenticated;
  end if;
  if to_regclass('public.brain_card_memory') is not null then
    revoke all on table public.brain_card_memory from public, anon, authenticated;
  end if;
end $r$;
commit;
select coalesce((select value #>> '{}' from public.brain_settings where key = 'mode'), 'off') = 'off' as mode_off,
  coalesce(has_table_privilege('authenticated', to_regclass('public.brain_skill_state'), 'select'), false)
    or coalesce(has_table_privilege('authenticated', to_regclass('public.brain_card_memory'), 'select'), false) as students_can_read_tables;
