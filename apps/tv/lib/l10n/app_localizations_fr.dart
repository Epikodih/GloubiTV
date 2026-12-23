// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get connectingToServer => 'Connexion au serveur';

  @override
  String get retry => 'Réessayer';

  @override
  String get retryConnectionLabel => 'Réessayer de se connecter au serveur';

  @override
  String unexpectedError(String details) {
    return 'Erreur inattendue : $details';
  }

  @override
  String get createAccount => 'Créer un compte';

  @override
  String get createAccountButton => 'Créer le compte';

  @override
  String get creating => 'Création...';

  @override
  String get back => 'Retour';

  @override
  String get name => 'Nom';

  @override
  String get nameHint => 'Prénom ou pseudo';

  @override
  String get enterName => 'Entrez un nom.';

  @override
  String get choosePhoto => 'Choisir ma photo';

  @override
  String get imagePickError => 'Impossible de choisir une image ici.';

  @override
  String avatarIcon(int number) {
    return 'Icône $number';
  }

  @override
  String avatarIconSelected(int number) {
    return 'Icône $number, sélectionnée';
  }

  @override
  String get age => 'Âge';

  @override
  String ageYears(int age) {
    return '$age ans';
  }

  @override
  String get decreaseAge => 'Diminuer l\'âge';

  @override
  String get increaseAge => 'Augmenter l\'âge';

  @override
  String get language => 'Langue';

  @override
  String get childProfile => 'Profil enfant';

  @override
  String get childProfileSemantic => 'Profil enfant (contrôle parental)';

  @override
  String get yes => 'Oui';

  @override
  String get no => 'Non';

  @override
  String get noContentBlocked => 'Aucun contenu bloqué';

  @override
  String get noContentBlockedAdult => 'Aucun contenu bloqué (18 ans et +)';

  @override
  String blocksRatingAndAbove(int rating) {
    return 'Bloque les +$rating et plus';
  }

  @override
  String get continueWithoutPhone => 'Continuer sans téléphone';

  @override
  String get quitConfirm => 'Quitter GloubiTV ?';

  @override
  String totalDuration(String duration) {
    return '$duration au total';
  }

  @override
  String get quitApp => 'Quitter';

  @override
  String get pairingTitle => 'Connecter la télécommande';

  @override
  String get pairingInstruction =>
      'Scannez le QR code avec l’appareil photo du téléphone : la télécommande s’ouvre dans le navigateur. Ou saisissez le code dans l’application.';

  @override
  String get newCode => 'Nouveau code';

  @override
  String newCodeCooldown(int seconds) {
    return 'Nouveau code ($seconds s)';
  }

  @override
  String get newCodeSemantics =>
      'Générer un nouveau code et un nouveau QR code';

  @override
  String get newCodeCoolingSemantics =>
      'Nouveau code, disponible dans quelques secondes';

  @override
  String expiresIn(String time) {
    return 'Expire dans $time';
  }

  @override
  String expiresSemantics(int minutes) {
    return 'Le code expire dans $minutes minutes';
  }

  @override
  String pairingCodeSemantics(String code) {
    return 'Code d’appairage : $code';
  }

  @override
  String get pairingQrSemantics => 'QR code d’appairage';

  @override
  String get switchLanguageLabel => 'Changer de langue';

  @override
  String get noAccountYet => 'Aucun compte pour l’instant';

  @override
  String get whoIsWatching => 'Qui regarde ?';

  @override
  String get createOrGuest => 'Créez un compte ou regardez en tant qu’invité';

  @override
  String get createCard => 'Créer';

  @override
  String get guestCard => 'Invité';

  @override
  String get continueAsGuest => 'Continuer en invité';

  @override
  String accountSemantics(String name) {
    return 'Compte $name';
  }

  @override
  String accountLockedSemantics(String name) {
    return 'Compte $name, protégé par un code PIN';
  }

  @override
  String get pairingButton => 'Appairage';

  @override
  String get backToPairingLabel => 'Revenir à l’écran d’appairage';

  @override
  String get profile => 'Profil';

  @override
  String profileMenuSemantics(String name) {
    return 'Menu du profil $name';
  }

  @override
  String get closeMenu => 'Fermer le menu';

  @override
  String get switchProfile => 'Changer de profil';

  @override
  String get pinTitle => 'Code PIN requis';

  @override
  String get pinSubtitle =>
      'Entrez le code PIN pour modifier la restriction d’âge.';

  @override
  String get newPinTitle => 'Choisis un code PIN';

  @override
  String get newPinSubtitle => 'Il protège le contrôle parental de ce compte.';

  @override
  String get confirmPinTitle => 'Confirme le code PIN';

  @override
  String get confirmPinSubtitle => 'Tape le même code une seconde fois.';

  @override
  String get pinMismatch => 'Les deux codes ne correspondent pas.';

  @override
  String get pinResetSubtitle =>
      'Ton code PIN a été effacé. Choisis-en un nouveau pour entrer.';

  @override
  String get adultPinTitle => 'Code PIN d’un adulte';

  @override
  String get adultPinCreateSubtitle =>
      'Un adulte doit autoriser la création d’un compte sans restriction.';

  @override
  String get adultPinDeleteSubtitle =>
      'Un adulte doit autoriser la suppression d’un compte.';

  @override
  String get editAccounts => 'Modifier';

  @override
  String get editDone => 'Terminé';

  @override
  String get manageAccounts => 'Gérer les comptes';

  @override
  String get chooseAccountToDelete => 'Choisis le compte à supprimer.';

  @override
  String get deleteAccount => 'Supprimer';

  @override
  String deleteAccountSemantics(String name) {
    return 'Supprimer le compte de $name';
  }

  @override
  String deleteAccountTitle(String name) {
    return 'Supprimer le compte de $name ?';
  }

  @override
  String get deleteAccountBody =>
      'Ses favoris, sa liste « À regarder » et sa reprise de lecture seront perdus. Les fichiers ne sont pas touchés.';

  @override
  String get pinWrong => 'Code PIN incorrect.';

  @override
  String pinDigitSemantics(String digit) {
    return 'Chiffre $digit';
  }

  @override
  String get deleteDigit => 'Effacer';

  @override
  String get cancel => 'Annuler';

  @override
  String get save => 'Enregistrer';

  @override
  String get saving => 'Enregistrement...';

  @override
  String get pinWillBeAsked => 'Le code PIN sera demandé à l’enregistrement.';

  @override
  String get sectionMovies => 'Films';

  @override
  String get sectionSeries => 'Séries';

  @override
  String get sectionMusic => 'Musique';

  @override
  String get sectionPodcasts => 'Podcasts';

  @override
  String get libraryLoadError => 'Impossible de charger la médiathèque.';

  @override
  String get noMediaForProfile => 'Aucun média disponible pour ce profil.';

  @override
  String get guestName => 'Invité';

  @override
  String get navSearch => 'Rechercher';

  @override
  String get navHome => 'Accueil';

  @override
  String get navContinue => 'Continuer';

  @override
  String get navWatchlist => 'À regarder';

  @override
  String get navFavorites => 'Favoris';

  @override
  String get libraryNavigation => 'Menu de la médiathèque';

  @override
  String get searchHint => 'Rechercher dans tout le media center';

  @override
  String get settings => 'Paramètres';

  @override
  String get sourcesTitle => 'Dossiers du media center';

  @override
  String get sourcesHint =>
      'Les dossiers que le media center scanne pour remplir la médiathèque. Tape un chemin (clavier du téléphone) ou parcours les dossiers.';

  @override
  String get sourcePathLabel => 'Chemin du dossier';

  @override
  String get sourcePathHint => 'D:\\Films ou smb://nas/films';

  @override
  String get browse => 'Parcourir…';

  @override
  String get addSource => 'Ajouter';

  @override
  String get removeSource => 'Retirer';

  @override
  String get rescanFromZero => 'Rescanner de zéro';

  @override
  String get rescanFromZeroConfirm =>
      'Vider la médiathèque et tout rescanner ? Les médias sont retrouvés, mais la progression, les favoris, les playlists et la file d’attente sont effacés. Les fichiers et les dossiers ne sont pas touchés.';

  @override
  String get scanAll => 'Tout scanner';

  @override
  String scanAllStarted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Scan des $count dossiers lancé.',
      one: 'Scan d’un dossier lancé.',
      zero: 'Aucun dossier à scanner.',
    );
    return '$_temp0';
  }

  @override
  String get rescan => 'Rescanner';

  @override
  String get noSources =>
      'Aucun dossier pour l’instant : ajoutes-en un pour remplir la médiathèque.';

  @override
  String get enterFolder => 'Indique d’abord un dossier.';

  @override
  String get folderPickError => 'Impossible d’ouvrir le sélecteur de dossier.';

  @override
  String get sourcesLoadError => 'Impossible de charger les dossiers.';

  @override
  String get sourceOnline => 'En ligne';

  @override
  String get sourceOffline => 'Hors ligne';

  @override
  String get sourceError => 'Erreur';

  @override
  String get sourceUnknown => 'Pas encore vérifié';

  @override
  String get neverScanned => 'Jamais scanné';

  @override
  String lastScan(String date) {
    return 'Dernier scan : $date';
  }

  @override
  String sourceMediaCount(int count) {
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
  String sourceAdded(String name) {
    return '« $name » ajouté : le scan commence.';
  }

  @override
  String sourceRemoved(String name) {
    return '« $name » retiré.';
  }

  @override
  String scanStarted(String name) {
    return 'Scan de « $name » lancé.';
  }

  @override
  String removeSourceConfirm(String name) {
    return 'Retirer « $name » ? Ses médias disparaîtront de la médiathèque (les fichiers ne sont pas supprimés).';
  }

  @override
  String get close => 'Fermer';

  @override
  String get play => 'Lecture';

  @override
  String get playSoon => 'La lecture arrive bientôt.';

  @override
  String get playRequestError => 'Impossible de lancer la lecture.';

  @override
  String resumeAt(String time) {
    return 'Reprendre à $time';
  }

  @override
  String get restart => 'Recommencer';

  @override
  String get addFavorite => 'Ajouter aux favoris';

  @override
  String get inFavorites => 'Dans les favoris';

  @override
  String get addWatchlist => 'À regarder plus tard';

  @override
  String get inWatchlist => 'Dans « À regarder »';

  @override
  String get listUpdateError => 'Impossible de mettre à jour la liste.';

  @override
  String get mediaDetailsLoadError =>
      'Impossible de charger la fiche du média.';

  @override
  String get noOverview => 'Pas encore de résumé pour ce média.';

  @override
  String get fileMissing => 'Fichier introuvable : lecture impossible.';

  @override
  String get notRated => 'Non classé';

  @override
  String get allAges => 'Tous publics';

  @override
  String ageRating(int age) {
    return '$age+';
  }

  @override
  String durationMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String durationHours(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String get filters => 'Filtres';

  @override
  String filtersActive(int count) {
    return 'Filtres, $count actifs';
  }

  @override
  String get clearFilters => 'Effacer les filtres';

  @override
  String get filterType => 'Type';

  @override
  String get filterGenre => 'Genre';

  @override
  String get filterAge => 'Âge';

  @override
  String get filterAll => 'Tous';

  @override
  String ageMax(int age) {
    return '$age ans max';
  }

  @override
  String get emptyContinue =>
      'Rien à continuer : les films et épisodes commencés s’affichent ici.';

  @override
  String get emptyWatchlist => 'Ta liste « À regarder » est vide.';

  @override
  String get emptyFavorites => 'Aucun favori pour l’instant.';

  @override
  String get emptyCategory => 'Rien dans cette catégorie pour l’instant.';

  @override
  String get noResults => 'Aucun résultat.';

  @override
  String get kindMovie => 'Film';

  @override
  String get kindSeries => 'Série';

  @override
  String get kindMusic => 'Musique';

  @override
  String get kindPodcast => 'Podcast';

  @override
  String mediaWithKind(String title, String kind) {
    return '$title, $kind';
  }

  @override
  String get unavailable => 'indisponible';

  @override
  String get playerPlay => 'Lecture';

  @override
  String get playerPause => 'Pause';

  @override
  String get playerPrevious => 'Précédent';

  @override
  String get playerNext => 'Suivant';

  @override
  String get playerRewind => 'Reculer de 10 secondes';

  @override
  String get playerForward => 'Avancer de 30 secondes';

  @override
  String get playerLoading => 'Chargement…';

  @override
  String get playerPaused => 'En pause';

  @override
  String get playerEnded => 'Lecture terminée';

  @override
  String get playerPositionLabel => 'Position de lecture';

  @override
  String playerPosition(String position, String duration) {
    return '$position sur $duration';
  }

  @override
  String playerError(String details) {
    return 'Lecture impossible : $details';
  }

  @override
  String get playerTracks => 'Audio et sous-titres';

  @override
  String get playerAudio => 'Audio';

  @override
  String get playerSubtitles => 'Sous-titres';

  @override
  String get playerSubtitlesOff => 'Désactivés';

  @override
  String get playerAudioDescription => 'Audiodescription';

  @override
  String playerTrackNumber(int number) {
    return 'Piste $number';
  }

  @override
  String get playerNoTrack => 'Aucune piste dans ce fichier';

  @override
  String get subtitleSize => 'Taille des sous-titres';

  @override
  String get subtitleSizeSmall => 'Petite';

  @override
  String get subtitleSizeNormal => 'Normale';

  @override
  String get subtitleSizeLarge => 'Grande';

  @override
  String get subtitleSizeExtraLarge => 'Très grande';

  @override
  String get subtitleColor => 'Couleur du texte';

  @override
  String get subtitleColorWhite => 'Blanc';

  @override
  String get subtitleColorYellow => 'Jaune';

  @override
  String get subtitleColorCyan => 'Cyan';

  @override
  String get subtitleBackground => 'Fond';

  @override
  String get subtitleBackgroundNone => 'Aucun';

  @override
  String get subtitleBackgroundTranslucent => 'Semi-transparent';

  @override
  String get subtitleBackgroundOpaque => 'Noir';

  @override
  String get subtitlePreview => 'Aperçu des sous-titres';

  @override
  String get playShuffle => 'Lecture aléatoire';

  @override
  String get playNext => 'Lire ensuite';

  @override
  String get addToQueue => 'Ajouter à la file';

  @override
  String playTitleNext(String title) {
    return 'Lire $title ensuite';
  }

  @override
  String addTitleToQueue(String title) {
    return 'Ajouter $title à la file';
  }

  @override
  String playTitle(String title) {
    return 'Lire $title';
  }

  @override
  String get addedNext => 'Sera lu juste après.';

  @override
  String get addedToQueue => 'Ajouté à la file.';

  @override
  String get queueTitle => 'File d\'attente';

  @override
  String get queueEmpty => 'La file est vide.';

  @override
  String get queueClear => 'Tout vider';

  @override
  String get queueCurrent => 'En cours';

  @override
  String get queueHistory => 'Historique';

  @override
  String get queueUpNext => 'À suivre';

  @override
  String get queuePlayInOrder => 'Lire dans l\'ordre';

  @override
  String queueRemove(String title) {
    return 'Retirer $title de la file';
  }

  @override
  String queueUpNextCount(int count) {
    return '$count à suivre';
  }

  @override
  String queueHistoryCount(int count) {
    return '$count dans l\'historique, au-dessus';
  }

  @override
  String get queueUpdateError => 'Impossible de modifier la file.';

  @override
  String get playChoiceTitle => 'Des médias attendent dans la file';

  @override
  String playChoiceWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count médias ajoutés à la file',
      one: '1 média ajouté à la file',
    );
    return '$_temp0';
  }

  @override
  String get playChoiceNow => 'Lire maintenant';

  @override
  String get playChoiceClears => 'La file est vidée';

  @override
  String get playChoiceAlbumClears => 'Lance l\'album, la file est vidée';

  @override
  String playChoiceCurrentAfter(String title) {
    return '« $title » passe juste après';
  }

  @override
  String get playChoiceNextDetail => 'Juste après le média en cours';

  @override
  String get playChoiceLastDetail => 'À la fin de la file';

  @override
  String get playStarted => 'Lecture lancée.';

  @override
  String get nothingToPlay => 'Rien à lire ici.';

  @override
  String get emptyContainer => 'Rien ici pour le moment.';

  @override
  String get sectionSeasons => 'Saisons';

  @override
  String get sectionEpisodes => 'Épisodes';

  @override
  String get sectionAlbums => 'Albums';

  @override
  String get sectionTracks => 'Morceaux';

  @override
  String seasonNumber(int number) {
    return 'Saison $number';
  }

  @override
  String seasonSelected(String season) {
    return '$season, choisie';
  }

  @override
  String get specials => 'Épisodes spéciaux';

  @override
  String episodeNumber(int number) {
    return 'Épisode $number';
  }

  @override
  String trackNumber(int number) {
    return 'Piste $number';
  }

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
  String volumeLevel(int level) {
    return 'Volume $level %';
  }

  @override
  String get volumeMuted => 'Son coupé';

  @override
  String get playerClose => 'Quitter le lecteur';

  @override
  String get playerMinimize => 'Réduire le lecteur';

  @override
  String get playerExpand => 'Agrandir le lecteur';

  @override
  String miniBarLabel(String title) {
    return 'En cours : $title';
  }

  @override
  String get scanRunning => 'Scan de la médiathèque';

  @override
  String scanListing(int count) {
    return 'Recherche des fichiers… $count trouvés';
  }

  @override
  String scanProcessing(int done, int total) {
    return 'Analyse : $done / $total';
  }

  @override
  String scanProcessingSource(String source, int done, int total) {
    return 'Analyse de $source : $done / $total';
  }

  @override
  String get scanEnriching => 'Récupération des infos (affiches, résumés)…';

  @override
  String get scanDone => 'Scan terminé';

  @override
  String get scanCancelled => 'Scan annulé';

  @override
  String get scanNothingNew => 'rien de nouveau';

  @override
  String scanAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ajoutés',
      one: '1 ajouté',
    );
    return '$_temp0';
  }

  @override
  String scanUpdated(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count mis à jour',
      one: '1 mis à jour',
    );
    return '$_temp0';
  }

  @override
  String scanMissing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count disparus',
      one: '1 disparu',
    );
    return '$_temp0';
  }

  @override
  String scanErrors(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count erreurs',
      one: '1 erreur',
    );
    return '$_temp0';
  }

  @override
  String playerAudioUnsupported(String codec) {
    return 'Piste audio $codec non prise en charge : une autre piste la remplace.';
  }

  @override
  String get extensionsTitle => 'Extensions';

  @override
  String get extensionsSubtitle =>
      'Installer, configurer, mettre à jour — sans redémarrer';

  @override
  String get extensionsLoadError => 'Impossible de charger les extensions.';

  @override
  String get installFromFile => 'Depuis un fichier…';

  @override
  String get installedExtensions => 'Installées';

  @override
  String get extensionCatalog => 'Catalogue';

  @override
  String get noExtensions => 'Aucune extension installée.';

  @override
  String get catalogEmpty => 'Tout le catalogue est déjà installé.';

  @override
  String get install => 'Installer';

  @override
  String get uninstall => 'Désinstaller';

  @override
  String get update => 'Mettre à jour';

  @override
  String get enable => 'Activer';

  @override
  String get disable => 'Désactiver';

  @override
  String get configure => 'Réglages';

  @override
  String get refuse => 'Refuser';

  @override
  String get acceptAndInstall => 'Accepter et installer';

  @override
  String get noPermissions => 'Cette extension ne demande aucune permission.';

  @override
  String get permissionsFootnote =>
      'Tout ce qui n\'est pas listé ici lui sera refusé. Vous pourrez la désactiver ou la désinstaller à tout moment.';

  @override
  String get settingsSaved => 'Réglages enregistrés.';

  @override
  String get secretHint => 'Masqué. Laissez tel quel pour ne pas le changer.';

  @override
  String get statusRunning => 'Active';

  @override
  String get statusCrashed => 'Arrêtée (erreur)';

  @override
  String get statusDisabled => 'Désactivée';

  @override
  String get statusStopped => 'Arrêtée';

  @override
  String get extTypeSource => 'Source';

  @override
  String get extTypeMetadata => 'Informations';

  @override
  String get extTypeWidget => 'Widget';

  @override
  String get extTypeService => 'Service';

  @override
  String get permNetwork => 'Accès à internet';

  @override
  String get permLibrary => 'Lire la médiathèque';

  @override
  String get permLibraryWrite => 'Ajouter des médias';

  @override
  String get permPlaybackControl => 'Contrôler la lecture';

  @override
  String get permPlaybackEvents => 'Savoir ce qui est lu';

  @override
  String get permStorage => 'Garder ses propres données';

  @override
  String get permHome => 'Afficher un widget sur l\'accueil';

  @override
  String get widgetUnavailable => 'Indisponible';

  @override
  String get themeTitle => 'Thème';

  @override
  String get themeSubtitle => 'Couleurs, police et disposition de l\'accueil';

  @override
  String get themeLoadError => 'Impossible de charger ce thème.';

  @override
  String get themeCurrent => 'thème actuel';

  @override
  String get themeHint =>
      'Le thème s\'applique tout de suite et reste attaché à votre profil.';

  @override
  String get navOnline => 'Sources en ligne';

  @override
  String get noOnlineSources =>
      'Aucune source en ligne. Installez-en une depuis « Extensions ».';

  @override
  String get searchInSource => 'Rechercher dans la source';

  @override
  String get loadMore => 'Voir plus';

  @override
  String get offlineCopy => 'Copie hors ligne';

  @override
  String get heroTitle => 'À la une';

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
  String updateAvailable(String version) {
    return 'Version $version disponible';
  }

  @override
  String lastError(String message) {
    return 'Dernière erreur : $message';
  }

  @override
  String byAuthor(String author) {
    return 'par $author';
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
  String settingsOf(String name) {
    return 'Réglages de « $name »';
  }

  @override
  String settingNumberInvalid(String label) {
    return '« $label » doit être un nombre.';
  }

  @override
  String resultsFor(String query) {
    return 'Résultats pour « $query »';
  }

  @override
  String heroLabel(String title) {
    return 'À la une : $title';
  }

  @override
  String extraFrom(String provider) {
    return 'Selon $provider';
  }

  @override
  String boxOffice(String amount) {
    return 'Recettes : $amount';
  }

  @override
  String get extraAwards => 'Récompenses';

  @override
  String get extraBoxOffice => 'Box-office';

  @override
  String get extraCertification => 'Classification';

  @override
  String get settingHelpScan =>
      'Pas encore de clé ? Scanne ce code avec ton téléphone pour en obtenir une :';

  @override
  String get readMore => 'Lire la suite';

  @override
  String get readLess => 'Réduire';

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
