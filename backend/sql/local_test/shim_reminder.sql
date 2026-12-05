-- LOCAL TEST ONLY (throw-away Postgres): reminder columns + live set_reminder_settings (export 30 Nov) + a stand-in
-- _reminder_json (its live text is not needed for the test). Never run on Supabase.
alter table public.user_reminder_state add column if not exists unsubscribed boolean not null default false,
  add column if not exists study_time text, add column if not exists study_days smallint[] not null default '{1,2,3,4,5,6,7}',
  add column if not exists stopped boolean not null default false, add column if not exists declines_in_row smallint not null default 0,
  add column if not exists paused_until timestamptz, add column if not exists after_pause boolean not null default false,
  add column if not exists second_chance_until timestamptz, add column if not exists second_chance_used boolean not null default false,
  add column if not exists prefs_updated_at timestamptz not null default now();
create or replace function public._reminder_json(p_uid uuid) returns jsonb language sql stable security definer
  set search_path = public as $$
  select jsonb_build_object('enabled', not u.unsubscribed, 'time', u.study_time, 'days', u.study_days)
    from public.user_reminder_state u where u.user_id = p_uid $$;
CREATE OR REPLACE FUNCTION public.set_reminder_settings(p_enabled boolean, p_time text DEFAULT NULL::text, p_days smallint[] DEFAULT NULL::smallint[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid(); on_ boolean := coalesce(p_enabled, true);
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if p_time is not null and p_time !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'invalid_time'; end if;
  if p_days is not null and (cardinality(p_days) = 0 or exists (select 1 from unnest(p_days) d where d not between 1 and 7)) then
    raise exception 'invalid_days';
  end if;
  insert into public.user_reminder_state (user_id) values (uid) on conflict (user_id) do nothing;
  update public.user_reminder_state
     set unsubscribed = not on_,
         study_time = coalesce(p_time, study_time),
         study_days = coalesce((select array_agg(distinct d order by d) from unnest(p_days) d), study_days),
         stopped = case when on_ then false else stopped end,
         declines_in_row = case when on_ then 0 else declines_in_row end,
         paused_until = case when on_ then null else paused_until end,
         after_pause = case when on_ then false else after_pause end,
         second_chance_until = case when on_ then null else second_chance_until end,
         second_chance_used = case when on_ then false else second_chance_used end,
         prefs_updated_at = now()
   where user_id = uid;
  return public._reminder_json(uid);
end
$function$;
grant execute on function public.set_reminder_settings(boolean, text, smallint[]) to authenticated;
