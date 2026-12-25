// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Fhemt';

  @override
  String get practiceTitle => 'Practice';

  @override
  String get examsTitle => 'Mock exams';

  @override
  String practiceCount(int count) {
    return '$count exercises';
  }

  @override
  String examCount(int count) {
    return '$count papers';
  }

  @override
  String get assessNotDownloaded =>
      'Not downloaded yet. Connect to the internet and pull down to refresh.';

  @override
  String exerciseNumber(int n) {
    return 'Exercise $n';
  }

  @override
  String get practiceNextPart => 'Next question';

  @override
  String get practiceRate => 'How did it go?';

  @override
  String get rateGotIt => 'Got it';

  @override
  String get ratePartly => 'Partly';

  @override
  String get rateMissed => 'Missed';

  @override
  String get practiceHint => 'Hint';

  @override
  String practiceHintCount(int n, int total) {
    return 'Hint $n/$total';
  }

  @override
  String get practiceShowSolution => 'Show solution';

  @override
  String get practiceSolution => 'Solution';

  @override
  String get practiceAnswer => 'Answer';

  @override
  String examMeta(int minutes, String points) {
    return '$minutes min · $points pts';
  }

  @override
  String get examOnPaper =>
      'Write your answers on paper. The app shows only the statements; the correction opens when you finish.';

  @override
  String get examStart => 'Start';

  @override
  String examBest(String score) {
    return 'Best $score/20';
  }

  @override
  String get examResume => 'Resume';

  @override
  String get examCorrection => 'Correction';

  @override
  String get examTenMinutes => '10 minutes left';

  @override
  String get examTimeUp => 'Time is up. Here is the correction.';

  @override
  String get examKeepGoing => 'Keep going';

  @override
  String get examFinish => 'Finish';

  @override
  String get examFinishConfirm =>
      'Finish the exam now? The correction will open.';

  @override
  String get examQuitTitle => 'Leave the exam?';

  @override
  String get examQuitBody =>
      'If you leave now, this attempt is marked as abandoned.';

  @override
  String get examQuit => 'Leave';

  @override
  String examTotal(String total, String max) {
    return 'Total: $total / $max';
  }

  @override
  String examOn20(String score) {
    return '$score / 20';
  }

  @override
  String examPoints(String points) {
    return '$points pts';
  }

  @override
  String get examMarking => 'Marking scheme';

  @override
  String get examYourPoints => 'Your points';

  @override
  String get contentNotSupported =>
      'This part needs a newer version of the app.';

  @override
  String get updateAvailable => 'A new version of Fhemt is ready.';

  @override
  String get webStorageWarning =>
      'Downloads may be lost when you close the browser. Use the phone app.';

  @override
  String get studyLevelTitle => 'My year & semester';

  @override
  String studyLevelValue(String year, int number) {
    return '$year · Semester $number';
  }

  @override
  String get studyLevelChange => 'Change';

  @override
  String get studyLevelYear => 'Year';

  @override
  String get studyLevelSemester => 'Semester';

  @override
  String get studyLevelSaved => 'Saved. Your modules are being updated.';

  @override
  String get studyLevelPending =>
      'Saved on this phone, sent when you are online.';

  @override
  String get semesterBannerText => 'Finished your semester? Change it here';

  @override
  String get codeCopy => 'Copy';

  @override
  String get codeCopied => 'Code copied';

  @override
  String get codeResult => 'Result';

  @override
  String get diagramUnavailable => 'Diagram unavailable';

  @override
  String get zoomFigure => 'Enlarge';

  @override
  String get resumeTitle => 'Pick up where you left off';

  @override
  String get reasonWrongAnswer => 'Wrong answer';

  @override
  String get reasonTypo => 'Typo';

  @override
  String get reasonUnclear => 'Unclear';

  @override
  String get reasonTranslation => 'Translation problem';

  @override
  String get semesterPick => 'Which semester are you in?';

  @override
  String get semesterPinnedHelp =>
      'Semesters you still follow (debts, retakes):';

  @override
  String get semesterNone => 'Choose your current semester';

  @override
  String semesterCurrent(int number) {
    return 'Current semester: S$number';
  }

  @override
  String semesterPinned(String list) {
    return 'Also following: $list';
  }

  @override
  String get semesterNewHint => 'New semester? Check that yours is right.';

  @override
  String get semesterUpdate => 'Update';

  @override
  String semesterThis(int number) {
    return 'This semester · S$number';
  }

  @override
  String semesterStillFollowing(int number) {
    return 'S$number · still following';
  }

  @override
  String get semesterPrevious => 'Previous semesters';

  @override
  String yearQuestionTitle(String year) {
    return 'Did you pass your year ($year)?';
  }

  @override
  String get yearPassed => 'I passed';

  @override
  String get yearPassedDebts => 'Passed with debts';

  @override
  String get yearRepeat => 'I repeat the year';

  @override
  String get yearThanks => 'Saved. Your modules are being updated.';

  @override
  String get previewTitle => 'Draft preview';

  @override
  String get previewDrafts => 'Preview drafts';

  @override
  String get previewDraftsHelp =>
      'Admins only: see draft lessons and sets before they are published.';

  @override
  String get draftBadge => 'DRAFT';

  @override
  String get kindMystery => 'Mystery';

  @override
  String get kindExplainer => 'Explainer';

  @override
  String get kindQuizChain => 'Quiz chain';

  @override
  String clueCount(int n, int total) {
    return 'Clue $n/$total';
  }

  @override
  String stepCount(int n, int total) {
    return 'Step $n/$total';
  }

  @override
  String get whyExam => 'Why it matters for the exam';

  @override
  String get nextCase => 'Next';

  @override
  String get reportMistake => 'Report a mistake';

  @override
  String get caseSaved => 'Saved';

  @override
  String get shuffleFeed => 'Shuffle the feed';

  @override
  String get feedAllModules => 'All';

  @override
  String get learnThis => 'Learn this';

  @override
  String get downloadsTitle => 'Downloads';

  @override
  String downloadsOnPhone(String size) {
    return 'On this phone: $size';
  }

  @override
  String downloadsLastUpdate(String date) {
    return 'Last update: $date';
  }

  @override
  String get downloadsNever => 'Not updated yet';

  @override
  String get downloadNow => 'Download now';

  @override
  String get downloadPause => 'Pause';

  @override
  String get downloadsPaused => 'Paused. Tap Download now to continue.';

  @override
  String get downloadsMobileData =>
      'Works on mobile data. Updates are checked once a day.';

  @override
  String get downloadFirstTitle => 'Download your courses';

  @override
  String downloadFirstBody(String size) {
    return 'About $size for all your modules, once. Then everything works without internet.';
  }

  @override
  String get downloadContinue => 'Continue';

  @override
  String get downloadLater => 'Later';

  @override
  String get swipeForMore => 'Swipe to see more';

  @override
  String get quickRight => 'Right!';

  @override
  String get quickWrong => 'Not quite. The right answer is in green.';

  @override
  String get dlRunCheck => 'Download check';

  @override
  String get dlOffline =>
      'No internet. What already arrived stays on your phone; we continue when you are back online.';

  @override
  String get dlTimeout =>
      'The server took too long. Tap Retry: we continue from where it stopped.';

  @override
  String get dlServer =>
      'The server had a problem sending this module. Tap Retry in a moment.';

  @override
  String get dlStorage =>
      'Your phone or browser has no space left (or blocks storage). Free some space, then Retry.';

  @override
  String get dlDatabase =>
      'Saving on this device failed. Tap Retry; if it keeps failing, send us the details.';

  @override
  String get dlUnknown =>
      'The download stopped. Tap Retry; if it keeps failing, send us the details.';

  @override
  String get dlDetails => 'Details';

  @override
  String get dlCopy => 'Copy';

  @override
  String get dlCopied => 'Copied';

  @override
  String dlDownloadingLessons(int done, int total) {
    return 'Downloading $done / $total lessons';
  }

  @override
  String get langDownloading => 'Downloading this language for the lesson…';

  @override
  String get splashTagline => 'Study smarter. Even offline.';

  @override
  String get languageLabel => 'Language';

  @override
  String get languageNameAr => 'العربية';

  @override
  String get languageNameFr => 'Français';

  @override
  String get languageNameEn => 'English';

  @override
  String get tabHome => 'Home';

  @override
  String get tabModules => 'Modules';

  @override
  String get tabProfile => 'Profile';

  @override
  String get comingSoon => 'Coming soon';

  @override
  String get modulesPlaceholder => 'Your modules, lessons, library and chat';

  @override
  String get profilePlaceholder => 'Your account, language and reminders';

  @override
  String get errorTitle => 'Something went wrong';

  @override
  String get errorOffline =>
      'You\'re offline. Connect to the internet and try again.';

  @override
  String get errorSession => 'Your session ended. Please sign in again.';

  @override
  String get errorForbidden => 'You don\'t have access to this.';

  @override
  String get errorNotFound => 'This is no longer available.';

  @override
  String get errorRateLimited =>
      'Slow down a little and try again in a minute.';

  @override
  String get errorServer => 'Our server had a problem. Try again in a moment.';

  @override
  String get errorServerBusyTitle => 'Our server is busy';

  @override
  String get errorServerBusyBody =>
      'Nothing is wrong with your phone. We keep trying and continue by ourselves.';

  @override
  String get errorUnknown => 'Something unexpected happened. Try again.';

  @override
  String get retry => 'Try again';

  @override
  String get loading => 'Loading…';

  @override
  String get offlineBanner =>
      'You\'re offline · showing what\'s saved on your phone';

  @override
  String semesterLabel(int number) {
    return 'Semester $number';
  }

  @override
  String lessonsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lessons',
      one: '1 lesson',
      zero: 'No lessons yet',
    );
    return '$_temp0';
  }

  @override
  String get signInToSeeModules => 'Sign in to download your modules';

  @override
  String get continueWithGoogle => 'Continue with Google';

  @override
  String get noModulesTitle => 'No modules yet';

  @override
  String get noModulesOffline =>
      'Connect to the internet once to download your modules.';

  @override
  String get noModulesOnline => 'We couldn\'t find modules for your year yet.';

  @override
  String get syncing => 'Syncing…';

  @override
  String get synced => 'Synced';

  @override
  String get signOut => 'Sign out';

  @override
  String signedInAs(String email) {
    return 'Signed in as $email';
  }

  @override
  String get onboardingNext => 'Next';

  @override
  String get onboardingSignInTitle => 'Save your progress';

  @override
  String get onboardingSignInBody =>
      'Sign in with Google to keep your streak, cards and notes on every phone.';

  @override
  String get onboardingStudiesTitle => 'Your studies';

  @override
  String get studiesPilot => 'Mining Engineering · L2';

  @override
  String get studiesComingSoon => 'More specialities coming soon';

  @override
  String get studiesNotifyMe => 'Notify me';

  @override
  String get universityLabel => 'University';

  @override
  String get chooseUniversity => 'Choose your university';

  @override
  String get usernameLabel => 'Username';

  @override
  String get usernameHelp => '3–20 characters: a–z, 0–9, _ or .';

  @override
  String get usernameTaken => 'This username is taken';

  @override
  String studyGoalLabel(int minutes) {
    return 'Daily study goal: $minutes min';
  }

  @override
  String get remindersLabel => 'Remind me to study';

  @override
  String reminderTime(String time) {
    return 'At $time';
  }

  @override
  String get onboardingFinishStudies => 'Download my modules';

  @override
  String get downloadTitle => 'Downloading your modules';

  @override
  String downloadProgress(int done, int total) {
    return '$done of $total ready';
  }

  @override
  String get downloadNoContent => 'Lessons coming soon';

  @override
  String get downloadReady => 'Ready';

  @override
  String get downloadSkip => 'Continue in the background';

  @override
  String get startLearning => 'Start learning';

  @override
  String get blockDefinition => 'Definition';

  @override
  String get blockExample => 'Example';

  @override
  String get blockNote => 'Note';

  @override
  String get blockApplication => 'Application';

  @override
  String get blockDiagram => 'Diagram';

  @override
  String get blockDescription => 'Description';

  @override
  String figureLabel(int number) {
    return 'Figure $number';
  }

  @override
  String get readerTextSize => 'Text size';

  @override
  String get moduleLessons => 'Lessons';

  @override
  String get moduleLibrary => 'Library';

  @override
  String chapterLabel(int number) {
    return 'Chapter $number';
  }

  @override
  String minutesShort(int minutes) {
    return '$minutes min';
  }

  @override
  String get moduleNotDownloaded => 'This module is not downloaded yet';

  @override
  String get downloadModule => 'Download';

  @override
  String get moduleNoLessons =>
      'No lessons yet for this module. They are coming soon.';

  @override
  String get moduleUpdateAvailable => 'New content available';

  @override
  String get updateAction => 'Update';

  @override
  String get needInternetToDownload =>
      'Connect to the internet to download it.';

  @override
  String get libraryEmpty => 'No files yet';

  @override
  String resourceType(String type) {
    String _temp0 = intl.Intl.selectLogic(type, {
      'cours': 'Course',
      'td': 'Tutorials',
      'tp': 'Labs',
      'textbook': 'Textbook',
      'exercices_corriges': 'Solved exercises',
      'exam': 'Exams',
      'notes': 'Notes',
      'memoire': 'Thesis',
      'other': 'Other files',
    });
    return '$_temp0';
  }

  @override
  String trustLabel(String label) {
    String _temp0 = intl.Intl.selectLogic(label, {
      'official': 'Official',
      'verified': 'Verified',
      'other': 'Student',
    });
    return '$_temp0';
  }

  @override
  String get backToWhereYouStopped => 'Back to where you stopped';

  @override
  String get markAsDone => 'Mark as done';

  @override
  String get lessonDone => 'Done';

  @override
  String get nextLesson => 'Next lesson';

  @override
  String get backToModule => 'Back to the module';

  @override
  String get lessonLanguage => 'Lesson language';

  @override
  String get lessonNotFound => 'This lesson is no longer on your phone.';

  @override
  String get needInternetForFile =>
      'Files open online for now. Connect to the internet.';

  @override
  String get fileOpenFailed => 'Could not open this file.';

  @override
  String get feedEmptyTitle => 'Nothing to review yet';

  @override
  String get feedEmptyBody =>
      'Download a module and its flashcards appear here.';

  @override
  String get openModules => 'Open my modules';

  @override
  String get feedDoneTitle => 'All done for now';

  @override
  String feedDoneNext(String time) {
    return 'Next cards at $time';
  }

  @override
  String get feedDoneNoMore => 'Read a lesson to unlock new cards.';

  @override
  String get practiseAhead => 'Practise ahead';

  @override
  String get tapToFlip => 'Tap to see the answer';

  @override
  String get knewIt => 'I knew it';

  @override
  String get again => 'Again';

  @override
  String get continueLabel => 'Continue';

  @override
  String get streakLabel => 'Day streak';

  @override
  String get xpLabel => 'XP';

  @override
  String todayMinutes(int done, int goal) {
    return '$done / $goal min today';
  }

  @override
  String get likeLabel => 'Like';

  @override
  String get saveLabel => 'Save';

  @override
  String get quizTitle => 'Quiz';

  @override
  String get takeQuiz => 'Take the quiz';

  @override
  String questionOf(int n, int total) {
    return 'Question $n of $total';
  }

  @override
  String get quizCorrect => 'Correct!';

  @override
  String get quizWrong => 'Not quite';

  @override
  String get quizNext => 'Next';

  @override
  String get quizSeeResults => 'See results';

  @override
  String quizScore(int correct, int total) {
    return '$correct / $total correct';
  }

  @override
  String get quizCardsBack => 'The cards of this lesson are back in your feed.';

  @override
  String get quizFinish => 'Finish';

  @override
  String get quizNoQuestions => 'No questions for this lesson yet.';

  @override
  String get trueLabel => 'True';

  @override
  String get falseLabel => 'False';

  @override
  String get noteIntuition => 'In plain words';

  @override
  String get noteMistake => 'Common mistake';

  @override
  String get noteExamTip => 'Exam tip';

  @override
  String get noteRemember => 'Remember';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get themeLabel => 'Theme';

  @override
  String get themeSystem => 'System';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get minutesStudied => 'Minutes studied';

  @override
  String get lessonsDoneLabel => 'Lessons done';

  @override
  String get savedCards => 'Saved cards';

  @override
  String get savedCardsEmpty =>
      'Tap the bookmark on a flashcard to keep it here.';

  @override
  String get allSynced => 'Everything is synced';

  @override
  String pendingSync(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count changes waiting to sync',
      one: '1 change waiting to sync',
    );
    return '$_temp0';
  }

  @override
  String get aboutTitle => 'About';

  @override
  String get sendFeedback => 'Send feedback';

  @override
  String appVersion(String version) {
    return 'Version $version';
  }

  @override
  String get deleteAccount => 'Delete my account';

  @override
  String get deleteAccountTitle => 'Delete your account?';

  @override
  String get deleteAccountBody =>
      'Your profile, progress, streak, XP and messages are deleted from our servers, and this phone is cleared. This cannot be undone.';

  @override
  String get deleteAccountCheck => 'I understand this cannot be undone';

  @override
  String get deleteAccountConfirm => 'Delete everything';

  @override
  String get deleteAccountDone => 'Your account was deleted.';

  @override
  String get chatTitle => 'Chat';

  @override
  String get chatEmpty => 'No messages yet. Say hello to your classmates!';

  @override
  String get chatHint => 'Write a message';

  @override
  String get chatSend => 'Send';

  @override
  String get chatSending => 'Sending...';

  @override
  String get chatFailed => 'Not sent. Tap to retry.';

  @override
  String get chatTranslated => 'Translated';

  @override
  String get chatShowOriginal => 'Show original';

  @override
  String get chatShowTranslation => 'Show translation';

  @override
  String get chatTranslating => 'translating...';

  @override
  String get chatReport => 'Report';

  @override
  String chatBlock(String name) {
    return 'Block @$name';
  }

  @override
  String get chatDelete => 'Delete';

  @override
  String get reportTitle => 'Report this message';

  @override
  String get reportSpam => 'Spam';

  @override
  String get reportHarassment => 'Harassment or insults';

  @override
  String get reportWrong => 'Wrong information';

  @override
  String get reportOther => 'Something else';

  @override
  String get reportDetails => 'Details (optional)';

  @override
  String get reportSend => 'Send report';

  @override
  String get reportThanks => 'Thanks. We will look at it.';

  @override
  String blockConfirmTitle(String name) {
    return 'Block @$name?';
  }

  @override
  String get blockConfirmBody =>
      'You will no longer see each other\'s messages.';

  @override
  String blockDone(String name) {
    return '@$name is blocked.';
  }

  @override
  String get updateTitle => 'A new version is ready';

  @override
  String get updateBody =>
      'A new version of Fhemt is ready. Update to keep playing.';

  @override
  String get caseLabel => 'Case';

  @override
  String get demoBadge => 'DEMO';

  @override
  String get continueCase => 'Continue the case';

  @override
  String get roleHook => 'The case';

  @override
  String get roleClue => 'Clue';

  @override
  String get roleStep => 'Step';

  @override
  String get roleCommit => 'Your guess';

  @override
  String get roleReveal => 'The answer';

  @override
  String get roleQuiz => 'Quick check';

  @override
  String get roleTakeaway => 'Remember this';

  @override
  String get lockGuess => 'Lock my guess';

  @override
  String get lockGuessFirst => 'Lock a guess before you see the answer';

  @override
  String get guessRight => 'You guessed right!';

  @override
  String get guessWrong => 'Not this time. Here is why:';

  @override
  String get swipeHint => 'Swipe to see the answer';

  @override
  String get caseDone => 'Case solved';

  @override
  String get reminderStepTitle => 'When do you want to study?';

  @override
  String get reminderStepBody =>
      'Pick a time and your days. We send one short reminder then: 10 minutes is enough. Tap Not now when you are busy; if you skip a few, we pause by ourselves.';

  @override
  String get reminderTimeLabel => 'Study time';

  @override
  String get reminderDaysLabel => 'Days';

  @override
  String get reminderAllow => 'Allow notifications';

  @override
  String get reminderSkip => 'Skip';

  @override
  String get remindersTitle => 'Study reminders';

  @override
  String get remindersOff => 'Off';

  @override
  String get remindersStoppedNote =>
      'Stopped after several skipped reminders. Turn them on again to restart.';

  @override
  String get remindersPausedNote =>
      'Paused for a few days after two skipped reminders.';

  @override
  String get remindersDeniedHint =>
      'Notifications are blocked for Fhemt. To get reminders, open your phone Settings > Apps > Fhemt > Notifications and turn them on.';

  @override
  String get reviewTitle => '10-minute review';

  @override
  String reviewTimeLeft(int minutes) {
    return '$minutes min';
  }

  @override
  String get reviewDoneTitle => 'Session done!';

  @override
  String reviewDoneBody(int count) {
    return '$count cards reviewed. See you next time.';
  }

  @override
  String get reviewEmpty => 'Nothing to review right now.';

  @override
  String get reviewBackHome => 'Back to Home';

  @override
  String get studiesSpecialityLabel => 'Speciality';

  @override
  String get studiesChooseSpeciality => 'Choose your speciality and year';

  @override
  String get studiesNotListed => 'My speciality isn\'t listed';

  @override
  String get studiesNotOffered =>
      'This speciality or year isn\'t open yet. Choose another one.';

  @override
  String get waitlistTitle => 'Which speciality do you study?';

  @override
  String get waitlistOther => 'Other (type it)';

  @override
  String get waitlistSpecialityText => 'Speciality name';

  @override
  String get waitlistYear => 'Year (optional)';

  @override
  String get waitlistJoin => 'Tell me when it\'s ready';

  @override
  String get comingSoonTitle => 'Coming soon';

  @override
  String comingSoonBody(String name) {
    return 'We\'ll tell you as soon as $name is on Fhemt.';
  }

  @override
  String get comingSoonBodyGeneric =>
      'We\'ll tell you as soon as your speciality is on Fhemt.';

  @override
  String get comingSoonChange => 'Choose another speciality';

  @override
  String get myStudiesTitle => 'My studies';

  @override
  String get myStudiesSaved => 'Saved. Your new modules are downloading.';

  @override
  String get myStudiesOffline =>
      'Connect to the internet to change your studies.';

  @override
  String remindersNext(String when) {
    return 'Next reminder: $when';
  }

  @override
  String get remindersNextNone =>
      'No reminder planned right now (none on a day you already studied).';

  @override
  String get remindersBatteryTip =>
      'Reminder late or missing? Set Fhemt to Unrestricted: Settings > Apps > Fhemt > Battery.';

  @override
  String get shareApp => 'Share Fhemt';

  @override
  String get shareAppHint => 'Invite your classmates';

  @override
  String get shareMessage =>
      'I study for the bac with Fhemt: 10 minutes a day, even offline. Join me!';

  @override
  String get shareCopy => 'Copy the link';

  @override
  String get shareCopied => 'Link copied';

  @override
  String get shopTitle => 'Shop';

  @override
  String get shopHint =>
      'Earn XP by studying and spend it here. Nothing here can be bought with money.';

  @override
  String get shopBuy => 'Buy';

  @override
  String get shopUse => 'Use';

  @override
  String get shopInUse => 'In use';

  @override
  String shopHave(int count, int max) {
    return 'You have $count of $max';
  }

  @override
  String get shopMax => 'Maximum reached';

  @override
  String get shopNotEnough => 'Not enough XP yet';

  @override
  String get shopEmpty => 'The shop is empty for now.';

  @override
  String get shopOffline => 'Connect to the internet to use the shop.';

  @override
  String get shopBought => 'Done!';

  @override
  String get feedShare => 'Share';

  @override
  String get feedMore => 'More';

  @override
  String get legalTerms => 'Terms of use';

  @override
  String get legalPrivacy => 'Privacy policy';

  @override
  String get legalAgree =>
      'By continuing, you accept our Terms of use and Privacy policy.';

  @override
  String get trackQuestion => 'What are you studying?';

  @override
  String get trackUniversity => 'University';

  @override
  String get trackBac => 'Bac (3rd year secondary)';

  @override
  String get bacStreamLabel => 'Your stream';

  @override
  String get bacComingSoon => 'Coming soon';

  @override
  String get bacNotifyMe => 'Notify me';

  @override
  String get bacNotified => 'We will tell you when it opens.';

  @override
  String get bacYearLabel => 'Year';

  @override
  String get wilayaLabel => 'Your wilaya';

  @override
  String get wilayaWhy =>
      'For wilaya competitions. Never shown to other students.';

  @override
  String get wilayaRequired => 'Choose your wilaya';

  @override
  String get bacConsent =>
      'If you are under 18, a parent or guardian agrees to your use of Fhemt.';

  @override
  String get bacStart => 'Start';

  @override
  String bacBadge(int year) {
    return 'Bac $year';
  }

  @override
  String get missionTitle => 'Today\'s mission';

  @override
  String missionCards(int count) {
    return 'Review $count cards';
  }

  @override
  String missionCardsProgress(int done, int total) {
    return '$done of $total cards';
  }

  @override
  String get missionLesson => 'Read one lesson step';

  @override
  String get missionQuiz => 'Answer 3 quiz questions';

  @override
  String get missionNothing => 'Download your modules to get a mission.';

  @override
  String get missionGo => 'Go';

  @override
  String get missionDoneTitle => 'Mission done';

  @override
  String missionDoneDay(int count) {
    return 'Day $count this week. Small steps every day beat long nights.';
  }

  @override
  String weekGoalLabel(int days, int goal) {
    return 'Week goal: $days of $goal days';
  }

  @override
  String weekReached(int count) {
    return '$count days this week. You\'re becoming someone who studies every day.';
  }

  @override
  String get weekFreshStart => 'New week, fresh start.';

  @override
  String get weeksInRowLabel => 'weeks in a row';

  @override
  String get whyTitle => 'What matters most to you?';

  @override
  String get whyBody =>
      'Pick 1 or 2. This stays on your phone, nobody else sees it.';

  @override
  String get whyValueFamily => 'My family';

  @override
  String get whyValueFutureJob => 'My future job';

  @override
  String get whyValueFaith => 'My faith';

  @override
  String get whyValueProveMyself => 'Proving it to myself';

  @override
  String get whyValueScholarship => 'A scholarship';

  @override
  String get whyValueOther => 'Something else';

  @override
  String get whyTextHint => 'In your own words (optional)';

  @override
  String get whyShownTitle => 'Your why';

  @override
  String get howTitle => 'How to study with Fhemt';

  @override
  String get how1 =>
      'Short sessions every day beat long nights before the exam.';

  @override
  String get how2 => 'Cards come back right before you would forget them.';

  @override
  String get how3 => 'Mistakes are how memory grows.';

  @override
  String get motNext => 'Next';

  @override
  String get motSkip => 'Skip';

  @override
  String get motStart => 'Let\'s go';

  @override
  String get anchorTitle => 'When will you study every day?';

  @override
  String get anchorAfterSchool => 'After school';

  @override
  String get anchorAfterMaghrib => 'After Maghrib';

  @override
  String get anchorAfterIsha => 'After Isha';

  @override
  String get anchorAfterDinner => 'After dinner';

  @override
  String get anchorBeforeSleep => 'Before sleep';

  @override
  String get anchorCustom => 'Pick a time';

  @override
  String get weekTileLabel => 'days this week';

  @override
  String bacCountdownWeeks(int count) {
    return 'Bac in about $count weeks';
  }

  @override
  String bacCountdownDays(int count) {
    return 'Bac in $count days';
  }

  @override
  String get bacReadinessTitle => 'How ready you are';

  @override
  String get bacReadinessHint =>
      'Cards you know well and lessons done, chapter by chapter.';

  @override
  String get bacSubjectSvt => 'Natural sciences';

  @override
  String get bacSubjectMath => 'Maths';

  @override
  String get bacSubjectPhys => 'Physics & chemistry';

  @override
  String bacCoef(int count) {
    return 'coef. $count';
  }

  @override
  String get weekFreezeUsed => 'A week freeze kept your weeks in a row.';

  @override
  String get blockAnswer => 'Answer';

  @override
  String get showAnswer => 'Show the answer';

  @override
  String get bacOtherStreamsSoon => 'Other streams are coming soon.';

  @override
  String get examModeStep => 'Question by question';

  @override
  String get examModeStepHint =>
      'One question per screen, timed by its points. Time you save carries over.';

  @override
  String get examModeFull => 'Full paper (real bac)';

  @override
  String examQuestionOf(int n, int total) {
    return 'Question $n of $total';
  }

  @override
  String get examExerciseText => 'Exercise text';

  @override
  String get examSkip => 'Skip';

  @override
  String get examNext => 'Next';

  @override
  String get examQuestionTimeUp => 'Time\'s up for this question - next one.';

  @override
  String examTimeSaved(String time) {
    return '+$time saved';
  }

  @override
  String examTotalLeft(String time) {
    return 'Total $time';
  }

  @override
  String get examSummaryTitle => 'Paper finished';

  @override
  String examSummaryLine(int done, int skipped, int late) {
    return '$done answered · $skipped skipped · $late out of time';
  }

  @override
  String get examCorrectNow => 'Correct my answers';

  @override
  String get clipLabel => 'Short clip, no sound';

  @override
  String get clipPlay => 'Play';

  @override
  String get clipPause => 'Pause';

  @override
  String get clipReplay => 'Replay';

  @override
  String get techOptionTitle => 'Choose your technology option';

  @override
  String get techOptionBody =>
      'You will see the lessons of your option. You can change it later in your profile.';

  @override
  String get techOptionLabel => 'Technology option';

  @override
  String get techOptionFailed =>
      'Not saved. Check your connection and try again.';

  @override
  String get techCivil => 'Civil engineering';

  @override
  String get techElectrical => 'Electrical engineering';

  @override
  String get techMechanical => 'Mechanical engineering';

  @override
  String get techProcess => 'Process engineering';

  @override
  String get rateOnPlay => 'Rate Fhemt on Google Play';
}
