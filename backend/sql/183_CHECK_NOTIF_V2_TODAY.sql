-- 183 CHECK NOTIF V2 TODAY - READ ONLY. Changes nothing. Paste all, Run, send the table.
-- Counts only (no users, no tokens). Today = Algiers date. Test rows are left out.
-- planned = waiting for its time; queued = handed to the sender; sent / failed / skipped / held / expired = done.
select n.kind, n.status, count(*) as rows, min(n.planned_minute) as first_minute, max(n.planned_minute) as last_minute,
       max(n.sent_at) as last_sent_at
  from public.kl_notif_sends n
 where n.day = (now() at time zone 'Africa/Algiers')::date
   and not n.test
 group by n.kind, n.status
union all
select 'mode now: ' || coalesce((select value ->> 'mode' from public.app_config where key = 'notif_v2'), '?'),
       'nb_server_reminder: ' || coalesce((select value ->> 'enabled' from public.app_config where key = 'nb_server_reminder'), '?'),
       null, null, null, null
 order by 1, 2;
