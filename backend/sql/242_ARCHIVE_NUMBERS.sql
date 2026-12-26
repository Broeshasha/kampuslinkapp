-- 242_ARCHIVE_NUMBERS.sql  (founder + advisor 26 Dec 2026: the archive never holds a student id)
--
-- What it does: one small table (student -> random archive number) and one function that fills it. No other table changed, nothing deleted.
--   * Old answers go to the archive with this number, never with the student id.
--   * The link student -> number is only here. When the account is deleted the line is deleted too (on delete cascade):
--     from then on nobody can say whose archived rows they were.
--   * The database makes the number (random, 52 bits). It is made only when the first archive of that student's rows is made.
--     The table keeps no date, so the number tells nothing.
--   * Server key only. Students cannot read the table or call the function. The function answers with a count, never with numbers.
-- The table stays empty until the first archive.
-- Safe to run twice. Test: 243_TEST_ARCHIVE_NUMBERS.sql. Rollback: 242_ROLLBACK_ARCHIVE_NUMBERS.sql.
-- Expected result: rls_on = true | students_blocked = true | cascade = true | ready = true
begin;
set local lock_timeout = '5s';
create table if not exists public.kl_archive_numbers (
  user_id uuid   primary key references public.profiles(id) on delete cascade,
  num     bigint not null unique
);
alter table public.kl_archive_numbers enable row level security;   -- no policy: server only
revoke all on public.kl_archive_numbers from public, anon, authenticated, service_role;
grant select on public.kl_archive_numbers to service_role;

create or replace function public.archive_numbers_make(p_table text, p_first date, p_last date)
returns integer language plpgsql volatile security definer set search_path = pg_catalog, pg_temp as $f$
-- 242: a number for each student who has rows of p_table in these days (UTC) and has none yet. Returns how many were made.
declare v_col text; v_date boolean; n integer;
begin
  v_col := case p_table when 'learn_quiz_attempts' then 'created_at' when 'kl_push_log' then 'sent_at'
                        when 'kl_channel_push_log' then 'day' when 'kl_nb_push_log' then 'day' end;
  if v_col is null then raise exception 'archive_numbers_make: this table is not archived'; end if;
  if p_first is null or p_last is null or p_first > p_last or p_last > (now() at time zone 'UTC')::date - 30 then
    raise exception 'archive_numbers_make: only days older than 30 days'; end if;
  v_date := v_col = 'day';
  execute format('insert into public.kl_archive_numbers (user_id, num)
      select x.user_id, (''x'' || substr(replace(gen_random_uuid()::text, ''-'', ''''), 1, 12) || substr(gen_random_uuid()::text, 1, 1))::bit(52)::bigint
        from (select distinct t.user_id from public.%I t where %s) x
       where not exists (select 1 from public.kl_archive_numbers a where a.user_id = x.user_id)
      on conflict (user_id) do nothing', p_table,
    case when v_date then format('t.day between %L::date and %L::date', p_first, p_last)
         else format('t.%I >= %L::timestamptz and t.%I < %L::timestamptz', v_col, p_first::text || ' 00:00+00', v_col, (p_last + 1)::text || ' 00:00+00') end);
  get diagnostics n = row_count;
  return n;
end $f$;
revoke all on function public.archive_numbers_make(text, date, date) from public, anon, authenticated;
grant execute on function public.archive_numbers_make(text, date, date) to service_role;
commit;

select x.*, (x.rls_on and x.students_blocked and x.cascade) as ready from (select
  (select relrowsecurity from pg_class where oid = 'public.kl_archive_numbers'::regclass) as rls_on,
  not has_table_privilege('anon', 'public.kl_archive_numbers', 'select') and not has_table_privilege('authenticated', 'public.kl_archive_numbers', 'select')
    and not has_function_privilege('authenticated', 'public.archive_numbers_make(text, date, date)', 'execute')
    and not has_function_privilege('anon', 'public.archive_numbers_make(text, date, date)', 'execute') as students_blocked,
  exists (select 1 from pg_constraint where conrelid = 'public.kl_archive_numbers'::regclass and contype = 'f' and confdeltype = 'c') as cascade) x;
