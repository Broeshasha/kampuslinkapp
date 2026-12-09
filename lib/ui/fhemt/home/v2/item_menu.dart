import 'package:flutter/material.dart';

import '../../../../core/theme/tokens.dart';
import '../../../../data/home/shelves/shelf_model.dart';
import '../../../../l10n/app_localizations.dart';
import '../../home_strings.dart';
import '../../tokens.dart';
import '../../../responsive.dart';

/// The ⋯ menu of a Home item (brief B): save, not now, report a mistake,
/// challenge a friend.
enum ItemMenuAction { save, notNow, report, challenge }

/// Which actions [item] offers. Report: only when the item points at a
/// reportable thing (question, card, set, lesson). Challenge: a question
/// or level, and only while the challenge switch is on.
List<ItemMenuAction> itemMenuActions(
  ShelfItem item, {
  required bool challengeOn,
}) => [
  ItemMenuAction.save,
  ItemMenuAction.notNow,
  if (item.report != null) ItemMenuAction.report,
  if (challengeOn && item.challengeable) ItemMenuAction.challenge,
];

/// Bottom sheet with the actions; returns the one picked (null = closed).
Future<ItemMenuAction?> showItemMenu(
  BuildContext context,
  ShelfItem item, {
  required bool challengeOn,
  bool saved = false,
}) => showFSheet<ItemMenuAction>(
  context: context,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => ItemMenuSheet(
    item: item,
    actions: itemMenuActions(item, challengeOn: challengeOn),
    saved: saved,
  ),
);

class ItemMenuSheet extends StatelessWidget {
  const ItemMenuSheet({
    super.key,
    required this.item,
    required this.actions,
    this.saved = false,
  });

  final ShelfItem item;
  final List<ItemMenuAction> actions;
  final bool saved;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = HomeStrings.of(context);
    final l10n = AppLocalizations.of(context);
    (IconData, String) look(ItemMenuAction a) => switch (a) {
      ItemMenuAction.save => saved
          ? (Icons.bookmark_remove_outlined, s.menuUnsave)
          : (Icons.bookmark_add_outlined, s.menuSave),
      ItemMenuAction.notNow => (Icons.visibility_off_outlined, s.menuNotNow),
      ItemMenuAction.report => (Icons.flag_outlined, l10n.reportMistake),
      ItemMenuAction.challenge => (Icons.sports_kabaddi_rounded, s.challengeFriend),
    };
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.sm),
            child: Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: FType.bodyStrong.copyWith(color: fc.text),
            ),
          ),
          for (final a in actions)
            ListTile(
              key: ValueKey('item-menu-${a.name}'),
              minTileHeight: 52,
              leading: Icon(look(a).$1, color: fc.text),
              title: Text(look(a).$2, style: FType.body.copyWith(color: fc.text)),
              onTap: () => Navigator.of(context).pop(a),
            ),
          const SizedBox(height: KSpace.sm),
        ],
      ),
    );
  }
}
