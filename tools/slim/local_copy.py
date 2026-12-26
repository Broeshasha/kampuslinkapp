#!/usr/bin/env python3
"""TEST ONLY: a local copy of the live lessons in a THROW-AWAY Postgres on this computer (never Supabase).
Reads the saved copies of the content repo (V2 chapters = raw answers of content_v2_export, V1 = the phone files) with their real ids.
  python tools/slim/local_copy.py --port 55477 --db slim --saved C:/kampuslink-content/_cdn_out/_audit26 [--modules 3003 3015] [--sql <folder with 139..231>]
"""
import argparse, glob, gzip, json, os, shutil, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(HERE))
PSQL = os.environ.get("PSQL", "C:/Program Files/PostgreSQL/18/bin/psql.exe" if os.name == "nt" else "psql")
BASE = ["local_test/shim_content_v2.sql", "139_CONTENT_V2_SCHEMA.sql", "141_CONTENT_V2_FUNCTIONS.sql", "local_test/shim_sets_trigger.sql",
        "217_V2_CDN_ROLLOUT.sql", "219_OPTION_ORDER.sql", "225_CONTENT_TEXT_FIX.sql", "231_LESSON_BLOCK_FIX.sql"]

V2 = """
insert into learn_lessons (id, module_id, position, status, source_lang, generated_by, rights_status, chapter_ref, unit_number, unit_title, estimated_minutes, ref, v2_state, v1_id)
 select (l->>'id')::bigint, (p->>'module_id')::bigint, (l->>'position')::int, 'draft', 'ar', 'kampus-content-v2', 'own_work', p->>'chapter', (l#>>'{unit,number}')::smallint,
        coalesce(l#>'{unit,title}', '{}'), (l->>'estimated_minutes')::smallint, l->>'ref', l->>'state', null from j, jsonb_array_elements(p->'lessons') l on conflict do nothing;
insert into learn_lesson_i18n (lesson_id, lang, title, summary, blocks) select (l->>'id')::bigint, x.key, x.value->>'title', x.value->>'summary', x.value->'blocks'
  from j, jsonb_array_elements(p->'lessons') l, jsonb_each(l->'i18n') x on conflict do nothing;
insert into learn_cards (id, lesson_id, position, concept, difficulty, card_kind, figure, source, based_on, ref, skill_id, qtype, v2_state)
 select (c->>'id')::bigint, (l->>'id')::bigint, (c->>'position')::int, c->>'concept', (c->>'difficulty')::smallint, c->>'card_kind', nullif(c->'figure','null'), c->'source', c->'based_on', c->>'ref', c->>'skill_id', c->>'qtype', 'v2'
  from j, jsonb_array_elements(p->'lessons') l, jsonb_array_elements(l->'cards') c on conflict do nothing;
insert into learn_card_i18n (card_id, lang, front, back, explanation) select (c->>'id')::bigint, x.key, x.value->>'front', x.value->>'back', x.value->>'explanation'
  from j, jsonb_array_elements(p->'lessons') l, jsonb_array_elements(l->'cards') c, jsonb_each(c->'i18n') x on conflict do nothing;
insert into learn_questions (id, lesson_id, kind, correct_index, position, concept, difficulty, figure, option_figures, source, based_on, ref, skill_id, qtype, tgroup, expected_time_s, v2_state)
 select (c->>'id')::bigint, (l->>'id')::bigint, c->>'kind', (c->>'correct_index')::int, (c->>'position')::int, c->>'concept', (c->>'difficulty')::smallint, nullif(c->'figure','null'), nullif(c->'option_figures','null'),
        c->'source', c->'based_on', c->>'ref', c->>'skill_id', c->>'qtype', c->>'tgroup', (c->>'expected_time_s')::int, 'v2'
  from j, jsonb_array_elements(p->'lessons') l, jsonb_array_elements(l->'questions') c on conflict do nothing;
insert into learn_question_i18n (question_id, lang, prompt, options, explanation) select (c->>'id')::bigint, x.key, x.value->>'prompt', x.value->'options', x.value->>'explanation'
  from j, jsonb_array_elements(p->'lessons') l, jsonb_array_elements(l->'questions') c, jsonb_each(c->'i18n') x on conflict do nothing;
insert into content_v2_items (module_id, kind, ref, chapter_ref, position, v1_id, skill_id, body, v2_state)
 select (p->>'module_id')::bigint, i->>'kind', i->>'ref', p->>'chapter', (i->>'position')::int, (i->>'v1_id')::bigint, i->>'skill_id', i->'body', 'v2' from j, jsonb_array_elements(p->'items') i on conflict do nothing;
insert into learn_skills (module_id, skill_id, chapter_ref, position, name, short_title, description, prerequisites, streams, bac_priority)
 select (p->>'module_id')::bigint, s->>'skill_id', p->>'chapter', (s->>'position')::int, s->'name', nullif(s->'short_title','null'), nullif(s->'description','null'),
        array(select jsonb_array_elements_text(s->'prerequisites')), array(select jsonb_array_elements_text(s->'streams')), s->>'bac_priority' from j, jsonb_array_elements(p->'skills') s on conflict do nothing;
insert into content_v2_releases (module_id, rev, state) select (p->>'module_id')::bigint, (p->>'rev')::int, 'live' from j on conflict do nothing;
"""
V1L = """
insert into learn_lessons (id, module_id, position, status, source_lang, generated_by, rights_status, chapter_ref, unit_number, unit_title, estimated_minutes, source_pages)
 select (p->>'id')::bigint, {m}, (p->>'position')::int, 'published', coalesce(p->>'source_lang','ar'), 'kampus-content', 'own_work', p#>>'{{unit,ref}}', (p#>>'{{unit,number}}')::smallint, coalesce(p#>'{{unit,title}}','{{}}'),
        (p->>'estimated_minutes')::smallint, nullif(p->'source_pages','null') from j on conflict do nothing;
insert into learn_lesson_i18n (lesson_id, lang, title, summary, body_md, key_terms, blocks) select (p->>'id')::bigint, x.key, x.value->>'title', x.value->>'summary', coalesce(x.value->>'body_md',''), coalesce(x.value->'key_terms','[]'), x.value->'blocks'
  from j, jsonb_each(p->'i18n') x on conflict do nothing;
insert into learn_cards (id, lesson_id, position, concept, difficulty, card_kind, figure, source, based_on) select (c->>'id')::bigint, (p->>'id')::bigint, (c->>'position')::int, c->>'concept', (c->>'difficulty')::smallint, c->>'card_kind', nullif(c->'figure','null'), c->'source', c->'based_on'
  from j, jsonb_array_elements(p->'cards') c on conflict do nothing;
insert into learn_card_i18n (card_id, lang, front, back) select (c->>'id')::bigint, x.key, x.value->>'front', x.value->>'back' from j, jsonb_array_elements(p->'cards') c, jsonb_each(c->'i18n') x on conflict do nothing;
insert into learn_questions (id, lesson_id, kind, correct_index, position, concept, difficulty, figure, option_figures, source, based_on) select (c->>'id')::bigint, (p->>'id')::bigint, c->>'kind', (c->>'correct_index')::int, (c->>'position')::int, c->>'concept',
  (c->>'difficulty')::smallint, nullif(c->'figure','null'), nullif(c->'option_figures','null'), c->'source', c->'based_on' from j, jsonb_array_elements(p->'questions') c on conflict do nothing;
insert into learn_question_i18n (question_id, lang, prompt, options, explanation) select (c->>'id')::bigint, x.key, x.value->>'prompt', x.value->'options', x.value->>'explanation' from j, jsonb_array_elements(p->'questions') c, jsonb_each(c->'i18n') x on conflict do nothing;
"""
V1X = """
insert into module_glossary (module_id, fr, ar, en, note, definition) select {m}, g->>'fr', g->>'ar', g->>'en', g->>'note', nullif(g->'definition','null') from j, jsonb_array_elements(p->'glossary') g;
insert into learn_card_sets (id, module_id, lesson_id, ref, position, kind, concept, difficulty, title, slides, status) select (s->>'id')::bigint, {m}, (s->>'lesson_id')::bigint, s->>'ref', (s->>'position')::int, s->>'kind', s->>'concept', (s->>'difficulty')::smallint, s->'title', s->'slides', 'published'
  from j, jsonb_array_elements(p->'sets') s on conflict do nothing;
"""
V1P = """
insert into learn_practice (id, module_id, chapter_ref, unit_number, ref, position, difficulty, concepts, title, statement, figure, table_data, parts, source, based_on, status)
 select (x->>'id')::bigint, {m}, x->>'chapter_ref', (x->>'unit_number')::smallint, x->>'ref', (x->>'position')::int, (x->>'difficulty')::smallint, case when jsonb_typeof(x->'concepts')='array' then array(select jsonb_array_elements_text(x->'concepts')) end,
        nullif(x->'title','null'), nullif(x->'statement','null'), nullif(x->'figure','null'), nullif(x->'table','null'), nullif(x->'parts','null'), x->'source', x->'based_on', 'published'
  from j, jsonb_array_elements(case when jsonb_typeof(p)='array' then p else p->'items' end) x on conflict do nothing;
"""
V1E = """
insert into learn_exam_papers (id, module_id, ref, position, schema, duration_min, total_points, title, instructions, exercises, status) select (p->>'id')::bigint, {m}, p->>'ref', (p->>'position')::int, p->>'schema', (p->>'duration_min')::int, (p->>'total_points')::numeric,
  p->'title', nullif(p->'instructions','null'), p->'exercises', 'published' from j on conflict do nothing;
"""


