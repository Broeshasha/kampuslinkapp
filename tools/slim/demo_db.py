"""A made-up database for the tests: the REAL table definitions (cut out of backend/sql) with made-up rows. Nothing here touches the internet."""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "backup"))
import pg  # noqa: E402

SQL = os.path.join(HERE, "..", "..", "backend", "sql")


def slim_files():
    """242, 246, 248 and every later RUN file of the autopilot: 250 to 269, even numbers, not TEST, not ROLLBACK."""
    more = sorted(f for f in os.listdir(SQL) if re.match(r"2[56]\d_", f) and f.endswith(".sql") and int(f[:3]) % 2 == 0 and "ROLLBACK" not in f and "TEST" not in f)
    return ["242_ARCHIVE_NUMBERS.sql", "246_SLIM_CORE.sql", "248_SLIM_ROWS.sql", *more]


def text(name):
    with open(os.path.join(SQL, name), encoding="utf-8", newline="") as f:
        return f.read().replace("\r", "")


def table(name, t):
    return re.search(rf"create table if not exists public\.{t} \(.*?\n\);", text(name), re.S)[0]


BASE = """
do $r$ declare r text; begin foreach r in array array['anon', 'authenticated', 'service_role'] loop
  if not exists (select 1 from pg_roles where rolname = r) then execute 'create role ' || r || ' nologin'; end if; end loop; end $r$;
create schema auth;   -- profiles -> auth.users has NO cascade in production: an account goes with delete_my_account, profile first
create function auth.uid() returns uuid language sql stable as $u$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $u$;
 create table auth.users (id uuid primary key, email text);
create table public.profiles (id uuid primary key references auth.users(id), username text unique, coins int default 0);
create table public.learn_lessons (id bigint primary key, module_id bigint, title text, status text default 'published');
create table public.learn_questions (id bigint primary key, lesson_id bigint references public.learn_lessons(id) on delete cascade, answer int);
create table public.ks_settings (key text primary key, value jsonb);
create table public.brain_nightly_runs (id bigint generated always as identity primary key, ran_at timestamptz not null default now(), summary jsonb not null);
create table public.app_config (key text primary key, value jsonb not null, updated_at timestamptz not null default now());
"""
AFTER = """
alter table public.kl_push_log add column if not exists kind text not null default 'comeback';
create table public.kl_app_seen (user_id uuid not null references public.profiles(id) on delete cascade, day date not null, build integer not null check (build between 1 and 99999),
  flags jsonb not null default '{}'::jsonb, updated_at timestamptz not null default now(), primary key (user_id, day));
insert into auth.users select md5(i::text)::uuid, 'made_up_' || i from generate_series(1, 30) i;
insert into public.profiles select id, 'Élève_فهمت_' || email, 5 from auth.users;
insert into public.learn_lessons select i, 3000 + i % 3, 'درس ' || i from generate_series(1, 5) i;
insert into public.learn_questions select i, 1 + i % 5, i % 4 from generate_series(1, 40) i;
insert into public.ks_settings values ('a', '{"x": 1}');
insert into public.brain_nightly_runs (ran_at, summary) select now() - i * interval '1 day', '{"students": 1}' from generate_series(0, 130, 10) i;
"""
# old rows: days of the month that ended more than 120 days ago, plus fresh rows that must stay
ROWS = """
insert into public.study_daily (user_id, day, active_seconds) select id, current_date - d, 60 from public.profiles, generate_series(0, 200, 3) d;
with old as (select (date_trunc('month', now() at time zone 'UTC') - interval '5 months')::date + n as d from generate_series(0, 2) n)
insert into public.learn_quiz_attempts (user_id, lesson_id, question_id, chosen_index, is_correct, created_at)
  select p.id, q.lesson_id, q.id, (q.id % 4)::int, (q.id + extract(day from old.d)::int) % 3 = 0, (old.d::timestamp at time zone 'UTC') + q.id * interval '35 minutes' + x * interval '1 second'
    from public.profiles p, public.learn_questions q, old, generate_series(0, 1) x where q.id % 5 = 0;
insert into public.learn_quiz_attempts (user_id, lesson_id, question_id, chosen_index, is_correct, created_at)
  select p.id, q.lesson_id, q.id, 1, true, now() - interval '3 days' from public.profiles p, public.learn_questions q where q.id < 5 or q.id in (5, 10);   -- 5 and 10: again, months later: not a first answer
insert into public.kl_push_log (user_id, day, step, sent_at) select p.id, d, 1, (d::timestamp + interval '10 hours') at time zone 'UTC'
  from public.profiles p, (values ((date_trunc('month', now() at time zone 'UTC') - interval '5 months')::date), (current_date)) v(d);
insert into public.kl_channel_push_log (user_id, day, channel_id) select p.id, (date_trunc('month', now() at time zone 'UTC') - interval '5 months')::date, 'maths' from public.profiles p;
insert into public.kl_nb_push_log (user_id, day) select p.id, (date_trunc('month', now() at time zone 'UTC') - interval '5 months')::date from public.profiles p;
insert into public.kl_notif_sends (user_id, day, kind, form, status, created_at, opened_at, studied_2h, params)
  select p.id, d, 'study', 'streak', 'sent', (d::timestamp + interval '9 hours') at time zone 'UTC', case when p.username like '%1' then (d::timestamp + interval '10 hours') at time zone 'UTC' end, p.username like '%1', jsonb_build_object('t', E'tab\\t "q" \\\\ \\n line')
  from public.profiles p, (values ((date_trunc('month', now() at time zone 'UTC') - interval '5 months')::date), (current_date)) v(d);
insert into public.kl_notif_daily_stats (day, kind, form, status, n, opened) values ((date_trunc('month', now() at time zone 'UTC') - interval '5 months')::date, 'study', 'streak', 'sent', 7, 2);
insert into public.kl_app_seen (user_id, day, build, flags) select p.id, d, 22, '{"reels": 1}' from public.profiles p, (values ((date_trunc('month', now() at time zone 'UTC') - interval '5 months')::date), (current_date - 1)) v(d);
"""


