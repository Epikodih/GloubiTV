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

  /// No description provided for @appTitle.
  ///
  /// In fr, this message translates to:
  /// **'GloubiTV Remote'**
  String get appTitle;

  /// No description provided for @welcomeTitle.
  ///
  /// In fr, this message translates to:
  /// **'Connecte-toi à ta TV'**
  String get welcomeTitle;

  /// No description provided for @welcomeBody.
  ///
  /// In fr, this message translates to:
  /// **'Scanne le QR code affiché sur la TV, ou tape le code à 6 chiffres.'**
  String get welcomeBody;

  /// No description provided for @scanQr.
  ///
  /// In fr, this message translates to:
  /// **'Scanner le QR code de la TV'**
  String get scanQr;

  /// No description provided for @addressHint.
  ///
  /// In fr, this message translates to:
  /// **'192.168.1.42'**
  String get addressHint;

  /// No description provided for @addressInvalid.
  ///
  /// In fr, this message translates to:
  /// **'Adresse invalide. Exemple : 192.168.1.42 ou 192.168.1.42:7878'**
  String get addressInvalid;

  /// No description provided for @scanTitle.
  ///
  /// In fr, this message translates to:
  /// **'Vise le QR code de la TV'**
  String get scanTitle;

  /// No description provided for @scanNotTv.
  ///
  /// In fr, this message translates to:
  /// **'Ce QR code ne vient pas d\'une TV GloubiTV.'**
  String get scanNotTv;

  /// No description provided for @scanNoPermission.
  ///
  /// In fr, this message translates to:
  /// **'GloubiTV a besoin de la caméra pour lire le QR code. Autorise-la dans les réglages, ou tape le code affiché sur la TV.'**
  String get scanNoPermission;

  /// No description provided for @scanUnavailable.
  ///
  /// In fr, this message translates to:
  /// **'La caméra n\'est pas disponible. Tape le code affiché sur la TV.'**
  String get scanUnavailable;

  /// No description provided for @codeSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Code d\'appairage à 6 chiffres'**
  String get codeSemantics;

  /// No description provided for @connect.
  ///
  /// In fr, this message translates to:
  /// **'Connecter'**
  String get connect;

  /// No description provided for @changeTv.
  ///
  /// In fr, this message translates to:
  /// **'Changer de TV'**
  String get changeTv;

  /// No description provided for @pairing.
  ///
  /// In fr, this message translates to:
  /// **'Connexion à la TV…'**
  String get pairing;

  /// No description provided for @errorCodeInvalid.
  ///
  /// In fr, this message translates to:
  /// **'Code incorrect. Encore {count, plural, =1{1 essai} other{{count} essais}}.'**
  String errorCodeInvalid(int count);

  /// No description provided for @errorCodeInvalidNoCount.
  ///
  /// In fr, this message translates to:
  /// **'Code incorrect. Vérifie le code affiché sur la TV.'**
  String get errorCodeInvalidNoCount;

  /// No description provided for @errorCodeExpired.
  ///
  /// In fr, this message translates to:
  /// **'Ce code a expiré. Tape le nouveau code affiché sur la TV.'**
  String get errorCodeExpired;

  /// No description provided for @errorTooManyAttempts.
  ///
  /// In fr, this message translates to:
  /// **'Trop d\'essais. Réessaie dans {seconds} s.'**
  String errorTooManyAttempts(int seconds);

  /// No description provided for @errorTooManyAttemptsNoDelay.
  ///
  /// In fr, this message translates to:
  /// **'Trop d\'essais. Attends un peu, puis tape le nouveau code de la TV.'**
  String get errorTooManyAttemptsNoDelay;

  /// No description provided for @errorUnreachable.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de joindre la TV à l\'adresse {address}. Vérifie que le téléphone et la TV sont sur le même Wi-Fi.'**
  String errorUnreachable(String address);

  /// No description provided for @errorUnexpected.
  ///
  /// In fr, this message translates to:
  /// **'Une erreur est survenue : {message}'**
  String errorUnexpected(String message);

  /// No description provided for @retry.
  ///
  /// In fr, this message translates to:
  /// **'Réessayer'**
  String get retry;

  /// No description provided for @checking.
  ///
  /// In fr, this message translates to:
  /// **'Connexion à ta TV…'**
  String get checking;

  /// No description provided for @guestProfile.
  ///
  /// In fr, this message translates to:
  /// **'Invité'**
  String get guestProfile;

  /// No description provided for @cancel.
  ///
  /// In fr, this message translates to:
  /// **'Annuler'**
  String get cancel;

  /// No description provided for @sessionExpired.
  ///
  /// In fr, this message translates to:
  /// **'La TV ne reconnaît plus ce téléphone. Connecte-toi de nouveau.'**
  String get sessionExpired;

  /// No description provided for @tvUnreachableTitle.
  ///
  /// In fr, this message translates to:
  /// **'Ta TV ne répond pas'**
  String get tvUnreachableTitle;

  /// No description provided for @tvUnreachableBody.
  ///
  /// In fr, this message translates to:
  /// **'Vérifie qu\'elle est allumée et sur le même Wi-Fi que ce téléphone ({address}).'**
  String tvUnreachableBody(String address);

  /// No description provided for @gloubiLabel.
  ///
  /// In fr, this message translates to:
  /// **'Gloubi, la mascotte'**
  String get gloubiLabel;

  /// No description provided for @serverLabel.
  ///
  /// In fr, this message translates to:
  /// **'Serveur : {address}'**
  String serverLabel(String address);

  /// No description provided for @changeServer.
  ///
  /// In fr, this message translates to:
  /// **'Changer'**
  String get changeServer;

  /// No description provided for @changeServerSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Changer l\'adresse du serveur, actuellement {address}'**
  String changeServerSemantics(String address);

  /// No description provided for @serverTitle.
  ///
  /// In fr, this message translates to:
  /// **'Adresse du serveur'**
  String get serverTitle;

  /// No description provided for @serverBody.
  ///
  /// In fr, this message translates to:
  /// **'L\'adresse du serveur du media center sur ton réseau.'**
  String get serverBody;

  /// No description provided for @save.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer'**
  String get save;

  /// No description provided for @resetServer.
  ///
  /// In fr, this message translates to:
  /// **'Adresse par défaut ({address})'**
  String resetServer(String address);

  /// No description provided for @orTypeCode.
  ///
  /// In fr, this message translates to:
  /// **'ou tape le code'**
  String get orTypeCode;

  /// No description provided for @qrNoCode.
  ///
  /// In fr, this message translates to:
  /// **'QR code lu. Tape maintenant le code à 6 chiffres affiché sous le QR.'**
  String get qrNoCode;

  /// No description provided for @connectingServer.
  ///
  /// In fr, this message translates to:
  /// **'Connexion au serveur…'**
  String get connectingServer;

  /// No description provided for @serverOfflineTitle.
  ///
  /// In fr, this message translates to:
  /// **'Serveur injoignable'**
  String get serverOfflineTitle;

  /// No description provided for @serverOfflineBody.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de joindre le serveur à l\'adresse {address}. Scanne le QR affiché sur la TV (il contient la bonne adresse) ou vérifie l\'adresse et le Wi-Fi.'**
  String serverOfflineBody(String address);

  /// No description provided for @changeAddress.
  ///
  /// In fr, this message translates to:
  /// **'Changer l\'adresse'**
  String get changeAddress;

  /// No description provided for @typeCodeInstead.
  ///
  /// In fr, this message translates to:
  /// **'Taper le code'**
  String get typeCodeInstead;

  /// No description provided for @profile.
  ///
  /// In fr, this message translates to:
  /// **'Profil'**
  String get profile;

  /// No description provided for @switchProfile.
  ///
  /// In fr, this message translates to:
  /// **'Changer de profil'**
  String get switchProfile;

  /// No description provided for @pairingMenu.
  ///
  /// In fr, this message translates to:
  /// **'Appairage'**
  String get pairingMenu;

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

  /// No description provided for @noProfile.
  ///
  /// In fr, this message translates to:
  /// **'Choisir un profil'**
  String get noProfile;

  /// No description provided for @keyUp.
  ///
  /// In fr, this message translates to:
  /// **'Haut'**
  String get keyUp;

  /// No description provided for @keyDown.
  ///
  /// In fr, this message translates to:
  /// **'Bas'**
  String get keyDown;

  /// No description provided for @keyLeft.
  ///
  /// In fr, this message translates to:
  /// **'Gauche'**
  String get keyLeft;

  /// No description provided for @keyRight.
  ///
  /// In fr, this message translates to:
  /// **'Droite'**
  String get keyRight;

  /// No description provided for @keyOk.
  ///
  /// In fr, this message translates to:
  /// **'OK'**
  String get keyOk;

  /// No description provided for @keyBack.
  ///
  /// In fr, this message translates to:
  /// **'Retour'**
  String get keyBack;

  /// No description provided for @keyHome.
  ///
  /// In fr, this message translates to:
  /// **'Accueil'**
  String get keyHome;

  /// No description provided for @pairingConfirmTitle.
  ///
  /// In fr, this message translates to:
  /// **'Revenir à l\'appairage ?'**
  String get pairingConfirmTitle;

  /// No description provided for @pairingConfirmBody.
  ///
  /// In fr, this message translates to:
  /// **'La TV revient à son écran d\'appairage et ce téléphone s\'en déconnecte. Il faudra de nouveau scanner le QR code ou taper le code.'**
  String get pairingConfirmBody;

  /// No description provided for @confirm.
  ///
  /// In fr, this message translates to:
  /// **'Continuer'**
  String get confirm;

  /// No description provided for @infoMenu.
  ///
  /// In fr, this message translates to:
  /// **'Infos'**
  String get infoMenu;

  /// No description provided for @infoTitle.
  ///
  /// In fr, this message translates to:
  /// **'Infos'**
  String get infoTitle;

  /// No description provided for @infoServer.
  ///
  /// In fr, this message translates to:
  /// **'Serveur'**
  String get infoServer;

  /// No description provided for @infoPhone.
  ///
  /// In fr, this message translates to:
  /// **'Ce téléphone'**
  String get infoPhone;

  /// No description provided for @infoProfile.
  ///
  /// In fr, this message translates to:
  /// **'Profil actif'**
  String get infoProfile;

  /// No description provided for @infoVersion.
  ///
  /// In fr, this message translates to:
  /// **'Version de l\'app'**
  String get infoVersion;

  /// No description provided for @changeServerConfirmTitle.
  ///
  /// In fr, this message translates to:
  /// **'Changer de serveur ?'**
  String get changeServerConfirmTitle;

  /// No description provided for @changeServerConfirmBody.
  ///
  /// In fr, this message translates to:
  /// **'Ce téléphone sera déconnecté de la TV actuelle, puis se connectera au nouveau serveur.'**
  String get changeServerConfirmBody;

  /// No description provided for @keyboardTitle.
  ///
  /// In fr, this message translates to:
  /// **'Écrire sur la TV'**
  String get keyboardTitle;

  /// No description provided for @keyboardDone.
  ///
  /// In fr, this message translates to:
  /// **'Valider'**
  String get keyboardDone;

  /// No description provided for @keyboardClose.
  ///
  /// In fr, this message translates to:
  /// **'Fermer le clavier'**
  String get keyboardClose;

  /// No description provided for @languageToggle.
  ///
  /// In fr, this message translates to:
  /// **'Langue : passer la TV et le téléphone en {language}'**
  String languageToggle(String language);

  /// No description provided for @pinPadTitle.
  ///
  /// In fr, this message translates to:
  /// **'Code PIN'**
  String get pinPadTitle;

  /// No description provided for @pinPadProgress.
  ///
  /// In fr, this message translates to:
  /// **'{count} chiffres saisis sur {total}'**
  String pinPadProgress(int count, int total);

  /// No description provided for @pinPadErase.
  ///
  /// In fr, this message translates to:
  /// **'Effacer'**
  String get pinPadErase;

  /// No description provided for @tabRemote.
  ///
  /// In fr, this message translates to:
  /// **'Télécommande'**
  String get tabRemote;

  /// No description provided for @tabLibrary.
  ///
  /// In fr, this message translates to:
  /// **'Médiathèque'**
  String get tabLibrary;

  /// No description provided for @tabHome.
  ///
  /// In fr, this message translates to:
  /// **'Accueil'**
  String get tabHome;

  /// No description provided for @tabMovies.
  ///
  /// In fr, this message translates to:
  /// **'Films'**
  String get tabMovies;

  /// No description provided for @tabSeries.
  ///
  /// In fr, this message translates to:
  /// **'Séries'**
  String get tabSeries;

  /// No description provided for @tabMusic.
  ///
  /// In fr, this message translates to:
  /// **'Musique'**
  String get tabMusic;

  /// No description provided for @tabPodcasts.
  ///
  /// In fr, this message translates to:
  /// **'Podcasts'**
  String get tabPodcasts;

  /// No description provided for @libraryNeedsProfile.
  ///
  /// In fr, this message translates to:
  /// **'Choisis un profil sur la TV pour parcourir la médiathèque.'**
  String get libraryNeedsProfile;

  /// No description provided for @searchHint.
  ///
  /// In fr, this message translates to:
  /// **'Rechercher un titre'**
  String get searchHint;

  /// No description provided for @searchLabel.
  ///
  /// In fr, this message translates to:
  /// **'Rechercher dans la médiathèque'**
  String get searchLabel;

  /// No description provided for @searchClear.
  ///
  /// In fr, this message translates to:
  /// **'Effacer la recherche'**
  String get searchClear;

  /// No description provided for @noResults.
  ///
  /// In fr, this message translates to:
  /// **'Aucun résultat.'**
  String get noResults;

  /// No description provided for @emptyCategory.
  ///
  /// In fr, this message translates to:
  /// **'Rien ici pour le moment.'**
  String get emptyCategory;

  /// No description provided for @noMediaYet.
  ///
  /// In fr, this message translates to:
  /// **'Rien à reprendre ni de nouveauté pour le moment.'**
  String get noMediaYet;

  /// No description provided for @libraryLoadError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de charger la médiathèque.'**
  String get libraryLoadError;

  /// No description provided for @homeResume.
  ///
  /// In fr, this message translates to:
  /// **'Reprendre la lecture'**
  String get homeResume;

  /// No description provided for @homeRecent.
  ///
  /// In fr, this message translates to:
  /// **'Derniers ajouts'**
  String get homeRecent;

  /// No description provided for @emptyContainer.
  ///
  /// In fr, this message translates to:
  /// **'Ce média est vide.'**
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

  /// No description provided for @sectionArtists.
  ///
  /// In fr, this message translates to:
  /// **'Artistes'**
  String get sectionArtists;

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

  /// No description provided for @kindPodcast.
  ///
  /// In fr, this message translates to:
  /// **'Podcast'**
  String get kindPodcast;

  /// No description provided for @kindPodcastEpisode.
  ///
  /// In fr, this message translates to:
  /// **'Épisode de podcast'**
  String get kindPodcastEpisode;

  /// No description provided for @seasonNumber.
  ///
  /// In fr, this message translates to:
  /// **'Saison {number}'**
  String seasonNumber(int number);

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

  /// No description provided for @durationMinutes.
  ///
  /// In fr, this message translates to:
  /// **'{minutes} min'**
  String durationMinutes(int minutes);

  /// No description provided for @durationHours.
  ///
  /// In fr, this message translates to:
  /// **'{hours} h {minutes}'**
  String durationHours(int hours, int minutes);

  /// No description provided for @unavailable.
  ///
  /// In fr, this message translates to:
  /// **'Indisponible'**
  String get unavailable;

  /// No description provided for @fileMissing.
  ///
  /// In fr, this message translates to:
  /// **'Le fichier a disparu : lecture impossible.'**
  String get fileMissing;

  /// No description provided for @allAges.
  ///
  /// In fr, this message translates to:
  /// **'Tous publics'**
  String get allAges;

  /// No description provided for @ageRating.
  ///
  /// In fr, this message translates to:
  /// **'{age} ans et plus'**
  String ageRating(int age);

  /// No description provided for @play.
  ///
  /// In fr, this message translates to:
  /// **'Lecture'**
  String get play;

  /// No description provided for @pause.
  ///
  /// In fr, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @playOnTv.
  ///
  /// In fr, this message translates to:
  /// **'Lire sur la TV'**
  String get playOnTv;

  /// No description provided for @playTitleOnTv.
  ///
  /// In fr, this message translates to:
  /// **'Lire {title} sur la TV'**
  String playTitleOnTv(String title);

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

  /// No description provided for @playingOnTv.
  ///
  /// In fr, this message translates to:
  /// **'Lecture lancée sur la TV.'**
  String get playingOnTv;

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

  /// No description provided for @nothingToPlay.
  ///
  /// In fr, this message translates to:
  /// **'Rien à lire ici.'**
  String get nothingToPlay;

  /// No description provided for @playRequestError.
  ///
  /// In fr, this message translates to:
  /// **'La TV n\'a pas pu lancer la lecture.'**
  String get playRequestError;

  /// No description provided for @nowPlaying.
  ///
  /// In fr, this message translates to:
  /// **'En cours'**
  String get nowPlaying;

  /// No description provided for @nothingPlaying.
  ///
  /// In fr, this message translates to:
  /// **'Rien en cours de lecture.'**
  String get nothingPlaying;

  /// No description provided for @playerMinimize.
  ///
  /// In fr, this message translates to:
  /// **'Réduire le lecteur'**
  String get playerMinimize;

  /// No description provided for @playerReconnecting.
  ///
  /// In fr, this message translates to:
  /// **'Reconnexion…'**
  String get playerReconnecting;

  /// No description provided for @miniPlayerSemantics.
  ///
  /// In fr, this message translates to:
  /// **'En cours : {title}, {position} sur {duration}. Ouvrir le lecteur'**
  String miniPlayerSemantics(String title, String position, String duration);

  /// No description provided for @spokenTime.
  ///
  /// In fr, this message translates to:
  /// **'{minutes} min {seconds} s'**
  String spokenTime(int minutes, int seconds);

  /// No description provided for @positionSemantics.
  ///
  /// In fr, this message translates to:
  /// **'{position} sur {duration}'**
  String positionSemantics(String position, String duration);

  /// No description provided for @previous.
  ///
  /// In fr, this message translates to:
  /// **'Précédent'**
  String get previous;

  /// No description provided for @next.
  ///
  /// In fr, this message translates to:
  /// **'Suivant'**
  String get next;

  /// No description provided for @seekBack.
  ///
  /// In fr, this message translates to:
  /// **'Reculer de {seconds} secondes'**
  String seekBack(int seconds);

  /// No description provided for @seekForward.
  ///
  /// In fr, this message translates to:
  /// **'Avancer de {seconds} secondes'**
  String seekForward(int seconds);

  /// No description provided for @mute.
  ///
  /// In fr, this message translates to:
  /// **'Couper le son'**
  String get mute;

  /// No description provided for @unmute.
  ///
  /// In fr, this message translates to:
  /// **'Remettre le son'**
  String get unmute;

  /// No description provided for @volumeSemantics.
  ///
  /// In fr, this message translates to:
  /// **'Volume {level} %'**
  String volumeSemantics(int level);

  /// No description provided for @shuffleOn.
  ///
  /// In fr, this message translates to:
  /// **'Aléatoire activé'**
  String get shuffleOn;

  /// No description provided for @shuffleOff.
  ///
  /// In fr, this message translates to:
  /// **'Aléatoire désactivé'**
  String get shuffleOff;

  /// No description provided for @repeatOff.
  ///
  /// In fr, this message translates to:
  /// **'Répétition désactivée'**
  String get repeatOff;

  /// No description provided for @repeatAll.
  ///
  /// In fr, this message translates to:
  /// **'Tout répéter'**
  String get repeatAll;

  /// No description provided for @repeatOne.
  ///
  /// In fr, this message translates to:
  /// **'Répéter ce morceau'**
  String get repeatOne;

  /// No description provided for @audioTrack.
  ///
  /// In fr, this message translates to:
  /// **'Piste audio'**
  String get audioTrack;

  /// No description provided for @subtitles.
  ///
  /// In fr, this message translates to:
  /// **'Sous-titres'**
  String get subtitles;

  /// No description provided for @subtitlesOff.
  ///
  /// In fr, this message translates to:
  /// **'Sans sous-titres'**
  String get subtitlesOff;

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

  /// No description provided for @queueRemove.
  ///
  /// In fr, this message translates to:
  /// **'Retirer {title} de la file'**
  String queueRemove(String title);

  /// No description provided for @queueWaiting.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =1{File d\'attente · 1 élément} other{File d\'attente · {count} éléments}}'**
  String queueWaiting(int count);

  /// No description provided for @queuePlayInOrder.
  ///
  /// In fr, this message translates to:
  /// **'Lire dans l\'ordre'**
  String get queuePlayInOrder;

  /// No description provided for @playerTvToggle.
  ///
  /// In fr, this message translates to:
  /// **'Réduire ou agrandir le lecteur sur la TV'**
  String get playerTvToggle;

  /// No description provided for @tabFavorites.
  ///
  /// In fr, this message translates to:
  /// **'Favoris'**
  String get tabFavorites;

  /// No description provided for @tabWatchlist.
  ///
  /// In fr, this message translates to:
  /// **'Ma liste'**
  String get tabWatchlist;

  /// No description provided for @moreOptionsFor.
  ///
  /// In fr, this message translates to:
  /// **'Plus d\'options pour {title}'**
  String moreOptionsFor(String title);

  /// No description provided for @themeMenu.
  ///
  /// In fr, this message translates to:
  /// **'Thème'**
  String get themeMenu;

  /// No description provided for @extensionsMenu.
  ///
  /// In fr, this message translates to:
  /// **'Extensions'**
  String get extensionsMenu;

  /// No description provided for @themeTitle.
  ///
  /// In fr, this message translates to:
  /// **'Thème'**
  String get themeTitle;

  /// No description provided for @themeHint.
  ///
  /// In fr, this message translates to:
  /// **'Le même thème sur la TV et le téléphone. Il reste attaché à votre profil.'**
  String get themeHint;

  /// No description provided for @themeCurrent.
  ///
  /// In fr, this message translates to:
  /// **'Thème actuel'**
  String get themeCurrent;

  /// No description provided for @themeApplied.
  ///
  /// In fr, this message translates to:
  /// **'Thème « {name} » appliqué.'**
  String themeApplied(String name);

  /// No description provided for @themeLoadError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de charger les thèmes.'**
  String get themeLoadError;

  /// No description provided for @themeChangeError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de changer de thème.'**
  String get themeChangeError;

  /// No description provided for @themeChoose.
  ///
  /// In fr, this message translates to:
  /// **'Choisir le thème {name}'**
  String themeChoose(String name);

  /// No description provided for @extensionsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Extensions'**
  String get extensionsTitle;

  /// No description provided for @extensionsHint.
  ///
  /// In fr, this message translates to:
  /// **'Installer, activer et régler les extensions, sans redémarrer.'**
  String get extensionsHint;

  /// No description provided for @extensionsLoadError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de charger les extensions.'**
  String get extensionsLoadError;

  /// No description provided for @extensionsAdminOnly.
  ///
  /// In fr, this message translates to:
  /// **'Seul un compte adulte peut gérer les extensions.'**
  String get extensionsAdminOnly;

  /// No description provided for @installedExtensions.
  ///
  /// In fr, this message translates to:
  /// **'Installées'**
  String get installedExtensions;

  /// No description provided for @noExtensionInstalled.
  ///
  /// In fr, this message translates to:
  /// **'Aucune extension installée.'**
  String get noExtensionInstalled;

  /// No description provided for @extensionCatalog.
  ///
  /// In fr, this message translates to:
  /// **'Catalogue'**
  String get extensionCatalog;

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

  /// No description provided for @extensionSettings.
  ///
  /// In fr, this message translates to:
  /// **'Réglages'**
  String get extensionSettings;

  /// No description provided for @extensionEnabledSwitch.
  ///
  /// In fr, this message translates to:
  /// **'Activer {name}'**
  String extensionEnabledSwitch(String name);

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

  /// No description provided for @updateAvailable.
  ///
  /// In fr, this message translates to:
  /// **'Version {version} disponible'**
  String updateAvailable(String version);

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

  /// No description provided for @permissionsNone.
  ///
  /// In fr, this message translates to:
  /// **'Aucune permission.'**
  String get permissionsNone;

  /// No description provided for @permissionsFootnote.
  ///
  /// In fr, this message translates to:
  /// **'Tout ce qui n\'est pas listé ici lui sera refusé. Vous pourrez la désactiver ou la désinstaller à tout moment.'**
  String get permissionsFootnote;

  /// No description provided for @accept.
  ///
  /// In fr, this message translates to:
  /// **'Accepter'**
  String get accept;

  /// No description provided for @refuse.
  ///
  /// In fr, this message translates to:
  /// **'Refuser'**
  String get refuse;

  /// No description provided for @settingsOf.
  ///
  /// In fr, this message translates to:
  /// **'Réglages de « {name} »'**
  String settingsOf(String name);

  /// No description provided for @settingsSaved.
  ///
  /// In fr, this message translates to:
  /// **'Réglages enregistrés.'**
  String get settingsSaved;

  /// No description provided for @settingNumberInvalid.
  ///
  /// In fr, this message translates to:
  /// **'« {label} » doit être un nombre.'**
  String settingNumberInvalid(String label);

  /// No description provided for @secretKept.
  ///
  /// In fr, this message translates to:
  /// **'Laissez vide pour garder la valeur actuelle.'**
  String get secretKept;

  /// No description provided for @homeContinue.
  ///
  /// In fr, this message translates to:
  /// **'Reprendre'**
  String get homeContinue;

  /// No description provided for @seeAll.
  ///
  /// In fr, this message translates to:
  /// **'Tout voir'**
  String get seeAll;

  /// No description provided for @mediaCount.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =0{Aucun média} =1{1 média} other{{count} médias}}'**
  String mediaCount(int count);

  /// No description provided for @tabOnline.
  ///
  /// In fr, this message translates to:
  /// **'En ligne'**
  String get tabOnline;

  /// No description provided for @onlineNoSources.
  ///
  /// In fr, this message translates to:
  /// **'Aucune source en ligne. Un compte adulte peut en installer une (Internet Archive…) depuis le menu du profil, Extensions.'**
  String get onlineNoSources;

  /// No description provided for @onlineEmpty.
  ///
  /// In fr, this message translates to:
  /// **'Rien ici.'**
  String get onlineEmpty;

  /// No description provided for @onlineLoadMore.
  ///
  /// In fr, this message translates to:
  /// **'Voir plus'**
  String get onlineLoadMore;

  /// No description provided for @onlineUp.
  ///
  /// In fr, this message translates to:
  /// **'Dossier précédent'**
  String get onlineUp;

  /// No description provided for @onlineOfflineCopy.
  ///
  /// In fr, this message translates to:
  /// **'Copie hors ligne'**
  String get onlineOfflineCopy;

  /// No description provided for @onlineClose.
  ///
  /// In fr, this message translates to:
  /// **'Fermer'**
  String get onlineClose;

  /// No description provided for @settingHelpLink.
  ///
  /// In fr, this message translates to:
  /// **'Obtenir une clé'**
  String get settingHelpLink;

  /// No description provided for @extraFrom.
  ///
  /// In fr, this message translates to:
  /// **'Selon {provider}'**
  String extraFrom(String provider);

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

  /// No description provided for @playChoiceTitle.
  ///
  /// In fr, this message translates to:
  /// **'Des morceaux attendent dans la file'**
  String get playChoiceTitle;

  /// No description provided for @playChoiceBody.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =1{1 élément attend après le morceau en cours.} other{{count} éléments attendent après le morceau en cours.}}'**
  String playChoiceBody(int count);

  /// No description provided for @playChoiceNow.
  ///
  /// In fr, this message translates to:
  /// **'Lire maintenant (vide la file)'**
  String get playChoiceNow;

  /// No description provided for @playChoiceNext.
  ///
  /// In fr, this message translates to:
  /// **'Lire ensuite'**
  String get playChoiceNext;

  /// No description provided for @playChoiceLast.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter à la fin de la file'**
  String get playChoiceLast;

  /// No description provided for @playChoiceCancel.
  ///
  /// In fr, this message translates to:
  /// **'Annuler'**
  String get playChoiceCancel;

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
