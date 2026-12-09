import 'package:kampuslink/core/theme/palette.dart';
import 'package:flutter/material.dart';

import 'ui/fhemt/gallery/design_gallery_page.dart';

/// Standalone design gallery: MOCK DATA ONLY (no Supabase, no Firebase,
/// no login), for the founder's browser preview.
///   flutter build web -t lib/design_gallery_main.dart
///   tools/design/open_gallery.ps1
/// URL options: ?section=home&lang=ar&theme=light&lite=1&rm=1&scale=1.3
/// &load=offline&chrome=0&extra=...
void main() {
  runApp(
    _PhoneFrame(
      child: DesignGalleryPage(
        initial: GalleryOptions.fromQuery(Uri.base.queryParameters),
      ),
    ),
  );
}

/// On a computer screen, show the app at phone size (412 wide) in the
/// middle; on a phone, full screen.
class _PhoneFrame extends StatelessWidget {
  const _PhoneFrame({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq =
        MediaQuery.maybeOf(context) ??
        MediaQueryData.fromView(View.of(context));
    if (mq.size.width < 600) return child;
    final h = mq.size.height.clamp(600.0, 915.0) - 24;
    return ColoredBox(
      color: FPalette.galleryBg,
      child: Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: SizedBox(
            width: 412,
            height: h,
            child: MediaQuery(
              data: mq.copyWith(
                size: Size(412, h),
                padding: EdgeInsets.zero,
                viewPadding: EdgeInsets.zero,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
