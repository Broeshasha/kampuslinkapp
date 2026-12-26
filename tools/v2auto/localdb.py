"""A throw-away local Postgres with the real new-type lessons (from the saved exports of content_v2_export), for freeze.py and the tests.
Never talks to Supabase. Needs PostgreSQL 15+ (PGBIN) and three folders:
  KL_SQL_DIR   folder with 139 141 217 219 225 231 and local_test/ (default C:/kampuslink/backend/sql)
  KL_V2_LIVE   the saved exports: <module>_index.json, <module>_<chapter>.json.gz (default C:/kampuslink-content/_cdn_out/_audit26/live2)"""
import glob
import gzip
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.join(HERE, "..", "..")
sys.path.insert(0, os.path.join(HERE, "..", "backup"))
import pg  # noqa: E402
import restore_local as rl  # noqa: E402

SQL = os.environ.get("KL_SQL_DIR", "C:/kampuslink/backend/sql")
LIVE = os.environ.get("KL_V2_LIVE", "C:/kampuslink-content/_cdn_out/_audit26/live2")
OWN = os.path.join(REPO, "backend", "sql")
MODULES = [3003, 3012, 3002, 3011, 3020, 3001, 3007, 3005, 3014]      # small ones first
if os.name == "nt":
    os.environ.setdefault("PGBIN", "C:/Program Files/PostgreSQL/18/bin")


OPEN = {}          # one psql per database and role: starting a program is the slow part on a laptop


def psql(env, sql=None, file=None, ok=True, role=None):
    """Runs SQL text or a file; gives (output, error text). ok=True: an error stops the program."""
    key = (env["PGPORT"], env["PGDATABASE"], role)
    if key not in OPEN:
        OPEN[key] = pg.Session(env)
        if role:
            OPEN[key].run(f"set role {role};")
    try:
        return "\n".join(OPEN[key].run(open(file, encoding="utf-8").read() if file else sql.rstrip().rstrip(";") + ";")), ""
    except pg.PgError as e:
        OPEN.pop(key).close()
        if ok:
            raise SystemExit(f"local SQL failed ({file or sql[:80]}): {e}")
        return "", str(e)


def hang_up(database=None):
    for k in [k for k in OPEN if database in (None, k[1])]:
        OPEN.pop(k).close()


def lit(v):
    return pg.lit(json.dumps(v, ensure_ascii=False)) + "::jsonb"


def chapters(m):
    ix = json.load(open(os.path.join(LIVE, f"{m}_index.json"), encoding="utf-8"))
    return ix, {c: gzip.open(os.path.join(LIVE, f"{m}_{c}.json.gz"), "rt", encoding="utf-8").read() for c in ix["chapters"]}


