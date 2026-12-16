import '../notif_v2/notif_channels.dart' show kNotifV2;
import 'package:kampuslink/core/theme/palette.dart';
import 'dart:async';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'nb_alarms.dart' show canScheduleExact, zonedScheduleSafe;
import 'notification_ledger.dart';
import 'reminder_texts.dart';

const reminderActionStart = 'start';
const reminderActionNotNow = 'not_now';

/// "Not now" tapped while the app is closed: written here, read by the app
/// at its next start (ReminderController drains it).
const reminderInboxKey = 'reminder_inbox_v1';

/// Notification ids reserved for study reminders.
const reminderFirstId = 7100;
const reminderMaxSlots = 12;

/// Our record of the study reminders on the phone (ANR fix, see
/// notification_ledger.dart).
const reminderLedgerKey = 'reminder_ledger_v1';

/// A study slot id (7100..7111); other ids (the test reminder) are never
/// part of the plan.
bool isStudySlotId(int id) =>
    id >= reminderFirstId && id < reminderFirstId + reminderMaxSlots;

/// Runs in a background isolate when "Not now" is tapped.
@pragma('vm:entry-point')
Future<void> reminderBackgroundTap(NotificationResponse response) async {
  if (response.actionId != reminderActionNotNow) {
    return;
  }
  DartPluginRegistrant.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final inbox = prefs.getStringList(reminderInboxKey) ?? <String>[];
  inbox.add('${response.payload ?? ''}|$reminderActionNotNow');
  await prefs.setStringList(reminderInboxKey, inbox);
}

class ReminderSlot {
  const ReminderSlot({
    required this.id,
    required this.at,
    required this.body,
    required this.payload,
    this.title = reminderTitle,
  });

  final int id;
  final DateTime at;
  final String title;
  final String body;
  final String payload;
}

/// White one-colour silhouette of the logo (never the colour launcher
/// icon, which Android shows as a grey square) + the colour logo.
const reminderSmallIcon = 'ic_stat_kampuslink';
const reminderLargeIcon = 'ic_large_kampuslink';

/// The phone side of reminders (a fake in tests).
abstract interface class ReminderNotifier {
  /// [onTap] gets the payload and the action id (null = the notification).
  Future<void> init(void Function(String? payload, String? action) onTap);
  Future<bool> enabled();
  Future<bool> requestPermission();

  /// No study reminder left on the phone.
  Future<void> cancelAll();

  /// The study reminders on the phone become exactly [slots] (ids 7100..
  /// 7111); only what changed is touched. Slots with other ids (the test
  /// reminder) are scheduled on their own and never change the plan.
  Future<void> schedule(List<ReminderSlot> slots, ReminderTexts texts);

  /// The payload when the app was opened by tapping a reminder.
  Future<String?> launchPayload();
}

/// flutter_local_notifications, inexact (a few minutes late is fine), no
/// full-screen intent, normal notification sound. [exact] (switch
/// p2_exact_reminders): exact time when the phone allows it, else inexact.
class LocalReminderNotifier implements ReminderNotifier {
  LocalReminderNotifier({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final _plugin = FlutterLocalNotificationsPlugin();
  final DateTime Function() _clock;

  Future<NotificationLedger> _ledger() async =>
      NotificationLedger(await SharedPreferences.getInstance(), reminderLedgerKey);

  /// Set by ReminderController before each plan.
  bool exact = false;
  tz.Location? _algiers;
  bool _ready = false;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> init(
    void Function(String? payload, String? action) onTap,
  ) async {
    if (_ready || kIsWeb) {
      return;
    }
    tzdata.initializeTimeZones();
    _algiers = tz.getLocation('Africa/Algiers');
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/$reminderSmallIcon'),
      ),
      onDidReceiveNotificationResponse: (r) => onTap(r.payload, r.actionId),
      onDidReceiveBackgroundNotificationResponse: reminderBackgroundTap,
    );
    _ready = true;
  }

