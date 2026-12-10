import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/auth/auth_repository.dart';
import '../../core/config/phase2_flags.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/fhemt/fhemt_logo.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/legal_links.dart';
import '../../ui/responsive.dart';
import '../auth/google_sign_in_button.dart';
import '../auth/guest_start_button.dart';
import '../profile/language_picker.dart';
import '../reminders/reminder_step.dart';
import '../motivation/motivation_step.dart';
import 'download_step.dart';
import 'fhemt_onboarding.dart';
import 'onboarding_status.dart';
import 'step_layout.dart';
import 'studies_step.dart';

/// First screen: welcome (+ language) with «ابدأ» Start (= guest, no Google)
/// and one small link "Already have an account? Sign in" -> step 1 (Google,
/// for 1.4.0 students). Then studies (or the 1.5.0 flow when p2_onboarding).
/// Already signed in (old accounts) -> starts at studies. Back always works.
/// An existing account signed in from step 1 whose profile is complete goes
/// straight to Home with its progress (no onboarding again).
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  late int _step;

  /// Signed in from the "Already have an account?" screen: wait for the
  /// profile, then Home (complete) or the onboarding (new / unfinished).
  bool _returning = false;

  @override
  void initState() {
    super.initState();
    _step = ref.read(isSignedInProvider) ? 2 : 0;
    Analytics.log('onboarding_start');
  }

  static const _stepNames = [
    'welcome',
    'sign_in',
    'studies',
    'reminders',
    'motivation',
    'download',
  ];

  void _go(int step) {
    setState(() => _step = step);
    Analytics.log('onboarding_step', {
      'step': step,
      'name': step < _stepNames.length ? _stepNames[step] : 'step_$step',
    });
  }

  void _back() => _go(_step == 2 ? 0 : _step - 1);

  Future<void> _finish() async {
    final uid = ref.read(authControllerProvider).userId;
    await markOnboardingDone(ref, uid);
    Analytics.log('onboarding_complete');
    if (mounted) context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(isSignedInProvider, (previous, next) {
      if (next && _step < 2) {
        _returning = _step == 1;
        _go(2);
      }
    });
    if (_returning) {
      final status = ref.watch(onboardingStatusProvider);
      if (status == OnboardingStatus.done) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) context.go('/home');
        });
      } else if (status == OnboardingStatus.needed) {
        _returning = false; // new or unfinished account: the onboarding
      }
      if (_returning) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
    }
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // 1.5.0 (app_config p2_onboarding): stream -> username -> first match.
    // University = FROZEN (founder, Dec 2026): both flows are bac only.
    if (_step >= 2 && ref.watch(phase2FlagsProvider).onboarding) {
      return FhemtOnboardingFlow(onFinish: _finish);
    }
    final Widget body = switch (_step) {
      0 => _WelcomeStep(
        onSignIn: () => _go(1),
        // back from studies while signed in: never a second (guest) account
        onContinue: ref.read(isSignedInProvider) ? () => _go(2) : null,
      ),
      1 => const _SignInStep(),
      2 => StudiesStep(onDone: () => _go(3)),
      3 => ReminderStep(onDone: () => _go(4)),
      4 => MotivationStep(onDone: () => _go(5)),
      _ => DownloadStep(onFinish: _finish),
    };
    final canGoBack = _step >= 1 && _step <= 4;
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && canGoBack) _back();
      },
      // tablets / laptops (the website): a centred column, never stretched
      child: PhoneFrame(
        width: KResponsive.form,
        child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  KSpace.sm,
                  KSpace.sm,
                  KSpace.sm,
                  0,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: canGoBack
                          ? IconButton(
                              onPressed: _back,
                              tooltip: MaterialLocalizations.of(context)
                                  .backButtonTooltip,
                              icon: const BackButtonIcon(),
                            )
                          : null,
                    ),
                    Expanded(
                      child: Center(child: _StepDots(current: _step)),
                    ),
                    const SizedBox(width: 48, height: 48),
                  ],
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: reduceMotion ? Duration.zero : KMotion.normal,
                  child: KeyedSubtree(key: ValueKey(_step), child: body),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _StepDots extends StatelessWidget {
  const _StepDots({required this.current});

  final int current;

  @override
  Widget build(BuildContext context) {
    final kc = context.kc;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 6; i++)
          AnimatedContainer(
            duration: KMotion.normal,
            curve: KMotion.curve,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == current ? 22 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: i <= current ? kc.accent : kc.border,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    );
  }
}

class _WelcomeStep extends StatelessWidget {
  const _WelcomeStep({required this.onSignIn, this.onContinue});

  final VoidCallback onSignIn;

  /// Already signed in: «ابدأ» just continues (no guest, no link).
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final s = FhemtStrings.of(context);
    final kc = context.kc;
    final theme = Theme.of(context).textTheme;
    return OnboardingStepLayout(
      items: [
        const SizedBox(height: KSpace.xl),
        // Fhemt brand (founder): the app icon + the wordmark
        const Center(child: FhemtLogo(size: 88, animate: true)),
        const SizedBox(height: KSpace.md),
        Text(
          'فهمت',
          textAlign: TextAlign.center,
          textDirection: TextDirection.rtl,
          style: theme.displaySmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        Text(
          'Fhemt',
          style: theme.titleMedium?.copyWith(color: kc.textSecondary),
        ),
        const SizedBox(height: KSpace.sm),
        Text(
          l10n.splashTagline,
          textAlign: TextAlign.center,
          style: theme.titleMedium?.copyWith(color: kc.textSecondary),
        ),
        const SizedBox(height: KSpace.xxl),
        Text(l10n.languageLabel, style: TextStyle(color: kc.textSecondary)),
        const SizedBox(height: KSpace.sm),
        const LanguagePicker(),
      ],
      // «ابدأ» = a guest account; the only other way in is the small link.
      // The legal line sits in small type under the button (6 Dec).
      action: onContinue != null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(onPressed: onContinue, child: Text(s.startNow)),
                const SizedBox(height: KSpace.sm),
                const LegalLinksLine(),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const GuestStartButton(),
                TextButton(
                  onPressed: onSignIn,
                  style: TextButton.styleFrom(
                    textStyle: theme.bodySmall,
                    foregroundColor: kc.textSecondary,
                  ),
                  child: Text(s.haveAccountSignIn, textAlign: TextAlign.center),
                ),
                const LegalLinksLine(),
              ],
            ),
    );
  }
}

/// "Already have an account? Sign in": for students of 1.4.0 and earlier
/// (Google is the only sign-in the app has; no e-mail sign-in exists).
class _SignInStep extends StatelessWidget {
  const _SignInStep();

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final kc = context.kc;
    return OnboardingStepLayout(
      items: [
        const SizedBox(height: KSpace.xxl),
        Icon(Icons.cloud_sync_rounded, size: 72, color: kc.accentText),
        const SizedBox(height: KSpace.xl),
        Text(
          s.welcomeBack,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: KSpace.md),
        Text(
          s.signInBackBody,
          textAlign: TextAlign.center,
          style: TextStyle(color: kc.textSecondary),
        ),
        const SizedBox(height: KSpace.xl),
        const LegalLinksLine(),
      ],
      action: const GoogleSignInButton(),
    );
  }
}
