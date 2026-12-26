"""Made-up lessons for the tests of skill A, B: the REAL functions of production (cut out of backend/sql) with small made-up modules, and a made-up
Cloudflare: the files the phones would read, built the same way as the publish tools do. Nothing touches the internet."""
import hashlib
import json
import os
import re

import demo_db
import pg

dump = lambda o: json.dumps(o, ensure_ascii=False, separators=(",", ":"), sort_keys=True).encode()  # noqa: E731
BASE = ["local_test/shim_content_v2.sql", "139_CONTENT_V2_SCHEMA.sql", "141_CONTENT_V2_FUNCTIONS.sql", "local_test/shim_sets_trigger.sql", "217_V2_CDN_ROLLOUT.sql", "219_OPTION_ORDER.sql",
        "225_CONTENT_TEXT_FIX.sql", "231_LESSON_BLOCK_FIX.sql"]
MORE = """
create table if not exists auth.users (id uuid primary key, email text, created_at timestamptz default now());
create table public.kl_app_seen (user_id uuid not null references public.profiles(id) on delete cascade, day date not null, build integer not null, flags jsonb not null default '{}', updated_at timestamptz not null default now(), primary key (user_id, day));
insert into public.app_config (key, value) values ('cdn_percent', '100'), ('v2_big_update', '"done"') on conflict (key) do update set value = excluded.value;
"""
# 3001 = both types, 3002 = both types (bigger), 3015 = only the new type
DATA = r"""
set search_path = public;
delete from public.learn_lessons; delete from public.learn_practice; delete from public.learn_exam_papers; delete from public.learn_card_sets; delete from public.module_content_versions;
insert into profiles (id, speciality_id, academic_year, track, bac_stream) select md5(i::text)::uuid, 74, '3AS', 'bac', 'SE' from generate_series(1, 50) i;
insert into auth.users (id) select id from profiles on conflict do nothing;
insert into kl_app_seen (user_id, day, build) select id, (now() at time zone 'Africa/Algiers')::date, 22 from profiles;
insert into study_modules (id, domain_id, speciality_id, academic_year, name) values (3001, 12, 74, '3AS', 'A'), (3002, 12, 74, '3AS', 'B'), (3015, 12, 74, '3AS', 'C') on conflict (id) do update set speciality_id = 74, academic_year = '3AS';
create function pg_temp.big(p text, n int) returns jsonb language sql as $$ select jsonb_build_array(
  jsonb_build_object('id', 'b1', 'type', 'text', 'content', 'درس "' || p || E'" فهمت \\frac{1}{2} \n é ' || p, 'n', 1.5, 'z', 100, 'e', 1e3, 'ok', true, 'nil', null),
  jsonb_build_object('id', 'b2', 'type', 'svg', 'svg', '<svg>' || (select string_agg(md5(p || i), '') from generate_series(1, n) i) || '</svg>'), jsonb_build_object('id', 'b3', 'type', 'note', 'content', 'x')) $$;
-- old type
insert into learn_lessons (id, module_id, position, status, source_lang, rights_status, chapter_ref, unit_number, unit_title, estimated_minutes)
  select m * 10 + i, m, i, 'published', 'ar', 'own_work', 'chapter_0' || (1 + i / 3), 1 + i / 3, '{"ar": "وحدة", "en": "Unit"}', 3 from unnest(array[3001, 3002]) m, generate_series(1, 4) i;
insert into learn_lessons (id, module_id, position, status, source_lang, rights_status, chapter_ref, unit_number) values (39999, 3001, 99, 'draft', 'ar', 'own_work', 'chapter_09', 9);
insert into learn_lesson_i18n (lesson_id, lang, title, summary, blocks) select l.id, g, 'T' || l.id, case when g = 'ar' then 'ملخص' end, pg_temp.big('v1' || l.id || g, 20 + (l.module_id - 3001)::int * 30) from learn_lessons l, unnest(array['ar', 'en']) g;
insert into learn_practice (id, module_id, chapter_ref, unit_number, ref, position, difficulty, title, statement, figure, table_data, parts, status, hidden)
  select m * 10 + i, m, 'chapter_01', 1, 'chapter_01/p' || i, i, 1, '{"ar": "تمرين"}', pg_temp.big('ps' || m || i, 20), case when i = 1 then pg_temp.big('pf' || m, 20) end, null, pg_temp.big('pp' || m || i, 20), 'published', i = 3 from unnest(array[3001, 3002]) m, generate_series(1, 3) i;
insert into learn_exam_papers (id, module_id, ref, position, schema, duration_min, total_points, title, exercises, status) select m, m, 'exams/e1', 1, 'kl-exams-1.0', 60, 20, '{"ar": "فرض"}', pg_temp.big('ex' || m, 40), 'published' from unnest(array[3001, 3002]) m;
insert into learn_card_sets (id, module_id, ref, position, kind, title, slides, status) select m, m, 'chapter_01/s1', 1, 'explainer', '{"ar": "ب"}', pg_temp.big('set' || m, 20), 'published' from unnest(array[3001, 3002]) m;
-- new type
insert into content_v2_releases (module_id, rev, state) values (3001, 7, 'live'), (3002, 3, 'live'), (3015, 5, 'live');
insert into learn_lessons (id, module_id, position, status, source_lang, rights_status, chapter_ref, unit_number, unit_title, estimated_minutes, ref, v2_state, v1_id)
  select m * 100 + i, m, 1000000 + i, 'draft', 'ar', 'own_work', 'chapter_0' || (1 + i / 3), 1 + i / 3, '{"ar": "وحدة"}', 4, 'v2/ep' || i, 'v2', case when m < 3015 then m * 10 + i end from unnest(array[3001, 3002, 3015]) m, generate_series(1, 4) i;
insert into learn_lesson_i18n (lesson_id, lang, title, summary, blocks) select l.id, g, 'V2 ' || l.id, 's', pg_temp.big('v2' || l.id || g, 20 + (l.module_id % 5)::int * 20) from learn_lessons l, unnest(array['ar', 'en']) g where l.v2_state = 'v2';
insert into learn_cards (id, lesson_id, position, card_kind, figure, ref, qtype, v2_state, hidden) select l.id * 10 + i, l.id, i, 'recall', case i when 1 then pg_temp.big('cf' || l.id, 30) when 2 then '{"small": 1}' when 3 then pg_temp.big('hid' || l.id, 30) end,
  case when l.v2_state is not null then 'c' || i end, case when l.v2_state is not null then 'flashcard' end, l.v2_state, i = 3 from learn_lessons l, generate_series(1, 4) i;
insert into learn_card_i18n (card_id, lang, front, back, explanation) select c.id, 'ar', 'وجه ' || c.id, 'ظهر', case when c.v2_state is not null then 'شرح' end from learn_cards c;
insert into learn_questions (id, lesson_id, kind, correct_index, position, figure, option_figures, ref, qtype, v2_state) select l.id * 10 + i, l.id, 'mcq', i % 4, i, case when i = 1 then pg_temp.big('qf' || l.id, 30) end, case when i = 2 then pg_temp.big('qo' || l.id, 30) end,
  case when l.v2_state is not null then 'q' || i end, case when l.v2_state is not null then 'mcq' end, l.v2_state from learn_lessons l, generate_series(1, 3) i;
insert into learn_question_i18n (question_id, lang, prompt, options, explanation) select q.id, 'ar', 'سؤال ' || q.id, '["أ", "ب", "ج", "د"]', null from learn_questions q;
insert into content_v2_items (module_id, kind, ref, chapter_ref, position, body, v2_state) select m, k, 'chapter_01/' || k || i, case when k = 'exam' then 'exams' else 'chapter_01' end, i, jsonb_build_object('title', 'x', 'n', case when m = 3002 then 1.50 else 1.5 end, 'slides', pg_temp.big('it' || m || k || i, 20)), 'v2'
  from unnest(array[3001, 3002, 3015]) m, unnest(array['set', 'practice', 'exam', 'glossary']) k, generate_series(1, 2) i;
insert into learn_lesson_progress (user_id, lesson_id, score) select p.id, 30011, 50 from profiles p limit 5;
update content_v2_settings set value = '100' where key in ('cdn_percent', 'percent');
insert into module_content_versions (module_id, version) values (3001, 41), (3002, 42) on conflict (module_id) do update set version = excluded.version;
"""


