import '../../../ui/fhemt/models.dart' show HomeFeed, knownShelfTypes;
import 'shelf_model.dart';

/// Shelves the phone knows better than the server (live progress, unread
/// counts, tonight's card): the server may only add a rank hint, a title,
/// a kicker, a subject or data keys the phone does not have.
const phoneWins = {
  ShelfKind.hero,
  ShelfKind.channels,
  ShelfKind.continueRow,
  ShelfKind.event,
  ShelfKind.friendsLeague,
  ShelfKind.progress,
  ShelfKind.spotlight,
  ShelfKind.saved,
};

/// The server's shelves from a cached / fresh home.json: v2 shelves +
/// the old shelf types (drawn as before, after the new ones).
List<HomeShelfV2> serverShelves(HomeFeed? feed, String lang) {
  if (feed == null) return const [];
  final out = <HomeShelfV2>[];
  for (final raw in feed.rawShelves) {
    final v2 = HomeShelfV2.fromJson(raw, lang);
    if (v2 != null) {
      out.add(v2);
    } else if (knownShelfTypes.contains(raw['type'])) {
      out.add(
        HomeShelfV2(
          id: 'legacy:${raw['id'] ?? raw['type']}',
          kind: ShelfKind.legacy,
          legacy: raw,
          source: ShelfSource.server,
        ),
      );
    }
  }
  return out;
}

/// Local shelves + server shelves -> one candidate list for the ranker.
/// - same id or same phone-wins kind: the phone's shelf, with the server's
///   hint / title / kicker / subject / missing data keys;
/// - otherwise the server's shelf replaces the local one with its id;
/// - server-only shelves are added; local-only shelves stay.
/// The server sending nothing = the local rules build the whole Home.
List<HomeShelfV2> mergeShelves(
  List<HomeShelfV2> local,
  List<HomeShelfV2> server,
) {
  final out = [...local];
  for (final s in server) {
    final i = out.indexWhere(
      (l) =>
          l.id == s.id ||
          (phoneWins.contains(s.kind) && l.kind == s.kind),
    );
    if (i < 0) {
      // a phone-wins kind the phone has nothing for (no hero today, no
      // channels joined): only the hero hint may stand alone
      if (phoneWins.contains(s.kind) && s.kind != ShelfKind.hero) continue;
      out.add(s);
      continue;
    }
    final l = out[i];
    if (phoneWins.contains(l.kind)) {
      out[i] = l.copyWith(
        hint: s.hint ?? l.hint,
        title: l.title.isEmpty ? s.title : l.title,
        kicker: l.kicker.isEmpty ? s.kicker : l.kicker,
        subject: l.subject ?? s.subject,
        data: {...s.data, ...l.data},
      );
    } else {
      out[i] = s;
    }
  }
  return out;
}
