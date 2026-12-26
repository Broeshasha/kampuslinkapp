import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/app/pending_link.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/challenge/challenge_repository.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';
import 'package:kampuslink/data/learning/quiz_repository.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/features/challenge/challenge_landing.dart';
import 'package:kampuslink/features/challenge/challenge_pages.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/feed_repository_test.dart' show studyBundle;

void main() {
  test('links: a friend\'s link waits for onboarding, then opens once', () {
    expect(isChallengeLink('/c/ABCD23'), isTrue);
    expect(isChallengeLink('/c/../home'), isFalse);
    expect(linkFromReferrer('utm_source=x&challenge=abcd23'), '/c/ABCD23');
    expect(linkFromReferrer('utm_source=google-play'), isNull);
    pendingLink.value = '/c/ABCD23';
    expect(takePendingLink(), '/c/ABCD23');
    expect(takePendingLink(), isNull);
    expect(
      playUrlFor('ABCD23').toString(),
      'https://play.google.com/store/apps/details?id=com.kampuslink.kampuslink&referrer=challenge%3DABCD23',
    );
    expect(challengeRouteFor(3002, '{"number":4}'), '/challenge/new?subject=physics&chapter=4');
    expect(challengeRouteFor(3002, null), '/challenge/new?subject=physics&chapter=1');
  });

  test('questions picked on the phone from the chapter\'s downloaded lessons', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final outbox = OutboxRepository(db);
    await BundleImporter(db).importBundle(studyBundle());
    SharedPreferences.setMockInitialValues({});
    final repo = ChallengeRepository(
      db: db,
      quiz: QuizRepository(db, outbox, ProgressRepository(db, outbox)),
      prefs: await SharedPreferences.getInstance(),
      send: (m, u, h, [b]) async => http.Response('{}', 500),
      token: () => 'tok',
    );
    final chapters = await repo.chapters([7]);
    expect(chapters, hasLength(1));
    expect(chapters.single.lessonIds, [21]);
    final picked = await repo.pick(chapters.single, 3, 'fr');
    expect(picked, hasLength(3));
    expect(picked.first.ids.keys, ['module_id', 'lesson_id', 'question_id']);
    expect([...picked.first.game.optionOrder!]..sort(), [0, 1, 2]);
    expect(await repo.pick(chapters.single, 5, 'fr'), hasLength(3)); // not enough: the screen says so
  });

  test('a challenge from the Worker: my result, questions in my language, offline copy', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final body = {
      'code': 'ABCD23', 'title': 'beat_me', 'subject': 'physics', 'size': 1, 'expired': false,
      'creator': {'name': 'swift_comet42', 'score': 1},
      'results': [
        {'name': 'swift_comet42', 'score': 1, 'me': false},
      ],
      'questions': [
        {'question_id': 5, 'lesson_id': 2, 'correct': 1, 'option_order': [1, 0],
         'ar': {'prompt': 'س', 'options': ['قوة', 'طاقة'], 'solution': 'ح'},
         'en': {'prompt': 'Q', 'options': ['force', 'energy'], 'solution': 'S'}},
      ],
    };
    var online = true;
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final outbox = OutboxRepository(db);
    final repo = ChallengeRepository(
      db: db,
      quiz: QuizRepository(db, outbox, ProgressRepository(db, outbox)),
      prefs: prefs,
      token: () => 'tok',
      send: (m, u, h, [b]) async {
        if (!online) throw Exception('offline');
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      },
    );
    final c = await repo.open('ABCD23');
    expect(c.mine, isNull);
    expect(c.questions('en').single.question, 'Q');
    expect(c.questions('fr').single.question, 'س'); // no French: the Arabic
    expect(c.questions('ar').single.optionOrder, [1, 0]);
    online = false;
    expect((await repo.open('ABCD23')).code, 'ABCD23'); // plays offline once opened
  });
}
