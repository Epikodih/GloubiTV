import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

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

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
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
    Locale('en'),
    Locale('fr')
  ];

  /// No description provided for @connectingToServer.
  ///
  /// In fr, this message translates to:
  /// **'Connexion au serveur'**
  String get connectingToServer;

  /// No description provided for @retry.
  ///
  /// In fr, this message translates to:
  /// **'Réessayer'**
  String get retry;

  /// No description provided for @retryConnectionLabel.
  ///
  /// In fr, this message translates to:
  /// **'Réessayer de se connecter au serveur'**
  String get retryConnectionLabel;

  /// No description provided for @unexpectedError.
  ///
  /// In fr, this message translates to:
  /// **'Erreur inattendue : {details}'**
  String unexpectedError(String details);

  /// No description provided for @createAccount.
  ///
  /// In fr, this message translates to:
  /// **'Créer un compte'**
  String get createAccount;

  /// No description provided for @createAccountButton.
  ///
  /// In fr, this message translates to:
  /// **'Créer le compte'**
  String get createAccountButton;

  /// No description provided for @creating.
  ///
  /// In fr, this message translates to:
  /// **'Création...'**
  String get creating;

  /// No description provided for @back.
  ///
  /// In fr, this message translates to:
  /// **'Retour'**
  String get back;

  /// No description provided for @name.
  ///
  /// In fr, this message translates to:
  /// **'Nom'**
  String get name;

  /// No description provided for @nameHint.
  ///
  /// In fr, this message translates to:
  /// **'Prénom ou pseudo'**
  String get nameHint;

  /// No description provided for @enterName.
  ///
  /// In fr, this message translates to:
  /// **'Entrez un nom.'**
  String get enterName;

  /// No description provided for @choosePhoto.
  ///
  /// In fr, this message translates to:
  /// **'Choisir ma photo'**
  String get choosePhoto;

  /// No description provided for @imagePickError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de choisir une image ici.'**
  String get imagePickError;

  /// No description provided for @avatarIcon.
  ///
  /// In fr, this message translates to:
  /// **'Icône {number}'**
  String avatarIcon(int number);

  /// No description provided for @avatarIconSelected.
  ///
  /// In fr, this message translates to:
  /// **'Icône {number}, sélectionnée'**
  String avatarIconSelected(int number);

  /// No description provided for @age.
  ///
  /// In fr, this message translates to:
  /// **'Âge'**
  String get age;

  /// No description provided for @ageYears.
  ///
  /// In fr, this message translates to:
  /// **'{age} ans'**
  String ageYears(int age);

  /// No description provided for @decreaseAge.
  ///
  /// In fr, this message translates to:
  /// **'Diminuer l\'âge'**
  String get decreaseAge;

  /// No description provided for @increaseAge.
  ///
  /// In fr, this message translates to:
  /// **'Augmenter l\'âge'**
  String get increaseAge;

  /// No description provided for @language.
  ///
  /// In fr, this message translates to:
  /// **'Langue'**
  String get language;

  /// No description provided for @childProfile.
  ///
  /// In fr, this message translates to:
  /// **'Profil enfant'**
  String get childProfile;

  /// No description provided for @childProfileSemantic.
  ///
  /// In fr, this message translates to:
  /// **'Profil enfant (contrôle parental)'**
  String get childProfileSemantic;

  /// No description provided for @yes.
  ///
  /// In fr, this message translates to:
  /// **'Oui'**
  String get yes;

  /// No description provided for @no.
  ///
  /// In fr, this message translates to:
  /// **'Non'**
  String get no;

  /// No description provided for @noContentBlocked.
  ///
  /// In fr, this message translates to:
  /// **'Aucun contenu bloqué'**
  String get noContentBlocked;

  /// No description provided for @noContentBlockedAdult.
  ///
  /// In fr, this message translates to:
  /// **'Aucun contenu bloqué (18 ans et +)'**
  String get noContentBlockedAdult;

  /// No description provided for @blocksRatingAndAbove.
  ///
  /// In fr, this message translates to:
  /// **'Bloque les +{rating} et plus'**
  String blocksRatingAndAbove(int rating);

  /// No description provided for @continueWithoutPhone.
  ///
  /// In fr, this message translates to:
  /// **'Continuer sans téléphone'**
  String get continueWithoutPhone;

  /// No description provided for @quitConfirm.
  ///
  /// In fr, this message translates to:
  /// **'Quitter GloubiTV ?'**
  String get quitConfirm;

  /// No description provided for @totalDuration.
  ///
  /// In fr, this message translates to:
  /// **'{duration} au total'**
  String totalDuration(String duration);

  /// No description provided for @quitApp.
  ///
  /// In fr, this message translates to:
  /// **'Quitter'**
  String get quitApp;

  /// No description provided for @pairingTitle.
  ///
  /// In fr, this message translates to:
  /// **'Connecter la télécommande'**
  String get pairingTitle;

  /// No description provided for @pairingInstruction.
  ///
  /// In fr, this message translates to:
  /// **'Scannez le QR code avec l’appareil photo du téléphone : la télécommande s’ouvre dans le navigateur. Ou saisissez le code dans l’application.'**
  String get pairingInstruction;

  /// No description provided for @newCode.
  ///
  /// In fr, this message translates to:
  /// **'Nouveau code'**
  String get newCode;

  /// No description provided for @newCodeCooldown.
  ///
  /// In fr, this message translates to:
  /// **'Nouveau code ({seconds} s)'**
  String newCodeCooldown(int seconds);

  /// No description provided for @newCodeSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Générer un nouveau code et un nouveau QR code'**
  String get newCodeSemantics;

  /// No description provided for @newCodeCoolingSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Nouveau code, disponible dans quelques secondes'**
  String get newCodeCoolingSemantics;

  /// No description provided for @expiresIn.
  ///
  /// In fr, this message translates to:
  /// **'Expire dans {time}'**
  String expiresIn(String time);

  /// No description provided for @expiresSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Le code expire dans {minutes} minutes'**
  String expiresSemantics(int minutes);

  /// No description provided for @pairingCodeSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Code d’appairage : {code}'**
  String pairingCodeSemantics(String code);

  /// No description provided for @pairingQrSemantics.
  ///
  /// In fr, this message translates to:
  /// **'QR code d’appairage'**
  String get pairingQrSemantics;

  /// No description provided for @switchLanguageLabel.
  ///
  /// In fr, this message translates to:
  /// **'Changer de langue'**
  String get switchLanguageLabel;

  /// No description provided for @noAccountYet.
  ///
  /// In fr, this message translates to:
  /// **'Aucun compte pour l’instant'**
  String get noAccountYet;

  /// No description provided for @whoIsWatching.
  ///
  /// In fr, this message translates to:
  /// **'Qui regarde ?'**
  String get whoIsWatching;

  /// No description provided for @createOrGuest.
  ///
  /// In fr, this message translates to:
  /// **'Créez un compte ou regardez en tant qu’invité'**
  String get createOrGuest;

  /// No description provided for @createCard.
  ///
  /// In fr, this message translates to:
  /// **'Créer'**
  String get createCard;

  /// No description provided for @guestCard.
  ///
  /// In fr, this message translates to:
  /// **'Invité'**
  String get guestCard;

  /// No description provided for @continueAsGuest.
  ///
  /// In fr, this message translates to:
  /// **'Continuer en invité'**
  String get continueAsGuest;

  /// No description provided for @accountSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Compte {name}'**
  String accountSemantics(String name);

  /// No description provided for @accountLockedSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Compte {name}, protégé par un code PIN'**
  String accountLockedSemantics(String name);

  /// No description provided for @pairingButton.
  ///
  /// In fr, this message translates to:
  /// **'Appairage'**
  String get pairingButton;

  /// No description provided for @backToPairingLabel.
  ///
  /// In fr, this message translates to:
  /// **'Revenir à l’écran d’appairage'**
  String get backToPairingLabel;

  /// No description provided for @profile.
  ///
  /// In fr, this message translates to:
  /// **'Profil'**
  String get profile;

  /// No description provided for @profileMenuSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Menu du profil {name}'**
  String profileMenuSemantics(String name);

  /// No description provided for @closeMenu.
  ///
  /// In fr, this message translates to:
  /// **'Fermer le menu'**
  String get closeMenu;

  /// No description provided for @switchProfile.
  ///
  /// In fr, this message translates to:
  /// **'Changer de profil'**
  String get switchProfile;

  /// No description provided for @pinTitle.
  ///
  /// In fr, this message translates to:
  /// **'Code PIN requis'**
  String get pinTitle;

  /// No description provided for @pinSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Entrez le code PIN pour modifier la restriction d’âge.'**
  String get pinSubtitle;

  /// No description provided for @newPinTitle.
  ///
  /// In fr, this message translates to:
  /// **'Choisis un code PIN'**
  String get newPinTitle;

  /// No description provided for @newPinSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Il protège le contrôle parental de ce compte.'**
  String get newPinSubtitle;

  /// No description provided for @confirmPinTitle.
  ///
  /// In fr, this message translates to:
  /// **'Confirme le code PIN'**
  String get confirmPinTitle;

  /// No description provided for @confirmPinSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Tape le même code une seconde fois.'**
  String get confirmPinSubtitle;

  /// No description provided for @pinMismatch.
  ///
  /// In fr, this message translates to:
  /// **'Les deux codes ne correspondent pas.'**
  String get pinMismatch;

  /// No description provided for @pinResetSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Ton code PIN a été effacé. Choisis-en un nouveau pour entrer.'**
  String get pinResetSubtitle;

  /// No description provided for @adultPinTitle.
  ///
  /// In fr, this message translates to:
  /// **'Code PIN d’un adulte'**
  String get adultPinTitle;

  /// No description provided for @adultPinCreateSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Un adulte doit autoriser la création d’un compte sans restriction.'**
  String get adultPinCreateSubtitle;

  /// No description provided for @adultPinDeleteSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Un adulte doit autoriser la suppression d’un compte.'**
  String get adultPinDeleteSubtitle;

  /// No description provided for @editAccounts.
  ///
  /// In fr, this message translates to:
  /// **'Modifier'**
  String get editAccounts;

  /// No description provided for @editDone.
  ///
  /// In fr, this message translates to:
  /// **'Terminé'**
  String get editDone;

  /// No description provided for @manageAccounts.
  ///
  /// In fr, this message translates to:
  /// **'Gérer les comptes'**
  String get manageAccounts;

  /// No description provided for @chooseAccountToDelete.
  ///
  /// In fr, this message translates to:
  /// **'Choisis le compte à supprimer.'**
  String get chooseAccountToDelete;

  /// No description provided for @deleteAccount.
  ///
  /// In fr, this message translates to:
  /// **'Supprimer'**
  String get deleteAccount;

  /// No description provided for @deleteAccountSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Supprimer le compte de {name}'**
  String deleteAccountSemantics(String name);

  /// No description provided for @deleteAccountTitle.
  ///
  /// In fr, this message translates to:
  /// **'Supprimer le compte de {name} ?'**
  String deleteAccountTitle(String name);

  /// No description provided for @deleteAccountBody.
  ///
  /// In fr, this message translates to:
  /// **'Ses favoris, sa liste « À regarder » et sa reprise de lecture seront perdus. Les fichiers ne sont pas touchés.'**
  String get deleteAccountBody;

  /// No description provided for @pinWrong.
  ///
  /// In fr, this message translates to:
  /// **'Code PIN incorrect.'**
  String get pinWrong;

  /// No description provided for @pinDigitSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Chiffre {digit}'**
  String pinDigitSemantics(String digit);

  /// No description provided for @deleteDigit.
  ///
  /// In fr, this message translates to:
  /// **'Effacer'**
  String get deleteDigit;

  /// No description provided for @cancel.
  ///
  /// In fr, this message translates to:
  /// **'Annuler'**
  String get cancel;

  /// No description provided for @save.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer'**
  String get save;

  /// No description provided for @saving.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrement...'**
  String get saving;

  /// No description provided for @pinWillBeAsked.
  ///
  /// In fr, this message translates to:
  /// **'Le code PIN sera demandé à l’enregistrement.'**
  String get pinWillBeAsked;

  /// No description provided for @sectionMovies.
  ///
  /// In fr, this message translates to:
  /// **'Films'**
  String get sectionMovies;

  /// No description provided for @sectionSeries.
  ///
  /// In fr, this message translates to:
  /// **'Séries'**
  String get sectionSeries;

  /// No description provided for @sectionMusic.
  ///
  /// In fr, this message translates to:
  /// **'Musique'**
  String get sectionMusic;

  /// No description provided for @sectionPodcasts.
  ///
  /// In fr, this message translates to:
  /// **'Podcasts'**
  String get sectionPodcasts;

  /// No description provided for @libraryLoadError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de charger la médiathèque.'**
  String get libraryLoadError;

  /// No description provided for @noMediaForProfile.
  ///
  /// In fr, this message translates to:
  /// **'Aucun média disponible pour ce profil.'**
  String get noMediaForProfile;

  /// No description provided for @guestName.
  ///
  /// In fr, this message translates to:
  /// **'Invité'**
  String get guestName;

  /// No description provided for @navSearch.
  ///
  /// In fr, this message translates to:
  /// **'Rechercher'**
  String get navSearch;

  /// No description provided for @navHome.
  ///
  /// In fr, this message translates to:
  /// **'Accueil'**
  String get navHome;

  /// No description provided for @navContinue.
  ///
  /// In fr, this message translates to:
  /// **'Continuer'**
  String get navContinue;

  /// No description provided for @navWatchlist.
  ///
  /// In fr, this message translates to:
  /// **'À regarder'**
  String get navWatchlist;

  /// No description provided for @navFavorites.
  ///
  /// In fr, this message translates to:
  /// **'Favoris'**
  String get navFavorites;

  /// No description provided for @libraryNavigation.
  ///
  /// In fr, this message translates to:
  /// **'Menu de la médiathèque'**
  String get libraryNavigation;

  /// No description provided for @searchHint.
  ///
  /// In fr, this message translates to:
  /// **'Rechercher dans tout le media center'**
  String get searchHint;

  /// No description provided for @settings.
  ///
  /// In fr, this message translates to:
  /// **'Paramètres'**
  String get settings;

  /// No description provided for @sourcesTitle.
  ///
  /// In fr, this message translates to:
  /// **'Dossiers du media center'**
  String get sourcesTitle;

  /// No description provided for @sourcesHint.
  ///
  /// In fr, this message translates to:
  /// **'Les dossiers que le media center scanne pour remplir la médiathèque. Tape un chemin (clavier du téléphone) ou parcours les dossiers.'**
  String get sourcesHint;

  /// No description provided for @sourcePathLabel.
  ///
  /// In fr, this message translates to:
  /// **'Chemin du dossier'**
  String get sourcePathLabel;

  /// No description provided for @sourcePathHint.
  ///
  /// In fr, this message translates to:
  /// **'D:\\Films ou smb://nas/films'**
  String get sourcePathHint;

  /// No description provided for @browse.
  ///
  /// In fr, this message translates to:
  /// **'Parcourir…'**
  String get browse;

  /// No description provided for @addSource.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter'**
  String get addSource;

  /// No description provided for @removeSource.
  ///
  /// In fr, this message translates to:
  /// **'Retirer'**
  String get removeSource;

  /// No description provided for @rescanFromZero.
  ///
  /// In fr, this message translates to:
  /// **'Rescanner de zéro'**
  String get rescanFromZero;

  /// No description provided for @rescanFromZeroConfirm.
  ///
  /// In fr, this message translates to:
  /// **'Vider la médiathèque et tout rescanner ? Les médias sont retrouvés, mais la progression, les favoris, les playlists et la file d’attente sont effacés. Les fichiers et les dossiers ne sont pas touchés.'**
  String get rescanFromZeroConfirm;

  /// No description provided for @scanAll.
  ///
  /// In fr, this message translates to:
  /// **'Tout scanner'**
  String get scanAll;

  /// No description provided for @scanAllStarted.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =0{Aucun dossier à scanner.} =1{Scan d’un dossier lancé.} other{Scan des {count} dossiers lancé.}}'**
  String scanAllStarted(int count);

  /// No description provided for @rescan.
  ///
  /// In fr, this message translates to:
  /// **'Rescanner'**
  String get rescan;

  /// No description provided for @noSources.
  ///
  /// In fr, this message translates to:
  /// **'Aucun dossier pour l’instant : ajoutes-en un pour remplir la médiathèque.'**
  String get noSources;

  /// No description provided for @enterFolder.
  ///
  /// In fr, this message translates to:
  /// **'Indique d’abord un dossier.'**
  String get enterFolder;

  /// No description provided for @folderPickError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible d’ouvrir le sélecteur de dossier.'**
  String get folderPickError;

  /// No description provided for @sourcesLoadError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de charger les dossiers.'**
  String get sourcesLoadError;

  /// No description provided for @sourceOnline.
  ///
  /// In fr, this message translates to:
  /// **'En ligne'**
  String get sourceOnline;

  /// No description provided for @sourceOffline.
  ///
  /// In fr, this message translates to:
  /// **'Hors ligne'**
  String get sourceOffline;

  /// No description provided for @sourceError.
  ///
  /// In fr, this message translates to:
  /// **'Erreur'**
  String get sourceError;

  /// No description provided for @sourceUnknown.
  ///
  /// In fr, this message translates to:
  /// **'Pas encore vérifié'**
  String get sourceUnknown;

  /// No description provided for @neverScanned.
  ///
  /// In fr, this message translates to:
  /// **'Jamais scanné'**
  String get neverScanned;

  /// No description provided for @lastScan.
  ///
  /// In fr, this message translates to:
  /// **'Dernier scan : {date}'**
  String lastScan(String date);

  /// No description provided for @sourceMediaCount.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =0{Aucun média} =1{1 média} other{{count} médias}}'**
  String sourceMediaCount(int count);

  /// No description provided for @sourceAdded.
  ///
  /// In fr, this message translates to:
  /// **'« {name} » ajouté : le scan commence.'**
  String sourceAdded(String name);

  /// No description provided for @sourceRemoved.
  ///
  /// In fr, this message translates to:
  /// **'« {name} » retiré.'**
  String sourceRemoved(String name);

  /// No description provided for @scanStarted.
  ///
  /// In fr, this message translates to:
  /// **'Scan de « {name} » lancé.'**
  String scanStarted(String name);

  /// No description provided for @removeSourceConfirm.
  ///
  /// In fr, this message translates to:
  /// **'Retirer « {name} » ? Ses médias disparaîtront de la médiathèque (les fichiers ne sont pas supprimés).'**
  String removeSourceConfirm(String name);

  /// No description provided for @close.
  ///
  /// In fr, this message translates to:
  /// **'Fermer'**
  String get close;

  /// No description provided for @play.
  ///
  /// In fr, this message translates to:
  /// **'Lecture'**
  String get play;

  /// No description provided for @playSoon.
  ///
  /// In fr, this message translates to:
  /// **'La lecture arrive bientôt.'**
  String get playSoon;

  /// No description provided for @playRequestError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de lancer la lecture.'**
  String get playRequestError;

  /// No description provided for @resumeAt.
  ///
  /// In fr, this message translates to:
  /// **'Reprendre à {time}'**
  String resumeAt(String time);

  /// No description provided for @restart.
  ///
  /// In fr, this message translates to:
  /// **'Recommencer'**
  String get restart;

  /// No description provided for @addFavorite.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter aux favoris'**
  String get addFavorite;

  /// No description provided for @inFavorites.
  ///
  /// In fr, this message translates to:
  /// **'Dans les favoris'**
  String get inFavorites;

  /// No description provided for @addWatchlist.
  ///
  /// In fr, this message translates to:
  /// **'À regarder plus tard'**
  String get addWatchlist;

  /// No description provided for @inWatchlist.
  ///
  /// In fr, this message translates to:
  /// **'Dans « À regarder »'**
  String get inWatchlist;

  /// No description provided for @listUpdateError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de mettre à jour la liste.'**
  String get listUpdateError;

  /// No description provided for @mediaDetailsLoadError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de charger la fiche du média.'**
  String get mediaDetailsLoadError;

  /// No description provided for @noOverview.
  ///
  /// In fr, this message translates to:
  /// **'Pas encore de résumé pour ce média.'**
  String get noOverview;

  /// No description provided for @fileMissing.
  ///
  /// In fr, this message translates to:
  /// **'Fichier introuvable : lecture impossible.'**
  String get fileMissing;

  /// No description provided for @notRated.
  ///
  /// In fr, this message translates to:
  /// **'Non classé'**
  String get notRated;

  /// No description provided for @allAges.
  ///
  /// In fr, this message translates to:
  /// **'Tous publics'**
  String get allAges;

  /// No description provided for @ageRating.
  ///
  /// In fr, this message translates to:
  /// **'{age}+'**
  String ageRating(int age);

  /// No description provided for @durationMinutes.
  ///
  /// In fr, this message translates to:
  /// **'{minutes} min'**
  String durationMinutes(int minutes);

  /// No description provided for @durationHours.
  ///
  /// In fr, this message translates to:
  /// **'{hours} h {minutes} min'**
  String durationHours(int hours, int minutes);

  /// No description provided for @filters.
  ///
  /// In fr, this message translates to:
  /// **'Filtres'**
  String get filters;

  /// No description provided for @filtersActive.
  ///
  /// In fr, this message translates to:
  /// **'Filtres, {count} actifs'**
  String filtersActive(int count);

  /// No description provided for @clearFilters.
  ///
  /// In fr, this message translates to:
  /// **'Effacer les filtres'**
  String get clearFilters;

  /// No description provided for @filterType.
  ///
  /// In fr, this message translates to:
  /// **'Type'**
  String get filterType;

  /// No description provided for @filterGenre.
  ///
  /// In fr, this message translates to:
  /// **'Genre'**
  String get filterGenre;

  /// No description provided for @filterAge.
  ///
  /// In fr, this message translates to:
  /// **'Âge'**
  String get filterAge;

  /// No description provided for @filterAll.
  ///
  /// In fr, this message translates to:
  /// **'Tous'**
  String get filterAll;

  /// No description provided for @ageMax.
  ///
  /// In fr, this message translates to:
  /// **'{age} ans max'**
  String ageMax(int age);

  /// No description provided for @emptyContinue.
  ///
  /// In fr, this message translates to:
  /// **'Rien à continuer : les films et épisodes commencés s’affichent ici.'**
  String get emptyContinue;

  /// No description provided for @emptyWatchlist.
  ///
  /// In fr, this message translates to:
  /// **'Ta liste « À regarder » est vide.'**
  String get emptyWatchlist;

  /// No description provided for @emptyFavorites.
  ///
  /// In fr, this message translates to:
  /// **'Aucun favori pour l’instant.'**
  String get emptyFavorites;

  /// No description provided for @emptyCategory.
  ///
  /// In fr, this message translates to:
  /// **'Rien dans cette catégorie pour l’instant.'**
  String get emptyCategory;

  /// No description provided for @noResults.
  ///
  /// In fr, this message translates to:
  /// **'Aucun résultat.'**
  String get noResults;

  /// No description provided for @kindMovie.
  ///
  /// In fr, this message translates to:
  /// **'Film'**
  String get kindMovie;

  /// No description provided for @kindSeries.
  ///
  /// In fr, this message translates to:
  /// **'Série'**
  String get kindSeries;

  /// No description provided for @kindMusic.
  ///
  /// In fr, this message translates to:
  /// **'Musique'**
  String get kindMusic;

  /// No description provided for @kindPodcast.
  ///
  /// In fr, this message translates to:
  /// **'Podcast'**
  String get kindPodcast;

  /// No description provided for @mediaWithKind.
  ///
  /// In fr, this message translates to:
  /// **'{title}, {kind}'**
  String mediaWithKind(String title, String kind);

  /// No description provided for @unavailable.
  ///
  /// In fr, this message translates to:
  /// **'indisponible'**
  String get unavailable;

  /// No description provided for @playerPlay.
  ///
  /// In fr, this message translates to:
  /// **'Lecture'**
  String get playerPlay;

  /// No description provided for @playerPause.
  ///
  /// In fr, this message translates to:
  /// **'Pause'**
  String get playerPause;

  /// No description provided for @playerPrevious.
  ///
  /// In fr, this message translates to:
  /// **'Précédent'**
  String get playerPrevious;

  /// No description provided for @playerNext.
  ///
  /// In fr, this message translates to:
  /// **'Suivant'**
  String get playerNext;

  /// No description provided for @playerRewind.
  ///
  /// In fr, this message translates to:
  /// **'Reculer de 10 secondes'**
  String get playerRewind;

  /// No description provided for @playerForward.
  ///
  /// In fr, this message translates to:
  /// **'Avancer de 30 secondes'**
  String get playerForward;

  /// No description provided for @playerLoading.
  ///
  /// In fr, this message translates to:
  /// **'Chargement…'**
  String get playerLoading;

  /// No description provided for @playerPaused.
  ///
  /// In fr, this message translates to:
  /// **'En pause'**
  String get playerPaused;

  /// No description provided for @playerEnded.
  ///
  /// In fr, this message translates to:
  /// **'Lecture terminée'**
  String get playerEnded;

  /// No description provided for @playerPositionLabel.
  ///
  /// In fr, this message translates to:
  /// **'Position de lecture'**
  String get playerPositionLabel;

  /// No description provided for @playerPosition.
  ///
  /// In fr, this message translates to:
  /// **'{position} sur {duration}'**
  String playerPosition(String position, String duration);

  /// No description provided for @playerError.
  ///
  /// In fr, this message translates to:
  /// **'Lecture impossible : {details}'**
  String playerError(String details);

  /// No description provided for @playerTracks.
  ///
  /// In fr, this message translates to:
  /// **'Audio et sous-titres'**
  String get playerTracks;

  /// No description provided for @playerAudio.
  ///
  /// In fr, this message translates to:
  /// **'Audio'**
  String get playerAudio;

  /// No description provided for @playerSubtitles.
  ///
  /// In fr, this message translates to:
  /// **'Sous-titres'**
  String get playerSubtitles;

  /// No description provided for @playerSubtitlesOff.
  ///
  /// In fr, this message translates to:
  /// **'Désactivés'**
  String get playerSubtitlesOff;

  /// No description provided for @playerAudioDescription.
  ///
  /// In fr, this message translates to:
  /// **'Audiodescription'**
  String get playerAudioDescription;

  /// No description provided for @playerTrackNumber.
  ///
  /// In fr, this message translates to:
  /// **'Piste {number}'**
  String playerTrackNumber(int number);

  /// No description provided for @playerNoTrack.
  ///
  /// In fr, this message translates to:
  /// **'Aucune piste dans ce fichier'**
  String get playerNoTrack;

  /// No description provided for @subtitleSize.
  ///
  /// In fr, this message translates to:
  /// **'Taille des sous-titres'**
  String get subtitleSize;

  /// No description provided for @subtitleSizeSmall.
  ///
  /// In fr, this message translates to:
  /// **'Petite'**
  String get subtitleSizeSmall;

  /// No description provided for @subtitleSizeNormal.
  ///
  /// In fr, this message translates to:
  /// **'Normale'**
  String get subtitleSizeNormal;

  /// No description provided for @subtitleSizeLarge.
  ///
  /// In fr, this message translates to:
  /// **'Grande'**
  String get subtitleSizeLarge;

  /// No description provided for @subtitleSizeExtraLarge.
  ///
  /// In fr, this message translates to:
  /// **'Très grande'**
  String get subtitleSizeExtraLarge;

  /// No description provided for @subtitleColor.
  ///
  /// In fr, this message translates to:
  /// **'Couleur du texte'**
  String get subtitleColor;

  /// No description provided for @subtitleColorWhite.
  ///
  /// In fr, this message translates to:
  /// **'Blanc'**
  String get subtitleColorWhite;

  /// No description provided for @subtitleColorYellow.
  ///
  /// In fr, this message translates to:
  /// **'Jaune'**
  String get subtitleColorYellow;

  /// No description provided for @subtitleColorCyan.
  ///
  /// In fr, this message translates to:
  /// **'Cyan'**
  String get subtitleColorCyan;

  /// No description provided for @subtitleBackground.
  ///
  /// In fr, this message translates to:
  /// **'Fond'**
  String get subtitleBackground;

  /// No description provided for @subtitleBackgroundNone.
  ///
  /// In fr, this message translates to:
  /// **'Aucun'**
  String get subtitleBackgroundNone;

  /// No description provided for @subtitleBackgroundTranslucent.
  ///
  /// In fr, this message translates to:
  /// **'Semi-transparent'**
  String get subtitleBackgroundTranslucent;

  /// No description provided for @subtitleBackgroundOpaque.
  ///
  /// In fr, this message translates to:
  /// **'Noir'**
  String get subtitleBackgroundOpaque;

  /// No description provided for @subtitlePreview.
  ///
  /// In fr, this message translates to:
  /// **'Aperçu des sous-titres'**
  String get subtitlePreview;

  /// No description provided for @playShuffle.
  ///
  /// In fr, this message translates to:
  /// **'Lecture aléatoire'**
  String get playShuffle;

  /// No description provided for @playNext.
  ///
  /// In fr, this message translates to:
  /// **'Lire ensuite'**
  String get playNext;

  /// No description provided for @addToQueue.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter à la file'**
  String get addToQueue;

  /// No description provided for @playTitleNext.
  ///
  /// In fr, this message translates to:
  /// **'Lire {title} ensuite'**
  String playTitleNext(String title);

  /// No description provided for @addTitleToQueue.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter {title} à la file'**
  String addTitleToQueue(String title);

  /// No description provided for @playTitle.
  ///
  /// In fr, this message translates to:
  /// **'Lire {title}'**
  String playTitle(String title);

  /// No description provided for @addedNext.
  ///
  /// In fr, this message translates to:
  /// **'Sera lu juste après.'**
  String get addedNext;

  /// No description provided for @addedToQueue.
  ///
  /// In fr, this message translates to:
  /// **'Ajouté à la file.'**
  String get addedToQueue;

  /// No description provided for @queueTitle.
  ///
  /// In fr, this message translates to:
  /// **'File d\'attente'**
  String get queueTitle;

  /// No description provided for @queueEmpty.
  ///
  /// In fr, this message translates to:
  /// **'La file est vide.'**
  String get queueEmpty;

  /// No description provided for @queueClear.
  ///
  /// In fr, this message translates to:
  /// **'Tout vider'**
  String get queueClear;

  /// No description provided for @queueCurrent.
  ///
  /// In fr, this message translates to:
  /// **'En cours'**
  String get queueCurrent;

  /// No description provided for @queueHistory.
  ///
  /// In fr, this message translates to:
  /// **'Historique'**
  String get queueHistory;

  /// No description provided for @queueUpNext.
  ///
  /// In fr, this message translates to:
  /// **'À suivre'**
  String get queueUpNext;

  /// No description provided for @queuePlayInOrder.
  ///
  /// In fr, this message translates to:
  /// **'Lire dans l\'ordre'**
  String get queuePlayInOrder;

  /// No description provided for @queueRemove.
  ///
  /// In fr, this message translates to:
  /// **'Retirer {title} de la file'**
  String queueRemove(String title);

  /// No description provided for @queueUpNextCount.
  ///
  /// In fr, this message translates to:
  /// **'{count} à suivre'**
  String queueUpNextCount(int count);

  /// No description provided for @queueHistoryCount.
  ///
  /// In fr, this message translates to:
  /// **'{count} dans l\'historique, au-dessus'**
  String queueHistoryCount(int count);

  /// No description provided for @queueUpdateError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de modifier la file.'**
  String get queueUpdateError;

  /// No description provided for @playChoiceTitle.
  ///
  /// In fr, this message translates to:
  /// **'Des médias attendent dans la file'**
  String get playChoiceTitle;

  /// No description provided for @playChoiceWaiting.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =1{1 média ajouté à la file} other{{count} médias ajoutés à la file}}'**
  String playChoiceWaiting(int count);

  /// No description provided for @playChoiceNow.
  ///
  /// In fr, this message translates to:
  /// **'Lire maintenant'**
  String get playChoiceNow;

  /// No description provided for @playChoiceClears.
  ///
  /// In fr, this message translates to:
  /// **'La file est vidée'**
  String get playChoiceClears;

  /// No description provided for @playChoiceAlbumClears.
  ///
  /// In fr, this message translates to:
  /// **'Lance l\'album, la file est vidée'**
  String get playChoiceAlbumClears;

  /// No description provided for @playChoiceCurrentAfter.
  ///
  /// In fr, this message translates to:
  /// **'« {title} » passe juste après'**
  String playChoiceCurrentAfter(String title);

  /// No description provided for @playChoiceNextDetail.
  ///
  /// In fr, this message translates to:
  /// **'Juste après le média en cours'**
  String get playChoiceNextDetail;

  /// No description provided for @playChoiceLastDetail.
  ///
  /// In fr, this message translates to:
  /// **'À la fin de la file'**
  String get playChoiceLastDetail;

  /// No description provided for @playStarted.
  ///
  /// In fr, this message translates to:
  /// **'Lecture lancée.'**
  String get playStarted;

  /// No description provided for @nothingToPlay.
  ///
  /// In fr, this message translates to:
  /// **'Rien à lire ici.'**
  String get nothingToPlay;

  /// No description provided for @emptyContainer.
  ///
  /// In fr, this message translates to:
  /// **'Rien ici pour le moment.'**
  String get emptyContainer;

  /// No description provided for @sectionSeasons.
  ///
  /// In fr, this message translates to:
  /// **'Saisons'**
  String get sectionSeasons;

  /// No description provided for @sectionEpisodes.
  ///
  /// In fr, this message translates to:
  /// **'Épisodes'**
  String get sectionEpisodes;

  /// No description provided for @sectionAlbums.
  ///
  /// In fr, this message translates to:
  /// **'Albums'**
  String get sectionAlbums;

  /// No description provided for @sectionTracks.
  ///
  /// In fr, this message translates to:
  /// **'Morceaux'**
  String get sectionTracks;

  /// No description provided for @seasonNumber.
  ///
  /// In fr, this message translates to:
  /// **'Saison {number}'**
  String seasonNumber(int number);

  /// No description provided for @seasonSelected.
  ///
  /// In fr, this message translates to:
  /// **'{season}, choisie'**
  String seasonSelected(String season);

  /// No description provided for @specials.
  ///
  /// In fr, this message translates to:
  /// **'Épisodes spéciaux'**
  String get specials;

  /// No description provided for @episodeNumber.
  ///
  /// In fr, this message translates to:
  /// **'Épisode {number}'**
  String episodeNumber(int number);

  /// No description provided for @trackNumber.
  ///
  /// In fr, this message translates to:
  /// **'Piste {number}'**
  String trackNumber(int number);

  /// No description provided for @kindSeason.
  ///
  /// In fr, this message translates to:
  /// **'Saison'**
  String get kindSeason;

  /// No description provided for @kindEpisode.
  ///
  /// In fr, this message translates to:
  /// **'Épisode'**
  String get kindEpisode;

  /// No description provided for @kindArtist.
  ///
  /// In fr, this message translates to:
  /// **'Artiste'**
  String get kindArtist;

  /// No description provided for @kindAlbum.
  ///
  /// In fr, this message translates to:
  /// **'Album'**
  String get kindAlbum;

  /// No description provided for @kindTrack.
  ///
  /// In fr, this message translates to:
  /// **'Morceau'**
  String get kindTrack;

  /// No description provided for @volumeLevel.
  ///
  /// In fr, this message translates to:
  /// **'Volume {level} %'**
  String volumeLevel(int level);

  /// No description provided for @volumeMuted.
  ///
  /// In fr, this message translates to:
  /// **'Son coupé'**
  String get volumeMuted;

  /// No description provided for @playerClose.
  ///
  /// In fr, this message translates to:
  /// **'Quitter le lecteur'**
  String get playerClose;

  /// No description provided for @playerMinimize.
  ///
  /// In fr, this message translates to:
  /// **'Réduire le lecteur'**
  String get playerMinimize;

  /// No description provided for @playerExpand.
  ///
  /// In fr, this message translates to:
  /// **'Agrandir le lecteur'**
  String get playerExpand;

  /// No description provided for @miniBarLabel.
  ///
  /// In fr, this message translates to:
  /// **'En cours : {title}'**
  String miniBarLabel(String title);

  /// No description provided for @scanRunning.
  ///
  /// In fr, this message translates to:
  /// **'Scan de la médiathèque'**
  String get scanRunning;

  /// No description provided for @scanListing.
  ///
  /// In fr, this message translates to:
  /// **'Recherche des fichiers… {count} trouvés'**
  String scanListing(int count);

  /// No description provided for @scanProcessing.
  ///
  /// In fr, this message translates to:
  /// **'Analyse : {done} / {total}'**
  String scanProcessing(int done, int total);

  /// No description provided for @scanProcessingSource.
  ///
  /// In fr, this message translates to:
  /// **'Analyse de {source} : {done} / {total}'**
  String scanProcessingSource(String source, int done, int total);

  /// No description provided for @scanEnriching.
  ///
  /// In fr, this message translates to:
  /// **'Récupération des infos (affiches, résumés)…'**
  String get scanEnriching;

  /// No description provided for @scanDone.
  ///
  /// In fr, this message translates to:
  /// **'Scan terminé'**
  String get scanDone;

  /// No description provided for @scanCancelled.
  ///
  /// In fr, this message translates to:
  /// **'Scan annulé'**
  String get scanCancelled;

  /// No description provided for @scanNothingNew.
  ///
  /// In fr, this message translates to:
  /// **'rien de nouveau'**
  String get scanNothingNew;

  /// No description provided for @scanAdded.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =1{1 ajouté} other{{count} ajoutés}}'**
  String scanAdded(int count);

  /// No description provided for @scanUpdated.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =1{1 mis à jour} other{{count} mis à jour}}'**
  String scanUpdated(int count);

  /// No description provided for @scanMissing.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =1{1 disparu} other{{count} disparus}}'**
  String scanMissing(int count);

  /// No description provided for @scanErrors.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =1{1 erreur} other{{count} erreurs}}'**
  String scanErrors(int count);

  /// No description provided for @playerAudioUnsupported.
  ///
  /// In fr, this message translates to:
  /// **'Piste audio {codec} non prise en charge : une autre piste la remplace.'**
  String playerAudioUnsupported(String codec);

  /// No description provided for @extensionsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Extensions'**
  String get extensionsTitle;

  /// No description provided for @extensionsSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Installer, configurer, mettre à jour — sans redémarrer'**
  String get extensionsSubtitle;

  /// No description provided for @extensionsLoadError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de charger les extensions.'**
  String get extensionsLoadError;

  /// No description provided for @installFromFile.
  ///
  /// In fr, this message translates to:
  /// **'Depuis un fichier…'**
  String get installFromFile;

  /// No description provided for @installedExtensions.
  ///
  /// In fr, this message translates to:
  /// **'Installées'**
  String get installedExtensions;

  /// No description provided for @extensionCatalog.
  ///
  /// In fr, this message translates to:
  /// **'Catalogue'**
  String get extensionCatalog;

  /// No description provided for @noExtensions.
  ///
  /// In fr, this message translates to:
  /// **'Aucune extension installée.'**
  String get noExtensions;

  /// No description provided for @catalogEmpty.
  ///
  /// In fr, this message translates to:
  /// **'Tout le catalogue est déjà installé.'**
  String get catalogEmpty;

  /// No description provided for @install.
  ///
  /// In fr, this message translates to:
  /// **'Installer'**
  String get install;

  /// No description provided for @uninstall.
  ///
  /// In fr, this message translates to:
  /// **'Désinstaller'**
  String get uninstall;

  /// No description provided for @update.
  ///
  /// In fr, this message translates to:
  /// **'Mettre à jour'**
  String get update;

  /// No description provided for @enable.
  ///
  /// In fr, this message translates to:
  /// **'Activer'**
  String get enable;

  /// No description provided for @disable.
  ///
  /// In fr, this message translates to:
  /// **'Désactiver'**
  String get disable;

  /// No description provided for @configure.
  ///
  /// In fr, this message translates to:
  /// **'Réglages'**
  String get configure;

  /// No description provided for @refuse.
  ///
  /// In fr, this message translates to:
  /// **'Refuser'**
  String get refuse;

  /// No description provided for @acceptAndInstall.
  ///
  /// In fr, this message translates to:
  /// **'Accepter et installer'**
  String get acceptAndInstall;

  /// No description provided for @noPermissions.
  ///
  /// In fr, this message translates to:
  /// **'Cette extension ne demande aucune permission.'**
  String get noPermissions;

  /// No description provided for @permissionsFootnote.
  ///
  /// In fr, this message translates to:
  /// **'Tout ce qui n\'est pas listé ici lui sera refusé. Vous pourrez la désactiver ou la désinstaller à tout moment.'**
  String get permissionsFootnote;

  /// No description provided for @settingsSaved.
  ///
  /// In fr, this message translates to:
  /// **'Réglages enregistrés.'**
  String get settingsSaved;

  /// No description provided for @secretHint.
  ///
  /// In fr, this message translates to:
  /// **'Masqué. Laissez tel quel pour ne pas le changer.'**
  String get secretHint;

  /// No description provided for @statusRunning.
  ///
  /// In fr, this message translates to:
  /// **'Active'**
  String get statusRunning;

  /// No description provided for @statusCrashed.
  ///
  /// In fr, this message translates to:
  /// **'Arrêtée (erreur)'**
  String get statusCrashed;

  /// No description provided for @statusDisabled.
  ///
  /// In fr, this message translates to:
  /// **'Désactivée'**
  String get statusDisabled;

  /// No description provided for @statusStopped.
  ///
  /// In fr, this message translates to:
  /// **'Arrêtée'**
  String get statusStopped;

  /// No description provided for @extTypeSource.
  ///
  /// In fr, this message translates to:
  /// **'Source'**
  String get extTypeSource;

  /// No description provided for @extTypeMetadata.
  ///
  /// In fr, this message translates to:
  /// **'Informations'**
  String get extTypeMetadata;

  /// No description provided for @extTypeWidget.
  ///
  /// In fr, this message translates to:
  /// **'Widget'**
  String get extTypeWidget;

  /// No description provided for @extTypeService.
  ///
  /// In fr, this message translates to:
  /// **'Service'**
  String get extTypeService;

  /// No description provided for @permNetwork.
  ///
  /// In fr, this message translates to:
  /// **'Accès à internet'**
  String get permNetwork;

  /// No description provided for @permLibrary.
  ///
  /// In fr, this message translates to:
  /// **'Lire la médiathèque'**
  String get permLibrary;

  /// No description provided for @permLibraryWrite.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter des médias'**
  String get permLibraryWrite;

  /// No description provided for @permPlaybackControl.
  ///
  /// In fr, this message translates to:
  /// **'Contrôler la lecture'**
  String get permPlaybackControl;

  /// No description provided for @permPlaybackEvents.
  ///
  /// In fr, this message translates to:
  /// **'Savoir ce qui est lu'**
  String get permPlaybackEvents;

  /// No description provided for @permStorage.
  ///
  /// In fr, this message translates to:
  /// **'Garder ses propres données'**
  String get permStorage;

  /// No description provided for @permHome.
  ///
  /// In fr, this message translates to:
  /// **'Afficher un widget sur l\'accueil'**
  String get permHome;

  /// No description provided for @widgetUnavailable.
  ///
  /// In fr, this message translates to:
  /// **'Indisponible'**
  String get widgetUnavailable;

  /// No description provided for @themeTitle.
  ///
  /// In fr, this message translates to:
  /// **'Thème'**
  String get themeTitle;

  /// No description provided for @themeSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Couleurs, police et disposition de l\'accueil'**
  String get themeSubtitle;

  /// No description provided for @themeLoadError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de charger ce thème.'**
  String get themeLoadError;

  /// No description provided for @themeCurrent.
  ///
  /// In fr, this message translates to:
  /// **'thème actuel'**
  String get themeCurrent;

  /// No description provided for @themeHint.
  ///
  /// In fr, this message translates to:
  /// **'Le thème s\'applique tout de suite et reste attaché à votre profil.'**
  String get themeHint;

  /// No description provided for @navOnline.
  ///
  /// In fr, this message translates to:
  /// **'Sources en ligne'**
  String get navOnline;

  /// No description provided for @noOnlineSources.
  ///
  /// In fr, this message translates to:
  /// **'Aucune source en ligne. Installez-en une depuis « Extensions ».'**
  String get noOnlineSources;

  /// No description provided for @searchInSource.
  ///
  /// In fr, this message translates to:
  /// **'Rechercher dans la source'**
  String get searchInSource;

  /// No description provided for @loadMore.
  ///
  /// In fr, this message translates to:
  /// **'Voir plus'**
  String get loadMore;

  /// No description provided for @offlineCopy.
  ///
  /// In fr, this message translates to:
  /// **'Copie hors ligne'**
  String get offlineCopy;

  /// No description provided for @heroTitle.
  ///
  /// In fr, this message translates to:
  /// **'À la une'**
  String get heroTitle;

  /// No description provided for @extensionInstalled.
  ///
  /// In fr, this message translates to:
  /// **'« {name} » est installée et démarrée.'**
  String extensionInstalled(String name);

  /// No description provided for @extensionUpdated.
  ///
  /// In fr, this message translates to:
  /// **'« {name} » est passée en version {version}.'**
  String extensionUpdated(String name, String version);

  /// No description provided for @extensionEnabled.
  ///
  /// In fr, this message translates to:
  /// **'« {name} » est activée.'**
  String extensionEnabled(String name);

  /// No description provided for @extensionDisabled.
  ///
  /// In fr, this message translates to:
  /// **'« {name} » est désactivée.'**
  String extensionDisabled(String name);

  /// No description provided for @extensionUninstalled.
  ///
  /// In fr, this message translates to:
  /// **'« {name} » est désinstallée.'**
  String extensionUninstalled(String name);

  /// No description provided for @uninstallConfirm.
  ///
  /// In fr, this message translates to:
  /// **'Désinstaller « {name} » ? Ses réglages et ses données seront effacés.'**
  String uninstallConfirm(String name);

  /// No description provided for @updateAvailable.
  ///
  /// In fr, this message translates to:
  /// **'Version {version} disponible'**
  String updateAvailable(String version);

  /// No description provided for @lastError.
  ///
  /// In fr, this message translates to:
  /// **'Dernière erreur : {message}'**
  String lastError(String message);

  /// No description provided for @byAuthor.
  ///
  /// In fr, this message translates to:
  /// **'par {author}'**
  String byAuthor(String author);

  /// No description provided for @permissionsTitle.
  ///
  /// In fr, this message translates to:
  /// **'« {name} » demande :'**
  String permissionsTitle(String name);

  /// No description provided for @networkDomains.
  ///
  /// In fr, this message translates to:
  /// **'Uniquement : {domains}'**
  String networkDomains(String domains);

  /// No description provided for @settingsOf.
  ///
  /// In fr, this message translates to:
  /// **'Réglages de « {name} »'**
  String settingsOf(String name);

  /// No description provided for @settingNumberInvalid.
  ///
  /// In fr, this message translates to:
  /// **'« {label} » doit être un nombre.'**
  String settingNumberInvalid(String label);

  /// No description provided for @resultsFor.
  ///
  /// In fr, this message translates to:
  /// **'Résultats pour « {query} »'**
  String resultsFor(String query);

  /// No description provided for @heroLabel.
  ///
  /// In fr, this message translates to:
  /// **'À la une : {title}'**
  String heroLabel(String title);

  /// No description provided for @extraFrom.
  ///
  /// In fr, this message translates to:
  /// **'Selon {provider}'**
  String extraFrom(String provider);

  /// No description provided for @boxOffice.
  ///
  /// In fr, this message translates to:
  /// **'Recettes : {amount}'**
  String boxOffice(String amount);

  /// No description provided for @extraAwards.
  ///
  /// In fr, this message translates to:
  /// **'Récompenses'**
  String get extraAwards;

  /// No description provided for @extraBoxOffice.
  ///
  /// In fr, this message translates to:
  /// **'Box-office'**
  String get extraBoxOffice;

  /// No description provided for @extraCertification.
  ///
  /// In fr, this message translates to:
  /// **'Classification'**
  String get extraCertification;

  /// No description provided for @settingHelpScan.
  ///
  /// In fr, this message translates to:
  /// **'Pas encore de clé ? Scanne ce code avec ton téléphone pour en obtenir une :'**
  String get settingHelpScan;

  /// No description provided for @readMore.
  ///
  /// In fr, this message translates to:
  /// **'Lire la suite'**
  String get readMore;

  /// No description provided for @readLess.
  ///
  /// In fr, this message translates to:
  /// **'Réduire'**
  String get readLess;

  /// No description provided for @extraOscars.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =1{1 Oscar} other{{count} Oscars}}'**
  String extraOscars(int count);

  /// No description provided for @extraOscarNominations.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =1{1 nomination aux Oscars} other{{count} nominations aux Oscars}}'**
  String extraOscarNominations(int count);

  /// No description provided for @extraWins.
  ///
  /// In fr, this message translates to:
  /// **'{count} prix'**
  String extraWins(int count);

  /// No description provided for @extraNominations.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =1{1 nomination} other{{count} nominations}}'**
  String extraNominations(int count);

  /// No description provided for @extraBoxOfficeUs.
  ///
  /// In fr, this message translates to:
  /// **'{amount} M\$ (États-Unis)'**
  String extraBoxOfficeUs(String amount);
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
      <String>['en', 'fr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'fr':
      return AppLocalizationsFr();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
