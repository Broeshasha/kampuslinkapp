/// What a crash report says about WHERE it happened: the screen code and
/// the Supabase user id (a random uuid; never a name, email or school).
/// Known before Crashlytics starts (it starts after the first frame), so
/// the values are kept here and given to it when it is ready.
abstract interface class CrashKeys {
  void setKey(String key, String value);
  void setUserId(String id);
}

class CrashContext {
  CrashContext._();

  static CrashKeys? _target;
  static String _screen = 'start';
  static String? _userId;

  static String get screen => _screen;
  static String? get userId => _userId;

  /// Crashlytics is ready: give it what we know so far.
  static void attach(CrashKeys target) {
    _target = target;
    _safe(() => target.setKey('screen', _screen));
    final id = _userId;
    if (id != null) _safe(() => target.setUserId(id));
  }

  static void setScreen(String name) {
    if (name == _screen) return;
    _screen = name;
    final t = _target;
    if (t != null) _safe(() => t.setKey('screen', name));
  }

  /// [id] = Supabase auth uid only. Signed out -> empty id.
  static void setUser(String? id) {
    if (id == _userId) return;
    _userId = id;
    final t = _target;
    if (t != null) _safe(() => t.setUserId(id ?? ''));
  }

  /// Tests only.
  static void reset() {
    _target = null;
    _screen = 'start';
    _userId = null;
  }

  static void _safe(void Function() f) {
    try {
      f();
    } catch (_) {
      // Crash reporting must never crash the app.
    }
  }
}
