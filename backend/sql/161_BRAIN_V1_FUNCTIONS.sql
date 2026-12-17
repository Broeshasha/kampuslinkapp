-- 161_BRAIN_V1_FUNCTIONS.sql  (Brain V1 stage 1; design docs/claude/BRAIN_V1_DESIGN.md 3.10, 5, 8). Needs 160.
--
-- What it does (only NEW functions; sync_progress and every other existing function are NOT changed):
--   brain_config()            the phone asks "is the brain on for me?" (mode off / testers / on; testers =
--                             content_v2_testers, the founder's test accounts). Signed out = off.
--   brain_save(p_items)       the phone backs up its brain: up to 40 rows (skill state / card memory per module).
--                             A row is replaced only by a HIGHER rev from the phone (old or repeated uploads change
--                             nothing, so retries are safe). Only modules of the student's own stream. 64 KB cap.
--                             Refused with "off" when the brain is not on for this student.
--   brain_get_my_state(p_module)  restore on a new phone: the student's OWN rows only.
-- Change from the design (8, stage 1): the backup uses these 2 functions instead of 2 new sync_progress ops, so the
-- live sync_progress (md5 68d2ff09...) is not replaced at all. The phone sends at most ~2 backups a day.
-- Safe to run twice. Test: 163_TEST_BRAIN_V1_FUNCTIONS.sql. Rollback: 161_ROLLBACK_BRAIN_V1_FUNCTIONS.sql.
-- Expected result (last select): functions = 3 | students_can_call = 3 | anon_role_can_call = 0 | sync_progress_untouched = true | ready = true

begin;

do $chk$
begin
  if to_regclass('public.brain_skill_state') is null or to_regclass('public.brain_card_memory') is null
     or to_regclass('public.brain_settings') is null then
    raise exception 'STOP: run 160 first (brain tables / brain_settings missing). Nothing changed.';
  end if;
  if to_regprocedure('public.my_module_ids()') is null then
    raise exception 'STOP: my_module_ids() is missing, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

create or replace function public._brain_on(p_uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select case coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'mode'), 'off')
           when 'on' then true
           when 'testers' then exists (select 1 from public.content_v2_testers t where t.user_id = p_uid)
           else false end
$$;
revoke all on function public._brain_on(uuid) from public, anon, authenticated;

create or replace function public.brain_config()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare uid uuid := auth.uid();
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out', 'enabled', false); end if;
  return jsonb_build_object('ok', true, 'v', 1, 'enabled', public._brain_on(uid),
    'mode', coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'mode'), 'off'));
end $$;