  @override
  Future<bool> enabled() async {
    if (!_ready) {
      return false;
    }
    return await _android?.areNotificationsEnabled() ?? false;
  }

  @override
  Future<bool> requestPermission() async {
    if (!_ready) {
      return false;
    }
    return await _android?.requestNotificationsPermission() ?? false;
  }

  /// ANR fix: only the reminders we scheduled and that did not ring yet
  /// (usually none: 0 plugin calls). The first time after the update (no
  /// record yet) the 12 old slot ids are cancelled once.
  @override
  Future<void> cancelAll() async {
    if (!_ready) {
      return;
    }
    await (await _ledger()).sync(
      want: const [],
      now: _clock(),
      cancel: _plugin.cancel,
      schedule: (_) async {},
      legacyIds: [
        for (var i = 0; i < reminderMaxSlots; i++) reminderFirstId + i,
      ],
    );
  }

  @override
  Future<void> schedule(List<ReminderSlot> slots, ReminderTexts texts) async {
    if (kNotifV2) return; // Notifications V2: the server sends, the phone plans nothing
    final algiers = _algiers;
    if (!_ready || algiers == null) {
      return;
    }
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'study_reminders',
        texts.channelName,
        channelDescription: texts.channelDescription,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        icon: reminderSmallIcon,
        largeIcon: const DrawableResourceAndroidBitmap(reminderLargeIcon),
        color: FPalette.legacyBlue,
        actions: [
          AndroidNotificationAction(
            reminderActionStart,
            texts.start,
            showsUserInterface: true,
          ),
          AndroidNotificationAction(
            reminderActionNotNow,
            texts.notNow,
            cancelNotification: true,
          ),
        ],
      ),
    );
    Future<void> one(ReminderSlot s) async {
      if (exact) {
        await zonedScheduleSafe(
          _plugin,
          id: s.id,
          title: s.title,
          body: s.body,
          at: tz.TZDateTime.from(s.at, algiers),
          details: details,
          payload: s.payload,
          wantExact: true,
        );
        return;
      }
      await _plugin.zonedSchedule(
        s.id,
        s.title,
        s.body,
        tz.TZDateTime.from(s.at, algiers),
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: s.payload,
      );
    }

    // exact or inexact follows the permission when scheduled: a change of
    // it schedules the slots again (part of the signature)
    final exactAllowed = exact ? await canScheduleExact(_plugin) : null;
    // the test reminder (another id): on its own, the plan is not touched
    for (final s in slots) {
      if (!isStudySlotId(s.id)) await one(s);
    }
    final byId = {
      for (final s in slots)
        if (isStudySlotId(s.id)) s.id: s,
    };
    // ANR fix: only new / changed slots are scheduled, only dropped ones
    // cancelled (see notification_ledger.dart)
    await (await _ledger()).sync(
      want: [
        for (final s in byId.values)
          PlannedNotification(
            id: s.id,
            at: s.at,
            sig: reminderSlotSig(
              s,
              texts,
              exact: exact,
              exactAllowed: exactAllowed,
            ),
          ),
      ],
      now: _clock(),
      cancel: _plugin.cancel,
      schedule: (p) => one(byId[p.id]!),
      legacyIds: [
        for (var i = 0; i < reminderMaxSlots; i++) reminderFirstId + i,
      ],
    );
  }

  @override
  Future<String?> launchPayload() async {
    if (!_ready) {
      return null;
    }
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) {
      return null;
    }
    return details.notificationResponse?.payload;
  }
}

/// Everything of a study slot that is shown besides its id and time: a
/// change means the slot is scheduled again (texts, language, exact mode).
String reminderSlotSig(
  ReminderSlot s,
  ReminderTexts texts, {
  required bool exact,
  bool? exactAllowed,
}) => shortHash(
  [
    s.title,
    s.body,
    s.payload,
    texts.channelName,
    texts.channelDescription,
    texts.start,
    texts.notNow,
    if (exact) 'exact=$exactAllowed',
  ].join('\u0001'),
);
