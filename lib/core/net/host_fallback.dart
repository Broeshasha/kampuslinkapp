/// Our servers on our own domain first, the old workers.dev address second
/// (founder 5 Dec: *.workers.dev is often unreachable from Algerian
/// networks; kampus-link.com is not). Both addresses reach the same Worker.
///
/// The first address that fails with no answer at all (network error,
/// timeout) is swapped for the other one, once; the one that answered is
/// kept for the rest of the app run. An HTTP answer (even 4xx / 5xx) is an
/// answer: no retry. Every server action is safe to receive twice (channel
/// taps are "set" / "once", a second challenge score is ignored).
library;

/// Custom domain -> the same Worker's workers.dev address. Home is not here
/// (6 Dec: own domain only, see home_repository.dart).
const hostFallbacks = {
  'live.kampus-link.com': 'kl-live.chidafarai06.workers.dev',
  'channels.kampus-link.com': 'kl-channels.chidafarai06.workers.dev',
  'challenge.kampus-link.com': 'kl-challenge.chidafarai06.workers.dev',
  'push.kampus-link.com': 'kl-push.chidafarai06.workers.dev',
  'photos.kampus-link.com': 'kl-media.chidafarai06.workers.dev',
};

class HostFallback {
  HostFallback._();

  /// Custom hosts that did not answer in this app run (use the fallback).
  static final Set<String> _down = {};

  /// Tests only.
  static void reset() => _down.clear();

  /// [url] with the host that should be tried first right now.
  static Uri current(Uri url) {
    final alt = hostFallbacks[url.host];
    return alt != null && _down.contains(url.host) ? url.replace(host: alt) : url;
  }

  /// [url] (a custom-domain address) failed / answered: remember it.
  static void failed(Uri url) {
    if (hostFallbacks.containsKey(url.host)) {
      _down.add(url.host);
    } else {
      // a workers.dev address failed: go back to the custom domain
      for (final e in hostFallbacks.entries) {
        if (e.value == url.host) _down.remove(e.key);
      }
    }
  }

  /// Sends to the current address; on no answer, once to the other one.
  static Future<T> send<T>(Uri url, Future<T> Function(Uri url) call) async {
    if (!hostFallbacks.containsKey(url.host)) return call(url);
    final first = current(url);
    try {
      return await call(first);
    } catch (_) {
      failed(first); // current() now gives the other address
      final second = current(url);
      try {
        return await call(second);
      } catch (_) {
        // both silent (phone offline / slow start): next time our own
        // domain first again, never stuck on workers.dev
        if (second.host != url.host) failed(second);
        rethrow;
      }
    }
  }
}
