// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get appTitle => 'Fhemt';

  @override
  String get practiceTitle => 'Exercices';

  @override
  String get examsTitle => 'Examens blancs';

  @override
  String practiceCount(int count) {
    return '$count exercices';
  }

  @override
  String examCount(int count) {
    return '$count sujets';
  }

  @override
  String get assessNotDownloaded =>
      'Pas encore téléchargé. Connecte-toi à internet puis tire vers le bas pour actualiser.';

  @override
  String exerciseNumber(int n) {
    return 'Exercice $n';
  }

  @override
  String get practiceNextPart => 'Question suivante';

  @override
  String get practiceRate => 'Comment ça s’est passé ?';

  @override
  String get rateGotIt => 'Réussi';

  @override
  String get ratePartly => 'En partie';

  @override
  String get rateMissed => 'Raté';

  @override
  String get practiceHint => 'Indice';

  @override
  String practiceHintCount(int n, int total) {
    return 'Indice $n/$total';
  }

  @override
  String get practiceShowSolution => 'Voir la solution';

  @override
  String get practiceSolution => 'Solution';

  @override
  String get practiceAnswer => 'Réponse';

  @override
  String examMeta(int minutes, String points) {
    return '$minutes min · $points pts';
  }

  @override
  String get examOnPaper =>
      'Écris tes réponses sur papier. L’application montre seulement les énoncés ; la correction s’ouvre à la fin.';

  @override
  String get examStart => 'Commencer';

  @override
  String examBest(String score) {
    return 'Meilleur $score/20';
  }

  @override
  String get examResume => 'Reprendre';

  @override
  String get examCorrection => 'Correction';

  @override
  String get examTenMinutes => 'Plus que 10 minutes';

  @override
  String get examTimeUp => 'Le temps est écoulé. Voici la correction.';

  @override
  String get examKeepGoing => 'Continuer';

  @override
  String get examFinish => 'Terminer';

  @override
  String get examFinishConfirm =>
      'Terminer l’examen maintenant ? La correction va s’ouvrir.';

  @override
  String get examQuitTitle => 'Quitter l’examen ?';

  @override
  String get examQuitBody =>
      'Si tu quittes maintenant, cette tentative sera marquée comme abandonnée.';

  @override
  String get examQuit => 'Quitter';

  @override
  String examTotal(String total, String max) {
    return 'Total : $total / $max';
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
  String get examMarking => 'Barème';

  @override
  String get examYourPoints => 'Tes points';

  @override
  String get contentNotSupported =>
      'Cette partie demande une version plus récente de l’application.';

  @override
  String get updateAvailable => 'Une nouvelle version de Fhemt est prête.';

  @override
  String get webStorageWarning =>
      'Les téléchargements peuvent être perdus quand tu fermes le navigateur. Utilise l’application sur ton téléphone.';

  @override
  String get studyLevelTitle => 'Mon année et mon semestre';

  @override
  String studyLevelValue(String year, int number) {
    return '$year · Semestre $number';
  }

  @override
  String get studyLevelChange => 'Changer';

  @override
  String get studyLevelYear => 'Année';

  @override
  String get studyLevelSemester => 'Semestre';

  @override
  String get studyLevelSaved => 'Enregistré. Tes modules sont mis à jour.';

  @override
  String get studyLevelPending =>
      'Enregistré sur ce téléphone, envoyé dès que tu es en ligne.';

  @override
  String get semesterBannerText => 'Semestre terminé ? Change-le ici';

  @override
  String get codeCopy => 'Copier';

  @override
  String get codeCopied => 'Code copié';

  @override
  String get codeResult => 'Résultat';

  @override
  String get diagramUnavailable => 'Schéma indisponible';

  @override
  String get zoomFigure => 'Agrandir';

  @override
  String get resumeTitle => 'Reprends là où tu t’es arrêté';

  @override
  String get reasonWrongAnswer => 'Réponse fausse';

  @override
  String get reasonTypo => 'Faute de frappe';

  @override
  String get reasonUnclear => 'Pas clair';

  @override
  String get reasonTranslation => 'Problème de traduction';

  @override
  String get semesterPick => 'Tu es en quel semestre ?';

  @override
  String get semesterPinnedHelp =>
      'Semestres que tu suis encore (dettes, rattrapages) :';

  @override
  String get semesterNone => 'Choisis ton semestre actuel';

  @override
  String semesterCurrent(int number) {
    return 'Semestre actuel : S$number';
  }

  @override
  String semesterPinned(String list) {
    return 'Suivis aussi : $list';
  }

  @override
  String get semesterNewHint =>
      'Nouveau semestre ? Vérifie que le tien est juste.';

  @override
  String get semesterUpdate => 'Mettre à jour';

  @override
  String semesterThis(int number) {
    return 'Ce semestre · S$number';
  }

  @override
  String semesterStillFollowing(int number) {
    return 'S$number · encore suivi';
  }

  @override
  String get semesterPrevious => 'Semestres précédents';

  @override
  String yearQuestionTitle(String year) {
    return 'As-tu validé ton année ($year) ?';
  }

  @override
  String get yearPassed => 'J’ai validé';

  @override
  String get yearPassedDebts => 'Validé avec dettes';

  @override
  String get yearRepeat => 'Je redouble';

  @override
  String get yearThanks => 'C’est noté. Tes modules sont mis à jour.';

  @override
  String get previewTitle => 'Aperçu des brouillons';

  @override
  String get previewDrafts => 'Aperçu des brouillons';

  @override
  String get previewDraftsHelp =>
      'Admins seulement : voir les leçons et séries en brouillon avant publication.';

  @override
  String get draftBadge => 'BROUILLON';

  @override
  String get kindMystery => 'Mystère';

  @override
  String get kindExplainer => 'Explication';

  @override
  String get kindQuizChain => 'Quiz en chaîne';

  @override
  String clueCount(int n, int total) {
    return 'Indice $n/$total';
  }

  @override
  String stepCount(int n, int total) {
    return 'Étape $n/$total';
  }

  @override
  String get whyExam => 'Pourquoi c’est important pour l’examen';

  @override
  String get nextCase => 'Suivant';

  @override
  String get reportMistake => 'Signaler une erreur';

  @override
  String get caseSaved => 'Enregistré';

  @override
  String get shuffleFeed => 'Mélanger le fil';

  @override
  String get feedAllModules => 'Tout';

  @override
  String get learnThis => 'Voir la leçon';

  @override
  String get downloadsTitle => 'Téléchargements';

  @override
  String downloadsOnPhone(String size) {
    return 'Sur ce téléphone : $size';
  }

  @override
  String downloadsLastUpdate(String date) {
    return 'Dernière mise à jour : $date';
  }

  @override
  String get downloadsNever => 'Pas encore mis à jour';

  @override
  String get downloadNow => 'Télécharger maintenant';

  @override
  String get downloadPause => 'Pause';

  @override
  String get downloadsPaused =>
      'En pause. Touche Télécharger maintenant pour continuer.';

  @override
  String get downloadsMobileData =>
      'Fonctionne avec les données mobiles. Mises à jour vérifiées une fois par jour.';

  @override
  String get downloadFirstTitle => 'Télécharger tes cours';

  @override
  String downloadFirstBody(String size) {
    return 'Environ $size pour tous tes modules, une seule fois. Ensuite tout marche sans internet.';
  }

  @override
  String get downloadContinue => 'Continuer';

  @override
  String get downloadLater => 'Plus tard';

  @override
  String get swipeForMore => 'Glisse pour voir la suite';

  @override
  String get quickRight => 'Bonne réponse !';

  @override
  String get quickWrong => 'Pas tout à fait. La bonne réponse est en vert.';

  @override
  String get dlRunCheck => 'Vérifier le téléchargement';

  @override
  String get dlOffline =>
      'Pas d\'internet. Ce qui est déjà arrivé reste sur ton téléphone ; on continue dès que tu es en ligne.';

  @override
  String get dlTimeout =>
      'Le serveur a mis trop de temps. Touche Réessayer : on reprend là où ça s\'est arrêté.';

  @override
  String get dlServer =>
      'Le serveur a eu un problème pour envoyer ce module. Réessaie dans un instant.';

  @override
  String get dlStorage =>
      'Plus de place sur ton téléphone ou ton navigateur (ou stockage bloqué). Libère de l\'espace puis réessaie.';

  @override
  String get dlDatabase =>
      'L\'enregistrement sur cet appareil a échoué. Réessaie ; si ça continue, envoie-nous les détails.';

  @override
  String get dlUnknown =>
      'Le téléchargement s\'est arrêté. Réessaie ; si ça continue, envoie-nous les détails.';

  @override
  String get dlDetails => 'Détails';

  @override
  String get dlCopy => 'Copier';

  @override
  String get dlCopied => 'Copié';

  @override
  String dlDownloadingLessons(int done, int total) {
    return 'Téléchargement $done / $total leçons';
  }

  @override
  String get langDownloading => 'Téléchargement de cette langue pour la leçon…';

  @override
  String get splashTagline => 'Révise mieux. Même hors ligne.';

  @override
  String get languageLabel => 'Langue';

  @override
  String get languageNameAr => 'العربية';

  @override
  String get languageNameFr => 'Français';

  @override
  String get languageNameEn => 'English';

  @override
  String get tabHome => 'Accueil';

  @override
  String get tabModules => 'Modules';

  @override
  String get tabProfile => 'Profil';

  @override
  String get comingSoon => 'Bientôt disponible';

  @override
  String get modulesPlaceholder => 'Tes modules, leçons, bibliothèque et chat';

  @override
  String get profilePlaceholder => 'Ton compte, ta langue et tes rappels';

  @override
  String get errorTitle => 'Un problème est survenu';

  @override
  String get errorOffline =>
      'Tu es hors ligne. Connecte-toi à Internet et réessaie.';

  @override
  String get errorSession => 'Ta session a expiré. Reconnecte-toi.';

  @override
  String get errorForbidden => 'Tu n\'as pas accès à ceci.';

  @override
  String get errorNotFound => 'Ce contenu n\'est plus disponible.';

  @override
  String get errorRateLimited => 'Doucement ! Réessaie dans une minute.';

  @override
  String get errorServer =>
      'Notre serveur a un souci. Réessaie dans un instant.';

  @override
  String get errorServerBusyTitle => 'Notre serveur est occupé';

  @override
  String get errorServerBusyBody =>
      'Ton téléphone n’a aucun problème. On réessaie et on continue tout seuls.';

  @override
  String get errorUnknown => 'Une erreur inattendue s\'est produite. Réessaie.';

  @override
  String get retry => 'Réessayer';

  @override
  String get loading => 'Chargement…';

  @override
  String get offlineBanner =>
      'Hors ligne · tu vois ce qui est enregistré sur ton téléphone';

  @override
  String semesterLabel(int number) {
    return 'Semestre $number';
  }

  @override
  String lessonsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count leçons',
      one: '1 leçon',
      zero: 'Pas encore de leçons',
    );
    return '$_temp0';
  }

  @override
  String get signInToSeeModules => 'Connecte-toi pour télécharger tes modules';

  @override
  String get continueWithGoogle => 'Continuer avec Google';

  @override
  String get noModulesTitle => 'Pas encore de modules';

  @override
  String get noModulesOffline =>
      'Connecte-toi une fois à Internet pour télécharger tes modules.';

  @override
  String get noModulesOnline =>
      'Aucun module trouvé pour ton année pour l\'instant.';

  @override
  String get syncing => 'Synchronisation…';

  @override
  String get synced => 'À jour';

  @override
  String get signOut => 'Se déconnecter';

  @override
  String signedInAs(String email) {
    return 'Connecté : $email';
  }

  @override
  String get onboardingNext => 'Suivant';

  @override
  String get onboardingSignInTitle => 'Sauvegarde ta progression';

  @override
  String get onboardingSignInBody =>
      'Connecte-toi avec Google pour garder ta série, tes cartes et tes notes sur tous tes téléphones.';

  @override
  String get onboardingStudiesTitle => 'Tes études';

  @override
  String get studiesPilot => 'Génie minier · L2';

  @override
  String get studiesComingSoon => 'D\'autres spécialités arrivent bientôt';

  @override
  String get studiesNotifyMe => 'Préviens-moi';

  @override
  String get universityLabel => 'Université';

  @override
  String get chooseUniversity => 'Choisis ton université';

  @override
  String get usernameLabel => 'Nom d\'utilisateur';

  @override
  String get usernameHelp => '3 à 20 caractères : a–z, 0–9, _ ou .';

  @override
  String get usernameTaken => 'Ce nom est déjà pris';

  @override
  String studyGoalLabel(int minutes) {
    return 'Objectif quotidien : $minutes min';
  }

  @override
  String get remindersLabel => 'Me rappeler de réviser';

  @override
  String reminderTime(String time) {
    return 'À $time';
  }

  @override
  String get onboardingFinishStudies => 'Télécharger mes modules';

  @override
  String get downloadTitle => 'Téléchargement de tes modules';

  @override
  String downloadProgress(int done, int total) {
    return '$done sur $total prêts';
  }

  @override
  String get downloadNoContent => 'Leçons bientôt';

  @override
  String get downloadReady => 'Prêt';

  @override
  String get downloadSkip => 'Continuer en arrière-plan';

  @override
  String get startLearning => 'Commencer';

  @override
  String get blockDefinition => 'Définition';

  @override
  String get blockExample => 'Exemple';

  @override
  String get blockNote => 'Remarque';

  @override
  String get blockApplication => 'Application';

  @override
  String get blockDiagram => 'Schéma';

  @override
  String get blockDescription => 'Description';

  @override
  String figureLabel(int number) {
    return 'Figure $number';
  }

  @override
  String get readerTextSize => 'Taille du texte';

  @override
  String get moduleLessons => 'Leçons';

  @override
  String get moduleLibrary => 'Bibliothèque';

  @override
  String chapterLabel(int number) {
    return 'Chapitre $number';
  }

  @override
  String minutesShort(int minutes) {
    return '$minutes min';
  }

  @override
  String get moduleNotDownloaded => 'Ce module n\'est pas encore téléchargé';

  @override
  String get downloadModule => 'Télécharger';

  @override
  String get moduleNoLessons =>
      'Pas encore de leçons pour ce module. Elles arrivent bientôt.';

  @override
  String get moduleUpdateAvailable => 'Nouveau contenu disponible';

  @override
  String get updateAction => 'Mettre à jour';

  @override
  String get needInternetToDownload =>
      'Connecte-toi à Internet pour le télécharger.';

  @override
  String get libraryEmpty => 'Aucun fichier pour l\'instant';

  @override
  String resourceType(String type) {
    String _temp0 = intl.Intl.selectLogic(type, {
      'cours': 'Cours',
      'td': 'TD',
      'tp': 'TP',
      'textbook': 'Manuel',
      'exercices_corriges': 'Exercices corrigés',
      'exam': 'Examens',
      'notes': 'Notes',
      'memoire': 'Mémoires',
      'other': 'Autres fichiers',
    });
    return '$_temp0';
  }

  @override
  String trustLabel(String label) {
    String _temp0 = intl.Intl.selectLogic(label, {
      'official': 'Officiel',
      'verified': 'Vérifié',
      'other': 'Étudiant',
    });
    return '$_temp0';
  }

  @override
  String get backToWhereYouStopped => 'Reprendre où tu t\'es arrêté';

  @override
  String get markAsDone => 'Marquer comme terminé';

  @override
  String get lessonDone => 'Terminé';

  @override
  String get nextLesson => 'Leçon suivante';

  @override
  String get backToModule => 'Retour au module';

  @override
  String get lessonLanguage => 'Langue de la leçon';

  @override
  String get lessonNotFound => 'Cette leçon n\'est plus sur ton téléphone.';

  @override
  String get needInternetForFile =>
      'Pour l\'instant, les fichiers s\'ouvrent en ligne. Connecte-toi à Internet.';

  @override
  String get fileOpenFailed => 'Impossible d\'ouvrir ce fichier.';

  @override
  String get feedEmptyTitle => 'Rien à réviser pour l\'instant';

  @override
  String get feedEmptyBody =>
      'Télécharge un module et ses cartes apparaîtront ici.';

  @override
  String get openModules => 'Ouvrir mes modules';

  @override
  String get feedDoneTitle => 'C\'est tout pour l\'instant';

  @override
  String feedDoneNext(String time) {
    return 'Prochaines cartes à $time';
  }

  @override
  String get feedDoneNoMore =>
      'Lis une leçon pour débloquer de nouvelles cartes.';

  @override
  String get practiseAhead => 'Réviser en avance';

  @override
  String get tapToFlip => 'Touche pour voir la réponse';

  @override
  String get knewIt => 'Je savais';

  @override
  String get again => 'Encore';

  @override
  String get continueLabel => 'Continuer';

  @override
  String get streakLabel => 'Jours d\'affilée';

  @override
  String get xpLabel => 'XP';

  @override
  String todayMinutes(int done, int goal) {
    return '$done / $goal min aujourd\'hui';
  }

  @override
  String get likeLabel => 'J\'aime';

  @override
  String get saveLabel => 'Enregistrer';

  @override
  String get quizTitle => 'Quiz';

  @override
  String get takeQuiz => 'Faire le quiz';

  @override
  String questionOf(int n, int total) {
    return 'Question $n sur $total';
  }

  @override
  String get quizCorrect => 'Correct !';

  @override
  String get quizWrong => 'Pas tout à fait';

  @override
  String get quizNext => 'Suivant';

  @override
  String get quizSeeResults => 'Voir les résultats';

  @override
  String quizScore(int correct, int total) {
    return '$correct / $total bonnes réponses';
  }

  @override
  String get quizCardsBack =>
      'Les cartes de cette leçon reviennent dans ton fil.';

  @override
  String get quizFinish => 'Terminer';

  @override
  String get quizNoQuestions => 'Pas encore de questions pour cette leçon.';

  @override
  String get trueLabel => 'Vrai';

  @override
  String get falseLabel => 'Faux';

  @override
  String get noteIntuition => 'En termes simples';

  @override
  String get noteMistake => 'Erreur fréquente';

  @override
  String get noteExamTip => 'Astuce d\'examen';

  @override
  String get noteRemember => 'À retenir';

  @override
  String get settingsTitle => 'Paramètres';

  @override
  String get themeLabel => 'Thème';

  @override
  String get themeSystem => 'Système';

  @override
  String get themeLight => 'Clair';

  @override
  String get themeDark => 'Sombre';

  @override
  String get minutesStudied => 'Minutes d\'étude';

  @override
  String get lessonsDoneLabel => 'Leçons terminées';

  @override
  String get savedCards => 'Cartes enregistrées';

  @override
  String get savedCardsEmpty =>
      'Touche le signet d\'une carte pour la garder ici.';

  @override
  String get allSynced => 'Tout est synchronisé';

  @override
  String pendingSync(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count changements en attente de synchronisation',
      one: '1 changement en attente de synchronisation',
    );
    return '$_temp0';
  }

  @override
  String get aboutTitle => 'À propos';

  @override
  String get sendFeedback => 'Envoyer un avis';

  @override
  String appVersion(String version) {
    return 'Version $version';
  }

  @override
  String get deleteAccount => 'Supprimer mon compte';

  @override
  String get deleteAccountTitle => 'Supprimer ton compte ?';

  @override
  String get deleteAccountBody =>
      'Ton profil, ta progression, ta série, tes XP et tes messages sont supprimés de nos serveurs, et ce téléphone est vidé. C\'est irréversible.';

  @override
  String get deleteAccountCheck => 'Je comprends que c\'est irréversible';

  @override
  String get deleteAccountConfirm => 'Tout supprimer';

  @override
  String get deleteAccountDone => 'Ton compte a été supprimé.';

  @override
  String get chatTitle => 'Discussion';

  @override
  String get chatEmpty =>
      'Pas encore de messages. Dis bonjour à tes camarades !';

  @override
  String get chatHint => 'Écris un message';

  @override
  String get chatSend => 'Envoyer';

  @override
  String get chatSending => 'Envoi...';

  @override
  String get chatFailed => 'Non envoyé. Touche pour réessayer.';

  @override
  String get chatTranslated => 'Traduit';

  @override
  String get chatShowOriginal => 'Voir l\'original';

  @override
  String get chatShowTranslation => 'Voir la traduction';

  @override
  String get chatTranslating => 'traduction...';

  @override
  String get chatReport => 'Signaler';

  @override
  String chatBlock(String name) {
    return 'Bloquer @$name';
  }

  @override
  String get chatDelete => 'Supprimer';

  @override
  String get reportTitle => 'Signaler ce message';

  @override
  String get reportSpam => 'Spam';

  @override
  String get reportHarassment => 'Harcèlement ou insultes';

  @override
  String get reportWrong => 'Information fausse';

  @override
  String get reportOther => 'Autre chose';

  @override
  String get reportDetails => 'Détails (facultatif)';

  @override
  String get reportSend => 'Envoyer le signalement';

  @override
  String get reportThanks => 'Merci. Nous allons vérifier.';

  @override
  String blockConfirmTitle(String name) {
    return 'Bloquer @$name ?';
  }

  @override
  String get blockConfirmBody => 'Vous ne verrez plus vos messages respectifs.';

  @override
  String blockDone(String name) {
    return '@$name est bloqué.';
  }

  @override
  String get updateTitle => 'Une nouvelle version est prête';

  @override
  String get updateBody =>
      'Une nouvelle version de Fhemt est prête. Mets à jour pour continuer à jouer.';

  @override
  String get caseLabel => 'Enquête';

  @override
  String get demoBadge => 'DÉMO';

  @override
  String get continueCase => 'Reprendre l\'enquête';

  @override
  String get roleHook => 'L\'enquête';

  @override
  String get roleClue => 'Indice';

  @override
  String get roleStep => 'Étape';

  @override
  String get roleCommit => 'Ton hypothèse';

  @override
  String get roleReveal => 'La réponse';

  @override
  String get roleQuiz => 'Vérification rapide';

  @override
  String get roleTakeaway => 'À retenir';

  @override
  String get lockGuess => 'Je valide mon choix';

  @override
  String get lockGuessFirst => 'Valide une réponse avant de voir la solution';

  @override
  String get guessRight => 'Bien vu !';

  @override
  String get guessWrong => 'Pas cette fois. Voici pourquoi :';

  @override
  String get swipeHint => 'Glisse pour voir la réponse';

  @override
  String get caseDone => 'Enquête résolue';

  @override
  String get reminderStepTitle => 'Quand veux-tu réviser ?';

  @override
  String get reminderStepBody =>
      'Choisis une heure et tes jours. On t\'envoie un petit rappel à ce moment-là : 10 minutes suffisent. Appuie sur Plus tard si tu es occupé ; si tu en sautes plusieurs, on fait une pause tout seuls.';

  @override
  String get reminderTimeLabel => 'Heure de révision';

  @override
  String get reminderDaysLabel => 'Jours';

  @override
  String get reminderAllow => 'Autoriser les notifications';

  @override
  String get reminderSkip => 'Passer';

  @override
  String get remindersTitle => 'Rappels de révision';

  @override
  String get remindersOff => 'Désactivés';

  @override
  String get remindersStoppedNote =>
      'Arrêtés après plusieurs rappels ignorés. Réactive-les pour recommencer.';

  @override
  String get remindersPausedNote =>
      'En pause quelques jours après deux rappels ignorés.';

  @override
  String get remindersDeniedHint =>
      'Les notifications de Fhemt sont bloquées. Pour recevoir les rappels, ouvre Paramètres > Applications > Fhemt > Notifications et active-les.';

  @override
  String get reviewTitle => 'Révision de 10 minutes';

  @override
  String reviewTimeLeft(int minutes) {
    return '$minutes min';
  }

  @override
  String get reviewDoneTitle => 'Séance terminée !';

  @override
  String reviewDoneBody(int count) {
    return '$count cartes révisées. À la prochaine !';
  }

  @override
  String get reviewEmpty => 'Rien à réviser pour le moment.';

  @override
  String get reviewBackHome => 'Retour à l\'accueil';

  @override
  String get studiesSpecialityLabel => 'Spécialité';

  @override
  String get studiesChooseSpeciality => 'Choisis ta spécialité et ton année';

  @override
  String get studiesNotListed => 'Ma spécialité n\'est pas dans la liste';

  @override
  String get studiesNotOffered =>
      'Cette spécialité ou cette année n\'est pas encore ouverte. Choisis-en une autre.';

  @override
  String get waitlistTitle => 'Quelle spécialité étudies-tu ?';

  @override
  String get waitlistOther => 'Autre (à écrire)';

  @override
  String get waitlistSpecialityText => 'Nom de la spécialité';

  @override
  String get waitlistYear => 'Année (facultatif)';

  @override
  String get waitlistJoin => 'Préviens-moi quand c\'est prêt';

  @override
  String get comingSoonTitle => 'Bientôt disponible';

  @override
  String comingSoonBody(String name) {
    return 'On te prévient dès que $name arrive sur Fhemt.';
  }

  @override
  String get comingSoonBodyGeneric =>
      'On te prévient dès que ta spécialité arrive sur Fhemt.';

  @override
  String get comingSoonChange => 'Choisir une autre spécialité';

  @override
  String get myStudiesTitle => 'Mes études';

  @override
  String get myStudiesSaved =>
      'Enregistré. Tes nouveaux modules se téléchargent.';

  @override
  String get myStudiesOffline =>
      'Connecte-toi à internet pour changer tes études.';

  @override
  String remindersNext(String when) {
    return 'Prochain rappel : $when';
  }

  @override
  String get remindersNextNone =>
      'Aucun rappel prévu pour l\'instant (pas de rappel un jour où tu as déjà révisé).';

  @override
  String get remindersBatteryTip =>
      'Rappel en retard ou absent ? Mets Fhemt sur Sans restriction : Paramètres > Applications > Fhemt > Batterie.';

  @override
  String get shareApp => 'Partager Fhemt';

  @override
  String get shareAppHint => 'Invite tes camarades';

  @override
  String get shareMessage =>
      'Je révise le bac avec Fhemt : 10 minutes par jour, même sans internet. Rejoins-moi !';

  @override
  String get shareCopy => 'Copier le lien';

  @override
  String get shareCopied => 'Lien copié';

  @override
  String get shopTitle => 'Boutique';

  @override
  String get shopHint =>
      'Gagne de l’XP en étudiant et dépense-la ici. Rien ici ne s’achète avec de l’argent.';

  @override
  String get shopBuy => 'Acheter';

  @override
  String get shopUse => 'Utiliser';

  @override
  String get shopInUse => 'Utilisé';

  @override
  String shopHave(int count, int max) {
    return 'Tu en as $count sur $max';
  }

  @override
  String get shopMax => 'Maximum atteint';

  @override
  String get shopNotEnough => 'Pas encore assez d’XP';

  @override
  String get shopEmpty => 'La boutique est vide pour le moment.';

  @override
  String get shopOffline =>
      'Connecte-toi à internet pour utiliser la boutique.';

  @override
  String get shopBought => 'C’est fait !';

  @override
  String get feedShare => 'Partager';

  @override
  String get feedMore => 'Plus';

  @override
  String get legalTerms => 'Conditions d\'utilisation';

  @override
  String get legalPrivacy => 'Politique de confidentialité';

  @override
  String get legalAgree =>
      'En continuant, tu acceptes nos conditions d\'utilisation et notre politique de confidentialité.';

  @override
  String get trackQuestion => 'Tu étudies où ?';

  @override
  String get trackUniversity => 'Université';

  @override
  String get trackBac => 'Bac (3e année secondaire)';

  @override
  String get bacStreamLabel => 'Ta filière';

  @override
  String get bacComingSoon => 'Bientôt';

  @override
  String get bacNotifyMe => 'Préviens-moi';

  @override
  String get bacNotified => 'On te prévient dès l\'ouverture.';

  @override
  String get bacYearLabel => 'Année';

  @override
  String get wilayaLabel => 'Ta wilaya';

  @override
  String get wilayaWhy =>
      'Pour les compétitions entre wilayas. Jamais montrée aux autres élèves.';

  @override
  String get wilayaRequired => 'Choisis ta wilaya';

  @override
  String get bacConsent =>
      'Si tu as moins de 18 ans, un parent ou tuteur accepte que tu utilises Fhemt.';

  @override
  String get bacStart => 'Commencer';

  @override
  String bacBadge(int year) {
    return 'Bac $year';
  }

  @override
  String get missionTitle => 'Mission du jour';

  @override
  String missionCards(int count) {
    return 'Réviser $count cartes';
  }

  @override
  String missionCardsProgress(int done, int total) {
    return '$done sur $total cartes';
  }

  @override
  String get missionLesson => 'Lire une étape de leçon';

  @override
  String get missionQuiz => 'Répondre à 3 questions';

  @override
  String get missionNothing => 'Télécharge tes modules pour avoir une mission.';

  @override
  String get missionGo => 'Aller';

  @override
  String get missionDoneTitle => 'Mission accomplie';

  @override
  String missionDoneDay(int count) {
    return 'Jour $count cette semaine. De petits pas chaque jour valent mieux que de longues nuits.';
  }

  @override
  String weekGoalLabel(int days, int goal) {
    return 'Objectif de la semaine : $days sur $goal jours';
  }

  @override
  String weekReached(int count) {
    return '$count jours cette semaine. Tu deviens quelqu\'un qui étudie chaque jour.';
  }

  @override
  String get weekFreshStart => 'Nouvelle semaine, nouveau départ.';

  @override
  String get weeksInRowLabel => 'semaines d\'affilée';

  @override
  String get whyTitle => 'Qu\'est-ce qui compte le plus pour toi ?';

  @override
  String get whyBody =>
      'Choisis 1 ou 2. Cela reste sur ton téléphone, personne d\'autre ne le voit.';

  @override
  String get whyValueFamily => 'Ma famille';

  @override
  String get whyValueFutureJob => 'Mon futur métier';

  @override
  String get whyValueFaith => 'Ma foi';

  @override
  String get whyValueProveMyself => 'Me le prouver à moi-même';

  @override
  String get whyValueScholarship => 'Une bourse';

  @override
  String get whyValueOther => 'Autre chose';

  @override
  String get whyTextHint => 'Avec tes mots (facultatif)';

  @override
  String get whyShownTitle => 'Ta raison';

  @override
  String get howTitle => 'Comment étudier avec Fhemt';

  @override
  String get how1 =>
      'Des séances courtes chaque jour valent mieux que de longues nuits avant l\'examen.';

  @override
  String get how2 => 'Les cartes reviennent juste avant que tu les oublies.';

  @override
  String get how3 => 'Les erreurs font grandir la mémoire.';

  @override
  String get motNext => 'Suivant';

  @override
  String get motSkip => 'Passer';

  @override
  String get motStart => 'C\'est parti';

  @override
  String get anchorTitle => 'Quand vas-tu étudier chaque jour ?';

  @override
  String get anchorAfterSchool => 'Après l\'école';

  @override
  String get anchorAfterMaghrib => 'Après le Maghrib';

  @override
  String get anchorAfterIsha => 'Après l\'Icha';

  @override
  String get anchorAfterDinner => 'Après le dîner';

  @override
  String get anchorBeforeSleep => 'Avant de dormir';

  @override
  String get anchorCustom => 'Choisir une heure';

  @override
  String get weekTileLabel => 'jours cette semaine';

  @override
  String bacCountdownWeeks(int count) {
    return 'Bac dans environ $count semaines';
  }

  @override
  String bacCountdownDays(int count) {
    return 'Bac dans $count jours';
  }

  @override
  String get bacReadinessTitle => 'Où tu en es';

  @override
  String get bacReadinessHint =>
      'Cartes bien sues et leçons faites, chapitre par chapitre.';

  @override
  String get bacSubjectSvt => 'SVT';

  @override
  String get bacSubjectMath => 'Maths';

  @override
  String get bacSubjectPhys => 'Physique-chimie';

  @override
  String bacCoef(int count) {
    return 'coef. $count';
  }

  @override
  String get weekFreezeUsed =>
      'Un gel de semaine a gardé tes semaines d\'affilée.';

  @override
  String get blockAnswer => 'Réponse';

  @override
  String get showAnswer => 'Voir la réponse';

  @override
  String get bacOtherStreamsSoon => 'Les autres filières arrivent bientôt.';

  @override
  String get examModeStep => 'Question par question';

  @override
  String get examModeStepHint =>
      'Une question par écran, chronométrée selon ses points. Le temps gagné est reporté.';

  @override
  String get examModeFull => 'Sujet complet (vrai bac)';

  @override
  String examQuestionOf(int n, int total) {
    return 'Question $n sur $total';
  }

  @override
  String get examExerciseText => 'Énoncé de l\'exercice';

  @override
  String get examSkip => 'Passer';

  @override
  String get examNext => 'Suivant';

  @override
  String get examQuestionTimeUp =>
      'Temps écoulé pour cette question - suivante.';

  @override
  String examTimeSaved(String time) {
    return '+$time gagné';
  }

  @override
  String examTotalLeft(String time) {
    return 'Total $time';
  }

  @override
  String get examSummaryTitle => 'Sujet terminé';

  @override
  String examSummaryLine(int done, int skipped, int late) {
    return '$done répondues · $skipped passées · $late hors temps';
  }

  @override
  String get examCorrectNow => 'Corriger mes réponses';

  @override
  String get clipLabel => 'Petit clip sans son';

  @override
  String get clipPlay => 'Lire';

  @override
  String get clipPause => 'Pause';

  @override
  String get clipReplay => 'Revoir';

  @override
  String get techOptionTitle => 'Choisis ton option de technologie';

  @override
  String get techOptionBody =>
      'Tu verras les leçons de ton option. Tu peux la changer plus tard dans ton profil.';

  @override
  String get techOptionLabel => 'Option de technologie';

  @override
  String get techOptionFailed =>
      'Choix non enregistré. Vérifie ta connexion et réessaie.';

  @override
  String get techCivil => 'Génie civil';

  @override
  String get techElectrical => 'Génie électrique';

  @override
  String get techMechanical => 'Génie mécanique';

  @override
  String get techProcess => 'Génie des procédés';

  @override
  String get rateOnPlay => 'Noter Fhemt sur Google Play';
}
