# For the advisor: SQL 196, 194, 195 (24 Dec 2026)

**All three RAN on production on 24 Dec** (195: ALL 4 PASSED). The check was first called 193; that number was already used, so it is 196 now.

Nothing here has run on production. Tested on a throw-away local Postgres.

| File | What it does | Changes data? |
|---|---|---|
| 196 CHECK | Counts why students who joined on 21 Dec have no reminder row on 22 Dec | No, one SELECT |
| 194 RUN | Default daily reminder time becomes 18:30 (one key in `app_config.notif_v2`) | Yes, one setting |
| 195 TEST | Checks 194 | No |
| 194 ROLLBACK | Back to 19:30 (school days) / 17:30 (free days) | Yes, one setting |

**Why 196.** `notif_plan_inputs` (153) only looks at students who have a phone token with `notif_perm` not false. Every
student it looks at gets a row (planned, or skipped with a reason). So "no row" can only mean: no token, notifications not
allowed, or the token came after the plan. 196 counts each. Totals only: no id, no name, no token.

**194 details.** The founder asked for 18:30 for students who never chose a time. A chosen time and the learned time still
win. Ramadan stays 22:00. Quiet times are not touched, and 195 checks that 18:30 is allowed on 7 normal days. Students are
spread over 18:30 to 18:39, as today. On free days this moves the default one hour later (17:30 to 18:30).

**Local results.** 196: 8 made-up students, one or more per reason, all in the right group, run in a read-only session.
194: 195 fails before it, passes after it, 194 twice is the same, the rollback works (195 fails again), 194 again passes.

**Order for the founder after your OK.** 196 first (send the table back). Then 194, then 195 (expected: `195 TEST: ALL 4 PASSED`).

## 196_CHECK_NO_REMINDER_ROW.sql

```sql
-- 196_CHECK_NO_REMINDER_ROW.sql - READ ONLY (one SELECT, changes nothing).
-- Question: why did 76 of the 133 students who joined on 21 Dec get NO row in kl_notif_sends on 22 Dec?
-- The planner (153 notif_plan_inputs) only looks at students with a phone token whose notif_perm is not false, and it
-- writes a row (planned or skipped + reason) for every student it looks at. So "no row" = no usable token that day.
-- This splits them by the reason. Totals only: no id, no name, no token. Join day = Algiers day of auth.users.
-- Limit: push_tokens keeps only the LATEST state, so "token OK now" = it arrived (or was allowed) after the plan.
-- Result: joined_on | bucket | students | of_them_no_stream (never finished onboarding) | of_them_studied_next_day
with
joined as (
  select u.id, (u.created_at at time zone 'Africa/Algiers')::date as d
    from auth.users u
   where (u.created_at at time zone 'Africa/Algiers')::date between date '2026-12-19' and date '2026-12-23'
),
facts as (
  select j.d, j.id,
         p.id is not null as has_profile,
         p.speciality_id is null as no_stream,
         exists (select 1 from public.kl_notif_sends s where s.user_id = j.id and s.day = j.d + 1 and not s.test) as has_row,
         exists (select 1 from public.kl_notif_sends s where s.user_id = j.id and s.day = j.d + 1 and not s.test
                    and s.status = 'sent') as was_sent,
         exists (select 1 from public.push_tokens t where t.user_id = j.id) as has_token,
         exists (select 1 from public.push_tokens t where t.user_id = j.id and t.notif_perm is distinct from false) as token_ok,
         exists (select 1 from public.study_daily x where x.user_id = j.id and x.day = j.d + 1)
           or exists (select 1 from public.kl_daily5_results x where x.user_id = j.id and x.day = j.d + 1) as next_day
    from joined j left join public.profiles p on p.id = j.id
),
bucketed as (
  select d, no_stream, next_day,
         case when was_sent                then '1 row: at least one notification sent'
              when has_row                 then '2 row: planned or skipped, nothing sent'
              when not has_profile         then '3 no row: account without a profile'
              when not has_token           then '4 no row: NO token ever reached the server'
              when not token_ok            then '5 no row: notifications not allowed on the phone'
              else                              '6 no row: token OK now, came after the plan' end as bucket
    from facts
)
select d as joined_on, bucket, count(*) as students,
       count(*) filter (where no_stream) as of_them_no_stream,
       count(*) filter (where next_day)  as of_them_studied_next_day
  from bucketed group by d, bucket
union all
select null, 'skip reason on 22 Dec (joined 21 Dec): ' || s.kind || ' / ' || s.status || ' / ' || coalesce(s.reason, '-'),
       count(distinct s.user_id), null, null
  from public.kl_notif_sends s join joined j on j.id = s.user_id
 where j.d = date '2026-12-21' and s.day = date '2026-12-22' and not s.test
 group by s.kind, s.status, s.reason
union all
select null, 'all phones: build ' || coalesce(t.app_build::text, 'old app') || ', allowed = ' || coalesce(t.notif_perm::text, 'unknown'),
       count(distinct t.user_id), null, null
  from public.push_tokens t group by t.app_build, t.notif_perm
 order by 1 nulls last, 2;
```