def psql(a, db, text=None, file=None):
    r = subprocess.run([PSQL, "-h", "127.0.0.1", "-p", str(a.port), "-U", "postgres", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-d", db] + (["-f", file] if file else []),
                       input=text.encode() if text else b"", stdout=subprocess.PIPE, stderr=subprocess.PIPE, env={**os.environ, "PGCLIENTENCODING": "UTF8"})
    if r.returncode: raise SystemExit("psql: " + r.stderr.decode("utf-8", "replace")[-800:])
    return r.stdout.decode()


def main():
    p = argparse.ArgumentParser(); p.add_argument("--port", type=int, required=True); p.add_argument("--db", default="slim"); p.add_argument("--saved", required=True)
    p.add_argument("--modules", type=int, nargs="*"); p.add_argument("--sql", default=os.path.join(ROOT, "backend", "sql")); a = p.parse_args()
    psql(a, "postgres", f"drop database if exists {a.db};"); psql(a, "postgres", f"create database {a.db};")
    for f in BASE: psql(a, a.db, file=os.path.join(a.sql, *f.split("/")))
    # the made-up lesson of the shim must not stand between the real ones
    psql(a, a.db, "set search_path = public; delete from learn_lessons where id < 4; delete from learn_card_sets where module_id = 3004; delete from learn_practice where module_id = 3004; delete from module_glossary where module_id = 3004;")
    tmp = tempfile.mkdtemp(prefix="slimcopy"); n = 0
    script = ["set session_replication_role = replica; set client_min_messages = warning;"]

    def add(path, sql):
        script.append("create temp table j as select pg_read_file('%s')::jsonb as p;\n%s\ndrop table j;" % (path.replace("\\", "/"), sql))
    v2 = sorted({int(os.path.basename(x)[:4]) for x in glob.glob(a.saved + "/live2/*_index.json")} or {int(os.path.basename(x)[:4]) for x in glob.glob(a.saved + "/live2/*.json.gz")})
    v1 = sorted(int(os.path.basename(x)[:4]) for x in glob.glob(a.saved + "/v1live/3*.json"))
    mods = [m for m in sorted(set(v1 + v2)) if not a.modules or m in a.modules]
    script.append("insert into study_modules (id, domain_id, speciality_id, academic_year, name) select x, 12, 74, '3AS', 'M' || x from unnest(array[%s]) x on conflict do nothing;" % ",".join(map(str, mods)))
    for m in mods:
        if m in v1:
            man = json.load(open(f"{a.saved}/v1live/{m}.json", encoding="utf-8")); b = lambda r: f"{a.saved}/v1live/b/{r['sha256']}.json"
            for l in man["lessons"]: add(b(l), V1L.format(m=m)); n += 1
            add(b(man["extras"]), V1X.format(m=m))
            for l in man["practice"]: add(b(l), V1P.format(m=m))
            for l in man["exams"]: add(b(l), V1E.format(m=m))
            script.append("insert into module_content_versions (module_id, version, cdn_version, cdn_path) values (%d, %d, %d, 'v1/m/%d/%d-%s/manifest.json') on conflict (module_id) do update set version = excluded.version, cdn_version = excluded.cdn_version, cdn_path = excluded.cdn_path;"
                          % (m, man["version"], man["version"], m, man["version"], "0" * 16))
        if m in v2:
            for g in sorted(glob.glob(f"{a.saved}/live2/{m}_*.json.gz")):
                t = os.path.join(tmp, os.path.basename(g)[:-3])
                with gzip.open(g, "rb") as i, open(t, "wb") as o: shutil.copyfileobj(i, o)
                add(t, V2); n += 1
    f = os.path.join(tmp, "load.sql"); open(f, "w", encoding="utf-8").write("\n".join(script)); psql(a, a.db, file=f); shutil.rmtree(tmp)
    print(n, "files loaded.", psql(a, a.db, "select string_agg(t || ' ' || round(pg_total_relation_size(('public.' || t)::regclass) / 1048576.0, 1), ', ') from unnest(array['learn_lesson_i18n','content_v2_items','learn_question_i18n','learn_practice','learn_cards','learn_questions','learn_card_i18n','learn_exam_papers','learn_card_sets']) t").strip())


if __name__ == "__main__":
    main()
