import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/tokens.dart';
import '../l10n/app_localizations.dart';

const privacyUrl = 'https://site.kampus-link.com/privacy';
const termsUrl = 'https://site.kampus-link.com/terms';

Future<void> openLegalPage(String url) =>
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// "By continuing, you accept..." + Terms / Privacy buttons (sign-in step).
class LegalLinksLine extends StatelessWidget {
  const LegalLinksLine({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kc = context.kc;
    final small = Theme.of(context).textTheme.bodySmall;
    // Small type, the two links side by side with a dot (6 Dec: no big gap
    // between stacked links). Tap targets stay >= 48 dp (padded).
    final link = TextButton.styleFrom(
      minimumSize: const Size(48, 36),
      padding: const EdgeInsets.symmetric(horizontal: KSpace.xs),
      textStyle: small?.copyWith(fontWeight: FontWeight.w600),
      foregroundColor: kc.accentText,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          l10n.legalAgree,
          textAlign: TextAlign.center,
          style: small?.copyWith(color: kc.textSecondary),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(
              style: link,
              onPressed: () => openLegalPage(termsUrl),
              child: Text(l10n.legalTerms),
            ),
            Text('·', style: small?.copyWith(color: kc.textSecondary)),
            TextButton(
              style: link,
              onPressed: () => openLegalPage(privacyUrl),
              child: Text(l10n.legalPrivacy),
            ),
          ],
        ),
      ],
    );
  }
}
