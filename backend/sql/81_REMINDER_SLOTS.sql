-- =====================================================================
-- 81_REMINDER_SLOTS.sql  (Phase 2 backend step 6: reminder slots)
-- The new app asks "When should we remind you?" with 3 choices (founder, 30 Nov):
--   after_school 18:30 (not 17:30: Maghrib) · after_dinner 20:30 · late_evening 21:30
-- The times live in app_config reminder_slots, so they can move (e.g. Ramadan) without an app release:
-- change the setting, then run  select public.apply_reminder_slots();  (moves every student on that slot).
--   * get_reminder_slots(): the 3 slots + the student's own slot.
--   * set_reminder_slot(p_slot): saves the slot AND its time through the existing set_reminder_settings
--     (the same reminder the app and the push already use). null = "not now": nothing changes.
--   * apply_reminder_slots(): server key only.
-- New column user_reminder_state.study_slot. No live function is changed. Old apps: nothing changes.
-- Safe to run twice. No DROP, no delete. Test: 82_TEST_REMINDER_SLOTS.sql.
-- =====================================================================
begin;

insert into public.app_config (key, value) values
  ('reminder_slots', '{"after_school": "18:30", "after_dinner": "20:30", "late_evening": "21:30"}'::jsonb)
on conflict (key) do nothing;

alter table public.user_reminder_state add column if not exists study_slot text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'user_reminder_state_study_slot_check') then
    alter table public.user_reminder_state add constraint user_reminder_state_study_slot_check
      check (study_slot ~ '^[a-z_]{1,30}$');
  end if;
end $$;

create or replace function public.get_reminder_slots()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'slots', coalesce((select c.value from public.app_config c where c.key = 'reminder_slots'), '{}'::jsonb),
    'slot', (select u.study_slot from public.user_reminder_state u where u.user_id = auth.uid()))
$$;

create or replace function public.set_reminder_slot(p_slot text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  v_slots jsonb := coalesce((select c.value from public.app_config c where c.key = 'reminder_slots'), '{}'::jsonb);
  v_time text;
  r jsonb;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if p_slot is null then                                   -- "not now": nothing changes
    return public.get_reminder_slots();
  end if;
  v_time := v_slots ->> p_slot;
  if v_time is null then raise exception 'invalid_slot'; end if;
  r := public.set_reminder_settings(true, v_time, null);   -- the existing reminder (same checks, same columns)
  update public.user_reminder_state set study_slot = p_slot where user_id = uid;
  return coalesce(r, '{}'::jsonb) || jsonb_build_object('slot', p_slot, 'slots', v_slots);
end $$;

-- After changing app_config reminder_slots: move every student on a slot to its new time.
create or replace function public.apply_reminder_slots()
returns integer language plpgsql security definer set search_path = public as $$
declare v_slots jsonb := coalesce((select c.value from public.app_config c where c.key = 'reminder_slots'), '{}'::jsonb);
        n int;
begin
  update public.user_reminder_state u
     set study_time = v_slots ->> u.study_slot, prefs_updated_at = now()
   where u.study_slot is not null and v_slots ? u.study_slot
     and u.study_time is distinct from v_slots ->> u.study_slot;
  get diagnostics n = row_count;
  return n;
end $$;

revoke all on function public.get_reminder_slots() from public, anon;
grant execute on function public.get_reminder_slots() to authenticated;
revoke all on function public.set_reminder_slot(text) from public, anon;
grant execute on function public.set_reminder_slot(text) to authenticated;
revoke all on function public.apply_reminder_slots() from public, anon, authenticated;
grant execute on function public.apply_reminder_slots() to service_role;
commit;

select '81 reminder slots ready' as result,
       (select value from public.app_config where key = 'reminder_slots') as slots,
       has_function_privilege('authenticated', 'public.apply_reminder_slots()', 'execute') as students_can_move_everyone;
