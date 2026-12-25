# Legal pages for the social features: full text of kampus-site PR 8, for the advisor

https://github.com/Broeshasha/kampus-site/pull/8 (draft, NOT merged). Text of 25 Dec 2026: English, then French, then Arabic.
**Before it goes live:** the founder's two written OKs, with `social_file_delete` and `desk_expiry` ON (the pages promise that deleted photos and old desk photos are
deleted "normally the next night"), and a native reader for the Arabic pages. PR 5 changes privacy.html too: whichever is second is rebased.

**Changed since the text of 24 Dec:**
- One identical line on all pages: "Fhemt is run by Mpofu Professor, Sidi Amar, Annaba, Algeria."
- "your Fhemt account must be at least 3 days old" (it is the Fhemt account, not the Google account).
- Delete path as in the app: tap your picture at the top of Home > Settings > Delete my account.
- Photo check: on our server at Cloudflare, before other students can see a photo. Google ML Kit is gone. A photo that does not pass stays private; private notes are not checked.
- "Nobody at Fhemt corrects the content of students' notes" (before: "not checked by Fhemt", which would contradict the photo check).
- Typo "students.." corrected. New: French and Arabic versions.

# ENGLISH

## privacy.html

### Privacy Policy
Last updated: 25 December 2026

The short version: Fhemt is a study app. We collect what we need to run your account and save your study progress. We do not sell your data, we do not show ads, and you can delete your account at any time.

**1. Who we are**

Fhemt (formerly KampusLink) is a study app for secondary-school (lycée) students in Algeria preparing for the baccalauréat. Accounts that university students created earlier keep working. Fhemt is run by Mpofu Professor, Sidi Amar, Annaba, Algeria. "We" and "us" mean the Fhemt team. Contact: kampuslink.team@kampus-link.com.
Fhemt is independent. It is not affiliated with the Ministry of Higher Education, the Ministry of National Education, the ONEC, any university or any school.

**2. What we collect**

When you sign in with Google: your name, email address and Google account ID. Google gives us these; we never see your Google password.
What you tell us during setup: a username, your language, and what you study. University students: speciality, year and semester. Bac students: stream (filière), year and wilaya. Your wilaya is used only for wilaya totals in competitions and is never shown to other students. We do not ask for the name of your school.
Your study activity: lessons opened and finished, flashcard reviews, quiz and exercise answers, mock exam scores, study time, streak, XP, and your reminder settings. This is what lets the app work offline and keep your progress on a new phone.
Learning activity (to personalise your studying): when you study, the app records what you do with each question and lesson: your answer and whether it was right, how long you took, whether you used a hint, which lessons you opened, the videos you watched, and your study plan for the day. We use this only to choose what you should study next, when to review, and when to remind you. These detailed records are linked to an anonymous ID, not to your name or email, and are deleted after 60 days. A summary of your progress (for example "this skill is solid") is saved with your account so it can be restored on a new phone; it is deleted when you delete your account. We never sell this data and never use it for ads.
What you send us: mistake reports on content, and feedback you send from the app.
Photos you choose to add (Study Notes and Study Desk): photos of your handwritten notes or of your desk. You take them with the back camera, or for notes you can pick them from your gallery; the app receives only the pictures you pick and never sees the rest of your gallery. Before a photo leaves your phone, the app makes it smaller and removes the hidden information in the file (place, date, phone model). Before other students can see a photo, our server checks it automatically (no nudity, no face, no personal information). This check runs at our storage provider, Cloudflare, and the picture is not sent anywhere else. A photo that does not pass stays private. Private notes are not checked. If you think the check made a mistake, write to us. We also keep the subject you choose, the reactions you give and receive, and who you follow.
Study buddy: if you and a friend link your accounts with a code, we keep that link and your common flame.
Technical data: crash reports and basic app diagnostics (device model, operating system, app version, time zone). We use Google Firebase Analytics to count how the app is used (for example lessons finished), without your name or email and never for advertising.
We do not collect: your contacts, any photo you did not choose to add, your precise location, your phone number, your date of birth or your school's name. We have no ads and no ad tracking.

**3. Why we use it**

- To create your account and keep you signed in.
- To show you the right modules and save and sync your progress, streak and XP.
- To send study reminders. Some reminders are scheduled on your phone; others are sent by our server at a time based on your study habits. You can turn them off or choose the time in the app.
- To show your public notes and your desk photo to other students, keep your private notes for you, and send you the alerts you turned on.
- To check photos automatically before other students can see them, moderate reports, hide or remove photos that break the rules, and stop a removed photo from being posted again.
- To fix bugs, keep the service secure and prevent abuse (for example fake XP or fake reports).
- To answer you when you contact us.

We process your data because you agreed to it when you created your account, because we need it to provide the service you asked for, or because we must meet a legal obligation. You can withdraw your agreement at any time by deleting your account.

**4. Who can see your data**

- Other students see only your username, your avatar, your stream, your streak, how many lessons you finished, and what you choose to make public:

- Private notes: only you can open them. They have no public link.
- Public notes: every student who uses the app can see them, until you make them private or delete them.
- Study Desk: every student who uses the app can see your desk photo for 24 hours. After that nobody can see it.
- Study buddy: your buddy sees your username, your stream and whether you studied that day (yes or no). Never your private notes, your answers or your scores.
- Reactions and followers: a student learns that someone reacted, never who. Nobody can see who follows whom.

They never see your email address, your real name or your wilaya.
- Our team can open a public photo that students reported, to decide if it stays. Our team tools do not open private notes.
- Service providers who run parts of the app for us, only to provide their service:

- Supabase: database, sign-in and account storage.
- Cloudflare: website hosting and file storage, including your photos, in a storage that is not public, and the automatic photo check.
- Google: Google sign-in, Google Play, Firebase Crashlytics (crash reports) and Firebase Analytics (while it is still in the app).
- Telegram and our email provider, which deliver the feedback you send us from the app to our team.

- Authorities, only when Algerian law requires it.

We do not sell or rent your data to anyone.

**5. Where your data is stored**

Our providers store data on servers outside Algeria. Data is encrypted while it travels between your phone and our servers, and access is restricted so that each account can only read its own private data. We handle these transfers under the conditions of Law No. 18-07 on the protection of personal data, as amended.

**6. Students under 18**

Many bac students are under 18. If you are under 18, you may use Fhemt only with the permission of your parent or legal guardian. Your parent or guardian can contact us at any time to ask what data we hold about you or to have your account deleted.
For bac students we keep data to the minimum: no school name, no date of birth, no free profile photo, no comments and no private messages between students. The app does not suggest people to you, and nobody can search for you. A parent or guardian can ask us to remove any photo.
Fhemt is not meant for children under 13. If we learn that a child under 13 has an account, we delete it.

**7. How long we keep data**

- Account and study progress (including the progress summary): while your account exists.
- Detailed learning-activity records: 60 days.
- Study Desk photos: visible for 24 hours, then the file is deleted, normally the next night.
- Notes: until you delete them. A deleted note disappears from the app at once and its photo files are deleted, normally the next night.
- A reported photo: until our team has decided. If it is removed for breaking the rules, we keep only a digital fingerprint of the file (not the picture, not your name) so it cannot be posted again.
- Feedback and mistake reports: only as long as we need them to fix the problem.
- Crash reports: as long as our crash-reporting provider keeps them, which is a limited period.

When you delete your account, we delete your account and the data linked to it. Copies in our backups disappear when those backups expire. We may keep a minimal record only if the law requires it or to prevent fraud.

**8. Your rights**

You can, at any time:

- ask what data we hold about you (access);
- correct it (in the app, or by writing to us);
- object to a use of your data, or withdraw your agreement;
- delete your account in the app, or by email (see Delete Account);
- turn off reminders in the app.

Write to kampuslink.team@kampus-link.com from the email address you sign in with. We answer within 30 days. You can also complain to Algeria's national authority for the protection of personal data (ANPDP).

**9. Data breaches**

If a security incident puts your data at risk, we will tell the national authority and the affected users, in plain words, as quickly as possible and within the time the law sets.

