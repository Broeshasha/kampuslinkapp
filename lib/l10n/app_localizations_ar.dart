// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appTitle => 'فهمت';

  @override
  String get practiceTitle => 'تمارين';

  @override
  String get examsTitle => 'امتحانات تجريبية';

  @override
  String practiceCount(int count) {
    return '$count تمارين';
  }

  @override
  String examCount(int count) {
    return '$count مواضيع';
  }

  @override
  String get assessNotDownloaded =>
      'لم يتم التنزيل بعد. اتصل بالإنترنت ثم اسحب للأسفل للتحديث.';

  @override
  String exerciseNumber(int n) {
    return 'التمرين $n';
  }

  @override
  String get practiceNextPart => 'السؤال التالي';

  @override
  String get practiceRate => 'كيف كان أداؤك؟';

  @override
  String get rateGotIt => 'فهمت';

  @override
  String get ratePartly => 'جزئيًا';

  @override
  String get rateMissed => 'لم أفهم';

  @override
  String get practiceHint => 'تلميح';

  @override
  String practiceHintCount(int n, int total) {
    return 'تلميح $n/$total';
  }

  @override
  String get practiceShowSolution => 'عرض الحل';

  @override
  String get practiceSolution => 'الحل';

  @override
  String get practiceAnswer => 'الإجابة';

  @override
  String examMeta(int minutes, String points) {
    return '$minutes دقيقة · $points نقطة';
  }

  @override
  String get examOnPaper =>
      'اكتب إجاباتك على الورق. يعرض التطبيق نص الأسئلة فقط، ويظهر التصحيح عند الانتهاء.';

  @override
  String get examStart => 'ابدأ';

  @override
  String examBest(String score) {
    return 'الأفضل $score/20';
  }

  @override
  String get examResume => 'متابعة';

  @override
  String get examCorrection => 'التصحيح';

  @override
  String get examTenMinutes => 'بقيت 10 دقائق';

  @override
  String get examTimeUp => 'انتهى الوقت. إليك التصحيح.';

  @override
  String get examKeepGoing => 'واصل';

  @override
  String get examFinish => 'إنهاء';

  @override
  String get examFinishConfirm => 'إنهاء الامتحان الآن؟ سيظهر التصحيح.';

  @override
  String get examQuitTitle => 'مغادرة الامتحان؟';

  @override
  String get examQuitBody => 'إذا غادرت الآن، ستُسجَّل هذه المحاولة كمتروكة.';

  @override
  String get examQuit => 'مغادرة';

  @override
  String examTotal(String total, String max) {
    return 'المجموع: $total / $max';
  }

  @override
  String examOn20(String score) {
    return '$score / 20';
  }

  @override
  String examPoints(String points) {
    return '$points ن';
  }

  @override
  String get examMarking => 'سلم التنقيط';

  @override
  String get examYourPoints => 'نقاطك';

  @override
  String get contentNotSupported =>
      'هذا الجزء يحتاج إلى إصدار أحدث من التطبيق.';

  @override
  String get updateAvailable => 'نسخة جديدة من فهمت جاهزة.';

  @override
  String get webStorageWarning =>
      'قد تضيع التنزيلات عند إغلاق المتصفح. استخدم تطبيق الهاتف.';

  @override
  String get studyLevelTitle => 'سنتي وسداسيي';

  @override
  String studyLevelValue(String year, int number) {
    return '$year · السداسي $number';
  }

  @override
  String get studyLevelChange => 'تغيير';

  @override
  String get studyLevelYear => 'السنة';

  @override
  String get studyLevelSemester => 'السداسي';

  @override
  String get studyLevelSaved => 'تم الحفظ. يجري تحديث مقاييسك.';

  @override
  String get studyLevelPending =>
      'تم الحفظ على هذا الهاتف، وسيُرسل عند الاتصال.';

  @override
  String get semesterBannerText => 'أنهيت السداسي؟ غيّره من هنا';

  @override
  String get codeCopy => 'نسخ';

  @override
  String get codeCopied => 'تم نسخ الكود';

  @override
  String get codeResult => 'النتيجة';

  @override
  String get diagramUnavailable => 'الرسم غير متاح';

  @override
  String get zoomFigure => 'تكبير';

  @override
  String get resumeTitle => 'تابع من حيث توقفت';

  @override
  String get reasonWrongAnswer => 'إجابة خاطئة';

  @override
  String get reasonTypo => 'خطأ مطبعي';

  @override
  String get reasonUnclear => 'غير واضح';

  @override
  String get reasonTranslation => 'مشكلة في الترجمة';

  @override
  String get semesterPick => 'في أي سداسي أنت؟';

  @override
  String get semesterPinnedHelp =>
      'السداسيات التي ما زلت تتابعها (ديون، استدراك):';

  @override
  String get semesterNone => 'اختر سداسيك الحالي';

  @override
  String semesterCurrent(int number) {
    return 'السداسي الحالي: S$number';
  }

  @override
  String semesterPinned(String list) {
    return 'تتابع أيضًا: $list';
  }

  @override
  String get semesterNewHint => 'سداسي جديد؟ تأكد أن اختيارك صحيح.';

  @override
  String get semesterUpdate => 'تحديث';

  @override
  String semesterThis(int number) {
    return 'هذا السداسي · S$number';
  }

  @override
  String semesterStillFollowing(int number) {
    return 'S$number · ما زلت تتابعه';
  }

  @override
  String get semesterPrevious => 'السداسيات السابقة';

  @override
  String yearQuestionTitle(String year) {
    return 'هل نجحت في سنتك ($year)؟';
  }

  @override
  String get yearPassed => 'نجحت';

  @override
  String get yearPassedDebts => 'نجحت بديون';

  @override
  String get yearRepeat => 'أعيد السنة';

  @override
  String get yearThanks => 'تم الحفظ. يجري تحديث مقاييسك.';

  @override
  String get previewTitle => 'معاينة المسودات';

  @override
  String get previewDrafts => 'معاينة المسودات';

  @override
  String get previewDraftsHelp =>
      'للمشرفين فقط: رؤية الدروس والسلاسل قبل النشر.';

  @override
  String get draftBadge => 'مسودة';

  @override
  String get kindMystery => 'لغز';

  @override
  String get kindExplainer => 'شرح';

  @override
  String get kindQuizChain => 'سلسلة أسئلة';

  @override
  String clueCount(int n, int total) {
    return 'دليل $n/$total';
  }

  @override
  String stepCount(int n, int total) {
    return 'خطوة $n/$total';
  }

  @override
  String get whyExam => 'لماذا هذا مهم للامتحان';

  @override
  String get nextCase => 'التالي';

  @override
  String get reportMistake => 'الإبلاغ عن خطأ';

  @override
  String get caseSaved => 'محفوظ';

  @override
  String get shuffleFeed => 'خلط المنشورات';

  @override
  String get feedAllModules => 'الكل';

  @override
  String get learnThis => 'تعلّم هذا';

  @override
  String get downloadsTitle => 'التنزيلات';

  @override
  String downloadsOnPhone(String size) {
    return 'على هذا الهاتف: $size';
  }

  @override
  String downloadsLastUpdate(String date) {
    return 'آخر تحديث: $date';
  }

  @override
  String get downloadsNever => 'لم يتم التحديث بعد';

  @override
  String get downloadNow => 'نزّل الآن';

  @override
  String get downloadPause => 'إيقاف مؤقت';

  @override
  String get downloadsPaused => 'متوقف مؤقتًا. اضغط نزّل الآن للمتابعة.';

  @override
  String get downloadsMobileData =>
      'يعمل ببيانات الهاتف. يتم التحقق من التحديثات مرة واحدة في اليوم.';

  @override
  String get downloadFirstTitle => 'نزّل دروسك';

  @override
  String downloadFirstBody(String size) {
    return 'حوالي $size لكل وحداتك، مرة واحدة. بعدها يعمل كل شيء بدون إنترنت.';
  }

  @override
  String get downloadContinue => 'متابعة';

  @override
  String get downloadLater => 'لاحقًا';

  @override
  String get swipeForMore => 'اسحب لرؤية المزيد';

  @override
  String get quickRight => 'إجابة صحيحة!';

  @override
  String get quickWrong => 'ليس تمامًا. الإجابة الصحيحة بالأخضر.';

  @override
  String get dlRunCheck => 'فحص التنزيل';

  @override
  String get dlOffline =>
      'لا يوجد إنترنت. ما وصل يبقى على هاتفك، ونكمل عند عودة الاتصال.';

  @override
  String get dlTimeout =>
      'تأخر الخادم كثيرًا. اضغط إعادة المحاولة: نكمل من حيث توقف.';

  @override
  String get dlServer =>
      'حدثت مشكلة في الخادم أثناء إرسال هذا المقياس. أعد المحاولة بعد لحظة.';

  @override
  String get dlStorage =>
      'لا توجد مساحة كافية في الهاتف أو المتصفح (أو التخزين محظور). حرر مساحة ثم أعد المحاولة.';

  @override
  String get dlDatabase =>
      'فشل الحفظ على هذا الجهاز. أعد المحاولة، وإذا تكرر أرسل لنا التفاصيل.';

  @override
  String get dlUnknown =>
      'توقف التنزيل. أعد المحاولة، وإذا تكرر أرسل لنا التفاصيل.';

  @override
  String get dlDetails => 'التفاصيل';

  @override
  String get dlCopy => 'نسخ';

  @override
  String get dlCopied => 'تم النسخ';

  @override
  String dlDownloadingLessons(int done, int total) {
    return 'جارٍ تنزيل $done / $total دروس';
  }

  @override
  String get langDownloading => 'جارٍ تنزيل هذه اللغة للدرس…';

  @override
  String get splashTagline => 'ادرس بذكاء، حتى دون إنترنت.';

  @override
  String get languageLabel => 'اللغة';

  @override
  String get languageNameAr => 'العربية';

  @override
  String get languageNameFr => 'Français';

  @override
  String get languageNameEn => 'English';

  @override
  String get tabHome => 'الرئيسية';

  @override
  String get tabModules => 'المقاييس';

  @override
  String get tabProfile => 'حسابي';

  @override
  String get comingSoon => 'قريبًا';

  @override
  String get modulesPlaceholder => 'مقاييسك، دروسك، مكتبتك والدردشة';

  @override
  String get profilePlaceholder => 'حسابك، لغتك وتذكيراتك';

  @override
  String get errorTitle => 'حدث خطأ ما';

  @override
  String get errorOffline => 'أنت غير متصل. اتصل بالإنترنت وحاول مجددًا.';

  @override
  String get errorSession => 'انتهت جلستك. يرجى تسجيل الدخول من جديد.';

  @override
  String get errorForbidden => 'ليس لديك صلاحية الوصول إلى هذا.';

  @override
  String get errorNotFound => 'هذا المحتوى لم يعد متاحًا.';

  @override
  String get errorRateLimited => 'تمهّل قليلًا وحاول بعد دقيقة.';

  @override
  String get errorServer => 'حدثت مشكلة في الخادم. حاول بعد لحظات.';

  @override
  String get errorServerBusyTitle => 'الخادم مشغول حالياً';

  @override
  String get errorServerBusyBody =>
      'لا توجد أي مشكلة في هاتفك. سنواصل المحاولة تلقائياً.';

  @override
  String get errorUnknown => 'حدث أمر غير متوقع. حاول مجددًا.';

  @override
  String get retry => 'إعادة المحاولة';

  @override
  String get loading => 'جارٍ التحميل…';

  @override
  String get offlineBanner => 'غير متصل · تشاهد ما هو محفوظ على هاتفك';

  @override
  String semesterLabel(int number) {
    return 'السداسي $number';
  }

  @override
  String lessonsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count درس',
      many: '$count درسًا',
      few: '$count دروس',
      two: 'درسان',
      one: 'درس واحد',
      zero: 'لا دروس بعد',
    );
    return '$_temp0';
  }

  @override
  String get signInToSeeModules => 'سجّل الدخول لتحميل مقاييسك';

  @override
  String get continueWithGoogle => 'المتابعة باستخدام Google';

  @override
  String get noModulesTitle => 'لا توجد مقاييس بعد';

  @override
  String get noModulesOffline => 'اتصل بالإنترنت مرة واحدة لتحميل مقاييسك.';

  @override
  String get noModulesOnline => 'لم نجد مقاييس لسنتك بعد.';

  @override
  String get syncing => 'جارٍ المزامنة…';

  @override
  String get synced => 'تمت المزامنة';

  @override
  String get signOut => 'تسجيل الخروج';

  @override
  String signedInAs(String email) {
    return 'مسجّل باسم $email';
  }

  @override
  String get onboardingNext => 'التالي';

  @override
  String get onboardingSignInTitle => 'احفظ تقدّمك';

  @override
  String get onboardingSignInBody =>
      'سجّل الدخول بحساب Google للحفاظ على سلسلتك وبطاقاتك وملاحظاتك على كل هواتفك.';

  @override
  String get onboardingStudiesTitle => 'دراستك';

  @override
  String get studiesPilot => 'هندسة المناجم · L2';

  @override
  String get studiesComingSoon => 'تخصصات أخرى قريبًا';

  @override
  String get studiesNotifyMe => 'أعلمني';

  @override
  String get universityLabel => 'الجامعة';

  @override
  String get chooseUniversity => 'اختر جامعتك';

  @override
  String get usernameLabel => 'اسم المستخدم';

  @override
  String get usernameHelp => 'من 3 إلى 20 حرفًا: a–z أو 0–9 أو _ أو .';

  @override
  String get usernameTaken => 'اسم المستخدم هذا مأخوذ';

  @override
  String studyGoalLabel(int minutes) {
    return 'هدف الدراسة اليومي: $minutes دقيقة';
  }

  @override
  String get remindersLabel => 'ذكّرني بالمراجعة';

  @override
  String reminderTime(String time) {
    return 'في $time';
  }

  @override
  String get onboardingFinishStudies => 'تحميل مقاييسي';

  @override
  String get downloadTitle => 'جارٍ تحميل مقاييسك';

  @override
  String downloadProgress(int done, int total) {
    return '$done من $total جاهزة';
  }

  @override
  String get downloadNoContent => 'الدروس قريبًا';

  @override
  String get downloadReady => 'جاهز';

  @override
  String get downloadSkip => 'المتابعة في الخلفية';

  @override
  String get startLearning => 'ابدأ التعلم';

  @override
  String get blockDefinition => 'تعريف';

  @override
  String get blockExample => 'مثال';

  @override
  String get blockNote => 'ملاحظة';

  @override
  String get blockApplication => 'تطبيق';

  @override
  String get blockDiagram => 'مخطط';

  @override
  String get blockDescription => 'الوصف';

  @override
  String figureLabel(int number) {
    return 'الشكل $number';
  }

  @override
  String get readerTextSize => 'حجم النص';

  @override
  String get moduleLessons => 'الدروس';

  @override
  String get moduleLibrary => 'المكتبة';

  @override
  String chapterLabel(int number) {
    return 'الفصل $number';
  }

  @override
  String minutesShort(int minutes) {
    return '$minutes د';
  }

  @override
  String get moduleNotDownloaded => 'لم يتم تنزيل هذه الوحدة بعد';

  @override
  String get downloadModule => 'تنزيل';

  @override
  String get moduleNoLessons => 'لا توجد دروس لهذه الوحدة بعد. ستصل قريبًا.';

  @override
  String get moduleUpdateAvailable => 'محتوى جديد متوفر';

  @override
  String get updateAction => 'تحديث';

  @override
  String get needInternetToDownload => 'اتصل بالإنترنت لتنزيلها.';

  @override
  String get libraryEmpty => 'لا توجد ملفات بعد';

  @override
  String resourceType(String type) {
    String _temp0 = intl.Intl.selectLogic(type, {
      'cours': 'محاضرات',
      'td': 'أعمال موجهة',
      'tp': 'أعمال تطبيقية',
      'textbook': 'كتاب',
      'exercices_corriges': 'تمارين محلولة',
      'exam': 'امتحانات',
      'notes': 'ملاحظات',
      'memoire': 'مذكرات',
      'other': 'ملفات أخرى',
    });
    return '$_temp0';
  }

  @override
  String trustLabel(String label) {
    String _temp0 = intl.Intl.selectLogic(label, {
      'official': 'رسمي',
      'verified': 'موثّق',
      'other': 'طالب',
    });
    return '$_temp0';
  }

  @override
  String get backToWhereYouStopped => 'العودة إلى حيث توقفت';

  @override
  String get markAsDone => 'تحديد كمكتمل';

  @override
  String get lessonDone => 'مكتمل';

  @override
  String get nextLesson => 'الدرس التالي';

  @override
  String get backToModule => 'العودة إلى الوحدة';

  @override
  String get lessonLanguage => 'لغة الدرس';

  @override
  String get lessonNotFound => 'هذا الدرس لم يعد على هاتفك.';

  @override
  String get needInternetForFile =>
      'تُفتح الملفات عبر الإنترنت حاليًا. اتصل بالإنترنت.';

  @override
  String get fileOpenFailed => 'تعذّر فتح هذا الملف.';

  @override
  String get feedEmptyTitle => 'لا شيء للمراجعة بعد';

  @override
  String get feedEmptyBody => 'نزّل وحدة وستظهر بطاقاتها هنا.';

  @override
  String get openModules => 'افتح وحداتي';

  @override
  String get feedDoneTitle => 'انتهيت الآن';

  @override
  String feedDoneNext(String time) {
    return 'البطاقات التالية في $time';
  }

  @override
  String get feedDoneNoMore => 'اقرأ درسًا لفتح بطاقات جديدة.';

  @override
  String get practiseAhead => 'تدرّب مسبقًا';

  @override
  String get tapToFlip => 'المس لرؤية الإجابة';

  @override
  String get knewIt => 'عرفتها';

  @override
  String get again => 'مرة أخرى';

  @override
  String get continueLabel => 'تابع';

  @override
  String get streakLabel => 'أيام متتالية';

  @override
  String get xpLabel => 'نقاط';

  @override
  String todayMinutes(int done, int goal) {
    return '$done / $goal د اليوم';
  }

  @override
  String get likeLabel => 'إعجاب';

  @override
  String get saveLabel => 'حفظ';

  @override
  String get quizTitle => 'اختبار';

  @override
  String get takeQuiz => 'ابدأ الاختبار';

  @override
  String questionOf(int n, int total) {
    return 'السؤال $n من $total';
  }

  @override
  String get quizCorrect => 'صحيح!';

  @override
  String get quizWrong => 'ليس تمامًا';

  @override
  String get quizNext => 'التالي';

  @override
  String get quizSeeResults => 'عرض النتائج';

  @override
  String quizScore(int correct, int total) {
    return '$correct / $total إجابات صحيحة';
  }

  @override
  String get quizCardsBack => 'عادت بطاقات هذا الدرس إلى قائمتك.';

  @override
  String get quizFinish => 'إنهاء';

  @override
  String get quizNoQuestions => 'لا توجد أسئلة لهذا الدرس بعد.';

  @override
  String get trueLabel => 'صح';

  @override
  String get falseLabel => 'خطأ';

  @override
  String get noteIntuition => 'ببساطة';

  @override
  String get noteMistake => 'خطأ شائع';

  @override
  String get noteExamTip => 'نصيحة للامتحان';

  @override
  String get noteRemember => 'تذكّر';

  @override
  String get settingsTitle => 'الإعدادات';

  @override
  String get themeLabel => 'المظهر';

  @override
  String get themeSystem => 'حسب النظام';

  @override
  String get themeLight => 'فاتح';

  @override
  String get themeDark => 'داكن';

  @override
  String get minutesStudied => 'دقائق الدراسة';

  @override
  String get lessonsDoneLabel => 'الدروس المكتملة';

  @override
  String get savedCards => 'البطاقات المحفوظة';

  @override
  String get savedCardsEmpty => 'المس علامة الحفظ على بطاقة لتحتفظ بها هنا.';

  @override
  String get allSynced => 'كل شيء متزامن';

  @override
  String pendingSync(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تغيير بانتظار المزامنة',
      many: '$count تغييرًا بانتظار المزامنة',
      few: '$count تغييرات بانتظار المزامنة',
      two: 'تغييران بانتظار المزامنة',
      one: 'تغيير واحد بانتظار المزامنة',
    );
    return '$_temp0';
  }

  @override
  String get aboutTitle => 'حول التطبيق';

  @override
  String get sendFeedback => 'أرسل ملاحظاتك';

  @override
  String appVersion(String version) {
    return 'الإصدار $version';
  }

  @override
  String get deleteAccount => 'حذف حسابي';

  @override
  String get deleteAccountTitle => 'حذف حسابك؟';

  @override
  String get deleteAccountBody =>
      'يُحذف ملفك وتقدّمك وسلسلتك ونقاطك ورسائلك من خوادمنا، ويُمسح هذا الهاتف. لا يمكن التراجع عن ذلك.';

  @override
  String get deleteAccountCheck => 'أفهم أنه لا يمكن التراجع';

  @override
  String get deleteAccountConfirm => 'احذف كل شيء';

  @override
  String get deleteAccountDone => 'تم حذف حسابك.';

  @override
  String get chatTitle => 'الدردشة';

  @override
  String get chatEmpty => 'لا توجد رسائل بعد. سلّم على زملائك!';

  @override
  String get chatHint => 'اكتب رسالة';

  @override
  String get chatSend => 'إرسال';

  @override
  String get chatSending => 'جارٍ الإرسال...';

  @override
  String get chatFailed => 'لم تُرسل. المس لإعادة المحاولة.';

  @override
  String get chatTranslated => 'مترجمة';

  @override
  String get chatShowOriginal => 'عرض الأصل';

  @override
  String get chatShowTranslation => 'عرض الترجمة';

  @override
  String get chatTranslating => 'جارٍ الترجمة...';

  @override
  String get chatReport => 'إبلاغ';

  @override
  String chatBlock(String name) {
    return 'حظر @$name';
  }

  @override
  String get chatDelete => 'حذف';

  @override
  String get reportTitle => 'الإبلاغ عن هذه الرسالة';

  @override
  String get reportSpam => 'رسائل مزعجة';

  @override
  String get reportHarassment => 'تحرش أو شتائم';

  @override
  String get reportWrong => 'معلومة خاطئة';

  @override
  String get reportOther => 'شيء آخر';

  @override
  String get reportDetails => 'تفاصيل (اختياري)';

  @override
  String get reportSend => 'إرسال البلاغ';

  @override
  String get reportThanks => 'شكرًا. سنراجع ذلك.';

  @override
  String blockConfirmTitle(String name) {
    return 'حظر @$name؟';
  }

  @override
  String get blockConfirmBody => 'لن يرى أحدكما رسائل الآخر بعد الآن.';

  @override
  String blockDone(String name) {
    return 'تم حظر @$name.';
  }

  @override
  String get updateTitle => 'نسخة جديدة جاهزة';

  @override
  String get updateBody =>
      'نسخة جديدة من فهمت جاهزة. حدّث التطبيق لتواصل اللعب.';

  @override
  String get caseLabel => 'قضية';

  @override
  String get demoBadge => 'تجريبي';

  @override
  String get continueCase => 'تابع القضية';

  @override
  String get roleHook => 'القضية';

  @override
  String get roleClue => 'دليل';

  @override
  String get roleStep => 'خطوة';

  @override
  String get roleCommit => 'تخمينك';

  @override
  String get roleReveal => 'الإجابة';

  @override
  String get roleQuiz => 'تحقّق سريع';

  @override
  String get roleTakeaway => 'تذكّر هذا';

  @override
  String get lockGuess => 'أثبّت اختياري';

  @override
  String get lockGuessFirst => 'ثبّت تخمينًا قبل رؤية الإجابة';

  @override
  String get guessRight => 'تخمين صحيح!';

  @override
  String get guessWrong => 'ليس هذه المرة. إليك السبب:';

  @override
  String get swipeHint => 'اسحب لرؤية الإجابة';

  @override
  String get caseDone => 'تم حل القضية';

  @override
  String get reminderStepTitle => 'متى تريد أن تراجع؟';

  @override
  String get reminderStepBody =>
      'اختر وقتاً وأياماً. سنرسل لك تذكيراً قصيراً في ذلك الوقت: 10 دقائق تكفي. اضغط «ليس الآن» إذا كنت مشغولاً، وإذا تجاهلت عدة تذكيرات سنتوقف من تلقاء أنفسنا.';

  @override
  String get reminderTimeLabel => 'وقت المراجعة';

  @override
  String get reminderDaysLabel => 'الأيام';

  @override
  String get reminderAllow => 'السماح بالإشعارات';

  @override
  String get reminderSkip => 'تخطي';

  @override
  String get remindersTitle => 'تذكيرات المراجعة';

  @override
  String get remindersOff => 'متوقفة';

  @override
  String get remindersStoppedNote =>
      'توقفت بعد تجاهل عدة تذكيرات. فعّلها من جديد للبدء.';

  @override
  String get remindersPausedNote =>
      'متوقفة مؤقتاً لبضعة أيام بعد تجاهل تذكيرين.';

  @override
  String get remindersDeniedHint =>
      'إشعارات فهمت محظورة. لتلقي التذكيرات افتح الإعدادات > التطبيقات > فهمت > الإشعارات وفعّلها.';

  @override
  String get reviewTitle => 'مراجعة 10 دقائق';

  @override
  String reviewTimeLeft(int minutes) {
    return '$minutes د';
  }

  @override
  String get reviewDoneTitle => 'انتهت الجلسة!';

  @override
  String reviewDoneBody(int count) {
    return 'راجعت $count بطاقة. إلى اللقاء!';
  }

  @override
  String get reviewEmpty => 'لا شيء للمراجعة الآن.';

  @override
  String get reviewBackHome => 'العودة إلى الرئيسية';

  @override
  String get studiesSpecialityLabel => 'التخصص';

  @override
  String get studiesChooseSpeciality => 'اختر تخصصك وسنتك';

  @override
  String get studiesNotListed => 'تخصصي غير موجود في القائمة';

  @override
  String get studiesNotOffered =>
      'هذا التخصص أو هذه السنة غير متاحة بعد. اختر غيرها.';

  @override
  String get waitlistTitle => 'ما التخصص الذي تدرسه؟';

  @override
  String get waitlistOther => 'آخر (اكتبه)';

  @override
  String get waitlistSpecialityText => 'اسم التخصص';

  @override
  String get waitlistYear => 'السنة (اختياري)';

  @override
  String get waitlistJoin => 'أخبرني عندما يصبح جاهزاً';

  @override
  String get comingSoonTitle => 'قريباً';

  @override
  String comingSoonBody(String name) {
    return 'سنخبرك فور توفر $name على فهمت.';
  }

  @override
  String get comingSoonBodyGeneric => 'سنخبرك فور توفر تخصصك على فهمت.';

  @override
  String get comingSoonChange => 'اختر تخصصاً آخر';

  @override
  String get myStudiesTitle => 'دراستي';

  @override
  String get myStudiesSaved => 'تم الحفظ. يتم تنزيل وحداتك الجديدة.';

  @override
  String get myStudiesOffline => 'اتصل بالإنترنت لتغيير دراستك.';

  @override
  String remindersNext(String when) {
    return 'التذكير القادم: $when';
  }

  @override
  String get remindersNextNone =>
      'لا يوجد تذكير مبرمج حالياً (لا تذكير في يوم راجعت فيه).';

  @override
  String get remindersBatteryTip =>
      'التذكير متأخر أو لا يصل؟ اجعل فهمت بدون قيود: الإعدادات > التطبيقات > فهمت > البطارية.';

  @override
  String get shareApp => 'شارك فهمت';

  @override
  String get shareAppHint => 'ادعُ زملاءك';

  @override
  String get shareMessage =>
      'أراجع للباك مع فهمت: 10 دقائق في اليوم، حتى بدون إنترنت. انضم إليّ!';

  @override
  String get shareCopy => 'نسخ الرابط';

  @override
  String get shareCopied => 'تم نسخ الرابط';

  @override
  String get shopTitle => 'المتجر';

  @override
  String get shopHint =>
      'اربح نقاط الخبرة (XP) بالدراسة وأنفقها هنا. لا شيء هنا يُشترى بالمال.';

  @override
  String get shopBuy => 'شراء';

  @override
  String get shopUse => 'استخدام';

  @override
  String get shopInUse => 'قيد الاستخدام';

  @override
  String shopHave(int count, int max) {
    return 'لديك $count من $max';
  }

  @override
  String get shopMax => 'بلغت الحد الأقصى';

  @override
  String get shopNotEnough => 'ليس لديك نقاط XP كافية بعد';

  @override
  String get shopEmpty => 'المتجر فارغ حالياً.';

  @override
  String get shopOffline => 'اتصل بالإنترنت لاستخدام المتجر.';

  @override
  String get shopBought => 'تم!';

  @override
  String get feedShare => 'مشاركة';

  @override
  String get feedMore => 'المزيد';

  @override
  String get legalTerms => 'شروط الاستخدام';

  @override
  String get legalPrivacy => 'سياسة الخصوصية';

  @override
  String get legalAgree =>
      'بالمتابعة، أنت توافق على شروط الاستخدام وسياسة الخصوصية.';

  @override
  String get trackQuestion => 'ماذا تدرس؟';

  @override
  String get trackUniversity => 'الجامعة';

  @override
  String get trackBac => 'البكالوريا (السنة الثالثة ثانوي)';

  @override
  String get bacStreamLabel => 'شعبتك';

  @override
  String get bacComingSoon => 'قريبًا';

  @override
  String get bacNotifyMe => 'أعلمني';

  @override
  String get bacNotified => 'سنعلمك عند افتتاحها.';

  @override
  String get bacYearLabel => 'السنة';

  @override
  String get wilayaLabel => 'ولايتك';

  @override
  String get wilayaWhy => 'لمسابقات الولايات. لا تظهر أبدًا للتلاميذ الآخرين.';

  @override
  String get wilayaRequired => 'اختر ولايتك';

  @override
  String get bacConsent =>
      'إذا كان عمرك أقل من 18 سنة، فإن أحد الوالدين أو الولي يوافق على استخدامك لـ فهمت.';

  @override
  String get bacStart => 'ابدأ';

  @override
  String bacBadge(int year) {
    return 'بكالوريا $year';
  }

  @override
  String get missionTitle => 'مهمة اليوم';

  @override
  String missionCards(int count) {
    return 'راجع $count بطاقات';
  }

  @override
  String missionCardsProgress(int done, int total) {
    return '$done من $total بطاقات';
  }

  @override
  String get missionLesson => 'اقرأ جزءًا من درس';

  @override
  String get missionQuiz => 'أجب عن 3 أسئلة';

  @override
  String get missionNothing => 'حمّل موادك لتحصل على مهمة.';

  @override
  String get missionGo => 'ابدأ';

  @override
  String get missionDoneTitle => 'أنجزت المهمة';

  @override
  String missionDoneDay(int count) {
    return 'اليوم $count هذا الأسبوع. خطوات صغيرة كل يوم أفضل من سهر طويل.';
  }

  @override
  String weekGoalLabel(int days, int goal) {
    return 'هدف الأسبوع: $days من $goal أيام';
  }

  @override
  String weekReached(int count) {
    return '$count أيام هذا الأسبوع. أنت تصبح شخصًا يدرس كل يوم.';
  }

  @override
  String get weekFreshStart => 'أسبوع جديد، بداية جديدة.';

  @override
  String get weeksInRowLabel => 'أسابيع متتالية';

  @override
  String get whyTitle => 'ما الذي يهمك أكثر؟';

  @override
  String get whyBody => 'اختر 1 أو 2. يبقى هذا على هاتفك ولا يراه أحد غيرك.';

  @override
  String get whyValueFamily => 'عائلتي';

  @override
  String get whyValueFutureJob => 'مهنتي المستقبلية';

  @override
  String get whyValueFaith => 'إيماني';

  @override
  String get whyValueProveMyself => 'أن أثبت ذلك لنفسي';

  @override
  String get whyValueScholarship => 'منحة دراسية';

  @override
  String get whyValueOther => 'شيء آخر';

  @override
  String get whyTextHint => 'بكلماتك (اختياري)';

  @override
  String get whyShownTitle => 'سببك';

  @override
  String get howTitle => 'كيف تدرس مع فهمت';

  @override
  String get how1 => 'جلسات قصيرة كل يوم أفضل من ليالٍ طويلة قبل الامتحان.';

  @override
  String get how2 => 'تعود البطاقات قبل أن تنساها مباشرة.';

  @override
  String get how3 => 'الأخطاء هي طريقة نمو الذاكرة.';

  @override
  String get motNext => 'التالي';

  @override
  String get motSkip => 'تخطّ';

  @override
  String get motStart => 'هيا بنا';

  @override
  String get anchorTitle => 'متى ستدرس كل يوم؟';

  @override
  String get anchorAfterSchool => 'بعد المدرسة';

  @override
  String get anchorAfterMaghrib => 'بعد المغرب';

  @override
  String get anchorAfterIsha => 'بعد العشاء (الصلاة)';

  @override
  String get anchorAfterDinner => 'بعد العشاء';

  @override
  String get anchorBeforeSleep => 'قبل النوم';

  @override
  String get anchorCustom => 'اختر وقتًا';

  @override
  String get weekTileLabel => 'أيام هذا الأسبوع';

  @override
  String bacCountdownWeeks(int count) {
    return 'البكالوريا بعد حوالي $count أسبوعًا';
  }

  @override
  String bacCountdownDays(int count) {
    return 'البكالوريا بعد $count يومًا';
  }

  @override
  String get bacReadinessTitle => 'مدى استعدادك';

  @override
  String get bacReadinessHint =>
      'البطاقات التي تتقنها والدروس المنجزة، فصلًا بفصل.';

  @override
  String get bacSubjectSvt => 'علوم الطبيعة والحياة';

  @override
  String get bacSubjectMath => 'الرياضيات';

  @override
  String get bacSubjectPhys => 'العلوم الفيزيائية';

  @override
  String bacCoef(int count) {
    return 'المعامل $count';
  }

  @override
  String get weekFreezeUsed => 'حافظ تجميد الأسبوع على أسابيعك المتتالية.';

  @override
  String get blockAnswer => 'الإجابة';

  @override
  String get showAnswer => 'أظهر الإجابة';

  @override
  String get bacOtherStreamsSoon => 'الشعب الأخرى قريبًا.';

  @override
  String get examModeStep => 'سؤالًا بسؤال';

  @override
  String get examModeStepHint =>
      'سؤال واحد في كل شاشة، بوقت حسب نقاطه. الوقت الذي توفّره يُضاف إلى الأسئلة التالية.';

  @override
  String get examModeFull => 'الموضوع كاملًا (مثل البكالوريا)';

  @override
  String examQuestionOf(int n, int total) {
    return 'السؤال $n من $total';
  }

  @override
  String get examExerciseText => 'نص التمرين';

  @override
  String get examSkip => 'تخطّ';

  @override
  String get examNext => 'التالي';

  @override
  String get examQuestionTimeUp => 'انتهى وقت هذا السؤال - ننتقل إلى التالي.';

  @override
  String examTimeSaved(String time) {
    return '+$time موفَّر';
  }

  @override
  String examTotalLeft(String time) {
    return 'المجموع $time';
  }

  @override
  String get examSummaryTitle => 'انتهى الموضوع';

  @override
  String examSummaryLine(int done, int skipped, int late) {
    return '$done مُجاب · $skipped متخطّى · $late انتهى وقته';
  }

  @override
  String get examCorrectNow => 'صحّح إجاباتي';

  @override
  String get clipLabel => 'مقطع قصير بلا صوت';

  @override
  String get clipPlay => 'تشغيل';

  @override
  String get clipPause => 'إيقاف مؤقت';

  @override
  String get clipReplay => 'إعادة';

  @override
  String get techOptionTitle => 'اختر خيارك في التكنولوجيا';

  @override
  String get techOptionBody =>
      'سنعرض لك دروس خيارك فقط. يمكنك تغييره لاحقًا من ملفك.';

  @override
  String get techOptionLabel => 'خيار التكنولوجيا';

  @override
  String get techOptionFailed =>
      'لم يُحفظ الاختيار. تحقّق من الإنترنت وحاول مرة أخرى.';

  @override
  String get techCivil => 'الهندسة المدنية';

  @override
  String get techElectrical => 'الهندسة الكهربائية';

  @override
  String get techMechanical => 'الهندسة الميكانيكية';

  @override
  String get techProcess => 'هندسة الطرائق';

  @override
  String get rateOnPlay => 'قيّم Fhemt على Google Play';
}
