-- LIVE-ONLY FUNCTIONS, copied from PRODUCTION on 30 Nov 2026 (founder ran docs/claude/SAVE_LIVE_FUNCTIONS.sql).
-- RECORD ONLY: do not run. Bodies kept byte-for-byte (they contain 
 like every live function).
-- handle_new_user + trigger on_auth_user_created are shared with the Kampus Store: never change without the founder.

-- ### TRIGGER on_auth_user_created (on auth.users)
CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION handle_new_user();

-- ### get_module_bundle_preview (p_module bigint, p_langs text[])
CREATE OR REPLACE FUNCTION public.get_module_bundle_preview(p_module bigint, p_langs text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  perform set_config('kampus.preview', '1', true);
  return public.get_module_bundle(p_module, p_langs);
end $function$;

-- ### get_my_exam_attempts (p_module bigint)
CREATE OR REPLACE FUNCTION public.get_my_exam_attempts(p_module bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if not public.user_in_module(p_module) then raise exception 'not_in_module'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'attempt_id', a.id, 'paper_id', a.paper_id, 'status', a.status, 'started_at', a.started_at,
      'finished_at', a.finished_at, 'scores', a.scores, 'total', a.total, 'max_total', a.max_total,
      'score_20', a.score_20, 'updated_at', a.updated_at) order by a.started_at desc)
    from public.learn_exam_attempts a join public.learn_exam_papers x on x.id = a.paper_id
    where a.user_id = auth.uid() and x.module_id = p_module), '[]'::jsonb);
end $function$;

-- ### get_notification_templates ()
CREATE OR REPLACE FUNCTION public.get_notification_templates()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'kind', t.kind, 'lang', t.lang, 'title', t.title, 'body', t.body,
                                               'weight', t.weight, 'updated_at', t.updated_at) order by t.kind, t.lang, t.id), '[]'::jsonb)
  from public.kl_notification_templates t where t.enabled
$function$;

-- ### get_reminder_settings ()
CREATE OR REPLACE FUNCTION public.get_reminder_settings()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  return public._reminder_json(auth.uid());
end
$function$;

-- ### handle_new_user ()
CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into public.profiles (id, onboarding_complete)
  values (new.id, false);
  return new;
end;
$function$;

-- ### join_waitlist (p_speciality_id integer, p_speciality_text text, p_year text, p_university_id integer)
CREATE OR REPLACE FUNCTION public.join_waitlist(p_speciality_id integer DEFAULT NULL::integer, p_speciality_text text DEFAULT NULL::text, p_year text DEFAULT NULL::text, p_university_id integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if p_speciality_id is null and coalesce(trim(p_speciality_text), '') = '' then raise exception 'invalid_speciality'; end if;
  insert into public.kl_waitlist (user_id, speciality_id, speciality_text, year, university_id)
  values (uid, p_speciality_id, nullif(left(trim(coalesce(p_speciality_text, '')), 80), ''), left(p_year, 20), p_university_id)
  on conflict (user_id) do update set speciality_id = excluded.speciality_id, speciality_text = excluded.speciality_text,
       year = excluded.year, university_id = excluded.university_id, created_at = now();
  return jsonb_build_object('waitlisted', true);
end
$function$;

-- ### set_reminder_settings (p_enabled boolean, p_time text, p_days smallint[])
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

-- ### set_study_level (p_year text, p_semester smallint)
CREATE OR REPLACE FUNCTION public.set_study_level(p_year text, p_semester smallint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare sp integer;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  select speciality_id into sp from public.profiles where id = auth.uid();
  if not found then raise exception 'profile_missing'; end if;
  return public.set_study_profile(sp, p_year, p_semester);
end
$function$;
