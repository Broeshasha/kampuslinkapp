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