**10. Changes**

If we change this policy in an important way, we will tell you in the app before the change applies.

**11. Contact**

Fhemt is run by Mpofu Professor, Sidi Amar, Annaba, Algeria. · kampuslink.team@kampus-link.com

## terms.html

### Terms of Service
Last updated: 25 December 2026

These are the rules for using Fhemt. By creating an account or using the app, you agree to them. If you are under 18, please read them with a parent or guardian.

**1. What Fhemt is**

Fhemt (formerly KampusLink) is a free study app for bac students in Algeria. It has short lessons, flashcards, quizzes, exercises, mock exams and an XP shop. It works offline once your content is downloaded. Fhemt is run by Mpofu Professor, Sidi Amar, Annaba, Algeria.
Fhemt is independent. It is not affiliated with or approved by the Ministry of Higher Education, the Ministry of National Education, the ONEC, any university or any school. It does not replace your teachers, your courses or official information.

**2. Who can use it**

- Fhemt is for secondary-school (lycée) students preparing for the bac. Accounts that university students created earlier keep working.
- If you are under 18, you need the permission of your parent or legal guardian to use Fhemt.
- You must be at least 13 years old.
- One account per person. The information you give during setup must be true.

**3. Your account**

- You sign in with Google. Keep your Google account safe; you are responsible for what happens in your account.
- Choose a username that does not impersonate anyone and does not contain insults, personal information or links.
- If you share a phone, sign out when you finish.
- You can delete your account at any time in the app (see Delete Account).

**4. Our study content**

- Lessons, cards and questions are written by the Fhemt team, partly with the help of AI tools, and checked against the official programmes. They can still contain mistakes. Use the report button when you find one; we fix reported mistakes.
- Past baccalauréat questions are shown with their source (year and stream). They come from official exam papers. Our worked answers are our own and are not official corrections.
- Fhemt helps you study. It does not guarantee any grade or exam result.
- The content is for your personal study. Do not copy, sell or republish it in bulk, and do not use scripts or bots to download it.

**5. What you post**

You keep ownership of what you post: your photos of notes and of your desk, and the reports and feedback you send. You allow us to store your photos and to show them in the app the way you chose (private, public, or 24 hours for a desk photo), and to use reports and feedback to fix content and to moderate. We do not use your photos for advertising. You can delete a photo at any time.

- Post only your own notes and your own desk. No faces, no names, no phone numbers, no school names, and no pages copied from a book you do not have the right to share.
- To post in public you must be signed in with Google, and your Fhemt account must be at least 3 days old. There are daily limits.
- Before other students can see a photo, our server checks it automatically (no nudity, no face, no personal information). A photo that does not pass stays private.
- Nobody at Fhemt corrects the content of students' notes: they can contain mistakes. Your lessons in the app and your teachers come first.
- A photo reported by several students is hidden until we have looked at it. Two photos removed for breaking the rules pause public posting for 14 days.
- You must accept these terms and the Community Guidelines in the app before your first photo.

Follow the Community Guidelines. We may remove any content that breaks them.

**6. XP and the XP shop**

- You earn XP by studying. XP is a game score: it has no money value, cannot be bought, and cannot be sold, transferred or exchanged for money.
- You can spend XP on items in the XP shop (for example avatars). Items have no money value either.
- We may change XP rules, prices and items, set daily limits, and remove XP or items gained by cheating or by exploiting a bug.

**7. What is not allowed**

- Cheating the XP or streak system, using bots, or creating fake accounts.
- False or abusive reports.
- Posting sexual, violent, hateful or insulting content, or photos of other people.
- Trying to access other people's accounts or data, or attacking or overloading the service.
- Using Fhemt to cheat during a real exam.
- Anything illegal under Algerian law.

**8. Suspension**

We may limit, suspend or delete an account that breaks these terms or puts other students at risk. When we can, we warn first. If you think we made a mistake, write to us.

**9. Availability**

We work to keep Fhemt available and your progress safe, but the service can sometimes be interrupted (for example during maintenance or a server problem). Content you have downloaded keeps working offline. We may change, add or remove features and content.

**10. Responsibility**

Fhemt is provided free and "as is". As far as the law allows, we are not responsible for decisions you take based on the app, for exam results, or for losses caused by events we cannot control. Nothing in these terms removes rights that Algerian law gives you.

**11. Changes**

If we change these terms in an important way, we will tell you in the app before the change applies. If you do not agree, you can delete your account.

**12. Law**

These terms are governed by Algerian law. Before going to court, please write to us so we can try to solve the problem together.

**13. Contact**

Fhemt is run by Mpofu Professor, Sidi Amar, Annaba, Algeria. · kampuslink.team@kampus-link.com

## community-guidelines.html

### Community Guidelines
Last updated: 25 December 2026

Fhemt (formerly KampusLink) is for helping each other study. Many students here are under 18, so the rules are strict.
The one-line version: be kind, stay on topic, and keep personal information private.

**1. Stay on topic**

Keep what you post about studying: lessons, exercises, exams, how to study. No ads, no spam, no chain messages.

**2. Respect everyone**

- No insults, harassment, threats or mocking another student.
- No hate or discrimination about origin, region, religion, gender, disability or anything else.
- Disagree with ideas, not with people.

**3. Keep personal information private**

- Do not share phone numbers, addresses, social-media accounts, photos of people or the name of your school, yours or anyone else's.
- Do not ask other students for personal information or try to move a conversation to another app.
- Never send money or codes to anyone you meet in the app.

**4. Photos of notes and desks**

- Only your own notes and your own desk. No faces, not even yours, and no other people in the picture.
- Before you publish, look at every page: no name, no phone number, no school name, no school stamp, no address, no grade sheet.
- Choose Private when you are not sure. Only you can see a private note.
- A public note can be seen by every student. A desk photo can be seen by every student for 24 hours.
- Our server checks every photo automatically before other students can see it. This check can miss something, so look at your pages yourself first.
- Reactions are there to encourage. There are no comments and no messages.

**5. Zero tolerance**

Any sexual content, any sexual abuse or exploitation of a child or a teenager, any attempt to contact a minor for that purpose, violence, drugs or weapons leads to immediate removal of the account. Where the law requires it, we report it to the authorities.

**6. Honest study**

- Do not post leaked exam papers or answers during a real exam.
- Do not present a guess as an official fact (dates, results, rules). Say where your information comes from.
- Do not copy and republish Fhemt content outside the app.

**7. Reports and blocking**

Use the ⋯ menu on a photo or on a student's page to report it or to block the student. The other student is never told who reported. After several reports a photo is hidden at once, until our team has looked at it. When you block someone, neither of you sees the other any more. Report honestly: false reports are themselves a violation.

**8. What happens when rules are broken**

Depending on how serious it is: the content is removed, public posting is paused for 14 days (after two removed photos), a warning, or the account is deleted. Serious violations lead to immediate deletion.

**9. Something is wrong?**

If something in the app worries you, report it, block the person if you can, and tell a parent or a teacher you trust. You can also write to us at kampuslink.team@kampus-link.com.
Fhemt is run by Mpofu Professor, Sidi Amar, Annaba, Algeria.

## delete-account.html

### Delete Your Account
Last updated: 25 December 2026

You can delete your Fhemt (formerly KampusLink) account and its data at any time, with or without the app installed.

**Option 1: in the app (immediate)**

Open Fhemt, tap your picture at the top of Home → Settings → Delete my account, and confirm.

**Option 2: by email (without the app)**

Send an email to kampuslink.team@kampus-link.com from the email address you sign in with, with the subject "Delete my account". A parent or legal guardian of a student under 18 can also ask; tell us the student's username. We confirm and delete within 7 days.

**What is deleted**

- Your account and profile: name, email, username, avatar, study choices.
- Your study progress: lessons, flashcards, quiz and exam results, study time, streak, XP and shop items.
- Your photos: public and private notes, and desk photos. The files are deleted from our storage, normally the next night.
- Your study buddies, your common flames, the reactions you gave and who you follow.
- Your reminder settings.
- The reports you sent.

