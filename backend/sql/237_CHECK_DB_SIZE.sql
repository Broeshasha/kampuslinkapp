-- 237_CHECK_DB_SIZE.sql (founder order 26 Dec 2026, point 1) - READ ONLY. Changes nothing. No rollback needed.
-- Totals only: no student id, no name. One command. Send the whole result to Claude (copy as JSON).
with t as (
  select c.oid, n.nspname || '.' || c.relname as name, pg_total_relation_size(c.oid) as total, pg_relation_size(c.oid) as heap,
         pg_indexes_size(c.oid) as idx, coalesce(s.n_live_tup, 0) as live, coalesce(s.n_dead_tup, 0) as dead,
         coalesce(s.n_tup_ins, 0) as ins, coalesce(s.n_tup_upd, 0) as upd, greatest(s.last_autovacuum, s.last_vacuum)::date as vac
    from pg_class c join pg_namespace n on n.oid = c.relnamespace left join pg_stat_all_tables s on s.relid = c.oid
   where c.relkind in ('r', 'm') and n.nspname not in ('pg_catalog', 'information_schema', 'pg_toast')
), i as (
  select x.indexrelid, x.indrelid, n.nspname || '.' || c.relname as tab, ic.relname as name, pg_relation_size(x.indexrelid) as size,
         coalesce(s.idx_scan, 0) as scans, x.indisunique as uniq, x.indkey::text || '|' || x.indclass::text || '|' || coalesce(pg_get_expr(x.indpred, x.indrelid), '') || '|' || coalesce(pg_get_expr(x.indexprs, x.indrelid), '') as sig
    from pg_index x join pg_class ic on ic.oid = x.indexrelid join pg_class c on c.oid = x.indrelid join pg_namespace n on n.oid = c.relnamespace
    left join pg_stat_all_indexes s on s.indexrelid = x.indexrelid
   where n.nspname = 'public'
), a as (
  select count(distinct user_id) as d7 from public.study_daily where day >= current_date - 7
), a30 as (select count(distinct user_id) as d30 from public.study_daily where day >= current_date - 30)
select jsonb_build_object(
  'database_mb', round(pg_database_size(current_database()) / 1048576.0, 1),
  'by_schema_mb', (select jsonb_object_agg(s, mb) from (select split_part(name, '.', 1) as s, round(sum(total) / 1048576.0, 1) as mb from t group by 1 order by 2 desc) x where mb >= 0.1),
  'top_tables', (select jsonb_agg(jsonb_build_object('t', name, 'mb', round(total / 1048576.0, 1), 'data', round(heap / 1048576.0, 1), 'index', round(idx / 1048576.0, 1),
                   'long_text', round((total - heap - idx) / 1048576.0, 1), 'rows', live, 'dead', dead, 'ins', ins, 'upd', upd, 'cleaned', vac) order by total desc)
                 from (select * from t order by total desc limit 25) x),
  'lessons_by_day', (select jsonb_object_agg(d, k) from (select created_at::date::text as d, count(*) as k from public.learn_lessons group by 1 order by 1 desc limit 12) x),
  'active_7_days', (select d7 from a), 'active_30_days', (select d30 from a30), 'accounts', (select count(*) from auth.users),
  'unused_indexes', (select jsonb_agg(jsonb_build_object('i', tab || ' / ' || name, 'mb', round(size / 1048576.0, 2)) order by size desc)
                     from (select * from i where scans = 0 and not uniq order by size desc limit 40) x),
  'same_indexes', (select jsonb_agg(tab || ': ' || names) from (select tab, string_agg(name, ' = ' order by name) as names from i group by tab, sig having count(*) > 1) x),
  'statistics_since', (select coalesce(stats_reset::text, 'never reset') from pg_stat_database where datname = current_database())
) as db_size;
