import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/connectivity/connectivity.dart' show isOnlineProvider;
import '../../core/theme/tokens.dart';
import '../../data/sync/offline_prep.dart';
import '../../ui/fhemt/games_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../../data/sync/download_stats.dart' show formatBytes;

/// "Get ready for offline" (polish 7). Texts ar / fr / en: NEEDS NATIVE CHECK.
class OfflinePrepText {
  const OfflinePrepText(this.lang);
  final String lang;
  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  String get title => _t('جهّز للدراسة بدون إنترنت', 'Prêt pour le hors-ligne', 'Get ready for offline');
  String get intro => _t(
    'كل الدروس (كل الفصول)، ملفات المراجعة، الألعاب وتحدي الأسبوع. ثم تدرس بدون إنترنت.',
    'Toutes les leçons (tous les semestres), les fichiers de révision, les jeux et le défi de la semaine. Ensuite tu révises sans internet.',
    'All lessons (every semester), review files, games and the week of daily challenges. Then you study without internet.',
  );
  String size(String s) => _t('الحجم تقريبًا: $s', 'Taille environ : $s', 'About $s');
  String get wifiOnly => _t('عبر الويفي فقط', 'Wi-Fi seulement', 'Wi-Fi only');
  String get start => _t('ابدأ', 'Commencer', 'Start');
  String get cancel => _t('إلغاء', 'Annuler', 'Cancel');
  String get close => _t('إغلاق', 'Fermer', 'Close');
  String get needWifi => _t(
    'أنت على بيانات الهاتف. اتصل بالويفي، أو أوقف "عبر الويفي فقط".',
    'Tu es sur les données mobiles. Connecte-toi au Wi-Fi, ou coupe « Wi-Fi seulement ».',
    'You are on mobile data. Connect to Wi-Fi, or turn off "Wi-Fi only".',
  );
  String get offline => _t('لا يوجد إنترنت الآن.', 'Pas d\'internet pour le moment.', 'No internet right now.');
  String ready(String when) => _t('جاهز للدراسة بدون إنترنت ✓ ($when)', 'Prêt hors-ligne ✓ ($when)', 'Ready for offline ✓ ($when)');
  String get readyShort => _t('جاهز للدراسة بدون إنترنت ✓', 'Prêt hors-ligne ✓', 'Ready for offline ✓');
  String get someFailed => _t(
    'بعض الأجزاء لم تكتمل. اضغط "ابدأ" لاحقًا لإكمالها.',
    'Certaines parties n\'ont pas fini. Appuie sur « Commencer » plus tard pour finir.',
    'Some parts did not finish. Tap Start later to finish them.',
  );
  String get resumes => _t('يكمل من حيث توقف.', 'Reprend là où il s\'est arrêté.', 'It continues where it stopped.');
  String part(String key) => switch (key) {
    'lessons' => _t('الدروس', 'Leçons', 'Lessons'),
    'v2' => _t('الفصول الجديدة', 'Nouveaux chapitres', 'New chapters'),
    'clips' => _t('صور المقاطع القصيرة', 'Images des petits clips', 'Pictures of the short clips'),
    'brain' => _t('ملفات المراجعة', 'Fichiers de révision', 'Review files'),
    'games' => _t('الألعاب', 'Jeux', 'Games'),
    'daily5' => _t('تحدي الأسبوع', 'Défi de la semaine', 'Daily challenge week'),
    _ => key,
  };
}

Future<void> showOfflinePrepSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => const OfflinePrepSheet(),
);

class OfflinePrepSheet extends ConsumerStatefulWidget {
  const OfflinePrepSheet({super.key});

  @override
  ConsumerState<OfflinePrepSheet> createState() => _OfflinePrepSheetState();
}

class _OfflinePrepSheetState extends ConsumerState<OfflinePrepSheet> {
  bool _wifiOnly = true;
  int? _bytes;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(offlinePrepProvider.notifier).estimate().then((b) {
      if (mounted) setState(() => _bytes = b);
    }, onError: (_) {}));
  }

  @override
  Widget build(BuildContext context) {
    final t = OfflinePrepText(GamesStrings.of(context).lang);
    final st = ref.watch(offlinePrepProvider);
    final online = ref.watch(isOnlineProvider);
    final notifier = ref.read(offlinePrepProvider.notifier);
    final fc = context.fc;
    final ml = MaterialLocalizations.of(context);
    final ready = st.readyAt;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.title, style: FType.title.copyWith(color: fc.text)),
            const SizedBox(height: KSpace.sm),
            Text(t.intro, style: FType.body.copyWith(color: fc.textSoft)),
            const SizedBox(height: KSpace.sm),
            if (_bytes != null && !st.running)
              Text(t.size(formatBytes(_bytes!)), key: const ValueKey('offline-prep-size'),
                  style: FType.bodyStrong.copyWith(color: fc.text)),
            if (ready != null && !st.running && st.failed.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: KSpace.xs),
                child: Text(t.ready(ml.formatShortDate(ready)), key: const ValueKey('offline-prep-ready'),
                    style: FType.bodyStrong.copyWith(color: fc.success)),
              ),
            SwitchListTile(
              key: const ValueKey('offline-prep-wifi'),
              contentPadding: EdgeInsets.zero,
              value: _wifiOnly,
              onChanged: st.running ? null : (v) => setState(() => _wifiOnly = v),
              title: Text(t.wifiOnly, style: FType.body.copyWith(color: fc.text)),
            ),
            if (st.needWifi && !st.running)
              Text(t.needWifi, style: FType.small.copyWith(color: fc.textSoft)),
            if (!online && !st.running) Text(t.offline, style: FType.small.copyWith(color: fc.textSoft)),
            if (st.failed.isNotEmpty && !st.running)
              Text(t.someFailed, style: FType.small.copyWith(color: fc.textSoft)),
            if (st.running) ...[
              const SizedBox(height: KSpace.sm),
              Text(st.current == null ? '' : t.part(st.current!), style: FType.body.copyWith(color: fc.text)),
              const SizedBox(height: KSpace.xs),
              LinearProgressIndicator(key: const ValueKey('offline-prep-progress'), value: st.progress),
              const SizedBox(height: KSpace.xs),
              Text(t.resumes, style: FType.small.copyWith(color: fc.textSoft)),
            ],
            const SizedBox(height: KSpace.md),
            if (st.running)
              OutlinedButton(
                key: const ValueKey('offline-prep-cancel'),
                onPressed: notifier.cancel,
                child: Text(t.cancel),
              )
            else
              FilledButton.icon(
                key: const ValueKey('offline-prep-start'),
                onPressed: online ? () => unawaited(notifier.start(wifiOnly: _wifiOnly)) : null,
                icon: const Icon(Icons.download_for_offline_rounded),
                label: Text(t.start),
              ),
          ],
        ),
      ),
    );
  }
}
