select p.proname, md5(replace(p.prosrc, chr(13), '')) as text_md5,
  p.prosrc ~* '(update|insert\s+into|delete\s+from)\s+(only\s+)?(public\.)?(learn_(lessons|lesson_i18n|cards|card_i18n|questions|question_i18n|practice)|content_v2_items)\y' as writes,
  p.prosrc ~* '\y(blocks|figure|option_figures|body)\y' as reads_body,
  case when p.proname in ('get_module_bundle', 'cdn_module_export') then pg_get_functiondef(p.oid) end as text
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and (p.prosrc ~* '\y(learn_(lessons|lesson_i18n|cards|card_i18n|questions|question_i18n|practice)|content_v2_items)\y'
       or p.proname in ('get_module_bundle', 'cdn_module_export', 'get_module_manifest', 'get_practice', 'get_lesson_bundle'))
order by writes desc, reads_body desc, 1;
