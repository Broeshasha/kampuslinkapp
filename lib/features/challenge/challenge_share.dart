import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the phone's share sheet (Telegram, WhatsApp, Messenger, Instagram...)
/// with the text + link and, when it could be drawn, the card picture.
typedef ChallengeShare = Future<void> Function(String text, List<int>? png);

Future<void> _share(String text, List<int>? png) async {
  await SharePlus.instance.share(
    ShareParams(
      text: text,
      files: png == null
          ? null
          : [
              XFile.fromData(
                Uint8List.fromList(png),
                mimeType: 'image/png',
                name: 'fhemt_challenge.png',
              ),
            ],
    ),
  );
}

final challengeShareProvider = Provider<ChallengeShare>((ref) => _share);