## 194_STUDY_DEFAULT_1830.sql

```sql
-- 194_STUDY_DEFAULT_1830.sql - one setting: the daily reminder time of students who never chose one becomes 18:30.
-- Before: 19:30 on school days, 17:30 on free days. A chosen time, or the time learned from study habits, still wins.
-- Ramadan (22:00, after the nudge hour) and the quiet times are NOT changed. Only app_config notif_v2.study_default.
-- Works from the next morning plan (06:30). Safe to run twice. Undo: 194_ROLLBACK_STUDY_DEFAULT_1830.sql
do $$
begin
  if not exists (select 1 from public.app_config where key = 'notif_v2' and jsonb_typeof(value) = 'object') then
    raise exception 'STOP: app_config notif_v2 is missing. Nothing changed.';
  end if;
  update public.app_config
     set value = jsonb_set(value, '{study_default}', '{"school": "18:30", "free": "18:30"}'::jsonb, true)
   where key = 'notif_v2';
end $$;
select value ->> 'mode' as mode, value -> 'study_default' as study_default from public.app_config where key = 'notif_v2';
```

## 195_TEST_STUDY_DEFAULT_1830.sql

```sql
-- 195_TEST_STUDY_DEFAULT_1830.sql - READ ONLY. Run after 194. Expected: "195 TEST: ALL 4 PASSED".
do $$
declare d date; w jsonb; v jsonb; n int := 0;
begin
  select value into v from public.app_config where key = 'notif_v2';
  if v -> 'study_default' is distinct from '{"school": "18:30", "free": "18:30"}'::jsonb then
    raise exception 'T1 FAILED: study_default is %', v -> 'study_default'; end if;
  if v ->> 'mode' is null then raise exception 'T2 FAILED: the mode is gone'; end if;
  for d in select x::date from generate_series(date '2027-01-04', date '2027-01-10', interval '1 day') x loop
    w := public.notif_day_windows(d);
    if (w ->> 'ramadan')::boolean is not true then
      n := n + 1;
      if (w ->> 'study_default')::int <> 1110 then raise exception 'T3 FAILED: % gives %', d, w ->> 'study_default'; end if;
      if not exists (select 1 from jsonb_array_elements(w -> 'allowed') a where (a ->> 0)::int <= 1110 and (a ->> 1)::int > 1110) then
        raise exception 'T4 FAILED: 18:30 is a quiet time on %', d; end if;
    end if;
  end loop;
  if n = 0 then raise exception 'T3 FAILED: no normal day checked'; end if;
end $$;
select '195 TEST: ALL 4 PASSED' as result;
```

## 194_ROLLBACK_STUDY_DEFAULT_1830.sql

```sql
-- 194_ROLLBACK_STUDY_DEFAULT_1830.sql - back to 19:30 (school days) / 17:30 (free days).
update public.app_config
   set value = jsonb_set(value, '{study_default}', '{"school": "19:30", "free": "17:30"}'::jsonb, true)
 where key = 'notif_v2' and jsonb_typeof(value) = 'object';
select value -> 'study_default' as study_default from public.app_config where key = 'notif_v2';
```
