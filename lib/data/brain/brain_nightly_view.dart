/// Stage 4: the founder's view of the nightly brain job on /founder/brain
/// (SQL 173 brain_founder_nightly, admin accounts only). Counts only, no ids.
library;

/// Plain-text lines for the founder page. [answer] = the RPC answer, or null
/// when the call failed (SQL 173 not run, offline, not admin).
List<String> nightlyReportLines(Map<String, dynamic>? answer) {
  if (answer == null) return ['not available (SQL 173 not run, offline or not an admin account)'];
  if (answer['ok'] != true) return ['not available (${answer['error'] ?? 'error'})'];
  final out = <String>[
    '${answer['line'] ?? 'Brain night: no run yet'}',
    'models: ${_models(answer['stage4_models'])}',
    'students with personal params: ${answer['params_rows'] ?? 0}, with a push hint: ${answer['hint_rows'] ?? 0}',
  ];
  final runs = answer['runs'];
  if (runs is List && runs.isNotEmpty) {
    out.add('last ${runs.length} nights (newest first):');
    for (final r in runs) {
      if (r is! Map) continue;
      final line = r['line'] is Map ? r['line'] as Map : const {};
      final undo = r['undo'] is Map ? r['undo'] as Map : const {};
      final models = r['models'] is Map ? r['models'] as Map : const {};
      final keys = models.keys.map((k) => '$k').toList()..sort();
      final per = [
        for (final k in keys)
          if (models[k] is Map) '$k ${(models[k] as Map)['state']}${_won(models[k] as Map)}',
      ].join(', ');
      out.add('  ${r['night'] ?? '?'}: ${line['students'] ?? '?'} students'
          '${per.isEmpty ? '' : ' | $per'}'
          '${undo['fired'] == true ? ' | UNDO (${undo['why'] ?? '?'})' : ''}');
    }
  }
  return out;
}

String _models(Object? v) {
  if (v is! Map || v.isEmpty) return 'not set';
  final keys = v.keys.map((k) => '$k').toList()..sort();
  return keys.map((k) => '$k ${v[k]}').join(', ');
}

String _won(Map m) {
  final s = m['streak'];
  return s is num && s > 0 ? ' (won ${s.toInt()} nights)' : '';
}
