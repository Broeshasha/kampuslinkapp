"""Builds backend/sql/105_CHANNEL_PUSH.sql and its rollback from push_batch as 85 left it (live since 1 Dec 2026).

Channel pushes (launch job 5): for each joined subject channel whose bell is ON, one push a day ("today's question
is in the channel"), max 3 a day per student (app_config push_channels_max_day), never in school hours (same rule as
the daily push), only 13:05-21:59 Algiers, switch app_config push_channels_enabled (OFF until the founder says).
Own log table (kl_channel_push_log): the daily / comeback pushes keep their own 1-a-day rule untouched.
  python tools/sqlgen/make_105.py
"""
import hashlib
from pathlib import Path

root = Path(__file__).resolve().parents[2]
s85 = (root / 'backend/sql/85_COMEBACK_PUSH.sql').read_bytes().decode('utf-8')
i = s85.index('CREATE OR REPLACE FUNCTION public.push_batch')
head, rest = s85[i:].split('AS $function$', 1)
body = rest.split('$function$;', 1)[0]
assert '\r\n' in body and 'kl_question_stats' in body


def md5_nocr(s):
    return hashlib.md5(s.replace('\r', '').encode('utf-8')).hexdigest()


def crlf(s):
    return s.replace('\r\n', '\n').replace('\n', '\r\n')


def patch(b, anchor, new):
    assert b.count(anchor) == 1, anchor
    return b.replace(anchor, new)


def fn(b):
    return head + 'AS $function$' + b + '$function$;\n'


nb = patch(body, "  v_q bigint; v_n int;   -- 85\r\n",
           "  v_q bigint; v_n int;   -- 85\r\n  v_subj text;   -- 105\r\n")
nb = patch(nb, "  return out;\r\nend\r\n", crlf("""  -- 105: channel pushes. Each joined subject channel with the bell ON: «سؤال اليوم» of that channel, once a day per
  -- channel, max push_channels_max_day (3) a day per student, own log (the 1-a-day rule above is untouched), never in
  -- school hours (same rule as the daily push), only 13:05-21:59 (the poll is at 13:00, nothing after 22:00).
  if coalesce((select value from public.app_config where key = 'push_channels_enabled'), 'false'::jsonb) = 'true'::jsonb
     and extract(hour from now_dz) * 60 + extract(minute from now_dz) between 13 * 60 + 5 and 21 * 60 + 59
     and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
         (case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end) then
    for r in
      select m.user_id, m.channel_id, coalesce(p.preferred_language, 'fr') as lang, array_agg(t.token) as tokens
        from public.kl_channel_members m
        join public.profiles p on p.id = m.user_id
        join public.push_tokens t on t.user_id = m.user_id
        left join public.user_reminder_state s on s.user_id = m.user_id
       where m.joined and m.push
         and m.channel_id ~ '^(se|m)-(maths|physics|svt)$'
         and not coalesce(s.unsubscribed, false)
         and not coalesce(s.stopped, false)
         and (s.paused_until is null or s.paused_until < now())
         and not exists (select 1 from public.kl_channel_push_log l
                          where l.user_id = m.user_id and l.day = today and l.channel_id = m.channel_id)
       group by m.user_id, m.channel_id, p.preferred_language
       order by m.user_id, m.channel_id
       limit greatest(p_limit - jsonb_array_length(out), 0)
    loop
      -- max a day per student, counted again here (several channels of one student in this same run)
      continue when (select count(*) from public.kl_channel_push_log l where l.user_id = r.user_id and l.day = today)
                    >= public._cfg_int('push_channels_max_day', 3);
      insert into public.kl_channel_push_log (user_id, day, channel_id, tokens)
      values (r.user_id, today, r.channel_id, cardinality(r.tokens))
      on conflict (user_id, day, channel_id) do nothing;
      continue when not found;
      v_subj := split_part(r.channel_id, '-', 2);
      title := 'Fhemt';
      body := case r.lang
        when 'ar' then 'سؤال اليوم في قناة ' || case v_subj when 'maths' then 'الرياضيات'
                         when 'physics' then 'العلوم الفيزيائية' else 'علوم الطبيعة والحياة' end || ': هل تعرف الإجابة؟'
        when 'en' then 'Today''s question in the ' || case v_subj when 'maths' then 'Mathematics'
                         when 'physics' then 'Physical sciences' else 'Natural and life sciences' end
                       || ' channel: do you know the answer?'
        else 'Question du jour dans la chaîne ' || case v_subj when 'maths' then 'Mathématiques'
               when 'physics' then 'Sciences physiques' else 'SVT' end || ' : tu connais la réponse ?' end;
      out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                       'kind', 'channel', 'channel', r.channel_id, 'step', 0);
    end loop;
  end if;
  return out;
end
"""))

