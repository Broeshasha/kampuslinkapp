import '../tokens.dart';
import 'spotlight.dart';

/// Tonight's Night Battle as the spotlight needs it (from the NB day file).
class NbSpot {
  const NbSpot({
    required this.gameId,
    required this.subject,
    required this.subjectLabel,
    required this.startsAt,
    this.endsAt,
    this.bacNight,
  });

  /// From the day file; null -> Thursday is Bac Night.
  final bool? bacNight;

  final String gameId;
  final FSubject subject;

  /// Already in the UI language ("Physics", «الفيزياء»).
  final String subjectLabel;
  final DateTime startsAt;
  final DateTime? endsAt;
}

/// A world the student just opened and has not played yet.
class NewWorldSpot {
  const NewWorldSpot({
    required this.moduleId,
    required this.chapterRef,
    required this.number,
    required this.title,
    required this.subject,
  });

  final int moduleId;
  final String chapterRef;
  final int number;
  final String title;
  final FSubject subject;
}

/// Picture of each game slide on the CDN (original art, no text in it).
const gameSpotImages = {
  SpotType.playBot: 'v1/home/img/game_robot.webp',
  SpotType.newWorld: 'v1/home/img/game_world.webp',
  SpotType.nightBattle: 'v1/home/img/game_night.webp',
  SpotType.bacNight: 'v1/home/img/game_bacnight.webp',
  SpotType.challengeFriend: 'v1/home/img/game_duel.webp',
};

String nbSpotId(String gameId) => 'g_nb_$gameId';

String _day(DateTime d) =>
    '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

/// The game slides the app adds to the server's spotlight (founder 4 Dec).
/// Only for what the student has unlocked (each input is null / false when
/// its switch is off or the feature is locked); no counts at all (nothing
/// under 10, nothing invented). Ids carry the day / game / world, so a slide
/// acted on disappears (play the bot: until tomorrow; challenge a friend:
/// for good, the Home button stays).
List<SpotSlide> gameSpotSlides({
  required DateTime now,
  int? botLevel,
  int? botModuleId,
  NewWorldSpot? newWorld,
  NbSpot? nightBattle,
  bool challengeFriend = false,
}) {
  final out = <SpotSlide>[];
  final nb = nightBattle;
  final nbEnd = nb == null
      ? null
      : nb.endsAt ?? nb.startsAt.add(const Duration(minutes: 30));
  if (nb != null && nbEnd != null && now.isBefore(nbEnd)) {
    // Thursday = Bac Night (badge for taking part)
    final type = (nb.bacNight ?? nb.startsAt.toLocal().weekday == DateTime.thursday)
        ? SpotType.bacNight
        : SpotType.nightBattle;
    out.add(
      SpotSlide(
        id: nbSpotId(nb.gameId),
        type: type,
        params: {'title': nb.subjectLabel},
        subject: nb.subject,
        image: gameSpotImages[type],
        action: '/nb',
        startsAt: nb.startsAt,
        endsAt: nbEnd,
        priority: 90,
      ),
    );
  }
  final w = newWorld;
  if (w != null) {
    out.add(
      SpotSlide(
        id: 'g_world_${w.moduleId}_${w.chapterRef}',
        type: SpotType.newWorld,
        params: {'n': w.number, 'title': w.title, 'module': w.moduleId},
        subject: w.subject,
        image: gameSpotImages[SpotType.newWorld],
        priority: 30,
      ),
    );
  }
  if (botLevel != null && botModuleId != null) {
    out.add(
      SpotSlide(
        id: 'g_bot_${_day(now)}',
        type: SpotType.playBot,
        params: {'level': botLevel, 'module': botModuleId},
        subject: subjectForModule(botModuleId),
        image: gameSpotImages[SpotType.playBot],
        priority: 20,
      ),
    );
  }
  if (challengeFriend) {
    out.add(
      SpotSlide(
        // once: tapped -> never again (the Home button stays for later)
        id: 'g_duel',
        type: SpotType.challengeFriend,
        params: const {},
        image: gameSpotImages[SpotType.challengeFriend],
        action: '/challenge/new',
        priority: 10,
      ),
    );
  }
  return out;
}