# the tables that delete_my_account also touches, only so that the real function runs
STORE = "".join(f"create table public.{t} ({c} uuid);\n" for t, c in (("study_resource_upvotes", "user_id"), ("study_bookmarks", "user_id"), ("study_stats", "user_id"), ("study_resources", "uploader_id"),
                ("blocked_users", "blocker_id uuid, blocked_id"), ("reports", "reporter_id"), ("kampus_store_orders", "student_id uuid, called_by")))


def function(name, fn):
    """The function text of a SQL file, with the \\r\\n that production has."""
    s = text(name)
    i = re.search(rf"create or replace function public\.{fn}\(", s, re.I).start()
    tag = re.search(r"\bas\s+(\$\w*\$)", s[i:], re.I)
    end = s.index(tag[1], i + tag.end()) + len(tag[1])
    return s[i:end].replace("\n", "\r\n") + ";\n"


def psql(env, *args):
    r = subprocess.run([pg.tool("psql"), "-X", "-A", "-t", *args], env={**os.environ, "PGCLIENTENCODING": "UTF8", **env}, capture_output=True, text=True, encoding="utf-8")
    return r.stdout + r.stderr


def script(env, folder, sql):
    p = os.path.join(folder, "x.sql")
    with open(p, "w", encoding="utf-8", newline="\n") as f:
        f.write(sql)
    out = psql(env, "-v", "ON_ERROR_STOP=1", "-f", p)
    bad = re.search(r"ERROR:.*", out)
    if bad:
        raise RuntimeError(bad[0])


def run_file(env, name):
    """Runs a numbered SQL file; the answer is the error text or the last line."""
    out = psql(env, "-f", os.path.join(SQL, name))
    m = re.search(r"(?:ERROR|FATAL):\s+(.*)", out)
    return (m[1] if m else out.strip().splitlines()[-1])[:250]


def build(local, slim=True, rows=True):
    env = local.env
    tables = [table("02_V1_SCHEMA.sql", "study_daily"), table("02_V1_SCHEMA.sql", "learn_quiz_attempts"), table("64_PUSH.sql", "kl_push_log"), table("105_CHANNEL_PUSH.sql", "kl_channel_push_log"),
              table("129_NB_SERVER_REMINDER.sql", "kl_nb_push_log"), table("151_NOTIF_V2_SCHEMA_APP.sql", "kl_notif_sends"), table("153_NOTIF_V2_ENGINE.sql", "kl_notif_daily_stats")]
    script(env, local.dir, BASE + "\n".join(tables) + AFTER + (ROWS if rows else ""))
    # the two live functions that SQL 260 changes, with production's line ends
    script(env, local.dir, table("85_COMEBACK_PUSH.sql", "kl_question_stats") + "\n" + function("85_COMEBACK_PUSH.sql", "_refresh_question_stats") + function("129_NB_SERVER_REMINDER.sql", "_push_batch_at")
           + "revoke all on function public._refresh_question_stats() from public;\n" + STORE + function("03_V1_FUNCTIONS.sql", "delete_my_account"))
    out = [run_file(env, n) for n in ("238_BACKUP_READER.sql", "240_DB_HEALTH.sql")]
    # the switch function of SQL 244 (the rest of 244 changes two big functions that are not here)
    script(env, local.dir, re.search(r"insert into public\.app_config.*?create or replace function public\._auto_delete_on\(\).*?\$f\$;", text("244_AUTO_DELETE_SWITCH.sql"), re.S)[0])
    if slim:
        out += [run_file(env, n) for n in slim_files()]
    return out