def cut(name, f, q):
    s = demo_db.text(name)
    return re.search(rf"create or replace function public\.{f}\(.*?{re.escape(q)}.*?{re.escape(q)}", s, re.S | re.I)[0] + ";\n"


def sql(env, folder, text):
    demo_db.script(env, folder, text)


def build(local, slim=True):
    env = local.env
    for f in BASE:
        out = demo_db.psql(env, "-v", "ON_ERROR_STOP=1", "-f", os.path.join(demo_db.SQL, *f.split("/")))
        if "ERROR" in out:
            raise RuntimeError(f"{f}: {out[-300:]}")
    live, d = "live/CONTENT_FUNCTIONS_2026-11-15.sql", "$function$"
    funcs = "".join(cut(live, f, d) for f in ("_filter_langs_deep", "_lesson_json", "_practice_json", "get_exam_paper", "get_lesson_bundle", "get_module_extras", "get_practice", "user_in_module"))
    funcs += cut("09_V1_1_CONTENT_AND_RESUME.sql", "get_module_bundle", "$$") + cut("57_BAC_SOURCE.sql", "get_module_manifest", d)
    sql(env, local.dir, funcs + MORE + DATA)
    files = publish(env)
    out = [demo_db.run_file(env, f) for f in ("238_BACKUP_READER.sql", "240_DB_HEALTH.sql", "246_SLIM_CORE.sql")]
    if slim:
        out += [demo_db.run_file(env, f) for f in ("250_SLIM_LESSONS.sql", "252_SLIM_OLD_V1.sql")]
    return files, out


