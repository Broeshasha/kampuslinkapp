import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';
import 'app_localizations_fr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
    Locale('fr'),
  ];

  /// App name, never translated
  ///
  /// In en, this message translates to:
  /// **'Fhemt'**
  String get appTitle;

  /// No description provided for @practiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Practice'**
  String get practiceTitle;

  /// No description provided for @examsTitle.
  ///
  /// In en, this message translates to:
  /// **'Mock exams'**
  String get examsTitle;

  /// No description provided for @practiceCount.
  ///
  /// In en, this message translates to:
  /// **'{count} exercises'**
  String practiceCount(int count);

  /// No description provided for @examCount.
  ///
  /// In en, this message translates to:
  /// **'{count} papers'**
  String examCount(int count);

  /// No description provided for @assessNotDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Not downloaded yet. Connect to the internet and pull down to refresh.'**
  String get assessNotDownloaded;

  /// No description provided for @exerciseNumber.
  ///
  /// In en, this message translates to:
  /// **'Exercise {n}'**
  String exerciseNumber(int n);

  /// No description provided for @practiceNextPart.
  ///
  /// In en, this message translates to:
  /// **'Next question'**
  String get practiceNextPart;

  /// No description provided for @practiceRate.
  ///
  /// In en, this message translates to:
  /// **'How did it go?'**
  String get practiceRate;

  /// No description provided for @rateGotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get rateGotIt;

  /// No description provided for @ratePartly.
  ///
  /// In en, this message translates to:
  /// **'Partly'**
  String get ratePartly;

  /// No description provided for @rateMissed.
  ///
  /// In en, this message translates to:
  /// **'Missed'**
  String get rateMissed;

  /// No description provided for @practiceHint.
  ///
  /// In en, this message translates to:
  /// **'Hint'**
  String get practiceHint;

  /// No description provided for @practiceHintCount.
  ///
  /// In en, this message translates to:
  /// **'Hint {n}/{total}'**
  String practiceHintCount(int n, int total);

  /// No description provided for @practiceShowSolution.
  ///
  /// In en, this message translates to:
  /// **'Show solution'**
  String get practiceShowSolution;

  /// No description provided for @practiceSolution.
  ///
  /// In en, this message translates to:
  /// **'Solution'**
  String get practiceSolution;

  /// No description provided for @practiceAnswer.
  ///
  /// In en, this message translates to:
  /// **'Answer'**
  String get practiceAnswer;

  /// No description provided for @examMeta.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min · {points} pts'**
  String examMeta(int minutes, String points);

  /// No description provided for @examOnPaper.
  ///
  /// In en, this message translates to:
  /// **'Write your answers on paper. The app shows only the statements; the correction opens when you finish.'**
  String get examOnPaper;

  /// No description provided for @examStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get examStart;

  /// No description provided for @examBest.
  ///
  /// In en, this message translates to:
  /// **'Best {score}/20'**
  String examBest(String score);

  /// No description provided for @examResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get examResume;

  /// No description provided for @examCorrection.
  ///
  /// In en, this message translates to:
  /// **'Correction'**
  String get examCorrection;

  /// No description provided for @examTenMinutes.
  ///
  /// In en, this message translates to:
  /// **'10 minutes left'**
  String get examTenMinutes;

  /// No description provided for @examTimeUp.
  ///
  /// In en, this message translates to:
  /// **'Time is up. Here is the correction.'**
  String get examTimeUp;

  /// No description provided for @examKeepGoing.
  ///
  /// In en, this message translates to:
  /// **'Keep going'**
  String get examKeepGoing;

  /// No description provided for @examFinish.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get examFinish;

  /// No description provided for @examFinishConfirm.
  ///
  /// In en, this message translates to:
  /// **'Finish the exam now? The correction will open.'**
  String get examFinishConfirm;

  /// No description provided for @examQuitTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave the exam?'**
  String get examQuitTitle;

  /// No description provided for @examQuitBody.
  ///
  /// In en, this message translates to:
  /// **'If you leave now, this attempt is marked as abandoned.'**
  String get examQuitBody;

  /// No description provided for @examQuit.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get examQuit;

  /// No description provided for @examTotal.
  ///
  /// In en, this message translates to:
  /// **'Total: {total} / {max}'**
  String examTotal(String total, String max);

  /// No description provided for @examOn20.
  ///
  /// In en, this message translates to:
  /// **'{score} / 20'**
  String examOn20(String score);

  /// No description provided for @examPoints.
  ///
  /// In en, this message translates to:
  /// **'{points} pts'**
  String examPoints(String points);

  /// No description provided for @examMarking.
  ///
  /// In en, this message translates to:
  /// **'Marking scheme'**
  String get examMarking;

  /// No description provided for @examYourPoints.
  ///
  /// In en, this message translates to:
  /// **'Your points'**
  String get examYourPoints;

  /// No description provided for @contentNotSupported.
  ///
  /// In en, this message translates to:
  /// **'This part needs a newer version of the app.'**
  String get contentNotSupported;

  /// No description provided for @updateAvailable.
  ///
  /// In en, this message translates to:
  /// **'A new version of Fhemt is ready.'**
  String get updateAvailable;

  /// No description provided for @webStorageWarning.
  ///
  /// In en, this message translates to:
  /// **'Downloads may be lost when you close the browser. Use the phone app.'**
  String get webStorageWarning;

  /// No description provided for @studyLevelTitle.
  ///
  /// In en, this message translates to:
  /// **'My year & semester'**
  String get studyLevelTitle;

  /// No description provided for @studyLevelValue.
  ///
  /// In en, this message translates to:
  /// **'{year} · Semester {number}'**
  String studyLevelValue(String year, int number);

  /// No description provided for @studyLevelChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get studyLevelChange;

  /// No description provided for @studyLevelYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get studyLevelYear;

  /// No description provided for @studyLevelSemester.
  ///
  /// In en, this message translates to:
  /// **'Semester'**
  String get studyLevelSemester;

  /// No description provided for @studyLevelSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved. Your modules are being updated.'**
  String get studyLevelSaved;

  /// No description provided for @studyLevelPending.
  ///
  /// In en, this message translates to:
  /// **'Saved on this phone, sent when you are online.'**
  String get studyLevelPending;

  /// No description provided for @semesterBannerText.
  ///
  /// In en, this message translates to:
  /// **'Finished your semester? Change it here'**
  String get semesterBannerText;

  /// No description provided for @codeCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get codeCopy;

  /// No description provided for @codeCopied.
  ///
  /// In en, this message translates to:
  /// **'Code copied'**
  String get codeCopied;

  /// No description provided for @codeResult.
  ///
  /// In en, this message translates to:
  /// **'Result'**
  String get codeResult;

  /// No description provided for @diagramUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Diagram unavailable'**
  String get diagramUnavailable;

  /// No description provided for @zoomFigure.
  ///
  /// In en, this message translates to:
  /// **'Enlarge'**
  String get zoomFigure;

  /// No description provided for @resumeTitle.
  ///
  /// In en, this message translates to:
  /// **'Pick up where you left off'**
  String get resumeTitle;

  /// No description provided for @reasonWrongAnswer.
  ///
  /// In en, this message translates to:
  /// **'Wrong answer'**
  String get reasonWrongAnswer;

  /// No description provided for @reasonTypo.
  ///
  /// In en, this message translates to:
  /// **'Typo'**
  String get reasonTypo;

  /// No description provided for @reasonUnclear.
  ///
  /// In en, this message translates to:
  /// **'Unclear'**
  String get reasonUnclear;

  /// No description provided for @reasonTranslation.
  ///
  /// In en, this message translates to:
  /// **'Translation problem'**
  String get reasonTranslation;

  /// No description provided for @semesterPick.
  ///
  /// In en, this message translates to:
  /// **'Which semester are you in?'**
  String get semesterPick;

  /// No description provided for @semesterPinnedHelp.
  ///
  /// In en, this message translates to:
  /// **'Semesters you still follow (debts, retakes):'**
  String get semesterPinnedHelp;

  /// No description provided for @semesterNone.
  ///
  /// In en, this message translates to:
  /// **'Choose your current semester'**
  String get semesterNone;

  /// No description provided for @semesterCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current semester: S{number}'**
  String semesterCurrent(int number);

  /// No description provided for @semesterPinned.
  ///
  /// In en, this message translates to:
  /// **'Also following: {list}'**
  String semesterPinned(String list);

  /// No description provided for @semesterNewHint.
  ///
  /// In en, this message translates to:
  /// **'New semester? Check that yours is right.'**
  String get semesterNewHint;

  /// No description provided for @semesterUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get semesterUpdate;

  /// No description provided for @semesterThis.
  ///
  /// In en, this message translates to:
  /// **'This semester · S{number}'**
  String semesterThis(int number);

  /// No description provided for @semesterStillFollowing.
  ///
  /// In en, this message translates to:
  /// **'S{number} · still following'**
  String semesterStillFollowing(int number);

  /// No description provided for @semesterPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous semesters'**
  String get semesterPrevious;

  /// No description provided for @yearQuestionTitle.
  ///
  /// In en, this message translates to:
  /// **'Did you pass your year ({year})?'**
  String yearQuestionTitle(String year);

  /// No description provided for @yearPassed.
  ///
  /// In en, this message translates to:
  /// **'I passed'**
  String get yearPassed;

  /// No description provided for @yearPassedDebts.
  ///
  /// In en, this message translates to:
  /// **'Passed with debts'**
  String get yearPassedDebts;

  /// No description provided for @yearRepeat.
  ///
  /// In en, this message translates to:
  /// **'I repeat the year'**
  String get yearRepeat;

  /// No description provided for @yearThanks.
  ///
  /// In en, this message translates to:
  /// **'Saved. Your modules are being updated.'**
  String get yearThanks;

  /// No description provided for @previewTitle.
  ///
  /// In en, this message translates to:
  /// **'Draft preview'**
  String get previewTitle;

  /// No description provided for @previewDrafts.
  ///
  /// In en, this message translates to:
  /// **'Preview drafts'**
  String get previewDrafts;

  /// No description provided for @previewDraftsHelp.
  ///
  /// In en, this message translates to:
  /// **'Admins only: see draft lessons and sets before they are published.'**
  String get previewDraftsHelp;

  /// No description provided for @draftBadge.
  ///
  /// In en, this message translates to:
  /// **'DRAFT'**
  String get draftBadge;

  /// No description provided for @kindMystery.
  ///
  /// In en, this message translates to:
  /// **'Mystery'**
  String get kindMystery;

  /// No description provided for @kindExplainer.
  ///
  /// In en, this message translates to:
  /// **'Explainer'**
  String get kindExplainer;

  /// No description provided for @kindQuizChain.
  ///
  /// In en, this message translates to:
  /// **'Quiz chain'**
  String get kindQuizChain;

  /// No description provided for @clueCount.
  ///
  /// In en, this message translates to:
  /// **'Clue {n}/{total}'**
  String clueCount(int n, int total);

  /// No description provided for @stepCount.
  ///
  /// In en, this message translates to:
  /// **'Step {n}/{total}'**
  String stepCount(int n, int total);

  /// No description provided for @whyExam.
  ///
  /// In en, this message translates to:
  /// **'Why it matters for the exam'**
  String get whyExam;

  /// No description provided for @nextCase.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get nextCase;

  /// No description provided for @reportMistake.
  ///
  /// In en, this message translates to:
  /// **'Report a mistake'**
  String get reportMistake;

  /// No description provided for @caseSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get caseSaved;

  /// No description provided for @shuffleFeed.
  ///
  /// In en, this message translates to:
  /// **'Shuffle the feed'**
  String get shuffleFeed;

  /// No description provided for @feedAllModules.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get feedAllModules;

  /// No description provided for @learnThis.
  ///
  /// In en, this message translates to:
  /// **'Learn this'**
  String get learnThis;

  /// No description provided for @downloadsTitle.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get downloadsTitle;

  /// No description provided for @downloadsOnPhone.
  ///
  /// In en, this message translates to:
  /// **'On this phone: {size}'**
  String downloadsOnPhone(String size);

  /// No description provided for @downloadsLastUpdate.
  ///
  /// In en, this message translates to:
  /// **'Last update: {date}'**
  String downloadsLastUpdate(String date);

  /// No description provided for @downloadsNever.
  ///
  /// In en, this message translates to:
  /// **'Not updated yet'**
  String get downloadsNever;

  /// No description provided for @downloadNow.
  ///
  /// In en, this message translates to:
  /// **'Download now'**
  String get downloadNow;

  /// No description provided for @downloadPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get downloadPause;

  /// No description provided for @downloadsPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused. Tap Download now to continue.'**
  String get downloadsPaused;

  /// No description provided for @downloadsMobileData.
  ///
  /// In en, this message translates to:
  /// **'Works on mobile data. Updates are checked once a day.'**
  String get downloadsMobileData;

  /// No description provided for @downloadFirstTitle.
  ///
  /// In en, this message translates to:
  /// **'Download your courses'**
  String get downloadFirstTitle;

  /// No description provided for @downloadFirstBody.
  ///
  /// In en, this message translates to:
  /// **'About {size} for all your modules, once. Then everything works without internet.'**
  String downloadFirstBody(String size);

  /// No description provided for @downloadContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get downloadContinue;

  /// No description provided for @downloadLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get downloadLater;

  /// No description provided for @swipeForMore.
  ///
  /// In en, this message translates to:
  /// **'Swipe to see more'**
  String get swipeForMore;

  /// No description provided for @quickRight.
  ///
  /// In en, this message translates to:
  /// **'Right!'**
  String get quickRight;

  /// No description provided for @quickWrong.
  ///
  /// In en, this message translates to:
  /// **'Not quite. The right answer is in green.'**
  String get quickWrong;

  /// No description provided for @dlRunCheck.
  ///
  /// In en, this message translates to:
  /// **'Download check'**
  String get dlRunCheck;

  /// No description provided for @dlOffline.
  ///
  /// In en, this message translates to:
  /// **'No internet. What already arrived stays on your phone; we continue when you are back online.'**
  String get dlOffline;

  /// No description provided for @dlTimeout.
  ///
  /// In en, this message translates to:
  /// **'The server took too long. Tap Retry: we continue from where it stopped.'**
  String get dlTimeout;

  /// No description provided for @dlServer.
  ///
  /// In en, this message translates to:
  /// **'The server had a problem sending this module. Tap Retry in a moment.'**
  String get dlServer;

  /// No description provided for @dlStorage.
  ///
  /// In en, this message translates to:
  /// **'Your phone or browser has no space left (or blocks storage). Free some space, then Retry.'**
  String get dlStorage;

  /// No description provided for @dlDatabase.
  ///
  /// In en, this message translates to:
  /// **'Saving on this device failed. Tap Retry; if it keeps failing, send us the details.'**
  String get dlDatabase;

  /// No description provided for @dlUnknown.
  ///
  /// In en, this message translates to:
  /// **'The download stopped. Tap Retry; if it keeps failing, send us the details.'**
  String get dlUnknown;

  /// No description provided for @dlDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get dlDetails;

  /// No description provided for @dlCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get dlCopy;

  /// No description provided for @dlCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get dlCopied;

  /// No description provided for @dlDownloadingLessons.
  ///
  /// In en, this message translates to:
  /// **'Downloading {done} / {total} lessons'**
  String dlDownloadingLessons(int done, int total);

  /// No description provided for @langDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading this language for the lesson…'**
  String get langDownloading;

  /// One-line promise under the logo
  ///
  /// In en, this message translates to:
  /// **'Study smarter. Even offline.'**
  String get splashTagline;

  /// Title above the language picker
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get languageLabel;

  /// Always written in Arabic
  ///
  /// In en, this message translates to:
  /// **'العربية'**
  String get languageNameAr;

  /// Always written in French
  ///
  /// In en, this message translates to:
  /// **'Français'**
  String get languageNameFr;

  /// Always written in English
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageNameEn;

  /// Bottom tab: flashcard feed
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get tabHome;

  /// Bottom tab: the student's modules (Arabic: maqayis)
  ///
  /// In en, this message translates to:
  /// **'Modules'**
  String get tabModules;

  /// Bottom tab: account and settings
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get tabProfile;

  /// Placeholder under a screen that is not built yet
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get comingSoon;

  /// Placeholder title on the Modules tab
  ///
  /// In en, this message translates to:
  /// **'Your modules, lessons, library and chat'**
  String get modulesPlaceholder;

  /// Placeholder title on the Profile tab
  ///
  /// In en, this message translates to:
  /// **'Your account, language and reminders'**
  String get profilePlaceholder;

  /// No description provided for @errorTitle.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get errorTitle;

  /// No description provided for @errorOffline.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Connect to the internet and try again.'**
  String get errorOffline;

  /// No description provided for @errorSession.
  ///
  /// In en, this message translates to:
  /// **'Your session ended. Please sign in again.'**
  String get errorSession;

  /// No description provided for @errorForbidden.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have access to this.'**
  String get errorForbidden;

  /// No description provided for @errorNotFound.
  ///
  /// In en, this message translates to:
  /// **'This is no longer available.'**
  String get errorNotFound;

  /// No description provided for @errorRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Slow down a little and try again in a minute.'**
  String get errorRateLimited;

  /// No description provided for @errorServer.
  ///
  /// In en, this message translates to:
  /// **'Our server had a problem. Try again in a moment.'**
  String get errorServer;

  /// No description provided for @errorServerBusyTitle.
  ///
  /// In en, this message translates to:
  /// **'Our server is busy'**
  String get errorServerBusyTitle;

  /// No description provided for @errorServerBusyBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing is wrong with your phone. We keep trying and continue by ourselves.'**
  String get errorServerBusyBody;

  /// No description provided for @errorUnknown.
  ///
  /// In en, this message translates to:
  /// **'Something unexpected happened. Try again.'**
  String get errorUnknown;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get retry;

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get loading;

  /// No description provided for @offlineBanner.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline · showing what\'s saved on your phone'**
  String get offlineBanner;

  /// No description provided for @semesterLabel.
  ///
  /// In en, this message translates to:
  /// **'Semester {number}'**
  String semesterLabel(int number);

  /// No description provided for @lessonsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No lessons yet} =1{1 lesson} other{{count} lessons}}'**
  String lessonsCount(int count);

  /// No description provided for @signInToSeeModules.
  ///
  /// In en, this message translates to:
  /// **'Sign in to download your modules'**
  String get signInToSeeModules;

  /// No description provided for @continueWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get continueWithGoogle;

  /// No description provided for @noModulesTitle.
  ///
  /// In en, this message translates to:
  /// **'No modules yet'**
  String get noModulesTitle;

  /// No description provided for @noModulesOffline.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet once to download your modules.'**
  String get noModulesOffline;

  /// No description provided for @noModulesOnline.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t find modules for your year yet.'**
  String get noModulesOnline;

  /// No description provided for @syncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get syncing;

  /// No description provided for @synced.
  ///
  /// In en, this message translates to:
  /// **'Synced'**
  String get synced;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @signedInAs.
  ///
  /// In en, this message translates to:
  /// **'Signed in as {email}'**
  String signedInAs(String email);

  /// No description provided for @onboardingNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get onboardingNext;

  /// No description provided for @onboardingSignInTitle.
  ///
  /// In en, this message translates to:
  /// **'Save your progress'**
  String get onboardingSignInTitle;

  /// No description provided for @onboardingSignInBody.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Google to keep your streak, cards and notes on every phone.'**
  String get onboardingSignInBody;

  /// No description provided for @onboardingStudiesTitle.
  ///
  /// In en, this message translates to:
  /// **'Your studies'**
  String get onboardingStudiesTitle;

  /// No description provided for @studiesPilot.
  ///
  /// In en, this message translates to:
  /// **'Mining Engineering · L2'**
  String get studiesPilot;

  /// No description provided for @studiesComingSoon.
  ///
  /// In en, this message translates to:
  /// **'More specialities coming soon'**
  String get studiesComingSoon;

  /// No description provided for @studiesNotifyMe.
  ///
  /// In en, this message translates to:
  /// **'Notify me'**
  String get studiesNotifyMe;

  /// No description provided for @universityLabel.
  ///
  /// In en, this message translates to:
  /// **'University'**
  String get universityLabel;

  /// No description provided for @chooseUniversity.
  ///
  /// In en, this message translates to:
  /// **'Choose your university'**
  String get chooseUniversity;

  /// No description provided for @usernameLabel.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get usernameLabel;

  /// No description provided for @usernameHelp.
  ///
  /// In en, this message translates to:
  /// **'3–20 characters: a–z, 0–9, _ or .'**
  String get usernameHelp;

  /// No description provided for @usernameTaken.
  ///
  /// In en, this message translates to:
  /// **'This username is taken'**
  String get usernameTaken;

  /// No description provided for @studyGoalLabel.
  ///
  /// In en, this message translates to:
  /// **'Daily study goal: {minutes} min'**
  String studyGoalLabel(int minutes);

  /// No description provided for @remindersLabel.
  ///
  /// In en, this message translates to:
  /// **'Remind me to study'**
  String get remindersLabel;

  /// No description provided for @reminderTime.
  ///
  /// In en, this message translates to:
  /// **'At {time}'**
  String reminderTime(String time);

  /// No description provided for @onboardingFinishStudies.
  ///
  /// In en, this message translates to:
  /// **'Download my modules'**
  String get onboardingFinishStudies;

  /// No description provided for @downloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Downloading your modules'**
  String get downloadTitle;

  /// No description provided for @downloadProgress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} ready'**
  String downloadProgress(int done, int total);

  /// No description provided for @downloadNoContent.
  ///
  /// In en, this message translates to:
  /// **'Lessons coming soon'**
  String get downloadNoContent;

  /// No description provided for @downloadReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get downloadReady;

  /// No description provided for @downloadSkip.
  ///
  /// In en, this message translates to:
  /// **'Continue in the background'**
  String get downloadSkip;

  /// No description provided for @startLearning.
  ///
  /// In en, this message translates to:
  /// **'Start learning'**
  String get startLearning;

  /// No description provided for @blockDefinition.
  ///
  /// In en, this message translates to:
  /// **'Definition'**
  String get blockDefinition;

  /// No description provided for @blockExample.
  ///
  /// In en, this message translates to:
  /// **'Example'**
  String get blockExample;

  /// No description provided for @blockNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get blockNote;

  /// No description provided for @blockApplication.
  ///
  /// In en, this message translates to:
  /// **'Application'**
  String get blockApplication;

  /// No description provided for @blockDiagram.
  ///
  /// In en, this message translates to:
  /// **'Diagram'**
  String get blockDiagram;

  /// No description provided for @blockDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get blockDescription;

  /// No description provided for @figureLabel.
  ///
  /// In en, this message translates to:
  /// **'Figure {number}'**
  String figureLabel(int number);

  /// No description provided for @readerTextSize.
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get readerTextSize;

  /// No description provided for @moduleLessons.
  ///
  /// In en, this message translates to:
  /// **'Lessons'**
  String get moduleLessons;

  /// No description provided for @moduleLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get moduleLibrary;

  /// No description provided for @chapterLabel.
  ///
  /// In en, this message translates to:
  /// **'Chapter {number}'**
  String chapterLabel(int number);

  /// No description provided for @minutesShort.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String minutesShort(int minutes);

  /// No description provided for @moduleNotDownloaded.
  ///
  /// In en, this message translates to:
  /// **'This module is not downloaded yet'**
  String get moduleNotDownloaded;

  /// No description provided for @downloadModule.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get downloadModule;

  /// No description provided for @moduleNoLessons.
  ///
  /// In en, this message translates to:
  /// **'No lessons yet for this module. They are coming soon.'**
  String get moduleNoLessons;

  /// No description provided for @moduleUpdateAvailable.
  ///
  /// In en, this message translates to:
  /// **'New content available'**
  String get moduleUpdateAvailable;

  /// No description provided for @updateAction.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get updateAction;

  /// No description provided for @needInternetToDownload.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to download it.'**
  String get needInternetToDownload;

  /// No description provided for @libraryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No files yet'**
  String get libraryEmpty;

  /// No description provided for @resourceType.
  ///
  /// In en, this message translates to:
  /// **'{type, select, cours{Course} td{Tutorials} tp{Labs} textbook{Textbook} exercices_corriges{Solved exercises} exam{Exams} notes{Notes} memoire{Thesis} other{Other files}}'**
  String resourceType(String type);

  /// No description provided for @trustLabel.
  ///
  /// In en, this message translates to:
  /// **'{label, select, official{Official} verified{Verified} other{Student}}'**
  String trustLabel(String label);

  /// No description provided for @backToWhereYouStopped.
  ///
  /// In en, this message translates to:
  /// **'Back to where you stopped'**
  String get backToWhereYouStopped;

  /// No description provided for @markAsDone.
  ///
  /// In en, this message translates to:
  /// **'Mark as done'**
  String get markAsDone;

  /// No description provided for @lessonDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get lessonDone;

  /// No description provided for @nextLesson.
  ///
  /// In en, this message translates to:
  /// **'Next lesson'**
  String get nextLesson;

  /// No description provided for @backToModule.
  ///
  /// In en, this message translates to:
  /// **'Back to the module'**
  String get backToModule;

  /// No description provided for @lessonLanguage.
  ///
  /// In en, this message translates to:
  /// **'Lesson language'**
  String get lessonLanguage;

  /// No description provided for @lessonNotFound.
  ///
  /// In en, this message translates to:
  /// **'This lesson is no longer on your phone.'**
  String get lessonNotFound;

  /// No description provided for @needInternetForFile.
  ///
  /// In en, this message translates to:
  /// **'Files open online for now. Connect to the internet.'**
  String get needInternetForFile;

  /// No description provided for @fileOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open this file.'**
  String get fileOpenFailed;

  /// No description provided for @feedEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing to review yet'**
  String get feedEmptyTitle;

  /// No description provided for @feedEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Download a module and its flashcards appear here.'**
  String get feedEmptyBody;

  /// No description provided for @openModules.
  ///
  /// In en, this message translates to:
  /// **'Open my modules'**
  String get openModules;

  /// No description provided for @feedDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'All done for now'**
  String get feedDoneTitle;

  /// No description provided for @feedDoneNext.
  ///
  /// In en, this message translates to:
  /// **'Next cards at {time}'**
  String feedDoneNext(String time);

  /// No description provided for @feedDoneNoMore.
  ///
  /// In en, this message translates to:
  /// **'Read a lesson to unlock new cards.'**
  String get feedDoneNoMore;

  /// No description provided for @practiseAhead.
  ///
  /// In en, this message translates to:
  /// **'Practise ahead'**
  String get practiseAhead;

  /// No description provided for @tapToFlip.
  ///
  /// In en, this message translates to:
  /// **'Tap to see the answer'**
  String get tapToFlip;

  /// No description provided for @knewIt.
  ///
  /// In en, this message translates to:
  /// **'I knew it'**
  String get knewIt;

  /// No description provided for @again.
  ///
  /// In en, this message translates to:
  /// **'Again'**
  String get again;

  /// No description provided for @continueLabel.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueLabel;

  /// No description provided for @streakLabel.
  ///
  /// In en, this message translates to:
  /// **'Day streak'**
  String get streakLabel;

  /// No description provided for @xpLabel.
  ///
  /// In en, this message translates to:
  /// **'XP'**
  String get xpLabel;

  /// No description provided for @todayMinutes.
  ///
  /// In en, this message translates to:
  /// **'{done} / {goal} min today'**
  String todayMinutes(int done, int goal);

  /// No description provided for @likeLabel.
  ///
  /// In en, this message translates to:
  /// **'Like'**
  String get likeLabel;

  /// No description provided for @saveLabel.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get saveLabel;

  /// No description provided for @quizTitle.
  ///
  /// In en, this message translates to:
  /// **'Quiz'**
  String get quizTitle;

  /// No description provided for @takeQuiz.
  ///
  /// In en, this message translates to:
  /// **'Take the quiz'**
  String get takeQuiz;

  /// No description provided for @questionOf.
  ///
  /// In en, this message translates to:
  /// **'Question {n} of {total}'**
  String questionOf(int n, int total);

  /// No description provided for @quizCorrect.
  ///
  /// In en, this message translates to:
  /// **'Correct!'**
  String get quizCorrect;

  /// No description provided for @quizWrong.
  ///
  /// In en, this message translates to:
  /// **'Not quite'**
  String get quizWrong;

  /// No description provided for @quizNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get quizNext;

  /// No description provided for @quizSeeResults.
  ///
  /// In en, this message translates to:
  /// **'See results'**
  String get quizSeeResults;

  /// No description provided for @quizScore.
  ///
  /// In en, this message translates to:
  /// **'{correct} / {total} correct'**
  String quizScore(int correct, int total);

  /// No description provided for @quizCardsBack.
  ///
  /// In en, this message translates to:
  /// **'The cards of this lesson are back in your feed.'**
  String get quizCardsBack;

  /// No description provided for @quizFinish.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get quizFinish;

  /// No description provided for @quizNoQuestions.
  ///
  /// In en, this message translates to:
  /// **'No questions for this lesson yet.'**
  String get quizNoQuestions;

  /// No description provided for @trueLabel.
  ///
  /// In en, this message translates to:
  /// **'True'**
  String get trueLabel;

  /// No description provided for @falseLabel.
  ///
  /// In en, this message translates to:
  /// **'False'**
  String get falseLabel;

  /// No description provided for @noteIntuition.
  ///
  /// In en, this message translates to:
  /// **'In plain words'**
  String get noteIntuition;

  /// No description provided for @noteMistake.
  ///
  /// In en, this message translates to:
  /// **'Common mistake'**
  String get noteMistake;

  /// No description provided for @noteExamTip.
  ///
  /// In en, this message translates to:
  /// **'Exam tip'**
  String get noteExamTip;

  /// No description provided for @noteRemember.
  ///
  /// In en, this message translates to:
  /// **'Remember'**
  String get noteRemember;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @themeLabel.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get themeLabel;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @minutesStudied.
  ///
  /// In en, this message translates to:
  /// **'Minutes studied'**
  String get minutesStudied;

  /// No description provided for @lessonsDoneLabel.
  ///
  /// In en, this message translates to:
  /// **'Lessons done'**
  String get lessonsDoneLabel;

  /// No description provided for @savedCards.
  ///
  /// In en, this message translates to:
  /// **'Saved cards'**
  String get savedCards;

  /// No description provided for @savedCardsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Tap the bookmark on a flashcard to keep it here.'**
  String get savedCardsEmpty;

  /// No description provided for @allSynced.
  ///
  /// In en, this message translates to:
  /// **'Everything is synced'**
  String get allSynced;

  /// No description provided for @pendingSync.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 change waiting to sync} other{{count} changes waiting to sync}}'**
  String pendingSync(int count);

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get aboutTitle;

  /// No description provided for @sendFeedback.
  ///
  /// In en, this message translates to:
  /// **'Send feedback'**
  String get sendFeedback;

  /// No description provided for @appVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String appVersion(String version);

  /// No description provided for @deleteAccount.
  ///
  /// In en, this message translates to:
  /// **'Delete my account'**
  String get deleteAccount;

  /// No description provided for @deleteAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete your account?'**
  String get deleteAccountTitle;

  /// No description provided for @deleteAccountBody.
  ///
  /// In en, this message translates to:
  /// **'Your profile, progress, streak, XP and messages are deleted from our servers, and this phone is cleared. This cannot be undone.'**
  String get deleteAccountBody;

  /// No description provided for @deleteAccountCheck.
  ///
  /// In en, this message translates to:
  /// **'I understand this cannot be undone'**
  String get deleteAccountCheck;

  /// No description provided for @deleteAccountConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete everything'**
  String get deleteAccountConfirm;

  /// No description provided for @deleteAccountDone.
  ///
  /// In en, this message translates to:
  /// **'Your account was deleted.'**
  String get deleteAccountDone;

  /// No description provided for @chatTitle.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get chatTitle;

  /// No description provided for @chatEmpty.
  ///
  /// In en, this message translates to:
  /// **'No messages yet. Say hello to your classmates!'**
  String get chatEmpty;

  /// No description provided for @chatHint.
  ///
  /// In en, this message translates to:
  /// **'Write a message'**
  String get chatHint;

  /// No description provided for @chatSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get chatSend;

  /// No description provided for @chatSending.
  ///
  /// In en, this message translates to:
  /// **'Sending...'**
  String get chatSending;

  /// No description provided for @chatFailed.
  ///
  /// In en, this message translates to:
  /// **'Not sent. Tap to retry.'**
  String get chatFailed;

  /// No description provided for @chatTranslated.
  ///
  /// In en, this message translates to:
  /// **'Translated'**
  String get chatTranslated;

  /// No description provided for @chatShowOriginal.
  ///
  /// In en, this message translates to:
  /// **'Show original'**
  String get chatShowOriginal;

  /// No description provided for @chatShowTranslation.
  ///
  /// In en, this message translates to:
  /// **'Show translation'**
  String get chatShowTranslation;

  /// No description provided for @chatTranslating.
  ///
  /// In en, this message translates to:
  /// **'translating...'**
  String get chatTranslating;

  /// No description provided for @chatReport.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get chatReport;

  /// No description provided for @chatBlock.
  ///
  /// In en, this message translates to:
  /// **'Block @{name}'**
  String chatBlock(String name);

  /// No description provided for @chatDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get chatDelete;

  /// No description provided for @reportTitle.
  ///
  /// In en, this message translates to:
  /// **'Report this message'**
  String get reportTitle;

  /// No description provided for @reportSpam.
  ///
  /// In en, this message translates to:
  /// **'Spam'**
  String get reportSpam;

  /// No description provided for @reportHarassment.
  ///
  /// In en, this message translates to:
  /// **'Harassment or insults'**
  String get reportHarassment;

  /// No description provided for @reportWrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong information'**
  String get reportWrong;

  /// No description provided for @reportOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get reportOther;

  /// No description provided for @reportDetails.
  ///
  /// In en, this message translates to:
  /// **'Details (optional)'**
  String get reportDetails;

  /// No description provided for @reportSend.
  ///
  /// In en, this message translates to:
  /// **'Send report'**
  String get reportSend;

  /// No description provided for @reportThanks.
  ///
  /// In en, this message translates to:
  /// **'Thanks. We will look at it.'**
  String get reportThanks;

  /// No description provided for @blockConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Block @{name}?'**
  String blockConfirmTitle(String name);

  /// No description provided for @blockConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'You will no longer see each other\'s messages.'**
  String get blockConfirmBody;

  /// No description provided for @blockDone.
  ///
  /// In en, this message translates to:
  /// **'@{name} is blocked.'**
  String blockDone(String name);

  /// No description provided for @updateTitle.
  ///
  /// In en, this message translates to:
  /// **'A new version is ready'**
  String get updateTitle;

  /// No description provided for @updateBody.
  ///
  /// In en, this message translates to:
  /// **'A new version of Fhemt is ready. Update to keep playing.'**
  String get updateBody;

  /// No description provided for @caseLabel.
  ///
  /// In en, this message translates to:
  /// **'Case'**
  String get caseLabel;

  /// No description provided for @demoBadge.
  ///
  /// In en, this message translates to:
  /// **'DEMO'**
  String get demoBadge;

  /// No description provided for @continueCase.
  ///
  /// In en, this message translates to:
  /// **'Continue the case'**
  String get continueCase;

  /// No description provided for @roleHook.
  ///
  /// In en, this message translates to:
  /// **'The case'**
  String get roleHook;

  /// No description provided for @roleClue.
  ///
  /// In en, this message translates to:
  /// **'Clue'**
  String get roleClue;

  /// No description provided for @roleStep.
  ///
  /// In en, this message translates to:
  /// **'Step'**
  String get roleStep;

  /// No description provided for @roleCommit.
  ///
  /// In en, this message translates to:
  /// **'Your guess'**
  String get roleCommit;

  /// No description provided for @roleReveal.
  ///
  /// In en, this message translates to:
  /// **'The answer'**
  String get roleReveal;

  /// No description provided for @roleQuiz.
  ///
  /// In en, this message translates to:
  /// **'Quick check'**
  String get roleQuiz;

  /// No description provided for @roleTakeaway.
  ///
  /// In en, this message translates to:
  /// **'Remember this'**
  String get roleTakeaway;

  /// No description provided for @lockGuess.
  ///
  /// In en, this message translates to:
  /// **'Lock my guess'**
  String get lockGuess;

  /// No description provided for @lockGuessFirst.
  ///
  /// In en, this message translates to:
  /// **'Lock a guess before you see the answer'**
  String get lockGuessFirst;

  /// No description provided for @guessRight.
  ///
  /// In en, this message translates to:
  /// **'You guessed right!'**
  String get guessRight;

  /// No description provided for @guessWrong.
  ///
  /// In en, this message translates to:
  /// **'Not this time. Here is why:'**
  String get guessWrong;

  /// No description provided for @swipeHint.
  ///
  /// In en, this message translates to:
  /// **'Swipe to see the answer'**
  String get swipeHint;

  /// No description provided for @caseDone.
  ///
  /// In en, this message translates to:
  /// **'Case solved'**
  String get caseDone;

  /// No description provided for @reminderStepTitle.
  ///
  /// In en, this message translates to:
  /// **'When do you want to study?'**
  String get reminderStepTitle;

  /// No description provided for @reminderStepBody.
  ///
  /// In en, this message translates to:
  /// **'Pick a time and your days. We send one short reminder then: 10 minutes is enough. Tap Not now when you are busy; if you skip a few, we pause by ourselves.'**
  String get reminderStepBody;

  /// No description provided for @reminderTimeLabel.
  ///
  /// In en, this message translates to:
  /// **'Study time'**
  String get reminderTimeLabel;

  /// No description provided for @reminderDaysLabel.
  ///
  /// In en, this message translates to:
  /// **'Days'**
  String get reminderDaysLabel;

  /// No description provided for @reminderAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications'**
  String get reminderAllow;

  /// No description provided for @reminderSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get reminderSkip;

  /// No description provided for @remindersTitle.
  ///
  /// In en, this message translates to:
  /// **'Study reminders'**
  String get remindersTitle;

  /// No description provided for @remindersOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get remindersOff;

  /// No description provided for @remindersStoppedNote.
  ///
  /// In en, this message translates to:
  /// **'Stopped after several skipped reminders. Turn them on again to restart.'**
  String get remindersStoppedNote;

  /// No description provided for @remindersPausedNote.
  ///
  /// In en, this message translates to:
  /// **'Paused for a few days after two skipped reminders.'**
  String get remindersPausedNote;

  /// No description provided for @remindersDeniedHint.
  ///
  /// In en, this message translates to:
  /// **'Notifications are blocked for Fhemt. To get reminders, open your phone Settings > Apps > Fhemt > Notifications and turn them on.'**
  String get remindersDeniedHint;

  /// No description provided for @reviewTitle.
  ///
  /// In en, this message translates to:
  /// **'10-minute review'**
  String get reviewTitle;

  /// No description provided for @reviewTimeLeft.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String reviewTimeLeft(int minutes);

  /// No description provided for @reviewDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Session done!'**
  String get reviewDoneTitle;

  /// No description provided for @reviewDoneBody.
  ///
  /// In en, this message translates to:
  /// **'{count} cards reviewed. See you next time.'**
  String reviewDoneBody(int count);

  /// No description provided for @reviewEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing to review right now.'**
  String get reviewEmpty;

  /// No description provided for @reviewBackHome.
  ///
  /// In en, this message translates to:
  /// **'Back to Home'**
  String get reviewBackHome;

  /// No description provided for @studiesSpecialityLabel.
  ///
  /// In en, this message translates to:
  /// **'Speciality'**
  String get studiesSpecialityLabel;

  /// No description provided for @studiesChooseSpeciality.
  ///
  /// In en, this message translates to:
  /// **'Choose your speciality and year'**
  String get studiesChooseSpeciality;

  /// No description provided for @studiesNotListed.
  ///
  /// In en, this message translates to:
  /// **'My speciality isn\'t listed'**
  String get studiesNotListed;

  /// No description provided for @studiesNotOffered.
  ///
  /// In en, this message translates to:
  /// **'This speciality or year isn\'t open yet. Choose another one.'**
  String get studiesNotOffered;

  /// No description provided for @waitlistTitle.
  ///
  /// In en, this message translates to:
  /// **'Which speciality do you study?'**
  String get waitlistTitle;

  /// No description provided for @waitlistOther.
  ///
  /// In en, this message translates to:
  /// **'Other (type it)'**
  String get waitlistOther;

  /// No description provided for @waitlistSpecialityText.
  ///
  /// In en, this message translates to:
  /// **'Speciality name'**
  String get waitlistSpecialityText;

  /// No description provided for @waitlistYear.
  ///
  /// In en, this message translates to:
  /// **'Year (optional)'**
  String get waitlistYear;

  /// No description provided for @waitlistJoin.
  ///
  /// In en, this message translates to:
  /// **'Tell me when it\'s ready'**
  String get waitlistJoin;

  /// No description provided for @comingSoonTitle.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get comingSoonTitle;

  /// No description provided for @comingSoonBody.
  ///
  /// In en, this message translates to:
  /// **'We\'ll tell you as soon as {name} is on Fhemt.'**
  String comingSoonBody(String name);

  /// No description provided for @comingSoonBodyGeneric.
  ///
  /// In en, this message translates to:
  /// **'We\'ll tell you as soon as your speciality is on Fhemt.'**
  String get comingSoonBodyGeneric;

  /// No description provided for @comingSoonChange.
  ///
  /// In en, this message translates to:
  /// **'Choose another speciality'**
  String get comingSoonChange;

  /// No description provided for @myStudiesTitle.
  ///
  /// In en, this message translates to:
  /// **'My studies'**
  String get myStudiesTitle;

  /// No description provided for @myStudiesSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved. Your new modules are downloading.'**
  String get myStudiesSaved;

  /// No description provided for @myStudiesOffline.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to change your studies.'**
  String get myStudiesOffline;

  /// No description provided for @remindersNext.
  ///
  /// In en, this message translates to:
  /// **'Next reminder: {when}'**
  String remindersNext(String when);

  /// No description provided for @remindersNextNone.
  ///
  /// In en, this message translates to:
  /// **'No reminder planned right now (none on a day you already studied).'**
  String get remindersNextNone;

  /// No description provided for @remindersBatteryTip.
  ///
  /// In en, this message translates to:
  /// **'Reminder late or missing? Set Fhemt to Unrestricted: Settings > Apps > Fhemt > Battery.'**
  String get remindersBatteryTip;

  /// No description provided for @shareApp.
  ///
  /// In en, this message translates to:
  /// **'Share Fhemt'**
  String get shareApp;

  /// No description provided for @shareAppHint.
  ///
  /// In en, this message translates to:
  /// **'Invite your classmates'**
  String get shareAppHint;

  /// No description provided for @shareMessage.
  ///
  /// In en, this message translates to:
  /// **'I study for the bac with Fhemt: 10 minutes a day, even offline. Join me!'**
  String get shareMessage;

  /// No description provided for @shareCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy the link'**
  String get shareCopy;

  /// No description provided for @shareCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get shareCopied;

  /// No description provided for @shopTitle.
  ///
  /// In en, this message translates to:
  /// **'Shop'**
  String get shopTitle;

  /// No description provided for @shopHint.
  ///
  /// In en, this message translates to:
  /// **'Earn XP by studying and spend it here. Nothing here can be bought with money.'**
  String get shopHint;

  /// No description provided for @shopBuy.
  ///
  /// In en, this message translates to:
  /// **'Buy'**
  String get shopBuy;

  /// No description provided for @shopUse.
  ///
  /// In en, this message translates to:
  /// **'Use'**
  String get shopUse;

  /// No description provided for @shopInUse.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get shopInUse;

  /// No description provided for @shopHave.
  ///
  /// In en, this message translates to:
  /// **'You have {count} of {max}'**
  String shopHave(int count, int max);

  /// No description provided for @shopMax.
  ///
  /// In en, this message translates to:
  /// **'Maximum reached'**
  String get shopMax;

  /// No description provided for @shopNotEnough.
  ///
  /// In en, this message translates to:
  /// **'Not enough XP yet'**
  String get shopNotEnough;

  /// No description provided for @shopEmpty.
  ///
  /// In en, this message translates to:
  /// **'The shop is empty for now.'**
  String get shopEmpty;

  /// No description provided for @shopOffline.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to use the shop.'**
  String get shopOffline;

  /// No description provided for @shopBought.
  ///
  /// In en, this message translates to:
  /// **'Done!'**
  String get shopBought;

  /// No description provided for @feedShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get feedShare;

  /// No description provided for @feedMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get feedMore;

  /// No description provided for @legalTerms.
  ///
  /// In en, this message translates to:
  /// **'Terms of use'**
  String get legalTerms;

  /// No description provided for @legalPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get legalPrivacy;

  /// No description provided for @legalAgree.
  ///
  /// In en, this message translates to:
  /// **'By continuing, you accept our Terms of use and Privacy policy.'**
  String get legalAgree;

  /// No description provided for @trackQuestion.
  ///
  /// In en, this message translates to:
  /// **'What are you studying?'**
  String get trackQuestion;

  /// No description provided for @trackUniversity.
  ///
  /// In en, this message translates to:
  /// **'University'**
  String get trackUniversity;

  /// No description provided for @trackBac.
  ///
  /// In en, this message translates to:
  /// **'Bac (3rd year secondary)'**
  String get trackBac;

  /// No description provided for @bacStreamLabel.
  ///
  /// In en, this message translates to:
  /// **'Your stream'**
  String get bacStreamLabel;

  /// No description provided for @bacComingSoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get bacComingSoon;

  /// No description provided for @bacNotifyMe.
  ///
  /// In en, this message translates to:
  /// **'Notify me'**
  String get bacNotifyMe;

  /// No description provided for @bacNotified.
  ///
  /// In en, this message translates to:
  /// **'We will tell you when it opens.'**
  String get bacNotified;

  /// No description provided for @bacYearLabel.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get bacYearLabel;

  /// No description provided for @wilayaLabel.
  ///
  /// In en, this message translates to:
  /// **'Your wilaya'**
  String get wilayaLabel;

  /// No description provided for @wilayaWhy.
  ///
  /// In en, this message translates to:
  /// **'For wilaya competitions. Never shown to other students.'**
  String get wilayaWhy;

  /// No description provided for @wilayaRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose your wilaya'**
  String get wilayaRequired;

  /// No description provided for @bacConsent.
  ///
  /// In en, this message translates to:
  /// **'If you are under 18, a parent or guardian agrees to your use of Fhemt.'**
  String get bacConsent;

  /// No description provided for @bacStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get bacStart;

  /// Badge on a question taken from a real bac exam
  ///
  /// In en, this message translates to:
  /// **'Bac {year}'**
  String bacBadge(int year);

  /// No description provided for @missionTitle.
  ///
  /// In en, this message translates to:
  /// **'Today\'s mission'**
  String get missionTitle;

  /// No description provided for @missionCards.
  ///
  /// In en, this message translates to:
  /// **'Review {count} cards'**
  String missionCards(int count);

  /// No description provided for @missionCardsProgress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} cards'**
  String missionCardsProgress(int done, int total);

  /// No description provided for @missionLesson.
  ///
  /// In en, this message translates to:
  /// **'Read one lesson step'**
  String get missionLesson;

  /// No description provided for @missionQuiz.
  ///
  /// In en, this message translates to:
  /// **'Answer 3 quiz questions'**
  String get missionQuiz;

  /// No description provided for @missionNothing.
  ///
  /// In en, this message translates to:
  /// **'Download your modules to get a mission.'**
  String get missionNothing;

  /// No description provided for @missionGo.
  ///
  /// In en, this message translates to:
  /// **'Go'**
  String get missionGo;

  /// No description provided for @missionDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Mission done'**
  String get missionDoneTitle;

  /// No description provided for @missionDoneDay.
  ///
  /// In en, this message translates to:
  /// **'Day {count} this week. Small steps every day beat long nights.'**
  String missionDoneDay(int count);

  /// No description provided for @weekGoalLabel.
  ///
  /// In en, this message translates to:
  /// **'Week goal: {days} of {goal} days'**
  String weekGoalLabel(int days, int goal);

  /// No description provided for @weekReached.
  ///
  /// In en, this message translates to:
  /// **'{count} days this week. You\'re becoming someone who studies every day.'**
  String weekReached(int count);

  /// No description provided for @weekFreshStart.
  ///
  /// In en, this message translates to:
  /// **'New week, fresh start.'**
  String get weekFreshStart;

  /// No description provided for @weeksInRowLabel.
  ///
  /// In en, this message translates to:
  /// **'weeks in a row'**
  String get weeksInRowLabel;

  /// No description provided for @whyTitle.
  ///
  /// In en, this message translates to:
  /// **'What matters most to you?'**
  String get whyTitle;

  /// No description provided for @whyBody.
  ///
  /// In en, this message translates to:
  /// **'Pick 1 or 2. This stays on your phone, nobody else sees it.'**
  String get whyBody;

  /// No description provided for @whyValueFamily.
  ///
  /// In en, this message translates to:
  /// **'My family'**
  String get whyValueFamily;

  /// No description provided for @whyValueFutureJob.
  ///
  /// In en, this message translates to:
  /// **'My future job'**
  String get whyValueFutureJob;

  /// No description provided for @whyValueFaith.
  ///
  /// In en, this message translates to:
  /// **'My faith'**
  String get whyValueFaith;

  /// No description provided for @whyValueProveMyself.
  ///
  /// In en, this message translates to:
  /// **'Proving it to myself'**
  String get whyValueProveMyself;

  /// No description provided for @whyValueScholarship.
  ///
  /// In en, this message translates to:
  /// **'A scholarship'**
  String get whyValueScholarship;

  /// No description provided for @whyValueOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get whyValueOther;

  /// No description provided for @whyTextHint.
  ///
  /// In en, this message translates to:
  /// **'In your own words (optional)'**
  String get whyTextHint;

  /// No description provided for @whyShownTitle.
  ///
  /// In en, this message translates to:
  /// **'Your why'**
  String get whyShownTitle;

  /// No description provided for @howTitle.
  ///
  /// In en, this message translates to:
  /// **'How to study with Fhemt'**
  String get howTitle;

  /// No description provided for @how1.
  ///
  /// In en, this message translates to:
  /// **'Short sessions every day beat long nights before the exam.'**
  String get how1;

  /// No description provided for @how2.
  ///
  /// In en, this message translates to:
  /// **'Cards come back right before you would forget them.'**
  String get how2;

  /// No description provided for @how3.
  ///
  /// In en, this message translates to:
  /// **'Mistakes are how memory grows.'**
  String get how3;

  /// No description provided for @motNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get motNext;

  /// No description provided for @motSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get motSkip;

  /// No description provided for @motStart.
  ///
  /// In en, this message translates to:
  /// **'Let\'s go'**
  String get motStart;

  /// No description provided for @anchorTitle.
  ///
  /// In en, this message translates to:
  /// **'When will you study every day?'**
  String get anchorTitle;

  /// No description provided for @anchorAfterSchool.
  ///
  /// In en, this message translates to:
  /// **'After school'**
  String get anchorAfterSchool;

  /// No description provided for @anchorAfterMaghrib.
  ///
  /// In en, this message translates to:
  /// **'After Maghrib'**
  String get anchorAfterMaghrib;

  /// No description provided for @anchorAfterIsha.
  ///
  /// In en, this message translates to:
  /// **'After Isha'**
  String get anchorAfterIsha;

  /// No description provided for @anchorAfterDinner.
  ///
  /// In en, this message translates to:
  /// **'After dinner'**
  String get anchorAfterDinner;

  /// No description provided for @anchorBeforeSleep.
  ///
  /// In en, this message translates to:
  /// **'Before sleep'**
  String get anchorBeforeSleep;

  /// No description provided for @anchorCustom.
  ///
  /// In en, this message translates to:
  /// **'Pick a time'**
  String get anchorCustom;

  /// No description provided for @weekTileLabel.
  ///
  /// In en, this message translates to:
  /// **'days this week'**
  String get weekTileLabel;

  /// No description provided for @bacCountdownWeeks.
  ///
  /// In en, this message translates to:
  /// **'Bac in about {count} weeks'**
  String bacCountdownWeeks(int count);

  /// No description provided for @bacCountdownDays.
  ///
  /// In en, this message translates to:
  /// **'Bac in {count} days'**
  String bacCountdownDays(int count);

  /// No description provided for @bacReadinessTitle.
  ///
  /// In en, this message translates to:
  /// **'How ready you are'**
  String get bacReadinessTitle;

  /// No description provided for @bacReadinessHint.
  ///
  /// In en, this message translates to:
  /// **'Cards you know well and lessons done, chapter by chapter.'**
  String get bacReadinessHint;

  /// No description provided for @bacSubjectSvt.
  ///
  /// In en, this message translates to:
  /// **'Natural sciences'**
  String get bacSubjectSvt;

  /// No description provided for @bacSubjectMath.
  ///
  /// In en, this message translates to:
  /// **'Maths'**
  String get bacSubjectMath;

  /// No description provided for @bacSubjectPhys.
  ///
  /// In en, this message translates to:
  /// **'Physics & chemistry'**
  String get bacSubjectPhys;

  /// No description provided for @bacCoef.
  ///
  /// In en, this message translates to:
  /// **'coef. {count}'**
  String bacCoef(int count);

  /// No description provided for @weekFreezeUsed.
  ///
  /// In en, this message translates to:
  /// **'A week freeze kept your weeks in a row.'**
  String get weekFreezeUsed;

  /// No description provided for @blockAnswer.
  ///
  /// In en, this message translates to:
  /// **'Answer'**
  String get blockAnswer;

  /// No description provided for @showAnswer.
  ///
  /// In en, this message translates to:
  /// **'Show the answer'**
  String get showAnswer;

  /// No description provided for @bacOtherStreamsSoon.
  ///
  /// In en, this message translates to:
  /// **'Other streams are coming soon.'**
  String get bacOtherStreamsSoon;

  /// No description provided for @examModeStep.
  ///
  /// In en, this message translates to:
  /// **'Question by question'**
  String get examModeStep;

  /// No description provided for @examModeStepHint.
  ///
  /// In en, this message translates to:
  /// **'One question per screen, timed by its points. Time you save carries over.'**
  String get examModeStepHint;

  /// No description provided for @examModeFull.
  ///
  /// In en, this message translates to:
  /// **'Full paper (real bac)'**
  String get examModeFull;

  /// No description provided for @examQuestionOf.
  ///
  /// In en, this message translates to:
  /// **'Question {n} of {total}'**
  String examQuestionOf(int n, int total);

  /// No description provided for @examExerciseText.
  ///
  /// In en, this message translates to:
  /// **'Exercise text'**
  String get examExerciseText;

  /// No description provided for @examSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get examSkip;

  /// No description provided for @examNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get examNext;

  /// No description provided for @examQuestionTimeUp.
  ///
  /// In en, this message translates to:
  /// **'Time\'s up for this question - next one.'**
  String get examQuestionTimeUp;

  /// No description provided for @examTimeSaved.
  ///
  /// In en, this message translates to:
  /// **'+{time} saved'**
  String examTimeSaved(String time);

  /// No description provided for @examTotalLeft.
  ///
  /// In en, this message translates to:
  /// **'Total {time}'**
  String examTotalLeft(String time);

  /// No description provided for @examSummaryTitle.
  ///
  /// In en, this message translates to:
  /// **'Paper finished'**
  String get examSummaryTitle;

  /// No description provided for @examSummaryLine.
  ///
  /// In en, this message translates to:
  /// **'{done} answered · {skipped} skipped · {late} out of time'**
  String examSummaryLine(int done, int skipped, int late);

  /// No description provided for @examCorrectNow.
  ///
  /// In en, this message translates to:
  /// **'Correct my answers'**
  String get examCorrectNow;

  /// No description provided for @clipLabel.
  ///
  /// In en, this message translates to:
  /// **'Short clip, no sound'**
  String get clipLabel;

  /// No description provided for @clipPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get clipPlay;

  /// No description provided for @clipPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get clipPause;

  /// No description provided for @clipReplay.
  ///
  /// In en, this message translates to:
  /// **'Replay'**
  String get clipReplay;

  /// No description provided for @techOptionTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose your technology option'**
  String get techOptionTitle;

  /// No description provided for @techOptionBody.
  ///
  /// In en, this message translates to:
  /// **'You will see the lessons of your option. You can change it later in your profile.'**
  String get techOptionBody;

  /// No description provided for @techOptionLabel.
  ///
  /// In en, this message translates to:
  /// **'Technology option'**
  String get techOptionLabel;

  /// No description provided for @techOptionFailed.
  ///
  /// In en, this message translates to:
  /// **'Not saved. Check your connection and try again.'**
  String get techOptionFailed;

  /// No description provided for @techCivil.
  ///
  /// In en, this message translates to:
  /// **'Civil engineering'**
  String get techCivil;

  /// No description provided for @techElectrical.
  ///
  /// In en, this message translates to:
  /// **'Electrical engineering'**
  String get techElectrical;

  /// No description provided for @techMechanical.
  ///
  /// In en, this message translates to:
  /// **'Mechanical engineering'**
  String get techMechanical;

  /// No description provided for @techProcess.
  ///
  /// In en, this message translates to:
  /// **'Process engineering'**
  String get techProcess;

  /// No description provided for @rateOnPlay.
  ///
  /// In en, this message translates to:
  /// **'Rate Fhemt on Google Play'**
  String get rateOnPlay;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en', 'fr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
    case 'fr':
      return AppLocalizationsFr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
