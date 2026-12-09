import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/push/channel_push_test.dart';

void main() {
  const check = {
    'switch_on': true,
    'quiet': 'maghrib',
    'window_open': true,
    'bell_channels': 3,
    'sent_today': 0,
    'max_day': 3,
    'phones': 1,
    'ramadan': false,
    'time': '17:50',
    'would_send_now': false,
  };

  test('queued: this phone, the server check and why a real push waits', () {
    final lines = channelTestLines({
      'ok': true,
      'queued': true,
      'channel': 'se-maths',
      'this_phone': true,
      'check': check,
      'last': {'asked': '17:50', 'sent': null, 'channel': 'se-maths'},
    });
    expect(lines[0], contains('this phone'));
    expect(lines[0], contains('se-maths'));
    expect(lines[1], contains('quiet: maghrib'));
    expect(
      lines[2],
      'A real channel push would NOT go out now: quiet time (maghrib).',
    );
    expect(lines[3], 'Last test: asked 17:50, not sent yet (se-maths).');
  });

  test('would send now', () {
    final lines = channelTestLines({
      'ok': true,
      'queued': false,
      'check': {...check, 'quiet': null, 'would_send_now': true},
    });
    expect(lines.last, 'A real channel push WOULD go out now.');
  });

  test('SQL 125: less than 60 min after the last channel push', () {
    final lines = channelTestLines({
      'ok': true,
      'queued': false,
      'check': {...check, 'quiet': null, 'spaced': false, 'would_send_now': false},
    });
    expect(
      lines.last,
      'A real channel push would NOT go out now: '
      'last channel push less than 60 min ago.',
    );
  });

  test('errors in plain words, never a token', () {
    expect(
      channelTestLines({'ok': false, 'error': 'not_allowed'}).single,
      startsWith('Not allowed'),
    );
    expect(
      channelTestLines({'ok': false, 'error': 'too_soon', 'check': check})
          .first,
      startsWith('Wait one minute'),
    );
    expect(channelTestLines(null).single, 'No answer from the server');
  });
}
