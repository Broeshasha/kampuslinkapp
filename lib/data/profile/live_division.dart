import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart'
    show authControllerProvider, isSignedInProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/supabase/supabase_bootstrap.dart'
    show supabaseClientProvider;

/// The 5 divisions (kl-live league.js, founder 5 Dec). Names in the UI:
/// Bronze, Silver, Gold, Diamond, Bac Legend.
enum Division { bronze, silver, gold, diamond, legend }

/// A stored division name -> [Division]. 'platinum' (removed 5 Dec) counts
/// as gold, like the Worker. Anything else / nothing = null: we never draw
/// a division the server did not give.
Division? divisionFrom(Object? v) => switch ('${v ?? ''}'.toLowerCase()) {
  'bronze' => Division.bronze,
  'silver' => Division.silver,
  'gold' || 'platinum' => Division.gold,
  'diamond' => Division.diamond,
  'legend' => Division.legend,
  _ => null,
};

/// The student's REAL division: the row the weekly league rollover wrote
/// (get_live_profile, SQL 68; own row only). No row yet = null (the Me
/// screen then invites to a Night Battle; never a default «Bronze»).
/// The last answer is kept per user for offline.
final liveDivisionProvider = FutureProvider<Division?>((ref) async {
  if (!ref.watch(isSignedInProvider)) return null;
  final uid = ref.watch(authControllerProvider.select((a) => a.userId));
  if (uid == null) return null;
  final prefs = ref.watch(sharedPrefsProvider);
  final key = 'live_division:$uid';
  final cached = divisionFrom(prefs.getString(key));
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return cached;
  try {
    final r = await client
        .rpc('get_live_profile')
        .timeout(const Duration(seconds: 10));
    final profile = r is Map ? r['profile'] : null;
    final d = divisionFrom(profile is Map ? profile['division'] : null);
    if (d == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, d.name);
    }
    return d;
  } catch (_) {
    return cached; // offline / server busy
  }
});
