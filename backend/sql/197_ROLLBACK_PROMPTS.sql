-- 197_ROLLBACK_PROMPTS.sql - undo of 197 WITHOUT deleting anything. Only if the advisor asks.
-- The app can no longer call the three functions: it then shows no Telegram sheet, and uses the phone's own counters for the
-- notification sheet and card. Tables and rows stay. If 197 is run again later, the
-- switch stays false: set telegram_prompt_on to true by hand. Safe to run twice. Expected: students_can_call = false | telegram_on = false
begin;
do $rb$
begin
  if to_regprocedure('public.prompt_claim(text)') is not null then
    revoke all on function public.prompt_claim(text) from public, anon, authenticated;
  end if;
  if to_regprocedure('public.prompt_answer(text, text)') is not null then
    revoke all on function public.prompt_answer(text, text) from public, anon, authenticated;
  end if;
  if to_regprocedure('public.prompt_totals(integer)') is not null then
    revoke all on function public.prompt_totals(integer) from public, anon, authenticated;
  end if;
end $rb$;
update public.app_config set value = 'false'::jsonb where key = 'telegram_prompt_on';
commit;
select coalesce((select bool_or(has_function_privilege('authenticated', p.oid, 'execute')) from pg_proc p
         where p.pronamespace = 'public'::regnamespace and p.proname in ('prompt_claim', 'prompt_answer', 'prompt_totals')), false) as students_can_call,
  coalesce((select value = 'true'::jsonb from public.app_config where key = 'telegram_prompt_on'), false) as telegram_on;