LOAD = """
with d as (select %(d)s as j), l as (select x.v from d, jsonb_array_elements(j->'lessons') x(v))
insert into public.learn_lessons (id, module_id, ref, v1_id, position, status, v2_state, source_lang, chapter_ref, unit_number, unit_title, estimated_minutes)
 overriding system value select (v->>'id')::bigint, %(m)s, v->>'ref', (v->>'v1_id')::bigint, (v->>'position')::int, 'draft', v->>'state', 'ar', v#>>'{unit,ref}',
 (v#>>'{unit,number}')::int, v#>'{unit,title}', (v->>'estimated_minutes')::int from l;
with d as (select %(d)s as j), l as (select x.v from d, jsonb_array_elements(j->'lessons') x(v))
insert into public.learn_lesson_i18n (lesson_id, lang, title, summary, blocks) select (v->>'id')::bigint, t.key, t.value->>'title', t.value->>'summary', t.value->'blocks' from l, jsonb_each(v->'i18n') t;
with d as (select %(d)s as j), c as (select x.v->>'id' as l, y.v from d, jsonb_array_elements(j->'lessons') x(v), jsonb_array_elements(x.v->'cards') y(v))
insert into public.learn_cards (id, lesson_id, ref, v1_id, position, concept, difficulty, card_kind, skill_id, qtype, figure, source, based_on, v2_state)
 overriding system value select (v->>'id')::bigint, l::bigint, v->>'ref', (v->>'v1_id')::bigint, (v->>'position')::int, v->>'concept', (v->>'difficulty')::int, v->>'card_kind', v->>'skill_id',
 v->>'qtype', nullif(v->'figure', 'null'), v->'source', v->'based_on', 'v2' from c;
with d as (select %(d)s as j), c as (select y.v from d, jsonb_array_elements(j->'lessons') x(v), jsonb_array_elements(x.v->'cards') y(v))
insert into public.learn_card_i18n (card_id, lang, front, back, explanation) select (v->>'id')::bigint, t.key, t.value->>'front', t.value->>'back', t.value->>'explanation' from c, jsonb_each(v->'i18n') t;
with d as (select %(d)s as j), c as (select x.v->>'id' as l, y.v from d, jsonb_array_elements(j->'lessons') x(v), jsonb_array_elements(x.v->'questions') y(v))
insert into public.learn_questions (id, lesson_id, ref, v1_id, kind, correct_index, position, concept, difficulty, skill_id, qtype, tgroup, expected_time_s, figure, option_figures, source, based_on, v2_state)
 overriding system value select (v->>'id')::bigint, l::bigint, v->>'ref', (v->>'v1_id')::bigint, v->>'kind', (v->>'correct_index')::int, (v->>'position')::int, v->>'concept', (v->>'difficulty')::int,
 v->>'skill_id', v->>'qtype', v->>'tgroup', (v->>'expected_time_s')::int, nullif(v->'figure', 'null'), nullif(v->'option_figures', 'null'), v->'source', v->'based_on', 'v2' from c;
with d as (select %(d)s as j), c as (select y.v from d, jsonb_array_elements(j->'lessons') x(v), jsonb_array_elements(x.v->'questions') y(v))
insert into public.learn_question_i18n (question_id, lang, prompt, options, explanation) select (v->>'id')::bigint, t.key, t.value->>'prompt', t.value->'options', t.value->>'explanation' from c, jsonb_each(v->'i18n') t;
with d as (select %(d)s as j) insert into public.content_v2_items (module_id, kind, ref, chapter_ref, position, v1_id, skill_id, body, v2_state)
 select %(m)s, v->>'kind', v->>'ref', %(c)s, (v->>'position')::int, (v->>'v1_id')::bigint, v->>'skill_id', v->'body', 'v2' from d, jsonb_array_elements(j->'items') x(v);
with d as (select %(d)s as j) insert into public.learn_skills (module_id, skill_id, chapter_ref, position, name, short_title, description, prerequisites, streams, bac_priority)
 select %(m)s, v->>'skill_id', %(c)s, (v->>'position')::int, v->'name', nullif(v->'short_title', 'null'), nullif(v->'description', 'null'), array(select jsonb_array_elements_text(v->'prerequisites')),
 array(select jsonb_array_elements_text(v->'streams')), v->>'bac_priority' from d, jsonb_array_elements(j->'skills') x(v);
"""


def build(env, modules=MODULES, old_paths=None):
    """The functions as in production + the lessons of the modules, live and on the CDN at their real revision."""
    psql(env, file=f"{SQL}/local_test/shim_content_v2.sql")
    for f in ("139_CONTENT_V2_SCHEMA", "141_CONTENT_V2_FUNCTIONS", "217_V2_CDN_ROLLOUT", "219_OPTION_ORDER", "225_CONTENT_TEXT_FIX", "231_LESSON_BLOCK_FIX"):
        psql(env, file=f"{SQL}/{f}.sql")
    psql(env, "create table if not exists public.kl_app_seen (user_id uuid, day date, build int); create table if not exists public.study_daily (user_id uuid, day date, answers int);")
    # the counter of SQL 246, the text of the file itself
    t = open(os.path.join(OWN, "246_SLIM_CORE.sql"), encoding="utf-8").read().replace("\r", "")
    a = t.index("create or replace function public.slim_build_share")
    psql(env, t[a:t.index("end $f$;", a) + 8])
    psql(env, "revoke all on function public.slim_build_share(int, int) from public, anon, authenticated; grant execute on function public.slim_build_share(int, int) to service_role;")
    for m in modules:
        ix, ch = chapters(m)
        path = (old_paths or {}).get(m) or f"v2/m/{m}/{ix['rev']}-0123456789abcdef/manifest.json"
        psql(env, f"insert into public.study_modules (id, name) values ({m}, 'm') on conflict do nothing; insert into public.content_v2_releases (module_id, rev, state, cdn_path, cdn_rev, counts)"
                  f" values ({m}, {ix['rev']}, 'live', '{path}', {ix['rev']}, {lit(ix['counts'])});")
        for c, raw in ch.items():
            psql(env, "begin;" + LOAD % {"d": pg.lit(raw) + "::jsonb", "m": m, "c": pg.lit(c)} + "commit;")


def prints_of(env, m, texts):
    """The fingerprint the database would give for these chapter texts: {chapter: md5}."""
    q = "select jsonb_object_agg(c, md5((t::jsonb - 'rev')::text)) from (values " + ", ".join(f"({pg.lit(c)}, {pg.lit(t)})" for c, t in texts.items()) + ") x(c, t);"
    return json.loads(psql(env, q)[0])


class Server(rl.Local):
    def __exit__(self, *x):
        hang_up()
        return super().__exit__(*x)


def server(port=55463):
    return Server(port)
