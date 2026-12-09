-- 113_ROLLBACK_AUTOPILOT.sql - undo 113 WITHOUT DROP: the functions stop doing anything, the caps are removed.
-- The kl_autopilot_alerts table stays (empty rows are harmless). Not part of the hand-off.
begin;
create or replace function public.autopilot_alert_once(p_key text, p_text text, p_fixed boolean default false)
returns boolean language sql security definer set search_path = public as $$ select false $$;
create or replace function public.autopilot_watch_state()
returns jsonb language sql stable security definer set search_path = public as $$ select '{}'::jsonb $$;
create or replace function public.autopilot_weekly_summary()
returns jsonb language sql stable security definer set search_path = public as $$ select '{}'::jsonb $$;
create or replace function public.autopilot_pause_push_kind(p_kind text)
returns jsonb language sql security definer set search_path = public as $$ select '[]'::jsonb $$;
delete from public.app_config where key in ('push_kind_caps', 'push_paused_kinds');
commit;
select 'autopilot_off' as result;
