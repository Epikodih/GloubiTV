// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get appTitle => 'GloubiTV Remote';

  @override
  String get welcomeTitle => 'Connecte-toi à ta TV';

  @override
  String get welcomeBody =>
      'Scanne le QR code affiché sur la TV, ou tape le code à 6 chiffres.';

  @override
  String get scanQr => 'Scanner le QR code de la TV';

  @override
  String get addressHint => '192.168.1.42';

  @override
  String get addressInvalid =>
      'Adresse invalide. Exemple : 192.168.1.42 ou 192.168.1.42:7878';

  @override
  String get scanTitle => 'Vise le QR code de la TV';

  @override
  String get scanNotTv => 'Ce QR code ne vient pas d\'une TV GloubiTV.';

  @override
  String get scanNoPermission =>
      'GloubiTV a besoin de la caméra pour lire le QR code. Autorise-la dans les réglages, ou tape le code affiché sur la TV.';

  @override
  String get scanUnavailable =>
      'La caméra n\'est pas disponible. Tape le code affiché sur la TV.';

  @override
  String get codeSemantics => 'Code d\'appairage à 6 chiffres';

  @override
  String get connect => 'Connecter';

  @override
  String get changeTv => 'Changer de TV';

  @override
  String get pairing => 'Connexion à la TV…';

  @override
  String errorCodeInvalid(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count essais',
      one: '1 essai',
    );
    return 'Code incorrect. Encore $_temp0.';
  }

  @override
  String get errorCodeInvalidNoCount =>
      'Code incorrect. Vérifie le code affiché sur la TV.';

  @override
  String get errorCodeExpired =>
      'Ce code a expiré. Tape le nouveau code affiché sur la TV.';

  @override
  String errorTooManyAttempts(int seconds) {
    return 'Trop d\'essais. Réessaie dans $seconds s.';
  }

  @override
  String get errorTooManyAttemptsNoDelay =>
      'Trop d\'essais. Attends un peu, puis tape le nouveau code de la TV.';

  @override
  String errorUnreachable(String address) {
    return 'Impossible de joindre la TV à l\'adresse $address. Vérifie que le téléphone et la TV sont sur le même Wi-Fi.';
  }

  @override
  String errorUnexpected(String message) {
    return 'Une erreur est survenue : $message';
  }

  @override
  String get retry => 'Réessayer';

  @override
  String get checking => 'Connexion à ta TV…';

  @override
  String get guestProfile => 'Invité';

  @override
  String get cancel => 'Annuler';

  @override
  String get sessionExpired =>
      'La TV ne reconnaît plus ce téléphone. Connecte-toi de nouveau.';

  @override
  String get tvUnreachableTitle => 'Ta TV ne répond pas';

  @override
  String tvUnreachableBody(String address) {
    return 'Vérifie qu\'elle est allumée et sur le même Wi-Fi que ce téléphone ($address).';
  }

  @override
  String get gloubiLabel => 'Gloubi, la mascotte';

  @override
  String serverLabel(String address) {
    return 'Serveur : $address';
  }

  @override
  String get changeServer => 'Changer';

  @override
  String changeServerSemantics(String address) {
    return 'Changer l\'adresse du serveur, actuellement $address';
  }

  @override
  String get serverTitle => 'Adresse du serveur';

  @override
  String get serverBody =>
      'L\'adresse du serveur du media center sur ton réseau.';

  @override
  String get save => 'Enregistrer';

  @override
  String resetServer(String address) {
    return 'Adresse par défaut ($address)';
  }

  @override
  String get orTypeCode => 'ou tape le code';

  @override
  String get qrNoCode =>
      'QR code lu. Tape maintenant le code à 6 chiffres affiché sous le QR.';

  @override
  String get connectingServer => 'Connexion au serveur…';

  @override
  String get serverOfflineTitle => 'Serveur injoignable';

  @override
  String serverOfflineBody(String address) {
    return 'Impossible de joindre le serveur à l\'adresse $address. Scanne le QR affiché sur la TV (il contient la bonne adresse) ou vérifie l\'adresse et le Wi-Fi.';
  }

  @override
  String get changeAddress => 'Changer l\'adresse';

  @override
  String get typeCodeInstead => 'Taper le code';

  @override
  String get profile => 'Profil';

  @override
  String get switchProfile => 'Changer de profil';

  @override
  String get pairingMenu => 'Appairage';

  @override
  String profileMenuSemantics(String name) {
    return 'Menu du profil $name';
  }

  @override
  String get closeMenu => 'Fermer le menu';

  @override
  String get noProfile => 'Choisir un profil';

  @override
  String get keyUp => 'Haut';

  @override
  String get keyDown => 'Bas';

  @override
  String get keyLeft => 'Gauche';

  @override
  String get keyRight => 'Droite';

  @override
  String get keyOk => 'OK';

  @override
  String get keyBack => 'Retour';

  @override
  String get keyHome => 'Accueil';

  @override
  String get pairingConfirmTitle => 'Revenir à l\'appairage ?';

  @override
  String get pairingConfirmBody =>
      'La TV revient à son écran d\'appairage et ce téléphone s\'en déconnecte. Il faudra de nouveau scanner le QR code ou taper le code.';

  @override
  String get confirm => 'Continuer';

  @override
  String get infoMenu => 'Infos';

  @override
  String get infoTitle => 'Infos';

  @override
  String get infoServer => 'Serveur';

  @override
  String get infoPhone => 'Ce téléphone';

  @override
  String get infoProfile => 'Profil actif';

  @override
  String get infoVersion => 'Version de l\'app';

  @override
  String get changeServerConfirmTitle => 'Changer de serveur ?';

  @override
  String get changeServerConfirmBody =>
      'Ce téléphone sera déconnecté de la TV actuelle, puis se connectera au nouveau serveur.';

  @override
  String get keyboardTitle => 'Écrire sur la TV';

  @override
  String get keyboardDone => 'Valider';

  @override
  String get keyboardClose => 'Fermer le clavier';

  @override
  String languageToggle(String language) {
    return 'Langue : passer la TV et le téléphone en $language';
  }

  @override
  String get pinPadTitle => 'Code PIN';

  @override
  String pinPadProgress(int count, int total) {
    return '$count chiffres saisis sur $total';
  }

  @override
  String get pinPadErase => 'Effacer';

  @override
  String get tabRemote => 'Télécommande';

  @override
  String get tabLibrary => 'Médiathèque';

  @override
  String get tabHome => 'Accueil';

  @override
  String get tabMovies => 'Films';

  @override
  String get tabSeries => 'Séries';

  @override
  String get tabMusic => 'Musique';

  @override
  String get tabPodcasts => 'Podcasts';

  @override
  String get libraryNeedsProfile =>
      'Choisis un profil sur la TV pour parcourir la médiathèque.';

  @override
  String get searchHint => 'Rechercher un titre';

  @override
  String get searchLabel => 'Rechercher dans la médiathèque';

  @override
  String get searchClear => 'Effacer la recherche';

  @override
  String get noResults => 'Aucun résultat.';

  @override
  String get emptyCategory => 'Rien ici pour le moment.';

  @override
  String get noMediaYet => 'Rien à reprendre ni de nouveauté pour le moment.';

  @override
  String get libraryLoadError => 'Impossible de charger la médiathèque.';

  @override
  String get homeResume => 'Reprendre la lecture';

  @override
  String get homeRecent => 'Derniers ajouts';

  @override
  String get emptyContainer => 'Ce média est vide.';

  @override
  String get sectionSeasons => 'Saisons';

  @override
  String get sectionEpisodes => 'Épisodes';

  @override
  String get sectionArtists => 'Artistes';

  @override
  String get sectionAlbums => 'Albums';

  @override
  String get sectionTracks => 'Morceaux';

  @override
  String get kindMovie => 'Film';

  @override
  String get kindSeries => 'Série';

  @override
  String get kindSeason => 'Saison';

  @override
  String get kindEpisode => 'Épisode';

  @override
  String get kindArtist => 'Artiste';

  @override
  String get kindAlbum => 'Album';

  @override
  String get kindTrack => 'Morceau';

  @override
  String get kindPodcast => 'Podcast';

  @override
  String get kindPodcastEpisode => 'Épisode de podcast';

  @override
  String seasonNumber(int number) {
    return 'Saison $number';
  }

  @override
  String episodeNumber(int number) {
    return 'Épisode $number';
  }

  @override
  String trackNumber(int number) {
    return 'Piste $number';
  }

  @override
  String durationMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String durationHours(int hours, int minutes) {
    return '$hours h $minutes';
  }

  @override
  String get unavailable => 'Indisponible';

  @override
  String get fileMissing => 'Le fichier a disparu : lecture impossible.';

  @override
  String get allAges => 'Tous publics';

  @override
  String ageRating(int age) {
    return '$age ans et plus';
  }

  @override
  String get play => 'Lecture';

  @override
  String get pause => 'Pause';

  @override
  String get playOnTv => 'Lire sur la TV';

  @override
  String playTitleOnTv(String title) {
    return 'Lire $title sur la TV';
  }

  @override
  String resumeAt(String time) {
    return 'Reprendre à $time';
  }

  @override
  String get restart => 'Recommencer';

  @override
  String get playShuffle => 'Lecture aléatoire';

  @override
  String get playNext => 'Lire ensuite';

  @override
  String get addToQueue => 'Ajouter à la file';

  @override
  String get playingOnTv => 'Lecture lancée sur la TV.';

  @override
  String get addedNext => 'Sera lu juste après.';

  @override
  String get addedToQueue => 'Ajouté à la file.';

  @override
  String get nothingToPlay => 'Rien à lire ici.';

  @override
  String get playRequestError => 'La TV n\'a pas pu lancer la lecture.';

  @override
  String get nowPlaying => 'En cours';

  @override
  String get nothingPlaying => 'Rien en cours de lecture.';

  @override
  String get playerMinimize => 'Réduire le lecteur';

  @override
  String get playerReconnecting => 'Reconnexion…';

  @override
  String miniPlayerSemantics(String title, String position, String duration) {
    return 'En cours : $title, $position sur $duration. Ouvrir le lecteur';
  }

  @override
  String spokenTime(int minutes, int seconds) {
    return '$minutes min $seconds s';
  }

  @override
  String positionSemantics(String position, String duration) {
    return '$position sur $duration';
  }

  @override
  String get previous => 'Précédent';

  @override
  String get next => 'Suivant';

  @override
  String seekBack(int seconds) {
    return 'Reculer de $seconds secondes';
  }

  @override
  String seekForward(int seconds) {
    return 'Avancer de $seconds secondes';
  }

  @override
  String get mute => 'Couper le son';

  @override
  String get unmute => 'Remettre le son';

  @override
  String volumeSemantics(int level) {
    return 'Volume $level %';
  }

  @override
  String get shuffleOn => 'Aléatoire activé';

  @override
  String get shuffleOff => 'Aléatoire désactivé';

  @override
  String get repeatOff => 'Répétition désactivée';

  @override
  String get repeatAll => 'Tout répéter';

  @override
  String get repeatOne => 'Répéter ce morceau';

  @override
  String get audioTrack => 'Piste audio';

  @override
  String get subtitles => 'Sous-titres';

  @override
  String get subtitlesOff => 'Sans sous-titres';

  @override
  String get queueTitle => 'File d\'attente';

  @override
  String get queueEmpty => 'La file est vide.';

  @override
  String get queueClear => 'Tout vider';

  @override
  String get queueCurrent => 'En cours';

  @override
  String queueRemove(String title) {
    return 'Retirer $title de la file';
  }

  @override
  String queueWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'File d\'attente · $count éléments',
      one: 'File d\'attente · 1 élément',
    );
    return '$_temp0';
  }

  @override
  String get queuePlayInOrder => 'Lire dans l\'ordre';

  @override
  String get playerTvToggle => 'Réduire ou agrandir le lecteur sur la TV';

  @override
  String get tabFavorites => 'Favoris';

  @override
  String get tabWatchlist => 'Ma liste';

  @override
  String moreOptionsFor(String title) {
    return 'Plus d\'options pour $title';
  }

  @override
  String get themeMenu => 'Thème';

  @override
  String get extensionsMenu => 'Extensions';

  @override
  String get themeTitle => 'Thème';

  @override
  String get themeHint =>
      'Le même thème sur la TV et le téléphone. Il reste attaché à votre profil.';

  @override
  String get themeCurrent => 'Thème actuel';

  @override
  String themeApplied(String name) {
    return 'Thème « $name » appliqué.';
  }

  @override
  String get themeLoadError => 'Impossible de charger les thèmes.';

  @override
  String get themeChangeError => 'Impossible de changer de thème.';

  @override
  String themeChoose(String name) {
    return 'Choisir le thème $name';
  }

  @override
  String get extensionsTitle => 'Extensions';

  @override
  String get extensionsHint =>
      'Installer, activer et régler les extensions, sans redémarrer.';

  @override
  String get extensionsLoadError => 'Impossible de charger les extensions.';

  @override
  String get extensionsAdminOnly =>
      'Seul un compte adulte peut gérer les extensions.';

  @override
  String get installedExtensions => 'Installées';

  @override
  String get noExtensionInstalled => 'Aucune extension installée.';

  @override
  String get extensionCatalog => 'Catalogue';

  @override
  String get catalogEmpty => 'Tout le catalogue est déjà installé.';

  @override
  String get install => 'Installer';

  @override
  String get uninstall => 'Désinstaller';

  @override
  String get update => 'Mettre à jour';

  @override
  String get extensionSettings => 'Réglages';

  @override
  String extensionEnabledSwitch(String name) {
    return 'Activer $name';
  }

  @override
  String get statusRunning => 'Active';

  @override
  String get statusCrashed => 'Arrêtée (erreur)';

  @override
  String get statusDisabled => 'Désactivée';

  @override
  String get statusStopped => 'Arrêtée';

  @override
  String updateAvailable(String version) {
    return 'Version $version disponible';
  }

  @override
  String extensionInstalled(String name) {
    return '« $name » est installée et démarrée.';
  }

  @override
  String extensionUpdated(String name, String version) {
    return '« $name » est passée en version $version.';
  }

  @override
  String extensionEnabled(String name) {
    return '« $name » est activée.';
  }

  @override
  String extensionDisabled(String name) {
    return '« $name » est désactivée.';
  }

  @override
  String extensionUninstalled(String name) {
    return '« $name » est désinstallée.';
  }

  @override
  String uninstallConfirm(String name) {
    return 'Désinstaller « $name » ? Ses réglages et ses données seront effacés.';
  }

  @override
  String permissionsTitle(String name) {
    return '« $name » demande :';
  }

  @override
  String networkDomains(String domains) {
    return 'Uniquement : $domains';
  }

  @override
  String get permissionsNone => 'Aucune permission.';

  @override
  String get permissionsFootnote =>
      'Tout ce qui n\'est pas listé ici lui sera refusé. Vous pourrez la désactiver ou la désinstaller à tout moment.';

  @override
  String get accept => 'Accepter';

  @override
  String get refuse => 'Refuser';

  @override
  String settingsOf(String name) {
    return 'Réglages de « $name »';
  }

  @override
  String get settingsSaved => 'Réglages enregistrés.';

  @override
  String settingNumberInvalid(String label) {
    return '« $label » doit être un nombre.';
  }

  @override
  String get secretKept => 'Laissez vide pour garder la valeur actuelle.';

  @override
  String get homeContinue => 'Reprendre';

  @override
  String get seeAll => 'Tout voir';

  @override
  String mediaCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count médias',
      one: '1 média',
      zero: 'Aucun média',
    );
    return '$_temp0';
  }

  @override
  String get tabOnline => 'En ligne';

  @override
  String get onlineNoSources =>
      'Aucune source en ligne. Un compte adulte peut en installer une (Internet Archive…) depuis le menu du profil, Extensions.';

  @override
  String get onlineEmpty => 'Rien ici.';

  @override
  String get onlineLoadMore => 'Voir plus';

  @override
  String get onlineUp => 'Dossier précédent';

  @override
  String get onlineOfflineCopy => 'Copie hors ligne';

  @override
  String get onlineClose => 'Fermer';

  @override
  String get settingHelpLink => 'Obtenir une clé';

  @override
  String extraFrom(String provider) {
    return 'Selon $provider';
  }

  @override
  String get extraAwards => 'Récompenses';

  @override
  String get extraBoxOffice => 'Box-office';

  @override
  String get extraCertification => 'Classification';

  @override
  String get queueHistory => 'Historique';

  @override
  String get queueUpNext => 'À suivre';

  @override
  String get playChoiceTitle => 'Des morceaux attendent dans la file';

  @override
  String playChoiceBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count éléments attendent après le morceau en cours.',
      one: '1 élément attend après le morceau en cours.',
    );
    return '$_temp0';
  }

  @override
  String get playChoiceNow => 'Lire maintenant (vide la file)';

  @override
  String get playChoiceNext => 'Lire ensuite';

  @override
  String get playChoiceLast => 'Ajouter à la fin de la file';

  @override
  String get playChoiceCancel => 'Annuler';

  @override
  String extraOscars(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Oscars',
      one: '1 Oscar',
    );
    return '$_temp0';
  }

  @override
  String extraOscarNominations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count nominations aux Oscars',
      one: '1 nomination aux Oscars',
    );
    return '$_temp0';
  }

  @override
  String extraWins(int count) {
    return '$count prix';
  }

  @override
  String extraNominations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count nominations',
      one: '1 nomination',
    );
    return '$_temp0';
  }

  @override
  String extraBoxOfficeUs(String amount) {
    return '$amount M\$ (États-Unis)';
  }
}