create or replace function public.brain_save(p_items jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid     uuid := auth.uid();
  item    jsonb;
  v_kind  text;
  v_mod   bigint;
  v_rev   integer;
  v_build integer;
  v_data  jsonb;
  v_mem   text;
  v_n     integer;
  v_mods  bigint[];
  v_st    text;
  v_why   text;
  results jsonb := '[]'::jsonb;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if not public._brain_on(uid) then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 40 then
    return jsonb_build_object('ok', false, 'error', 'invalid');
  end if;
  v_mods := array(select public.my_module_ids());

  for item in select e.value from jsonb_array_elements(p_items) e loop
    v_kind := item ->> 'kind'; v_mod := null; v_st := 'rejected'; v_why := null;
    begin
      v_mod   := (item ->> 'module_id')::bigint;
      v_rev   := (item ->> 'rev')::integer;
      v_build := nullif(item ->> 'build', '')::integer;
      if v_mod is null or v_rev is null or v_rev < 1 then
        v_why := 'invalid';
      elsif not (v_mod = any(v_mods)) then
        v_why := 'not_in_module';
      elsif v_kind = 'skill' then
        v_data := item -> 'data';
        if v_data is null or jsonb_typeof(v_data) <> 'object' then
          v_why := 'invalid';
        elsif pg_column_size(v_data) > 65536 then
          v_why := 'too_big';
        else
          insert into public.brain_skill_state as s (user_id, module_id, state, rev, app_build, updated_at)
          values (uid, v_mod, v_data, v_rev, v_build, now())
          on conflict (user_id, module_id) do update
            set state = excluded.state, rev = excluded.rev, app_build = excluded.app_build, updated_at = now()
            where s.rev < excluded.rev;
          get diagnostics v_n = row_count;
          v_st := case when v_n > 0 then 'applied' else 'kept' end;
        end if;
      elsif v_kind = 'cards' then
        v_mem := item ->> 'data';
        v_n   := coalesce(nullif(item ->> 'cards', '')::integer, 0);
        if v_mem is null or v_mem !~ '^[A-Za-z0-9+/=]*$' or v_n < 0 then
          v_why := 'invalid';
        elsif octet_length(v_mem) > 65536 then
          v_why := 'too_big';
        else
          insert into public.brain_card_memory as m (user_id, module_id, mem, format, cards, rev, app_build, updated_at)
          values (uid, v_mod, v_mem, least(greatest(coalesce(nullif(item ->> 'format', '')::integer, 1), 1), 9),
                  v_n, v_rev, v_build, now())
          on conflict (user_id, module_id) do update
            set mem = excluded.mem, format = excluded.format, cards = excluded.cards, rev = excluded.rev,
                app_build = excluded.app_build, updated_at = now()
            where m.rev < excluded.rev;
          get diagnostics v_n = row_count;
          v_st := case when v_n > 0 then 'applied' else 'kept' end;
        end if;
      else
        v_why := 'unknown_kind';
      end if;
    exception when others then
      -- server trouble aborts the whole call; the phone keeps its data and retries later
      if sqlstate in ('40001', '40P01', '55P03', '57014') then raise; end if;
      v_st := 'rejected'; v_why := left(sqlerrm, 80);
    end;
    results := results || jsonb_build_object('kind', v_kind, 'module_id', v_mod, 'status', v_st, 'why', v_why);
  end loop;
  return jsonb_build_object('ok', true, 'results', results);
end $$;

create or replace function public.brain_get_my_state(p_module bigint default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare uid uuid := auth.uid();
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  return jsonb_build_object('ok', true,
    'skills', coalesce((select jsonb_agg(jsonb_build_object('module_id', s.module_id, 'rev', s.rev, 'data', s.state,
                                                              'updated_at', s.updated_at) order by s.module_id)
                          from public.brain_skill_state s
                         where s.user_id = uid and (p_module is null or s.module_id = p_module)), '[]'::jsonb),
    'cards', coalesce((select jsonb_agg(jsonb_build_object('module_id', m.module_id, 'rev', m.rev, 'format', m.format,
                                                             'cards', m.cards, 'data', m.mem, 'updated_at', m.updated_at)
                                         order by m.module_id)
                         from public.brain_card_memory m
                        where m.user_id = uid and (p_module is null or m.module_id = p_module)), '[]'::jsonb));
end $$;

revoke all on function public.brain_config() from public, anon;
revoke all on function public.brain_save(jsonb) from public, anon;
revoke all on function public.brain_get_my_state(bigint) from public, anon;
grant execute on function public.brain_config() to authenticated;
grant execute on function public.brain_save(jsonb) to authenticated;
grant execute on function public.brain_get_my_state(bigint) to authenticated;

commit;

-- Check (read only)
select
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('brain_config', 'brain_save', 'brain_get_my_state')) as functions,
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('brain_config', 'brain_save', 'brain_get_my_state')
     and has_function_privilege('authenticated', oid, 'execute')) as students_can_call,
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('brain_config', 'brain_save', 'brain_get_my_state', '_brain_on')
     and has_function_privilege('anon', oid, 'execute')) as anon_role_can_call,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'sync_progress')
     = '68d2ff090bb093fedc2111d464bdaa38' as sync_progress_untouched,
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('brain_config', 'brain_save', 'brain_get_my_state')
     and has_function_privilege('authenticated', oid, 'execute')) = 3
    and not has_function_privilege('authenticated', 'public._brain_on(uuid)', 'execute') as ready;