def ask(env, q):
    s = pg.Session(env)
    try:
        return s.json(q)[0]
    finally:
        s.close()


def publish(env, v1=(3001, 3002), v2=(3001, 3002, 3015)):
    """{path: bytes}: what v2_cdn_publish.py and cdn_publish.py of the content repo put on Cloudflare; the database learns the paths."""
    files, todo = {}, []

    def put(folder, o):
        b = dump(o)
        h = hashlib.sha256(b).hexdigest()
        files[f"{folder}/b/{h}.json"] = b
        return {"path": f"{folder}/b/{h}.json", "sha256": h, "bytes": len(b)}
    for m in v2:
        ix = ask(env, f"select public.content_v2_export({m})")
        chapters = {c: {k: v for k, v in put("v2", ask(env, f"select public.content_v2_export({m}, '{c}')")).items() if k != "sha256"} for c in ix["chapters"]}
        man = dump({"schema": 1, "module_id": m, "rev": ix["rev"], "chapters": chapters})
        path = f"v2/m/{m}/{ix['rev']}-{hashlib.sha256(man).hexdigest()[:16]}/manifest.json"
        files[path] = man
        todo.append(f"select public.content_v2_cdn_set({m}, {ix['rev']}, '{path}');")
    for m in v1:
        x = ask(env, f"select public.cdn_module_export({m})")
        man = dump({"schema": 1, "module_id": m, "version": x["version"], "lessons": [{"id": l["id"], **put("v1", l)} for l in x["lessons"]], "extras": put("v1", {"glossary": x["glossary"], "sets": x["sets"]}),
                    "practice": [{"chapter_ref": p["chapter_ref"], **put("v1", p["items"])} for p in x["practice"]], "exams": [{"id": e["id"], **put("v1", e)} for e in x["exams"]]})
        path = f"v1/m/{m}/{x['version']}-{hashlib.sha256(man).hexdigest()[:16]}/manifest.json"
        files[path] = man
        todo.append(f"select public.cdn_set_path({m}, {x['version']}, '{path}');")
    s = pg.Session(env)
    try:
        for t in todo:
            s.run(t)
    finally:
        s.close()
    return files