Deletion is permanent and cannot be undone. Copies in our backups disappear when those backups expire. We may keep a minimal record only where the law requires it or to prevent fraud (see the Privacy Policy).

**Delete only your photos**

You do not need to delete your account to delete a photo. In the app, open My library, hold a note and choose Delete; or open your desk photo and choose Delete.

**Questions**

kampuslink.team@kampus-link.com
Fhemt is run by Mpofu Professor, Sidi Amar, Annaba, Algeria.

# FRENCH

## fr/privacy.html

### Politique de confidentialité
Dernière mise à jour : 25 décembre 2026

En bref : Fhemt est une application pour réviser. Nous collectons ce qu'il faut pour faire marcher ton compte et garder ta progression. Nous ne vendons pas tes données, il n'y a pas de publicité, et tu peux supprimer ton compte à tout moment.

**1. Qui nous sommes**

Fhemt (avant : KampusLink) est une application de révision pour les lycéens en Algérie qui préparent le baccalauréat. Les comptes créés avant par des étudiants de l'université marchent toujours. Fhemt est géré par Mpofu Professor, Sidi Amar, Annaba, Algérie. « Nous » veut dire l'équipe de Fhemt. Contact : kampuslink.team@kampus-link.com.
Fhemt est indépendant. Il n'est lié ni au ministère de l'Enseignement supérieur, ni au ministère de l'Éducation nationale, ni à l'ONEC, ni à une université ou une école.

**2. Ce que nous collectons**

