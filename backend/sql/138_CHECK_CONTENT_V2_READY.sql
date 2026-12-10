-- 138_CHECK_CONTENT_V2_READY.sql  (Content V2 upload, founder 9 Dec 2026) - READ ONLY. Changes nothing.
-- Reads the facts the V2 files (139+) need, BEFORE anything is written:
--   A. lesson tables (learn_*, study_modules, module_content_versions, kl_*): exist? rows? columns, CHECK / UNIQUE rules
--   B. lesson status counts (V2 rows will use a new status, never 'published')
--   C. is module id 3015 free? the id sequence value; modules 3010-3030
--   D. bac streams (codes, ids) and the stream links of Arabic 3008 / French 3009
--   E. fingerprints (md5, line endings removed) of the 6 functions V2 must widen + the triggers on lesson tables
-- No student data is read (only counts). Missing tables / functions say 'missing', never an error.
-- Result: ONE table (section, item, detail). Save it (copy as JSON) and send it to the lead: it is the baseline.
begin;
create temp table _v2check (section text, item text, detail text) on commit drop;

do $$
declare
  t text; n bigint; d text; r record; seq text;
  tabs text[] := array['learn_lessons','learn_lesson_i18n','learn_cards','learn_card_i18n','learn_questions',
    'learn_question_i18n','learn_card_sets','learn_card_set_items','learn_practice','learn_exams',
    'learn_lesson_resources','learn_quiz_attempts','learn_card_likes','learn_card_saves','learn_reading_position',
    'module_content_versions','module_glossary','study_modules','kl_module_meta','kl_module_links','kl_bac_streams'];
begin
  -- A. tables: rows, columns, rules (+ any other learn_* table we did not list)
  for t in select unnest(tabs) union
           select c.relname from pg_class c join pg_namespace s on s.oid = c.relnamespace
            where s.nspname = 'public' and c.relkind = 'r' and c.relname like 'learn\_%'
  loop
    if to_regclass('public.' || t) is null then
      insert into _v2check values ('A table', t, 'missing');
      continue;
    end if;
    execute format('select count(*) from public.%I', t) into n;
    select string_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod)
                      || case when a.attnotnull then ' not null' else '' end, ', ' order by a.attnum)
      into d from pg_attribute a
     where a.attrelid = ('public.' || t)::regclass and a.attnum > 0 and not a.attisdropped;
    insert into _v2check values ('A table', t, n || ' rows | ' || coalesce(d, '-'));
    for r in select conname, contype, pg_get_constraintdef(oid) def from pg_constraint
              where conrelid = ('public.' || t)::regclass and contype in ('c','u','p','f') order by conname
    loop
      insert into _v2check values ('A rule', t || '.' || r.conname,
        case r.contype when 'c' then 'CHECK ' when 'u' then 'UNIQUE ' when 'p' then 'PK ' else 'FK ' end || r.def);
    end loop;
    for r in select indexrelid::regclass::text iname, pg_get_indexdef(indexrelid) def from pg_index
              where indrelid = ('public.' || t)::regclass and indisunique and not indisprimary
    loop
      insert into _v2check values ('A unique index', t || '.' || r.iname, r.def);
    end loop;
  end loop;

  -- B. status counts of lesson-like tables that have a status column
  for t in select c.table_name from information_schema.columns c
            where c.table_schema = 'public' and c.column_name = 'status'
              and (c.table_name like 'learn\_%' or c.table_name = 'module_content_versions')
  loop
    execute format($q$select string_agg(s || ': ' || k, ', ' order by s) from
                    (select coalesce(status::text, '(null)') s, count(*) k from public.%I group by 1) x$q$, t) into d;
    insert into _v2check values ('B status', t, coalesce(d, '0 rows'));
  end loop;

  -- C. module 3015 and the id sequence
  if to_regclass('public.study_modules') is not null then
    select count(*) into n from public.study_modules where id = 3015;
    insert into _v2check values ('C 3015', 'id 3015 taken?', case when n = 0 then 'FREE' else 'TAKEN' end);
    for r in execute $q$select id, row_to_json(m)::jsonb - 'created_at' - 'updated_at' j
                         from public.study_modules m where id between 3010 and 3030 order by id$q$
    loop
      insert into _v2check values ('C modules 3010-3030', r.id::text, r.j::text);
    end loop;
    seq := pg_get_serial_sequence('public.study_modules', 'id');
    if seq is not null then
      execute format('select last_value || case when is_called then '' (used)'' else '' (not used yet)'' end from %s', seq)
        into d;
      insert into _v2check values ('C 3015', 'sequence ' || seq, d);
    else
      insert into _v2check values ('C 3015', 'sequence', 'none (ids set by hand)');
    end if;
    select max(id)::text into d from public.study_modules;
    insert into _v2check values ('C 3015', 'max(id)', coalesce(d, '-'));
  else
    insert into _v2check values ('C 3015', 'study_modules', 'missing');
  end if;

  -- D. streams and the links of 3008 / 3009
  if to_regclass('public.kl_bac_streams') is not null then
    for r in execute 'select row_to_json(s)::text j from public.kl_bac_streams s order by 1' loop
      insert into _v2check values ('D stream', '-', r.j);
    end loop;
  end if;
  if to_regclass('public.kl_module_links') is not null then
    for r in execute $q$select row_to_json(l)::text j from public.kl_module_links l
                        where (row_to_json(l)::jsonb ->> 'module_id')::int in (3008, 3009, 3014, 3015)$q$ loop
      insert into _v2check values ('D link', '-', r.j);
    end loop;
  else
    insert into _v2check values ('D link', 'kl_module_links', 'missing');
  end if;

  -- E. fingerprints of the functions V2 must widen (md5 without \r, like every md5 guard)
  for r in select p.proname, pg_get_function_identity_arguments(p.oid) args,
                  md5(replace(p.prosrc, chr(13), '')) h, length(p.prosrc) len
             from pg_proc p join pg_namespace s on s.oid = p.pronamespace
            where s.nspname = 'public' and p.proname in ('trg_bump_module_version','submit_answer','review_card',
                  'complete_lesson','save_reading_position','sync_progress','app_open','get_my_cdn_paths',
                  'cdn_module_export','cdn_set_path','_lesson_json')
            order by 1, 2
  loop
    insert into _v2check values ('E function', r.proname || '(' || r.args || ')', 'md5 ' || r.h || ' | ' || r.len || ' chars');
  end loop;
  for r in select c.relname, tg.tgname, p.proname from pg_trigger tg
             join pg_class c on c.oid = tg.tgrelid join pg_proc p on p.oid = tg.tgfoid
             join pg_namespace s on s.oid = c.relnamespace
            where not tg.tgisinternal and s.nspname = 'public'
              and (c.relname like 'learn\_%' or c.relname in ('module_content_versions','study_modules'))
            order by 1, 2
  loop
    insert into _v2check values ('E trigger', r.relname || '.' || r.tgname, 'calls ' || r.proname);
  end loop;
end $$;

select section, item, detail from _v2check order by section, item;
rollback;  -- read only: the temp table goes away, nothing is kept