up = f"""-- 105_CHANNEL_PUSH.sql  (launch job 5: the channel bell)
--
-- push_batch (the 15-minute push job of the kl-push Worker) gets a third part: channel pushes. For each joined
-- subject channel whose bell is ON (SQL 103), one push a day ("today's question is in the channel"), at most 3 a day
-- per student, never in school hours (same rule as the daily push), only between 13:05 and 21:59 (nothing after
-- 22:00). Its own small log table, so the "1 push a day" rule of the daily / comeback pushes stays exactly as it is.
-- Switch app_config push_channels_enabled: OFF (false) until the founder turns it on at launch.
--
-- Guarded: STOPS, changing nothing, if push_batch is not the version 85 put live. Needs 103 (channel members).
-- Safe to run twice. No DROP, no delete. Test: 106_TEST_CHANNEL_PUSH.sql (changes nothing).
-- Expected result (last select): ready = true, switch = false.
begin;

do $g$
declare h text;
begin
  if to_regclass('public.kl_channel_members') is null then
    raise exception '105 STOPPED: run 103 (channel members) first. Nothing changed.';
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = 'push_batch' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '{md5_nocr(body)}' and h is distinct from '{md5_nocr(nb)}' then
    raise exception '105 STOPPED: the live push_batch is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

create table if not exists public.kl_channel_push_log (
  user_id    uuid not null references public.profiles(id) on delete cascade,
  day        date not null,
  channel_id text not null,
  tokens     int not null default 0,
  created_at timestamptz not null default now(),
  primary key (user_id, day, channel_id)
);
alter table public.kl_channel_push_log enable row level security;   -- no policy: service only
revoke all on public.kl_channel_push_log from anon, authenticated;

insert into public.app_config (key, value) values
  ('push_channels_enabled', 'false'::jsonb),
  ('push_channels_max_day', '3'::jsonb)
on conflict (key) do nothing;

{fn(nb)}
revoke all on function public.push_batch(integer) from public, anon, authenticated;
grant execute on function public.push_batch(integer) to service_role;
commit;

select position('kl_channel_push_log' in (select prosrc from pg_proc where proname = 'push_batch'
                                           and pronamespace = 'public'::regnamespace)) > 0 as ready,
       (select value from public.app_config where key = 'push_channels_enabled') as switch;
"""

down = f"""-- 105_ROLLBACK_CHANNEL_PUSH.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- push_batch back as 85 left it (no channel pushes). The log table stays (no DROP, no delete). Safe to run twice.
begin;
{fn(body)}
revoke all on function public.push_batch(integer) from public, anon, authenticated;
grant execute on function public.push_batch(integer) to service_role;
commit;
select md5(replace(prosrc, chr(13), '')) = '{md5_nocr(body)}' as push_batch_back_to_85
  from pg_proc where proname = 'push_batch' and pronamespace = 'public'::regnamespace;
"""

(root / 'backend/sql/105_CHANNEL_PUSH.sql').write_text(up, encoding='utf-8', newline='\n')
(root / 'backend/sql/105_ROLLBACK_CHANNEL_PUSH.sql').write_text(down, encoding='utf-8', newline='\n')
print('85', md5_nocr(body), '105', md5_nocr(nb))