Quand tu te connectes avec Google : ton nom, ton adresse email et l'identifiant de ton compte Google. C'est Google qui nous les donne ; nous ne voyons jamais ton mot de passe Google.
Ce que tu nous dis au début : un pseudo, ta langue et ce que tu étudies. À l'université : spécialité, année et semestre. Pour le bac : filière, année et wilaya. Ta wilaya sert seulement aux totaux par wilaya dans les compétitions et n'est jamais montrée aux autres élèves. Nous ne demandons pas le nom de ton école.
Ton activité de révision : leçons ouvertes et terminées, cartes, réponses aux quiz et aux exercices, notes des examens blancs, temps d'étude, série de jours, XP et réglages des rappels. C'est ce qui permet à l'application de marcher sans internet et de retrouver ta progression sur un nouveau téléphone.
Ton apprentissage (pour adapter tes révisions) : quand tu révises, l'application enregistre ce que tu fais avec chaque question et chaque leçon : ta réponse et si elle est juste, le temps passé, si tu as pris un indice, les leçons ouvertes, les vidéos regardées et ton plan du jour. Nous l'utilisons seulement pour choisir quoi réviser ensuite, quand revoir et quand te rappeler. Ces détails sont liés à un identifiant anonyme, pas à ton nom ni à ton email, et sont supprimés après 60 jours. Un résumé de ta progression (par exemple « cette compétence est solide ») est gardé avec ton compte pour le retrouver sur un nouveau téléphone ; il est supprimé avec ton compte. Nous ne vendons jamais ces données et ne les utilisons jamais pour la publicité.
Ce que tu nous envoies : les erreurs que tu signales dans les cours et les avis envoyés depuis l'application.
Les photos que tu choisis d'ajouter (Notes et Bureau) : des photos de tes notes écrites à la main ou de ton bureau. Tu les prends avec la caméra arrière ou, pour les notes, tu peux les choisir dans ta galerie ; l'application reçoit seulement les photos choisies et ne voit jamais le reste de ta galerie. Avant qu'une photo quitte ton téléphone, l'application la rend plus petite et enlève les informations cachées dans le fichier (lieu, date, modèle du téléphone). Avant que d'autres élèves puissent voir une photo, notre serveur la vérifie automatiquement (pas de nudité, pas de visage, pas d'information personnelle). Cette vérification se fait chez notre hébergeur, Cloudflare, et la photo n'est envoyée nulle part ailleurs. Une photo refusée reste privée. Les notes privées ne sont pas vérifiées. Si tu penses que la vérification s'est trompée, écris-nous. Nous gardons aussi la matière choisie, les réactions que tu donnes et reçois, et les élèves que tu suis.
Binôme de révision : si toi et un ami reliez vos comptes avec un code, nous gardons ce lien et votre flamme commune.
Données techniques : rapports de plantage et informations de base (modèle du téléphone, système, version de l'application, fuseau horaire). Nous utilisons Google Firebase Analytics pour compter l'utilisation de l'application (par exemple les leçons terminées), sans ton nom ni ton email et jamais pour la publicité.
Nous ne collectons pas : tes contacts, une photo que tu n'as pas choisi d'ajouter, ta position précise, ton numéro de téléphone, ta date de naissance ou le nom de ton école. Il n'y a ni publicité ni suivi publicitaire.

**3. Pourquoi nous les utilisons**

- Pour créer ton compte et te garder connecté.
- Pour te montrer les bons modules, enregistrer et synchroniser ta progression, ta série de jours et tes XP.
- Pour envoyer des rappels de révision. Certains sont programmés sur ton téléphone, d'autres sont envoyés par notre serveur à une heure choisie selon tes habitudes. Tu peux les couper ou choisir l'heure dans l'application.
- Pour montrer tes notes publiques et la photo de ton bureau aux autres élèves, garder tes notes privées pour toi et t'envoyer les alertes que tu as activées.
- Pour vérifier automatiquement les photos avant que d'autres élèves les voient, traiter les signalements, masquer ou retirer les photos qui ne respectent pas les règles et empêcher qu'une photo retirée soit publiée de nouveau.
- Pour corriger les bugs, protéger le service et éviter les abus (par exemple les faux XP ou les faux signalements).
- Pour te répondre quand tu nous écris.

Nous traitons tes données parce que tu l'as accepté en créant ton compte, parce que c'est nécessaire au service que tu demandes, ou parce que la loi nous y oblige. Tu peux retirer ton accord à tout moment en supprimant ton compte.

**4. Qui peut voir tes données**

- Les autres élèves voient seulement ton pseudo, ton avatar, ta filière, ta série de jours, le nombre de leçons terminées et ce que tu choisis de rendre public. Ils ne voient jamais ton email, ton vrai nom ni ta wilaya.

- Notes privées : toi seul peux les ouvrir. Elles n'ont pas de lien public.
- Notes publiques : tous les élèves qui utilisent l'application peuvent les voir, jusqu'à ce que tu les rendes privées ou que tu les supprimes.
- Bureau : tous les élèves qui utilisent l'application peuvent voir la photo pendant 24 heures. Ensuite, personne ne peut la voir.
- Binôme : ton binôme voit ton pseudo, ta filière et si tu as révisé ce jour-là (oui ou non). Jamais tes notes privées, tes réponses ou tes résultats.
- Réactions et abonnés : un élève apprend que quelqu'un a réagi, jamais qui. Personne ne peut voir qui suit qui.

- Notre équipe peut ouvrir une photo publique signalée par des élèves, pour décider si elle reste. Nos outils n'ouvrent pas les notes privées.
- Les prestataires qui font marcher une partie de l'application pour nous, seulement pour ce service :

- Supabase : base de données, connexion et stockage des comptes.
- Cloudflare : hébergement du site et stockage des fichiers, dont tes photos, dans un espace qui n'est pas public, et la vérification automatique des photos.
- Google : connexion Google, Google Play, Firebase Crashlytics (rapports de plantage) et Firebase Analytics (tant qu'il est dans l'application).
- Telegram et notre service d'email, qui apportent à notre équipe les avis envoyés depuis l'application.

- Les autorités, seulement quand la loi algérienne l'exige.

Nous ne vendons et ne louons tes données à personne.

**5. Où sont tes données**

Nos prestataires gardent les données sur des serveurs hors d'Algérie. Les données sont chiffrées entre ton téléphone et nos serveurs, et chaque compte ne peut lire que ses propres données privées. Ces transferts suivent la loi n° 18-07 sur la protection des données personnelles, modifiée.

**6. Élèves de moins de 18 ans**

Beaucoup d'élèves de terminale ont moins de 18 ans. Si c'est ton cas, tu peux utiliser Fhemt seulement avec la permission de ton parent ou tuteur légal. Il peut nous écrire à tout moment pour savoir quelles données nous avons sur toi ou pour faire supprimer ton compte.
Pour les élèves du bac, nous gardons le minimum : pas de nom d'école, pas de date de naissance, pas de photo de profil libre, pas de commentaires et pas de messages privés entre élèves. L'application ne te suggère personne et personne ne peut te chercher. Un parent ou tuteur peut nous demander de retirer une photo.
Fhemt n'est pas fait pour les enfants de moins de 13 ans. Si nous apprenons qu'un enfant de moins de 13 ans a un compte, nous le supprimons.

**7. Combien de temps nous gardons les données**

- Compte et progression (avec le résumé) : tant que ton compte existe.
- Détails de l'apprentissage : 60 jours.
- Photos du bureau : visibles 24 heures, puis le fichier est supprimé, normalement la nuit suivante.
- Notes : jusqu'à ce que tu les supprimes. Une note supprimée disparaît tout de suite de l'application et ses photos sont supprimées, normalement la nuit suivante.
- Une photo signalée : jusqu'à la décision de notre équipe. Si elle est retirée, nous gardons seulement une empreinte numérique du fichier (pas la photo, pas ton nom) pour qu'elle ne soit pas publiée de nouveau.
- Avis et erreurs signalées : seulement le temps de régler le problème.
- Rapports de plantage : tant que notre prestataire les garde, pour une durée limitée.

Quand tu supprimes ton compte, nous supprimons le compte et les données liées. Les copies de sauvegarde disparaissent quand elles expirent. Nous pouvons garder une trace minimale seulement si la loi l'exige ou pour éviter la fraude.

**8. Tes droits**

Tu peux, à tout moment :

- demander quelles données nous avons sur toi (accès) ;
- les corriger (dans l'application ou en nous écrivant) ;
- t'opposer à une utilisation ou retirer ton accord ;
- supprimer ton compte dans l'application ou par email (voir Supprimer le compte) ;
- couper les rappels dans l'application.

Écris à kampuslink.team@kampus-link.com avec l'adresse que tu utilises pour te connecter. Nous répondons en 30 jours au plus. Tu peux aussi t'adresser à l'autorité nationale de protection des données personnelles (ANPDP).

**9. Fuite de données**

Si un incident de sécurité met tes données en danger, nous prévenons l'autorité nationale et les personnes concernées, avec des mots simples, le plus vite possible et dans le délai prévu par la loi.

**10. Changements**

Si nous changeons cette politique de façon importante, nous te prévenons dans l'application avant.

**11. Contact**

Fhemt est géré par Mpofu Professor, Sidi Amar, Annaba, Algérie. · kampuslink.team@kampus-link.com

## fr/terms.html

### Conditions d'utilisation
Dernière mise à jour : 25 décembre 2026

Voici les règles pour utiliser Fhemt. En créant un compte ou en utilisant l'application, tu les acceptes. Si tu as moins de 18 ans, lis-les avec un parent ou ton tuteur.

**1. Ce qu'est Fhemt**

Fhemt (avant : KampusLink) est une application gratuite de révision pour les élèves du bac en Algérie : leçons courtes, cartes, quiz, exercices, examens blancs et boutique d'XP. Elle marche sans internet quand le contenu est téléchargé. Fhemt est géré par Mpofu Professor, Sidi Amar, Annaba, Algérie.
Fhemt est indépendant. Il n'est ni lié ni approuvé par le ministère de l'Enseignement supérieur, le ministère de l'Éducation nationale, l'ONEC, une université ou une école. Il ne remplace pas tes professeurs, tes cours ni les informations officielles.

**2. Qui peut l'utiliser**

- Fhemt est pour les lycéens qui préparent le bac. Les comptes créés avant par des étudiants de l'université marchent toujours.
- Si tu as moins de 18 ans, il te faut la permission de ton parent ou tuteur légal.
- Tu dois avoir au moins 13 ans.
- Un seul compte par personne. Les informations données au début doivent être vraies.

**3. Ton compte**

- Tu te connectes avec Google. Protège ton compte Google ; tu es responsable de ce qui se passe dans ton compte.
- Choisis un pseudo qui n'imite personne et qui ne contient ni insulte, ni information personnelle, ni lien.
- Si tu partages un téléphone, déconnecte-toi à la fin.
- Tu peux supprimer ton compte à tout moment dans l'application (voir Supprimer le compte).

**4. Nos contenus**

- Les leçons, cartes et questions sont écrites par l'équipe de Fhemt, en partie avec des outils d'IA, et comparées aux programmes officiels. Il peut rester des erreurs. Utilise le bouton de signalement ; nous corrigeons.
- Les questions d'anciens bacs sont montrées avec leur source (année et filière). Elles viennent des sujets officiels. Nos corrigés sont les nôtres et ne sont pas officiels.
- Fhemt t'aide à réviser. Il ne garantit aucune note et aucun résultat.
- Le contenu est pour ton usage personnel. Ne le copie pas, ne le vends pas et ne le republie pas en masse ; n'utilise pas de robots pour le télécharger.

**5. Ce que tu publies**

Ce que tu publies reste à toi : tes photos de notes et de bureau, tes signalements et tes avis. Tu nous permets de garder tes photos et de les montrer dans l'application comme tu l'as choisi (privé, public, ou 24 heures pour le bureau), et d'utiliser les signalements et les avis pour corriger et modérer. Nous n'utilisons pas tes photos pour la publicité. Tu peux supprimer une photo à tout moment.

- Publie seulement tes notes et ton bureau. Pas de visage, pas de nom, pas de numéro, pas de nom d'école, et pas de pages copiées d'un livre que tu n'as pas le droit de partager.
- Pour publier, tu dois être connecté avec Google et ton compte Fhemt doit avoir au moins 3 jours. Il y a des limites par jour.
- Avant que d'autres élèves puissent voir une photo, notre serveur la vérifie automatiquement (pas de nudité, pas de visage, pas d'information personnelle). Une photo refusée reste privée.
- Personne chez Fhemt ne corrige le contenu des notes d'élèves : il peut y avoir des erreurs. Les leçons de l'application et tes professeurs passent d'abord.
- Une photo signalée par plusieurs élèves est masquée jusqu'à notre vérification. Après deux photos retirées, la publication est en pause 14 jours.
- Tu dois accepter ces conditions et les règles de la communauté dans l'application avant ta première photo.

Respecte les règles de la communauté. Nous pouvons retirer tout contenu qui ne les respecte pas.

**6. XP et boutique d'XP**

- Tu gagnes des XP en révisant. Les XP sont un score de jeu : ils n'ont aucune valeur en argent, ne s'achètent pas, ne se vendent pas et ne s'échangent pas contre de l'argent.
- Tu peux dépenser tes XP dans la boutique (par exemple pour un avatar). Ces objets n'ont pas non plus de valeur en argent.
- Nous pouvons changer les règles, les prix et les objets, fixer des limites par jour et retirer les XP ou objets gagnés en trichant ou grâce à un bug.

**7. Ce qui est interdit**

- Tricher avec les XP ou la série de jours, utiliser des robots ou créer de faux comptes.
- Les signalements faux ou abusifs.
- Publier un contenu sexuel, violent, haineux ou insultant, ou des photos d'autres personnes.
- Essayer d'entrer dans les comptes ou les données des autres, attaquer ou surcharger le service.
- Utiliser Fhemt pour tricher pendant un vrai examen.
- Tout ce qui est illégal selon la loi algérienne.

**8. Suspension**

Nous pouvons limiter, suspendre ou supprimer un compte qui ne respecte pas ces conditions ou qui met d'autres élèves en danger. Quand c'est possible, nous prévenons d'abord. Si tu penses que c'est une erreur, écris-nous.

**9. Disponibilité**

Nous faisons tout pour que Fhemt marche et que ta progression soit en sécurité, mais le service peut parfois s'arrêter (maintenance, problème de serveur). Le contenu téléchargé marche toujours sans internet. Nous pouvons changer, ajouter ou enlever des fonctions et des contenus.

**10. Responsabilité**

Fhemt est gratuit et fourni « tel quel ». Dans les limites de la loi, nous ne sommes pas responsables des décisions prises grâce à l'application, des résultats d'examen ni des pertes dues à des événements que nous ne contrôlons pas. Rien ici n'enlève les droits que la loi algérienne te donne.

**11. Changements**

Si nous changeons ces conditions de façon importante, nous te prévenons dans l'application avant. Si tu n'es pas d'accord, tu peux supprimer ton compte.

**12. Loi**

Ces conditions suivent la loi algérienne. Avant d'aller devant un tribunal, écris-nous pour chercher une solution ensemble.

**13. Contact**

Fhemt est géré par Mpofu Professor, Sidi Amar, Annaba, Algérie. · kampuslink.team@kampus-link.com

## fr/community-guidelines.html

### Règles de la communauté
Dernière mise à jour : 25 décembre 2026

Fhemt (avant : KampusLink) sert à s'entraider pour réviser. Beaucoup d'élèves ici ont moins de 18 ans, donc les règles sont strictes.
En une ligne : sois gentil, parle de révision et garde les informations personnelles pour toi.

**1. Reste sur le sujet**

Publie seulement des choses sur les études : leçons, exercices, examens, méthodes. Pas de publicité, pas de spam, pas de messages en chaîne.

**2. Respecte tout le monde**

- Pas d'insultes, de harcèlement, de menaces ni de moqueries.
- Pas de haine ni de discrimination sur l'origine, la région, la religion, le sexe, le handicap ou autre chose.
- Critique les idées, pas les personnes.

**3. Garde les informations personnelles pour toi**

- Ne partage pas de numéro, d'adresse, de compte de réseau social, de photo de personne ni le nom de ton école, pour toi ou pour quelqu'un d'autre.
- Ne demande pas d'informations personnelles aux autres élèves et n'essaie pas de continuer sur une autre application.
- N'envoie jamais d'argent ni de code à quelqu'un rencontré dans l'application.

**4. Photos de notes et de bureau**

- Seulement tes notes et ton bureau. Pas de visage, même pas le tien, et personne d'autre sur la photo.
- Avant de publier, regarde chaque page : pas de nom, pas de numéro, pas de nom ni de cachet d'école, pas d'adresse, pas de relevé de notes.
- Choisis Privée quand tu n'es pas sûr. Toi seul peux voir une note privée.
- Une note publique peut être vue par tous les élèves. La photo du bureau peut être vue par tous les élèves pendant 24 heures.
- Notre serveur vérifie chaque photo automatiquement avant que d'autres élèves la voient. Il peut se tromper : regarde d'abord tes pages toi-même.
- Les réactions servent à encourager. Il n'y a ni commentaires ni messages.

**5. Tolérance zéro**

Tout contenu sexuel, tout abus ou toute exploitation sexuelle d'un enfant ou d'un adolescent, toute tentative de contacter un mineur dans ce but, la violence, la drogue ou les armes : le compte est supprimé tout de suite. Quand la loi l'exige, nous prévenons les autorités.

**6. Révision honnête**

- Ne publie pas de sujets ou de réponses qui ont fuité pendant un vrai examen.
- Ne présente pas une supposition comme un fait officiel (dates, résultats, règles). Dis d'où vient l'information.
- Ne copie pas et ne republie pas les contenus de Fhemt ailleurs.

**7. Signaler et bloquer**

Le menu ⋯ sur une photo ou sur la page d'un élève permet de signaler ou de bloquer. L'autre élève ne sait jamais qui a signalé. Après plusieurs signalements, une photo est masquée tout de suite, jusqu'à la vérification de notre équipe. Quand tu bloques quelqu'un, vous ne vous voyez plus. Signale honnêtement : un faux signalement est aussi une faute.

**8. Si les règles ne sont pas respectées**

Selon la gravité : le contenu est retiré, la publication est en pause 14 jours (après deux photos retirées), un avertissement, ou le compte est supprimé. Une faute grave mène à la suppression immédiate.

**9. Quelque chose ne va pas ?**

Si quelque chose t'inquiète dans l'application, signale-le, bloque la personne si tu peux, et parles-en à un parent ou à un professeur de confiance. Tu peux aussi nous écrire à kampuslink.team@kampus-link.com.
Fhemt est géré par Mpofu Professor, Sidi Amar, Annaba, Algérie.

## fr/delete-account.html

### Supprimer ton compte
Dernière mise à jour : 25 décembre 2026

Tu peux supprimer ton compte Fhemt (avant : KampusLink) et ses données à tout moment, avec ou sans l'application.

**Option 1 : dans l'application (tout de suite)**

Ouvre Fhemt, touche ton image en haut de l'accueil → Paramètres → Supprimer mon compte, puis confirme.

**Option 2 : par email (sans l'application)**

Écris à kampuslink.team@kampus-link.com avec l'adresse que tu utilises pour te connecter, avec l'objet « Supprimer mon compte ». Le parent ou tuteur légal d'un élève de moins de 18 ans peut aussi le demander ; donne-nous le pseudo de l'élève. Nous confirmons et supprimons en 7 jours au plus.

**Ce qui est supprimé**

- Ton compte et ton profil : nom, email, pseudo, avatar, choix d'études.
- Ta progression : leçons, cartes, résultats des quiz et des examens, temps d'étude, série de jours, XP et objets de la boutique.
- Tes photos : notes publiques et privées, et photos de bureau. Les fichiers sont supprimés de notre stockage, normalement la nuit suivante.
- Tes binômes, vos flammes communes, tes réactions et les élèves que tu suis.
- Tes réglages de rappels.
- Les signalements que tu as envoyés.

La suppression est définitive. Les copies de sauvegarde disparaissent quand elles expirent. Nous pouvons garder une trace minimale seulement si la loi l'exige ou pour éviter la fraude (voir la politique de confidentialité).

**Supprimer seulement tes photos**

Tu peux supprimer une photo sans supprimer ton compte. Dans l'application, ouvre Ma bibliothèque, appuie longtemps sur une note et choisis Supprimer ; ou ouvre la photo de ton bureau et choisis Supprimer.

**Questions**

kampuslink.team@kampus-link.com
Fhemt est géré par Mpofu Professor, Sidi Amar, Annaba, Algérie.

# ARABIC (TODO native-check)

## ar/privacy.html

### سياسة الخصوصية
آخر تحديث: 25 ديسمبر 2026

باختصار: فهمت تطبيق للمراجعة. نجمع ما يلزم لتشغيل حسابك وحفظ تقدّمك. لا نبيع بياناتك، ولا نعرض إعلانات، ويمكنك حذف حسابك في أي وقت.

**1. من نحن**

فهمت (سابقًا KampusLink) تطبيق مراجعة لتلاميذ الثانوي في الجزائر الذين يحضّرون للبكالوريا. الحسابات التي أنشأها طلبة الجامعة سابقًا ما زالت تعمل. يدير فهمت (Fhemt) Mpofu Professor، سيدي عمار، عنابة، الجزائر. «نحن» تعني فريق فهمت. للتواصل: kampuslink.team@kampus-link.com.
فهمت تطبيق مستقل. لا علاقة له بوزارة التعليم العالي ولا بوزارة التربية الوطنية ولا بالديوان الوطني للامتحانات والمسابقات ولا بأي جامعة أو مؤسسة تعليمية.

**2. ما الذي نجمعه**

عند تسجيل الدخول بحساب Google: اسمك وبريدك الإلكتروني ومعرّف حسابك في Google. تعطينا Google هذه المعلومات، ولا نرى أبدًا كلمة سر حسابك.
ما تخبرنا به في البداية: اسم مستعار ولغتك وما تدرسه. في الجامعة: التخصص والسنة والسداسي. للبكالوريا: الشعبة والسنة والولاية. تُستعمل ولايتك فقط لمجاميع الولايات في المنافسات ولا تظهر أبدًا للتلاميذ الآخرين. لا نطلب اسم مؤسستك.
نشاطك في المراجعة: الدروس التي فتحتها وأنهيتها، البطاقات، أجوبة الاختبارات القصيرة والتمارين، نقاط الامتحانات التجريبية، وقت الدراسة، سلسلة الأيام، نقاط XP وإعدادات التذكير. بهذا يعمل التطبيق دون إنترنت وتستعيد تقدّمك على هاتف جديد.
تعلّمك (لتكييف المراجعة): عندما تراجع، يسجّل التطبيق ما تفعله مع كل سؤال ودرس: جوابك وهل هو صحيح، الوقت، هل استعملت مساعدة، الدروس التي فتحتها، الفيديوهات التي شاهدتها وخطة يومك. نستعمل ذلك فقط لاختيار ما تراجعه لاحقًا ومتى تعيده ومتى نذكّرك. ترتبط هذه التفاصيل بمعرّف مجهول، لا باسمك ولا ببريدك، وتُحذف بعد 60 يومًا. يُحفظ ملخص لتقدّمك مع حسابك لتستعيده على هاتف جديد، ويُحذف مع حسابك. لا نبيع هذه البيانات أبدًا ولا نستعملها للإعلانات.
ما ترسله إلينا: الأخطاء التي تبلّغ عنها في المحتوى والآراء التي ترسلها من التطبيق.
الصور التي تختار إضافتها (الملخصات والمكتب): صور لملخصاتك المكتوبة بخط اليد أو لمكتبك. تلتقطها بالكاميرا الخلفية، أو تختارها من المعرض بالنسبة للملخصات. يستلم التطبيق الصور التي اخترتها فقط ولا يرى بقية المعرض. قبل أن تغادر الصورة هاتفك، يصغّرها التطبيق ويحذف المعلومات المخفية في الملف (المكان والتاريخ ونوع الهاتف). قبل أن يتمكن تلاميذ آخرون من رؤية صورة، يفحصها خادمنا تلقائيًا (لا عُري، لا وجه، لا معلومات شخصية). يتم هذا الفحص لدى مزوّد التخزين Cloudflare، ولا تُرسل الصورة إلى أي مكان آخر. الصورة المرفوضة تبقى خاصة. لا تُفحص الملخصات الخاصة. إذا رأيت أن الفحص أخطأ فراسلنا. نحفظ أيضًا المادة التي تختارها والتفاعلات التي تعطيها وتستلمها ومن تتابع.
رفيق المراجعة: إذا ربطت حسابك بحساب صديق عن طريق رمز، نحفظ هذا الربط وشعلتكما المشتركة.
بيانات تقنية: تقارير الأعطال ومعلومات أساسية (نوع الهاتف، النظام، نسخة التطبيق، المنطقة الزمنية). نستعمل Google Firebase Analytics لإحصاء استعمال التطبيق (مثل الدروس المنتهية) دون اسمك أو بريدك، وليس للإعلانات أبدًا.
لا نجمع: جهات الاتصال، ولا أي صورة لم تختر إضافتها، ولا موقعك الدقيق، ولا رقم هاتفك، ولا تاريخ ميلادك، ولا اسم مؤسستك. لا إعلانات ولا تتبّع إعلاني.

**3. لماذا نستعملها**

- لإنشاء حسابك وإبقائك متصلًا.
- لعرض المواد المناسبة لك وحفظ ومزامنة تقدّمك وسلسلة أيامك ونقاط XP.
- لإرسال تذكيرات المراجعة. بعضها مبرمج على هاتفك وبعضها يرسله خادمنا في وقت يناسب عاداتك. يمكنك إيقافها أو اختيار الوقت في التطبيق.
- لعرض ملخصاتك العامة وصورة مكتبك على التلاميذ الآخرين، وإبقاء ملخصاتك الخاصة لك وحدك، وإرسال التنبيهات التي فعّلتها.
- لفحص الصور تلقائيًا قبل أن يراها تلاميذ آخرون، ومعالجة البلاغات، وإخفاء أو حذف الصور المخالفة للقواعد، ومنع إعادة نشر صورة محذوفة.
- لإصلاح الأعطال وحماية الخدمة ومنع التجاوزات (مثل نقاط XP المزيفة أو البلاغات الكاذبة).
- للرد عليك عندما تراسلنا.

نعالج بياناتك لأنك وافقت عند إنشاء حسابك، أو لأنها ضرورية للخدمة التي طلبتها، أو لأن القانون يلزمنا بذلك. يمكنك سحب موافقتك في أي وقت بحذف حسابك.

**4. من يمكنه رؤية بياناتك**

- التلاميذ الآخرون يرون فقط اسمك المستعار وصورتك الرمزية وشعبتك وسلسلة أيامك وعدد الدروس التي أنهيتها وما تختار جعله عامًا. لا يرون أبدًا بريدك ولا اسمك الحقيقي ولا ولايتك.

- الملخصات الخاصة: أنت وحدك تستطيع فتحها. ليس لها رابط عام.
- الملخصات العامة: يمكن لكل تلميذ يستعمل التطبيق رؤيتها، إلى أن تجعلها خاصة أو تحذفها.
- المكتب: يمكن لكل تلميذ يستعمل التطبيق رؤية الصورة لمدة 24 ساعة. بعدها لا يراها أحد.
- رفيق المراجعة: يرى اسمك المستعار وشعبتك وهل راجعت في ذلك اليوم (نعم أو لا). لا يرى أبدًا ملخصاتك الخاصة ولا أجوبتك ولا نقاطك.
- التفاعلات والمتابعون: يعلم التلميذ أن أحدهم تفاعل، ولا يعلم من هو. لا أحد يرى من يتابع من.

- فريقنا يمكنه فتح صورة عامة بلّغ عنها تلاميذ، ليقرر هل تبقى. أدواتنا لا تفتح الملخصات الخاصة.
- مزوّدو الخدمات الذين يشغّلون أجزاء من التطبيق لصالحنا، لهذه الخدمة فقط:

- Supabase: قاعدة البيانات وتسجيل الدخول وحفظ الحسابات.
- Cloudflare: استضافة الموقع وتخزين الملفات، ومنها صورك، في مساحة غير عامة، والفحص التلقائي للصور.
- Google: تسجيل الدخول بحساب Google، وGoogle Play، وFirebase Crashlytics (تقارير الأعطال)، وFirebase Analytics (ما دام في التطبيق).
- Telegram ومزوّد البريد الإلكتروني، لإيصال آرائك المرسلة من التطبيق إلى فريقنا.

- السلطات، فقط عندما يفرض القانون الجزائري ذلك.

لا نبيع بياناتك ولا نؤجرها لأحد.

**5. أين تُحفظ بياناتك**

يحفظ مزوّدونا البيانات على خوادم خارج الجزائر. البيانات مشفّرة أثناء انتقالها بين هاتفك وخوادمنا، ولا يستطيع كل حساب إلا قراءة بياناته الخاصة. تتم هذه التحويلات وفق شروط القانون رقم 18-07 المتعلق بحماية المعطيات ذات الطابع الشخصي، المعدّل.

**6. التلاميذ دون 18 سنة**

كثير من تلاميذ البكالوريا دون 18 سنة. إذا كنت منهم، يمكنك استعمال فهمت فقط بإذن والدك أو وليّك الشرعي. يمكنه مراسلتنا في أي وقت ليعرف البيانات التي لدينا عنك أو ليطلب حذف حسابك.
نحتفظ بأقل قدر من بيانات تلاميذ البكالوريا: لا اسم مؤسسة، لا تاريخ ميلاد، لا صورة شخصية حرة، لا تعليقات ولا رسائل خاصة بين التلاميذ. لا يقترح عليك التطبيق أشخاصًا، ولا يستطيع أحد البحث عنك. يمكن للوالد أو الولي أن يطلب منا حذف أي صورة.
فهمت غير موجّه للأطفال دون 13 سنة. إذا علمنا أن طفلًا دون 13 سنة لديه حساب، نحذفه.

**7. مدة حفظ البيانات**

- الحساب والتقدّم (مع الملخص): ما دام حسابك موجودًا.
- تفاصيل التعلّم: 60 يومًا.
- صور المكتب: تظهر 24 ساعة، ثم يُحذف الملف، عادةً في الليلة التالية.
- الملخصات: إلى أن تحذفها. يختفي الملخص المحذوف من التطبيق فورًا وتُحذف ملفات صوره، عادةً في الليلة التالية.
- صورة مبلّغ عنها: إلى أن يقرر فريقنا. إذا حُذفت لمخالفتها القواعد، نحتفظ فقط ببصمة رقمية للملف (لا الصورة ولا اسمك) حتى لا تُنشر من جديد.
- الآراء والأخطاء المبلّغ عنها: فقط المدة اللازمة لحل المشكلة.
- تقارير الأعطال: ما دام مزوّدنا يحفظها، وهي مدة محدودة.

عندما تحذف حسابك، نحذف الحساب والبيانات المرتبطة به. تختفي النسخ الاحتياطية عند انتهاء مدتها. قد نحتفظ بأثر أدنى فقط إذا فرض القانون ذلك أو لمنع الاحتيال.

**8. حقوقك**

يمكنك في أي وقت:

- أن تسأل عن البيانات التي لدينا عنك (الاطلاع)؛
- أن تصححها (في التطبيق أو بمراسلتنا)؛
- أن تعترض على استعمال بياناتك أو تسحب موافقتك؛
- أن تحذف حسابك في التطبيق أو بالبريد (انظر حذف الحساب)؛
- أن توقف التذكيرات في التطبيق.

اكتب إلى kampuslink.team@kampus-link.com من البريد الذي تسجّل به الدخول. نجيب خلال 30 يومًا. يمكنك أيضًا التوجه إلى السلطة الوطنية لحماية المعطيات ذات الطابع الشخصي (ANPDP).

**9. تسرّب البيانات**

إذا عرّض حادث أمني بياناتك للخطر، نخبر السلطة الوطنية والأشخاص المعنيين بكلمات بسيطة، في أسرع وقت وضمن المدة التي يحددها القانون.

**10. التغييرات**

إذا غيّرنا هذه السياسة تغييرًا مهمًا، نخبرك في التطبيق قبل تطبيقه.

**11. التواصل**

يدير فهمت (Fhemt) Mpofu Professor، سيدي عمار، عنابة، الجزائر. · kampuslink.team@kampus-link.com

## ar/terms.html

### شروط الاستخدام
آخر تحديث: 25 ديسمبر 2026

هذه قواعد استعمال فهمت. بإنشاء حساب أو باستعمال التطبيق فأنت توافق عليها. إذا كنت دون 18 سنة، اقرأها مع أحد والديك أو وليّك.

**1. ما هو فهمت**

فهمت (سابقًا KampusLink) تطبيق مراجعة مجاني لتلاميذ البكالوريا في الجزائر: دروس قصيرة، بطاقات، اختبارات قصيرة، تمارين، امتحانات تجريبية ومتجر XP. يعمل دون إنترنت بعد تنزيل المحتوى. يدير فهمت (Fhemt) Mpofu Professor، سيدي عمار، عنابة، الجزائر.
فهمت تطبيق مستقل. لا علاقة له بوزارة التعليم العالي ولا بوزارة التربية الوطنية ولا بالديوان الوطني للامتحانات والمسابقات ولا بأي جامعة أو مؤسسة تعليمية، ولم تعتمده أي جهة منها. لا يعوّض أساتذتك ولا دروسك ولا المعلومات الرسمية.

**2. من يمكنه استعماله**

- فهمت موجّه لتلاميذ الثانوي الذين يحضّرون للبكالوريا. الحسابات التي أنشأها طلبة الجامعة سابقًا ما زالت تعمل.
- إذا كنت دون 18 سنة، تحتاج إلى إذن والدك أو وليّك الشرعي.
- يجب أن يكون عمرك 13 سنة على الأقل.
- حساب واحد لكل شخص. يجب أن تكون المعلومات التي تعطيها في البداية صحيحة.

**3. حسابك**

- تسجّل الدخول بحساب Google. احمِ حسابك؛ أنت مسؤول عمّا يحدث فيه.
- اختر اسمًا مستعارًا لا ينتحل شخصية أحد ولا يحتوي على إهانة أو معلومات شخصية أو روابط.
- إذا كنت تتشارك الهاتف مع غيرك، سجّل الخروج عند الانتهاء.
- يمكنك حذف حسابك في أي وقت من التطبيق (انظر حذف الحساب).

**4. محتوانا**

- يكتب فريق فهمت الدروس والبطاقات والأسئلة، جزئيًا بمساعدة أدوات الذكاء الاصطناعي، ويقارنها بالبرامج الرسمية. قد تبقى فيها أخطاء. استعمل زر الإبلاغ وسنصحّحها.
- تُعرض أسئلة البكالوريا السابقة مع مصدرها (السنة والشعبة). مصدرها المواضيع الرسمية. حلولنا من إعدادنا وليست تصحيحًا رسميًا.
- يساعدك فهمت على المراجعة. لا يضمن أي نقطة أو نتيجة.
- المحتوى لاستعمالك الشخصي. لا تنسخه ولا تبعه ولا تعد نشره بكميات كبيرة، ولا تستعمل برامج آلية لتنزيله.

**5. ما تنشره**

يبقى ما تنشره ملكًا لك: صور ملخصاتك ومكتبك، وبلاغاتك وآراؤك. تسمح لنا بحفظ صورك وعرضها في التطبيق بالطريقة التي اخترتها (خاص أو عام أو 24 ساعة للمكتب)، وباستعمال البلاغات والآراء للتصحيح والإشراف. لا نستعمل صورك للإعلانات. يمكنك حذف صورة في أي وقت.

- انشر ملخصاتك أنت ومكتبك أنت فقط. لا وجه، لا اسم، لا رقم هاتف، لا اسم مؤسسة، ولا صفحات منسوخة من كتاب لا تملك حق مشاركته.
- للنشر العام يجب أن تسجّل الدخول بحساب Google وأن يكون عمر حسابك في فهمت 3 أيام على الأقل. توجد حدود يومية.
- قبل أن يتمكن تلاميذ آخرون من رؤية صورة، يفحصها خادمنا تلقائيًا (لا عُري، لا وجه، لا معلومات شخصية). الصورة المرفوضة تبقى خاصة.
- لا يصحّح أحد في فهمت محتوى ملخصات التلاميذ، وقد تحتوي على أخطاء. دروس التطبيق وأساتذتك أولًا.
- الصورة التي يبلّغ عنها عدة تلاميذ تُخفى إلى أن نراجعها. بعد حذف صورتين يتوقف النشر العام 14 يومًا.
- يجب أن تقبل هذه الشروط وقواعد المجتمع في التطبيق قبل أول صورة لك.

احترم قواعد المجتمع. يمكننا حذف أي محتوى يخالفها.

**6. نقاط XP ومتجر XP**

- تكسب نقاط XP بالمراجعة. هي نقاط لعب: ليست لها قيمة مالية، ولا تُشترى ولا تُباع ولا تُحوّل ولا تُستبدل بالمال.
- يمكنك صرف نقاطك في المتجر (مثلًا على صور رمزية). ليست لهذه العناصر قيمة مالية أيضًا.
- يمكننا تغيير القواعد والأسعار والعناصر، ووضع حدود يومية، وسحب النقاط أو العناصر المكتسبة بالغش أو بسبب خلل.

**7. الممنوعات**

- الغش في نقاط XP أو سلسلة الأيام، أو استعمال برامج آلية، أو إنشاء حسابات مزيفة.
- البلاغات الكاذبة أو التعسفية.
- نشر محتوى جنسي أو عنيف أو يحضّ على الكراهية أو مهين، أو صور أشخاص آخرين.
- محاولة الدخول إلى حسابات الآخرين أو بياناتهم، أو مهاجمة الخدمة أو إثقالها.
- استعمال فهمت للغش أثناء امتحان حقيقي.
- كل ما يخالف القانون الجزائري.

**8. التعليق**

يمكننا تقييد أو تعليق أو حذف حساب يخالف هذه الشروط أو يعرّض تلاميذ آخرين للخطر. نحذّر أولًا عندما يكون ذلك ممكنًا. إذا رأيت أننا أخطأنا فراسلنا.

**9. توفر الخدمة**

نعمل على أن يبقى فهمت متاحًا وتقدّمك محفوظًا، لكن الخدمة قد تتوقف أحيانًا (صيانة أو مشكل في الخادم). المحتوى الذي نزّلته يعمل دون إنترنت. يمكننا تغيير أو إضافة أو إزالة وظائف ومحتوى.

**10. المسؤولية**

فهمت مجاني ويُقدّم «كما هو». في حدود القانون، لسنا مسؤولين عن القرارات المبنية على التطبيق ولا عن نتائج الامتحانات ولا عن خسائر سببها أحداث خارجة عن سيطرتنا. لا شيء هنا يلغي الحقوق التي يمنحك إياها القانون الجزائري.

**11. التغييرات**

إذا غيّرنا هذه الشروط تغييرًا مهمًا، نخبرك في التطبيق قبل تطبيقه. إذا لم توافق، يمكنك حذف حسابك.

**12. القانون**

تخضع هذه الشروط للقانون الجزائري. قبل اللجوء إلى القضاء، راسلنا لنبحث عن حل معًا.

**13. التواصل**

يدير فهمت (Fhemt) Mpofu Professor، سيدي عمار، عنابة، الجزائر. · kampuslink.team@kampus-link.com

## ar/community-guidelines.html

### قواعد المجتمع
آخر تحديث: 25 ديسمبر 2026

فهمت (سابقًا KampusLink) مكان نتعاون فيه على المراجعة. كثير من التلاميذ هنا دون 18 سنة، لذلك القواعد صارمة.
في سطر واحد: كن لطيفًا، ابقَ في موضوع الدراسة، واحتفظ بالمعلومات الشخصية لنفسك.

**1. ابقَ في الموضوع**

انشر ما يخص الدراسة فقط: دروس، تمارين، امتحانات، طرق مراجعة. لا إعلانات ولا رسائل مزعجة ولا رسائل متسلسلة.

**2. احترم الجميع**

- لا إهانات ولا تنمّر ولا تهديد ولا سخرية من تلميذ آخر.
- لا كراهية ولا تمييز بسبب الأصل أو المنطقة أو الدين أو الجنس أو الإعاقة أو غير ذلك.
- انتقد الأفكار لا الأشخاص.

**3. احتفظ بالمعلومات الشخصية لنفسك**

- لا تنشر رقم هاتف أو عنوانًا أو حسابًا على مواقع التواصل أو صورة شخص أو اسم مؤسستك، لك أو لغيرك.
- لا تطلب معلومات شخصية من التلاميذ ولا تحاول نقل الحديث إلى تطبيق آخر.
- لا ترسل أبدًا مالًا أو رموزًا إلى شخص عرفته في التطبيق.

**4. صور الملخصات والمكتب**

- ملخصاتك أنت ومكتبك أنت فقط. لا وجوه، ولا حتى وجهك، ولا أشخاص آخرون في الصورة.
- قبل النشر انظر إلى كل صفحة: لا اسم، لا رقم هاتف، لا اسم مؤسسة، لا ختم، لا عنوان، لا كشف نقاط.
- اختر خاص إذا لم تكن متأكدًا. أنت وحدك ترى الملخص الخاص.
- يمكن لكل التلاميذ رؤية الملخص العام. ويمكن لكل التلاميذ رؤية صورة المكتب لمدة 24 ساعة.
- يفحص خادمنا كل صورة تلقائيًا قبل أن يراها تلاميذ آخرون. قد يفوته شيء، لذلك راجع صفحاتك بنفسك أولًا.
- التفاعلات للتشجيع. لا توجد تعليقات ولا رسائل.

**5. لا تسامح**

أي محتوى جنسي، أو أي اعتداء أو استغلال جنسي لطفل أو مراهق، أو أي محاولة للتواصل مع قاصر لهذا الغرض، أو العنف أو المخدرات أو الأسلحة: يُحذف الحساب فورًا. عندما يفرض القانون ذلك، نبلّغ السلطات.

**6. مراجعة نزيهة**

- لا تنشر مواضيع مسرّبة أو أجوبة أثناء امتحان حقيقي.
- لا تقدّم تخمينًا على أنه معلومة رسمية (تواريخ، نتائج، قوانين). اذكر مصدر معلومتك.
- لا تنسخ محتوى فهمت ولا تعد نشره خارج التطبيق.

**7. الإبلاغ والحظر**

استعمل القائمة ⋯ على صورة أو على صفحة تلميذ للإبلاغ أو الحظر. لا يعرف التلميذ الآخر أبدًا من بلّغ. بعد عدة بلاغات تُخفى الصورة فورًا إلى أن يراجعها فريقنا. عندما تحظر شخصًا، لن يرى أحدكما الآخر بعد ذلك. بلّغ بصدق: البلاغ الكاذب مخالفة أيضًا.

**8. ماذا يحدث عند مخالفة القواعد**

حسب الخطورة: يُحذف المحتوى، أو يتوقف النشر العام 14 يومًا (بعد حذف صورتين)، أو تحذير، أو يُحذف الحساب. المخالفات الخطيرة تؤدي إلى الحذف الفوري.

**9. هل هناك ما يقلقك؟**

إذا أقلقك شيء في التطبيق، بلّغ عنه، واحظر الشخص إن أمكن، وأخبر أحد والديك أو أستاذًا تثق به. يمكنك أيضًا مراسلتنا على kampuslink.team@kampus-link.com.
يدير فهمت (Fhemt) Mpofu Professor، سيدي عمار، عنابة، الجزائر.

## ar/delete-account.html

### حذف حسابك
آخر تحديث: 25 ديسمبر 2026

يمكنك حذف حسابك في فهمت (سابقًا KampusLink) وبياناته في أي وقت، مع التطبيق أو دونه.

**الطريقة 1: من التطبيق (فورًا)**

افتح فهمت، اضغط على صورتك أعلى الصفحة الرئيسية ← الإعدادات ← حذف حسابي، ثم أكّد.

**الطريقة 2: بالبريد الإلكتروني (دون التطبيق)**

اكتب إلى kampuslink.team@kampus-link.com من البريد الذي تسجّل به الدخول، بعنوان «حذف حسابي». يمكن أيضًا لوالد أو وليّ تلميذ دون 18 سنة أن يطلب ذلك؛ اذكر الاسم المستعار للتلميذ. نؤكد ونحذف خلال 7 أيام.

**ما الذي يُحذف**

- حسابك وملفك: الاسم والبريد والاسم المستعار والصورة الرمزية وخيارات الدراسة.
- تقدّمك: الدروس والبطاقات ونتائج الاختبارات والامتحانات ووقت الدراسة وسلسلة الأيام ونقاط XP وعناصر المتجر.
- صورك: الملخصات العامة والخاصة وصور المكتب. تُحذف الملفات من مساحة التخزين، عادةً في الليلة التالية.
- رفاق المراجعة وشعلاتكم المشتركة والتفاعلات التي أعطيتها ومن تتابع.
- إعدادات التذكير.
- البلاغات التي أرسلتها.

الحذف نهائي ولا يمكن التراجع عنه. تختفي النسخ الاحتياطية عند انتهاء مدتها. قد نحتفظ بأثر أدنى فقط إذا فرض القانون ذلك أو لمنع الاحتيال (انظر سياسة الخصوصية).

**حذف صورك فقط**

لا تحتاج إلى حذف حسابك لحذف صورة. في التطبيق افتح مكتبتي، واضغط مطولًا على ملخص واختر حذف؛ أو افتح صورة مكتبك واختر حذف.

**أسئلة**

kampuslink.team@kampus-link.com
يدير فهمت (Fhemt) Mpofu Professor، سيدي عمار، عنابة، الجزائر.
