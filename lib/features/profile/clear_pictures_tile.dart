import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../render/lesson_image_cache.dart';
import '../../ui/fhemt/games_strings.dart';
import '../../ui/fhemt/tokens.dart';

final _picturesSizeProvider =
    FutureProvider.autoDispose<int>((ref) => LessonImageCache.sizeBytes());

/// Settings: "Clear saved pictures" (polish 3). Only shown when lesson
/// pictures from links are saved on the phone (none in today's content).
/// Texts ar / fr / en, NEEDS NATIVE CHECK.
class ClearPicturesTile extends ConsumerWidget {
  const ClearPicturesTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = ref.watch(_picturesSizeProvider).value ?? 0;
    if (size == 0) return const SizedBox.shrink();
    final lang = GamesStrings.of(context).lang;
    String t(String ar, String fr, String en) => switch (lang) {
      'ar' => ar,
      'fr' => fr,
      _ => en,
    };
    final mb = (size / (1024 * 1024)).toStringAsFixed(1);
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.md),
      child: Material(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const ValueKey('pictures-clear'),
          leading: Icon(Icons.image_outlined, color: fc.textSoft),
          title: Text(
            t('مسح الصور المحفوظة', 'Effacer les images gardées', 'Clear saved pictures'),
            style: FType.bodyStrong.copyWith(color: fc.text),
          ),
          subtitle: Text(
            t('صور الدروس على هاتفك: $mb ميغا. تُحمَّل من جديد عند الحاجة.',
                'Images des leçons sur ton téléphone : $mb Mo. Elles reviennent au besoin.',
                'Lesson pictures on your phone: $mb MB. They come back when needed.'),
            style: FType.small.copyWith(color: fc.textSoft),
          ),
          onTap: () async {
            await LessonImageCache.clear();
            ref.invalidate(_picturesSizeProvider);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(t('تم المسح', 'Effacé', 'Cleared')),
              ));
            }
          },
        ),
      ),
    );
  }
}
