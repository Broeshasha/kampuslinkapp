import 'package:flutter/widgets.dart';

import 'buddy_strings.dart' show BuddyStrings;

/// Texts of Study Notes and Following (docs/claude/HANDOVER_SOCIAL.md).
/// ar / fr / en.
class NotesStrings {
  const NotesStrings(this.lang);

  final String lang;

  static NotesStrings of(BuildContext context) => NotesStrings(BuddyStrings.of(context).lang);

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };
  static String nick(String n) => BuddyStrings.nick(n);

  // ------------------------------------------------------------ rules (once)
  // TODO(native-check): "Before your first photo"
  String get rulesTitle => _t('قبل أول صورة لك', 'Avant ta première photo', 'Before your first photo');
  // TODO(native-check): "Only your own notes and your own desk."
  String get ruleMine => _t('ملخصاتك أنت ومكتبك أنت فقط.', 'Seulement tes notes et ton bureau.', 'Only your own notes and your own desk.');
  // TODO(native-check): "No face, no name, no phone number, no school name."
  String get ruleNoFace => _t(
    'لا وجه، لا اسم، لا رقم هاتف، لا اسم مؤسسة.',
    "Pas de visage, pas de nom, pas de numéro, pas de nom d'école.",
    'No face, no name, no phone number, no school name.',
  );
  // TODO(native-check): "Nothing shocking, no insults."
  String get ruleKind => _t('لا شيء صادم، ولا إهانات.', "Rien de choquant, pas d'insultes.", 'Nothing shocking, no insults.');
  // TODO(native-check): "A photo that breaks the rules is removed. After 2 removed photos, public posting is paused for 14 days."
  String get ruleRemoved => _t(
    'كل صورة تخالف القواعد تُحذف. بعد حذف صورتين، يتوقف النشر العام 14 يومًا.',
    'Une photo qui ne respecte pas les règles est retirée. Après 2 photos retirées, la publication publique est en pause 14 jours.',
    'A photo that breaks the rules is removed. After 2 removed photos, public posting is paused for 14 days.',
  );
  // Public notes closed (social_notes_public off): the same page, private notes only.
  // TODO(native-check): "Only photos of your own notes."
  String get ruleMinePrivate => _t('صور ملخصاتك أنت فقط.', 'Seulement des photos de tes notes.', 'Only photos of your own notes.');
  // TODO(native-check): "Other students do not see your notes. You can delete them at any time."
  String get rulePrivate => _t(
    'لا يرى التلاميذ الآخرون ملخصاتك. يمكنك حذفها في أي وقت.',
    'Les autres élèves ne voient pas tes notes. Tu peux les supprimer quand tu veux.',
    'Other students do not see your notes. You can delete them at any time.',
  );
  // TODO(native-check): "Community rules" / "Terms of use" / "I accept the rules and the terms"
  String get guidelinesLink => _t('قواعد المجتمع', 'Règles de la communauté', 'Community rules');
  String get termsLink => _t('شروط الاستخدام', "Conditions d'utilisation", 'Terms of use');
  String get rulesYes => _t('أقبل القواعد والشروط', "J'accepte les règles et les conditions", 'I accept the rules and the terms');

  // ------------------------------------------------------------ camera
  // TODO(native-check): "Note" (a photo of handwritten notes)
  String get note => _t('ملخص', 'Note', 'Note');
  // TODO(native-check): "Frame your page. No face, no name."
  String get frameNote => _t('ضع صفحتك في الإطار. لا وجه، لا اسم.', 'Cadre ta page. Pas de visage, pas de nom.', 'Frame your page. No face, no name.');
  // TODO(native-check): "Public"
  String get public => _t('عام', 'Publique', 'Public');
  // TODO(native-check): "Every student can see it"
  String get publicSub => _t('يمكن لكل التلاميذ رؤيته', 'Tous les élèves peuvent la voir', 'Every student can see it');
  // TODO(native-check): "Private"
  String get private => _t('خاص', 'Privée', 'Private');
  // TODO(native-check): "Only you"
  String get privateSub => _t('أنت فقط', 'Seulement toi', 'Only you');
  // TODO(native-check): "No other student sees this note"
  String get onlyMe => _t('لا يرى أي تلميذ آخر هذا الملخص', 'Aucun autre élève ne voit cette note', 'No other student sees this note');
  // TODO(native-check): "Choose Public or Private to go on"
  String get choose => _t('اختر عام أو خاص للمتابعة', 'Choisis Publique ou Privée pour continuer', 'Choose Public or Private to go on');
  // TODO(native-check): "Gallery"
  String get gallery => _t('المعرض', 'Galerie', 'Gallery');
  // TODO(native-check): "Next"
  String get next => _t('التالي', 'Suivant', 'Next');
  // TODO(native-check): "Take the photo"
  String get shoot => _t('التقط الصورة', 'Prendre la photo', 'Take the photo');
  // TODO(native-check): "Camera or gallery · up to 10 pages · place removed"
  String get noteFooter => _t(
    'الكاميرا أو المعرض · حتى 10 صفحات · يُحذف المكان',
    "Caméra ou galerie · jusqu'à 10 pages · lieu effacé",
    'Camera or gallery · up to 10 pages · place removed',
  );
  // TODO(native-check): "Checking the photo..."
  String get checking => _t('جارٍ فحص الصورة...', 'Vérification de la photo...', 'Checking the photo...');
  // TODO(native-check): "The camera is off. Allow it in the phone settings, or choose from the gallery."
  String get noCamera => _t(
    'الكاميرا غير متاحة. اسمح بها في إعدادات الهاتف.',
    "Pas d'accès à la caméra. Autorise-la dans les réglages du téléphone.",
    'No camera access. Allow it in the phone settings.',
  );
  // TODO(native-check): "Preparing the photo..."
  String get preparing => _t('جارٍ تحضير الصورة...', 'Préparation de la photo...', 'Preparing the photo...');

  /// Why a photo was not added.
  // TODO(native-check): the 3 reasons
  String refused(String why) => switch (why) {
    'refused' => _t('لا يمكن إضافة هذه الصورة.', "Cette photo n'est pas acceptée.", 'This photo cannot be added.'),
    'full' => _t('10 صفحات على الأكثر.', '10 pages au maximum.', '10 pages at most.'),
    _ => _t('تعذّر فتح الصورة.', "Impossible d'ouvrir cette photo.", 'This photo cannot be opened.'),
  };

  // ------------------------------------------------------------ photo check (server)
  // TODO(native-check): "Fhemt checks every photo before others can see it."
  String get serverCheck => _t(
    'يفحص فهمت كل صورة تلقائيًا قبل أن يراها الآخرون.',
    'Fhemt vérifie chaque photo automatiquement avant que les autres la voient.',
    'Fhemt checks every photo automatically before others can see it.',
  );
  // TODO(native-check): "This photo cannot be published. Keep it private?" (+ page 3) / "Change"
  String blockedAsk(int? page) => _t(
    '${page == null ? 'لا يمكن نشر هذه الصورة.' : 'لا يمكن نشر الصفحة $page.'} هل تحتفظ بها خاصة؟',
    page == null ? 'Cette photo ne peut pas être publiée. Garde-la en privé ?' : 'La photo de la page $page ne peut pas être publiée. Garde la note en privé ?',
    page == null ? 'This photo cannot be published. Keep it private?' : 'The photo of page $page cannot be published. Keep the note private?',
  );
  String get change => _t('تعديل', 'Modifier', 'Change it');
  // TODO(native-check): "This photo cannot be published (page 3). It stays private."
  String blockedLine(int? page) => _t(
    '${page == null ? 'لا يمكن نشر هذه الصورة.' : 'لا يمكن نشر الصفحة $page.'} تبقى خاصة.',
    '${page == null ? 'Cette photo ne peut pas être publiée.' : 'La photo de la page $page ne peut pas être publiée.'} La note reste privée.',
    '${page == null ? 'This photo cannot be published.' : 'The photo of page $page cannot be published.'} The note stays private.',
  );
  // TODO(native-check): "Being checked" / "Being checked. Others will see it when it is done." / "Not published"
  String get inCheck => _t('قيد الفحص', 'En vérification', 'Being checked');
  String get noteChecking => _t(
    'قيد الفحص. سيراه الآخرون بعد انتهاء الفحص.',
    'En vérification. Les autres la verront quand ce sera fini.',
    'Being checked. Others will see it when it is done.',
  );
  String get notPublished => _t('لم تُنشر', 'Non publiée', 'Not published');
  // TODO(native-check): the same two lines for a desk
  String get deskChecking => _t(
    'مكتبك قيد الفحص. سيظهر لمدة 24 ساعة بعد انتهاء الفحص.',
    'Ton bureau est en vérification. Il sera visible 24 h quand ce sera fini.',
    'Your desk is being checked. It will be visible for 24 h when it is done.',
  );
  String get deskBlocked => _t(
    'لا يمكن نشر هذه الصورة. مكتبك فقط: لا وجه، لا اسم، لا رقم.',
    'Cette photo ne peut pas être publiée. Ton bureau seulement : pas de visage, pas de nom, pas de numéro.',
    'This photo cannot be published. Your desk only: no face, no name, no number.',
  );

  // ------------------------------------------------------------ check
  // TODO(native-check): "Check your note"
  String get checkTitle => _t('راجع ملخصك', 'Vérifie ta note', 'Check your note');
  // TODO(native-check): "Check before publishing"
  String get checkFirst => _t('راجع قبل النشر', 'Vérifie avant de publier', 'Check before publishing');
  // TODO(native-check): "On every page: no name, no number, no face, no school name."
  String get checkBody => _t(
    'في كل صفحة: لا اسم، لا رقم، لا وجه، لا اسم مؤسسة.',
    "Sur chaque page : pas de nom, pas de numéro, pas de visage, pas de nom d'école.",
    'On every page: no name, no number, no face, no school name.',
  );
  // TODO(native-check): "3 pages of 10" / "Hold a page to move it"
  String pagesOf(int n) => _t('$n من 10 صفحات', '$n ${n > 1 ? 'pages' : 'page'} sur 10', '$n of 10 pages');
  String get reorder => _t('اضغط مطولًا لتغيير الترتيب', "Appuie longtemps pour l'ordre", 'Hold a page to move it');
  // TODO(native-check): "Add a page" / "Remove this page"
  String get addPage => _t('إضافة صفحة', 'Ajouter une page', 'Add a page');
  String get removePage => _t('حذف هذه الصفحة', 'Enlever cette page', 'Remove this page');
  // TODO(native-check): "Chapter (optional)"
  String get chapter => _t('الفصل (اختياري)', 'Chapitre (facultatif)', 'Chapter (optional)');
  // TODO(native-check): "No chapter"
  String get noChapter => _t('دون فصل', 'Sans chapitre', 'No chapter');
  // TODO(native-check): "Publish" / "Keep private"
  String get publish => _t('نشر', 'Publier', 'Publish');
  String get keepPrivate => _t('احتفظ به خاصًا', 'Garder en privé', 'Keep private');
  // TODO(native-check): "Save"
  String get save => _t('حفظ', 'Enregistrer', 'Save');
  // TODO(native-check): "Sending 2 of 3..."
  String sending(int a, int b) => _t('جارٍ الإرسال $a من $b...', 'Envoi $a sur $b...', 'Sending $a of $b...');
  // TODO(native-check): "Published" / "Saved in My library"
  String sent(bool public) => public
      ? _t('تم النشر', "C'est publié", 'Published')
      : _t('محفوظ في مكتبتي', 'Gardée dans Ma bibliothèque', 'Saved in My library');
  // TODO(native-check): "Your nickname is shown with this note. Is it free of your real name?"
  String nicknameLine(String n) => _t(
    'سيظهر اسمك المستعار ${nick(n)} مع الملخص. تأكد أنه ليس اسمك الحقيقي.',
    "Ton pseudo ${nick(n)} s'affiche avec la note. Vérifie que ce n'est pas ton vrai nom.",
    'Your nickname ${nick(n)} is shown with the note. Make sure it is not your real name.',
  );
  // TODO(native-check): "Leave without saving?" + buttons
  String get leaveAsk => _t('المغادرة دون حفظ؟', 'Quitter sans garder ces pages ?', 'Leave without keeping these pages?');
  String get leave => _t('مغادرة', 'Quitter', 'Leave');
  String get stay => _t('البقاء', 'Rester', 'Stay');

  // ------------------------------------------------------------ feed
  // TODO(native-check): "Reels" | "Notes"
  String get tabNotes => _t('ملخصات', 'Notes', 'Notes');
  // TODO(native-check): "Share a note"
  String get share => _t('شارك ملخصًا', 'Partager une note', 'Share a note');
  // TODO(native-check): "All" / "Following" / "My stream"
  String get all => _t('الكل', 'Tout', 'All');
  String get following => _t('أتابعهم', 'Abonnements', 'Following');
  String get myStream => _t('شعبتي', 'Ma filière', 'My stream');
  // TODO(native-check): "Student's note · not corrected by Fhemt"
  String get unverified => _t("ملخص تلميذ · لم يصححه فهمت", "Note d'élève · pas corrigée par Fhemt", "Student's note · not corrected by Fhemt");
  // TODO(native-check): "Follow" / "Following"
  String get follow => _t('متابعة', 'Suivre', 'Follow');
  String get followed => _t('تتابعه', 'Suivi', 'Following');
  // TODO(native-check): "Swipe for the 6 pages"
  String swipePages(int n) => _t('اسحب لرؤية $n صفحات', 'Glisse ← → pour les $n pages', 'Swipe ← → for the $n pages');
  // TODO(native-check): "Your reaction arrives without your name"
  String get noName => _t('يصل تفاعلك دون اسمك', 'Ta réaction arrive sans ton nom', 'Your reaction arrives without your name');
  // TODO(native-check): "Nothing here yet" + "Be the first to share a note"
  String get feedEmpty => _t('لا شيء هنا بعد', "Rien ici pour l'instant", 'Nothing here yet');
  String get feedEmptyBody => _t('كن أول من يشارك ملخصًا.', 'Sois le premier à partager une note.', 'Be the first to share a note.');
  // TODO(native-check): "You have seen everything"
  String get feedEnd => _t('شاهدت كل شيء', 'Tu as tout vu', 'You have seen everything');
  // TODO(native-check): "Try again"
  String get retry => _t('أعد المحاولة', 'Réessayer', 'Try again');
  // TODO(native-check): Heart / Fire / Courage
  String get heart => _t('قلب', 'Cœur', 'Heart');
  String get fire => _t('نار', 'Feu', 'Fire');
  String get courage => _t('تشجيع', 'Courage', 'Keep going');
  // TODO(native-check): "2 h ago"
  String ago(DateTime at, DateTime now) {
    final d = now.difference(at);
    if (d.inMinutes < 60) return _t('منذ ${d.inMinutes.clamp(1, 59)} د', 'il y a ${d.inMinutes.clamp(1, 59)} min', '${d.inMinutes.clamp(1, 59)} min ago');
    if (d.inHours < 24) return _t('منذ ${d.inHours} سا', 'il y a ${d.inHours} h', '${d.inHours} h ago');
    return _t('منذ ${d.inDays} ي', 'il y a ${d.inDays} j', '${d.inDays} d ago');
  }

  // ------------------------------------------------------------ folders
  // TODO(native-check): "Students' notes" / "See the feed"
  String get studentsNotes => _t('ملخصات التلاميذ', 'Notes des élèves', "Students' notes");
  String get seeFeed => _t('عرض الكل', 'Voir le fil', 'See the feed');
  // TODO(native-check): "My library" / "See all"
  String get library => _t('مكتبتي', 'Ma bibliothèque', 'My library');
  String get seeAll => _t('عرض الكل', 'Tout voir', 'See all');
  // TODO(native-check): "New note"
  String get newNote => _t('ملخص جديد', 'Nouvelle note', 'New note');
  // TODO(native-check): filters "All / Public / Private"
  String filter(String f) => switch (f) {
    'public' => _t('العامة', 'Publiques', 'Public'),
    'private' => _t('الخاصة', 'Privées', 'Private'),
    _ => _t('الكل', 'Toutes', 'All'),
  };
  // TODO(native-check): "9 notes"
  String notes(int n) => _t(
    n == 1
        ? 'ملخص واحد'
        : n == 2
        ? 'ملخصان'
        : n >= 3 && n <= 10
        ? '$n ملخصات'
        : '$n ملخصًا',
    '$n ${n > 1 ? 'notes' : 'note'}',
    '$n ${n == 1 ? 'note' : 'notes'}',
  );
  // TODO(native-check): "3 private"
  String privateN(int n) => _t('$n خاصة', '$n ${n > 1 ? 'privées' : 'privée'}', '$n private');
  // TODO(native-check): "sorted by chapter"
  String get byChapter => _t('مرتبة حسب الفصل', 'triées par chapitre', 'sorted by chapter');
  // TODO(native-check): "6 p."
  String pagesShort(int n) => _t('$n ص', '$n p.', '$n p.');
  // TODO(native-check): "12 reactions"
  String reactions(int n) => _t('$n تفاعل', '$n ${n > 1 ? 'réactions' : 'réaction'}', '$n ${n == 1 ? 'reaction' : 'reactions'}');
  // TODO(native-check): "Chap. 3"
  String chapterNo(int n) => _t('الفصل $n', 'Ch. $n', 'Ch. $n');
  // TODO(native-check): the lock line of My library
  String get lockLine => _t(
    'القفل = في هذا المجلد ملخصات خاصة. يرى الآخرون ملخصاتك العامة فقط. اضغط مطولًا على ملخص لتغييره.',
    'Le cadenas = ce dossier a des notes privées. Les autres élèves voient seulement tes notes publiques. Appuie longtemps sur une note pour la changer.',
    'The lock = this folder has private notes. Other students only see your public notes. Hold a note to change it.',
  );
  // TODO(native-check): "Other students do not see your notes. Hold a note to delete it."
  String get onlyMeLine => _t(
    'لا يرى التلاميذ الآخرون ملخصاتك. اضغط مطولًا على ملخص لحذفه.',
    'Les autres élèves ne voient pas tes notes. Appuie longtemps sur une note pour la supprimer.',
    'Other students do not see your notes. Hold a note to delete it.',
  );
  // TODO(native-check): "Your library is empty" + body
  String get libraryEmpty => _t('مكتبتك فارغة', 'Ta bibliothèque est vide', 'Your library is empty');
  String get libraryEmptyBody => _t(
    'صوّر ملخصاتك واحتفظ بها مرتبة حسب المادة.',
    'Prends tes notes en photo et garde-les rangées par matière.',
    'Take photos of your notes and keep them sorted by subject.',
  );
  // TODO(native-check): "Grid" / "List"
  String get grid => _t('شبكة', 'Grille', 'Grid');
  String get list => _t('قائمة', 'Liste', 'List');
  // TODO(native-check): "Make it public / private", "Delete", + question
  String get makePublic => _t('اجعله عامًا', 'Rendre publique', 'Make it public');
  String get makePrivate => _t('اجعله خاصًا', 'Rendre privée', 'Make it private');
  String get delete => _t('حذف', 'Supprimer', 'Delete');
  String get deleteAsk => _t('حذف هذا الملخص؟', 'Supprimer cette note ?', 'Delete this note?');
  String get cancel => _t('إلغاء', 'Annuler', 'Cancel');
  // TODO(native-check): "Hidden: other students reported it. We are checking it."
  String get hiddenLine => _t(
    'مخفي: أبلغ عنه تلاميذ. نحن نراجعه.',
    'Masquée : des élèves l’ont signalée. Nous la vérifions.',
    'Hidden: students reported it. We are checking it.',
  );

  // ------------------------------------------------------------ student page
  // TODO(native-check): "Folders of sara"
  String foldersOf(String n) => _t('مجلدات ${nick(n)}', 'Dossiers de ${nick(n)}', 'Folders of ${nick(n)}');
  // TODO(native-check): "Days in a row / Lessons done / Notes / Followers"
  String get streak => _t('أيام متتالية', 'Jours de suite', 'Days in a row');
  String get lessons => _t('دروس منجزة', 'Leçons terminées', 'Lessons done');
  String get notesLabel => _t('ملخصات', 'Notes', 'Notes');
  String get followers => _t('متابعون', 'Abonnés', 'Followers');
  // TODO(native-check): "Nobody can see who follows whom."
  String get noLists => _t('لا أحد يرى من يتابع من.', 'Personne ne peut voir qui suit qui.', 'Nobody can see who follows whom.');
  // TODO(native-check): "Student photos, not corrected by Fhemt."
  String get unverifiedPhotos => _t('صور تلاميذ، لم يصححها فهمت.', "Photos d'élève, pas corrigées par Fhemt.", 'Student photos, not corrected by Fhemt.');
  // TODO(native-check): "This page is not available"
  String get notFound => _t('هذه الصفحة غير متاحة', "Cette page n'est pas disponible", 'This page is not available');

  // ------------------------------------------------------------ report
  // TODO(native-check): "Report or block" / "Report this note" / "Block sara"
  String get more => _t('إبلاغ أو حظر', 'Signaler ou bloquer', 'Report or block');
  String get report => _t('الإبلاغ عن هذا الملخص', 'Signaler cette note', 'Report this note');
  // TODO(native-check): "Report this student (sara)"
  String reportStudent(String n) => _t('الإبلاغ عن ${nick(n)}', 'Signaler ${nick(n)}', 'Report ${nick(n)}');
  String block(String n) => _t('حظر ${nick(n)}', 'Bloquer ${nick(n)}', 'Block ${nick(n)}');
  // TODO(native-check): "Block sara? You will not see each other any more."
  String blockAsk(String n) => _t(
    'حظر ${nick(n)}؟ لن يرى أحدكما الآخر بعد الآن.',
    'Bloquer ${nick(n)} ? Vous ne vous verrez plus.',
    'Block ${nick(n)}? You will not see each other any more.',
  );
  // TODO(native-check): "What is the problem?" + reasons
  String get whatProblem => _t('ما المشكلة؟', 'Quel est le problème ?', 'What is the problem?');
  String reason(String r) => switch (r) {
    'face' => _t('يظهر وجه', 'On voit un visage', 'A face is visible'),
    'name' => _t('اسم أو رقم هاتف', 'Un nom ou un numéro', 'A name or a number'),
    'school' => _t('اسم مؤسسة', "Un nom d'école", 'A school name'),
    'insult' => _t('إهانة', 'Une insulte', 'An insult'),
    'shocking' => _t('صورة صادمة', 'Une image choquante', 'A shocking picture'),
    _ => _t('شيء آخر', 'Autre chose', 'Something else'),
  };
  // TODO(native-check): "Thank you. We will look at it."
  String get reported => _t('شكرًا. سنراجعه.', 'Merci. Nous allons vérifier.', 'Thank you. We will look at it.');

  // ------------------------------------------------------------ desk
  // TODO(native-check): "My desk" / "Desk 24 h"
  String get myDesk => _t('مكتبي', 'Mon bureau', 'My desk');
  String get deskMode => _t('مكتبي 24 سا', 'Bureau 24 h', 'Desk 24 h');
  // TODO(native-check): "Your desk only. No face, no name."
  String get frameDesk => _t('مكتبك فقط. لا وجه، لا اسم.', 'Ton bureau seulement. Pas de visage, pas de nom.', 'Your desk only. No face, no name.');
  // TODO(native-check): "Visible for 24 h · every student can see it"
  String get desk24 => _t('يظهر لمدة 24 ساعة · يمكن لكل التلاميذ رؤيته', 'Visible 24 h · tous les élèves peuvent le voir', 'Visible for 24 h · every student can see it');
  // TODO(native-check): "Back camera only · place removed"
  String get deskFooter => _t('الكاميرا الخلفية فقط · يُحذف المكان', 'Caméra arrière seulement · lieu effacé', 'Back camera only · place removed');
  // TODO(native-check): "Take it again"
  String get again => _t('أعد التصوير', 'Reprendre', 'Take it again');
  // TODO(native-check): "In the photo: no name, no number, no face, no school name. Your nickname x is shown with it."
  String deskCheck(String n) => [
    _t('في الصورة: لا اسم، لا رقم، لا وجه، لا اسم مؤسسة.', "Sur la photo : pas de nom, pas de numéro, pas de visage, pas de nom d'école.", 'In the photo: no name, no number, no face, no school name.'),
    if (n.isNotEmpty) _t('سيظهر معها اسمك المستعار ${nick(n)}.', "Ton pseudo ${nick(n)} s'affiche avec la photo.", 'Your nickname ${nick(n)} is shown with it.'),
    serverCheck,
    desk24,
  ].join('\n');
  // TODO(native-check): "2 h ago · gone in 22 h"
  String deskTime(DateTime at, DateTime expires, DateTime now) {
    final m = expires.difference(now).inMinutes.clamp(1, 1440);
    final left = m < 60 ? _t('$m د', '$m min', '$m min') : _t('${m ~/ 60} سا', '${m ~/ 60} h', '${m ~/ 60} h');
    return _t('${ago(at, now)} · يختفي بعد $left', '${ago(at, now)} · disparaît dans $left', '${ago(at, now)} · gone in $left');
  }
  // TODO(native-check): "Studying: SVT"
  String studying(String subject) => _t('يراجع الآن: $subject', 'En train de réviser : $subject', 'Studying: $subject');
  // TODO(native-check): "React: sara gets an alert, without your name."
  String deskReact(String n) => _t(
    'تفاعل: يصل تنبيه إلى ${nick(n)} دون اسمك.',
    'Réagis : ${nick(n)} reçoit une alerte, sans ton nom.',
    'React: ${nick(n)} gets an alert, without your name.',
  );
  // TODO(native-check): "Report this photo" / "Delete this photo?" / "Your desk is online for 24 h"
  String get reportDesk => _t('الإبلاغ عن هذه الصورة', 'Signaler cette photo', 'Report this photo');
  String get deleteDesk => _t('حذف هذه الصورة؟', 'Supprimer cette photo ?', 'Delete this photo?');
  String get deskSent => _t('مكتبك ظاهر لمدة 24 ساعة', 'Ton bureau est visible pendant 24 h', 'Your desk is visible for 24 h');
  // TODO(native-check): "5 desks a day at most. Come back tomorrow."
  String get deskLimit => _t('5 صور للمكتب في اليوم على الأكثر. عد غدًا.', '5 bureaux par jour au maximum. Reviens demain.', '5 desks a day at most. Come back tomorrow.');
  // TODO(native-check): "You can share your desk 3 days after your account was made."
  String get deskNew => _t(
    'يمكنك مشاركة مكتبك بعد 3 أيام من فتح حسابك.',
    'Tu pourras partager ton bureau 3 jours après la création de ton compte.',
    'You can share your desk 3 days after your account was made.',
  );

  // ------------------------------------------------------------ errors
  // TODO(native-check): the errors of the server
  String error(String code) => switch (code) {
    'offline' || 'failed' => _t('لا يوجد اتصال. أعد المحاولة.', 'Pas de connexion. Réessaie.', 'No connection. Try again.'),
    'guest' => _t('سجّل الدخول بحساب Google لتتمكن من ذلك.', 'Connecte-toi avec Google pour faire ça.', 'Sign in with Google to do this.'),
    'no_username' => _t('اختر أولًا اسمًا مستعارًا.', "Choisis d'abord un pseudo.", 'Choose a nickname first.'),
    'new_account' => _t(
      'يمكنك النشر بعد 3 أيام من فتح حسابك. احتفظ به خاصًا الآن.',
      'Tu pourras publier 3 jours après la création de ton compte. Garde-la en privé pour le moment.',
      'You can publish 3 days after your account was made. Keep it private for now.',
    ),
    'paused' => _t('النشر العام متوقف مؤقتًا في حسابك.', 'La publication est en pause sur ton compte.', 'Publishing is paused on your account.'),
    'daily_limit' => _t('بلغت حد اليوم. عد غدًا.', "Limite du jour atteinte. Reviens demain.", "Today's limit is reached. Come back tomorrow."),
    'full' => _t('مكتبتك ممتلئة (200 ملخص).', 'Ta bibliothèque est pleine (200 notes).', 'Your library is full (200 notes).'),
    // TODO(native-check): "Accept the rules first: open the camera again."
    'terms' => _t(
      'اقبل القواعد أولًا: افتح الكاميرا من جديد.',
      "Accepte d'abord les règles : rouvre l'appareil photo.",
      'Accept the rules first: open the camera again.',
    ),
    // TODO(native-check): "Notes can only be private for now."
    'public_off' => _t('الملخصات خاصة فقط حاليًا.', 'Les notes sont seulement privées pour le moment.', 'Notes can only be private for now.'),
    'blocked' => blockedLine(null),
    'refused' || 'bad_photo' => refused('refused'),
    'hidden' => hiddenLine,
    'not_found' => notFound,
    _ => _t('حدث خطأ. أعد المحاولة.', 'Un problème est survenu. Réessaie.', 'Something went wrong. Try again.'),
  };
}
