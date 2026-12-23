// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get connectingToServer => 'Connecting to server';

  @override
  String get retry => 'Retry';

  @override
  String get retryConnectionLabel => 'Try connecting to the server again';

  @override
  String unexpectedError(String details) {
    return 'Unexpected error: $details';
  }

  @override
  String get createAccount => 'Create an account';

  @override
  String get createAccountButton => 'Create account';

  @override
  String get creating => 'Creating...';

  @override
  String get back => 'Back';

  @override
  String get name => 'Name';

  @override
  String get nameHint => 'First name or nickname';

  @override
  String get enterName => 'Enter a name.';

  @override
  String get choosePhoto => 'Choose my photo';

  @override
  String get imagePickError => 'Unable to pick an image here.';

  @override
  String avatarIcon(int number) {
    return 'Icon $number';
  }

  @override
  String avatarIconSelected(int number) {
    return 'Icon $number, selected';
  }

  @override
  String get age => 'Age';

  @override
  String ageYears(int age) {
    return '$age years old';
  }

  @override
  String get decreaseAge => 'Decrease age';

  @override
  String get increaseAge => 'Increase age';

  @override
  String get language => 'Language';

  @override
  String get childProfile => 'Child profile';

  @override
  String get childProfileSemantic => 'Child profile (parental control)';

  @override
  String get yes => 'Yes';

  @override
  String get no => 'No';

  @override
  String get noContentBlocked => 'No content blocked';

  @override
  String get noContentBlockedAdult => 'No content blocked (18 and over)';

  @override
  String blocksRatingAndAbove(int rating) {
    return 'Blocks $rating+ and above';
  }

  @override
  String get continueWithoutPhone => 'Continue without a phone';

  @override
  String get quitConfirm => 'Quit GloubiTV?';

  @override
  String totalDuration(String duration) {
    return '$duration total';
  }

  @override
  String get quitApp => 'Quit';

  @override
  String get pairingTitle => 'Connect the remote';

  @override
  String get pairingInstruction =>
      'Scan the QR code with the phone camera: the remote opens in the browser. Or enter the code in the app.';

  @override
  String get newCode => 'New code';

  @override
  String newCodeCooldown(int seconds) {
    return 'New code ($seconds s)';
  }

  @override
  String get newCodeSemantics => 'Generate a new code and a new QR code';

  @override
  String get newCodeCoolingSemantics => 'New code, available in a few seconds';

  @override
  String expiresIn(String time) {
    return 'Expires in $time';
  }

  @override
  String expiresSemantics(int minutes) {
    return 'The code expires in $minutes minutes';
  }

  @override
  String pairingCodeSemantics(String code) {
    return 'Pairing code: $code';
  }

  @override
  String get pairingQrSemantics => 'Pairing QR code';

  @override
  String get switchLanguageLabel => 'Switch language';

  @override
  String get noAccountYet => 'No account yet';

  @override
  String get whoIsWatching => 'Who\'s watching?';

  @override
  String get createOrGuest => 'Create an account or watch as a guest';

  @override
  String get createCard => 'Create';

  @override
  String get guestCard => 'Guest';

  @override
  String get continueAsGuest => 'Continue as guest';

  @override
  String accountSemantics(String name) {
    return 'Account $name';
  }

  @override
  String accountLockedSemantics(String name) {
    return 'Account $name, protected by a PIN code';
  }

  @override
  String get pairingButton => 'Pairing';

  @override
  String get backToPairingLabel => 'Back to the pairing screen';

  @override
  String get profile => 'Profile';

  @override
  String profileMenuSemantics(String name) {
    return '$name profile menu';
  }

  @override
  String get closeMenu => 'Close menu';

  @override
  String get switchProfile => 'Switch profile';

  @override
  String get pinTitle => 'PIN required';

  @override
  String get pinSubtitle => 'Enter the PIN to change the age restriction.';

  @override
  String get newPinTitle => 'Choose a PIN';

  @override
  String get newPinSubtitle => 'It protects this account\'s parental controls.';

  @override
  String get confirmPinTitle => 'Confirm the PIN';

  @override
  String get confirmPinSubtitle => 'Type the same PIN again.';

  @override
  String get pinMismatch => 'The two PINs do not match.';

  @override
  String get pinResetSubtitle =>
      'Your PIN was reset. Choose a new one to continue.';

  @override
  String get adultPinTitle => 'An adult\'s PIN';

  @override
  String get adultPinCreateSubtitle =>
      'An adult must approve creating an unrestricted account.';

  @override
  String get adultPinDeleteSubtitle =>
      'An adult must approve deleting an account.';

  @override
  String get editAccounts => 'Edit';

  @override
  String get editDone => 'Done';

  @override
  String get manageAccounts => 'Manage accounts';

  @override
  String get chooseAccountToDelete => 'Choose the account to delete.';

  @override
  String get deleteAccount => 'Delete';

  @override
  String deleteAccountSemantics(String name) {
    return 'Delete $name\'s account';
  }

  @override
  String deleteAccountTitle(String name) {
    return 'Delete $name\'s account?';
  }

  @override
  String get deleteAccountBody =>
      'Their favorites, watchlist and resume points will be lost. Files are not touched.';

  @override
  String get pinWrong => 'Incorrect PIN.';

  @override
  String pinDigitSemantics(String digit) {
    return 'Digit $digit';
  }

  @override
  String get deleteDigit => 'Delete';

  @override
  String get cancel => 'Cancel';

  @override
  String get save => 'Save';

  @override
  String get saving => 'Saving...';

  @override
  String get pinWillBeAsked => 'The PIN will be requested when saving.';

  @override
  String get sectionMovies => 'Movies';

  @override
  String get sectionSeries => 'TV shows';

  @override
  String get sectionMusic => 'Music';

  @override
  String get sectionPodcasts => 'Podcasts';

  @override
  String get libraryLoadError => 'Unable to load the library.';

  @override
  String get noMediaForProfile => 'No media available for this profile.';

  @override
  String get guestName => 'Guest';

  @override
  String get navSearch => 'Search';

  @override
  String get navHome => 'Home';

  @override
  String get navContinue => 'Continue';

  @override
  String get navWatchlist => 'Watchlist';

  @override
  String get navFavorites => 'Favorites';

  @override
  String get libraryNavigation => 'Library menu';

  @override
  String get searchHint => 'Search the whole media center';

  @override
  String get settings => 'Settings';

  @override
  String get sourcesTitle => 'Media center folders';

  @override
  String get sourcesHint =>
      'The folders the media center scans to fill the library. Type a path (phone keyboard) or browse the folders.';

  @override
  String get sourcePathLabel => 'Folder path';

  @override
  String get sourcePathHint => 'D:\\Movies or smb://nas/movies';

  @override
  String get browse => 'Browse…';

  @override
  String get addSource => 'Add';

  @override
  String get removeSource => 'Remove';

  @override
  String get rescanFromZero => 'Rescan from scratch';

  @override
  String get rescanFromZeroConfirm =>
      'Empty the library and rescan everything? Your media will be found again, but progress, favorites, playlists and the queue are erased. Files and folders are not touched.';

  @override
  String get scanAll => 'Scan all';

  @override
  String scanAllStarted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Scanning $count folders.',
      one: 'Scanning 1 folder.',
      zero: 'No folder to scan.',
    );
    return '$_temp0';
  }

  @override
  String get rescan => 'Rescan';

  @override
  String get noSources => 'No folders yet: add one to fill the library.';

  @override
  String get enterFolder => 'Enter a folder first.';

  @override
  String get folderPickError => 'Unable to open the folder picker.';

  @override
  String get sourcesLoadError => 'Unable to load the folders.';

  @override
  String get sourceOnline => 'Online';

  @override
  String get sourceOffline => 'Offline';

  @override
  String get sourceError => 'Error';

  @override
  String get sourceUnknown => 'Not checked yet';

  @override
  String get neverScanned => 'Never scanned';

  @override
  String lastScan(String date) {
    return 'Last scan: $date';
  }

  @override
  String sourceMediaCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count media',
      one: '1 media',
      zero: 'No media',
    );
    return '$_temp0';
  }

  @override
  String sourceAdded(String name) {
    return '“$name” added: scanning starts.';
  }

  @override
  String sourceRemoved(String name) {
    return '“$name” removed.';
  }

  @override
  String scanStarted(String name) {
    return 'Scan of “$name” started.';
  }

  @override
  String removeSourceConfirm(String name) {
    return 'Remove “$name”? Its media will leave the library (files are not deleted).';
  }

  @override
  String get close => 'Close';

  @override
  String get play => 'Play';

  @override
  String get playSoon => 'Playback is coming soon.';

  @override
  String get playRequestError => 'Could not start playback.';

  @override
  String resumeAt(String time) {
    return 'Resume at $time';
  }

  @override
  String get restart => 'Start over';

  @override
  String get addFavorite => 'Add to favorites';

  @override
  String get inFavorites => 'In favorites';

  @override
  String get addWatchlist => 'Watch later';

  @override
  String get inWatchlist => 'In watchlist';

  @override
  String get listUpdateError => 'Unable to update the list.';

  @override
  String get mediaDetailsLoadError => 'Unable to load the media details.';

  @override
  String get noOverview => 'No summary for this media yet.';

  @override
  String get fileMissing => 'File not found: cannot play.';

  @override
  String get notRated => 'Not rated';

  @override
  String get allAges => 'All ages';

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
  String get filters => 'Filters';

  @override
  String filtersActive(int count) {
    return 'Filters, $count active';
  }

  @override
  String get clearFilters => 'Clear filters';

  @override
  String get filterType => 'Type';

  @override
  String get filterGenre => 'Genre';

  @override
  String get filterAge => 'Age';

  @override
  String get filterAll => 'All';

  @override
  String ageMax(int age) {
    return 'Up to $age';
  }

  @override
  String get emptyContinue =>
      'Nothing to continue: movies and episodes you started show up here.';

  @override
  String get emptyWatchlist => 'Your watchlist is empty.';

  @override
  String get emptyFavorites => 'No favorites yet.';

  @override
  String get emptyCategory => 'Nothing in this category yet.';

  @override
  String get noResults => 'No results.';

  @override
  String get kindMovie => 'Movie';

  @override
  String get kindSeries => 'TV show';

  @override
  String get kindMusic => 'Music';

  @override
  String get kindPodcast => 'Podcast';

  @override
  String mediaWithKind(String title, String kind) {
    return '$title, $kind';
  }

  @override
  String get unavailable => 'unavailable';

  @override
  String get playerPlay => 'Play';

  @override
  String get playerPause => 'Pause';

  @override
  String get playerPrevious => 'Previous';

  @override
  String get playerNext => 'Next';

  @override
  String get playerRewind => 'Rewind 10 seconds';

  @override
  String get playerForward => 'Forward 30 seconds';

  @override
  String get playerLoading => 'Loading…';

  @override
  String get playerPaused => 'Paused';

  @override
  String get playerEnded => 'Playback finished';

  @override
  String get playerPositionLabel => 'Playback position';

  @override
  String playerPosition(String position, String duration) {
    return '$position of $duration';
  }

  @override
  String playerError(String details) {
    return 'Unable to play: $details';
  }

  @override
  String get playerTracks => 'Audio and subtitles';

  @override
  String get playerAudio => 'Audio';

  @override
  String get playerSubtitles => 'Subtitles';

  @override
  String get playerSubtitlesOff => 'Off';

  @override
  String get playerAudioDescription => 'Audio description';

  @override
  String playerTrackNumber(int number) {
    return 'Track $number';
  }

  @override
  String get playerNoTrack => 'No track in this file';

  @override
  String get subtitleSize => 'Subtitle size';

  @override
  String get subtitleSizeSmall => 'Small';

  @override
  String get subtitleSizeNormal => 'Normal';

  @override
  String get subtitleSizeLarge => 'Large';

  @override
  String get subtitleSizeExtraLarge => 'Extra large';

  @override
  String get subtitleColor => 'Text colour';

  @override
  String get subtitleColorWhite => 'White';

  @override
  String get subtitleColorYellow => 'Yellow';

  @override
  String get subtitleColorCyan => 'Cyan';

  @override
  String get subtitleBackground => 'Background';

  @override
  String get subtitleBackgroundNone => 'None';

  @override
  String get subtitleBackgroundTranslucent => 'Semi-transparent';

  @override
  String get subtitleBackgroundOpaque => 'Black';

  @override
  String get subtitlePreview => 'Subtitle preview';

  @override
  String get playShuffle => 'Shuffle play';

  @override
  String get playNext => 'Play next';

  @override
  String get addToQueue => 'Add to queue';

  @override
  String playTitleNext(String title) {
    return 'Play $title next';
  }

  @override
  String addTitleToQueue(String title) {
    return 'Add $title to queue';
  }

  @override
  String playTitle(String title) {
    return 'Play $title';
  }

  @override
  String get addedNext => 'Will play next.';

  @override
  String get addedToQueue => 'Added to the queue.';

  @override
  String get queueTitle => 'Queue';

  @override
  String get queueEmpty => 'The queue is empty.';

  @override
  String get queueClear => 'Clear all';

  @override
  String get queueCurrent => 'Now playing';

  @override
  String get queueHistory => 'History';

  @override
  String get queueUpNext => 'Up next';

  @override
  String get queuePlayInOrder => 'Play in order';

  @override
  String queueRemove(String title) {
    return 'Remove $title from the queue';
  }

  @override
  String queueUpNextCount(int count) {
    return '$count up next';
  }

  @override
  String queueHistoryCount(int count) {
    return '$count in history, above';
  }

  @override
  String get queueUpdateError => 'Couldn\'t update the queue.';

  @override
  String get playChoiceTitle => 'There are items waiting in the queue';

  @override
  String playChoiceWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items added to the queue',
      one: '1 item added to the queue',
    );
    return '$_temp0';
  }

  @override
  String get playChoiceNow => 'Play now';

  @override
  String get playChoiceClears => 'Clears the queue';

  @override
  String get playChoiceAlbumClears => 'Starts the album, clears the queue';

  @override
  String playChoiceCurrentAfter(String title) {
    return '“$title” plays right after';
  }

  @override
  String get playChoiceNextDetail => 'Right after the current item';

  @override
  String get playChoiceLastDetail => 'At the end of the queue';

  @override
  String get playStarted => 'Playing.';

  @override
  String get nothingToPlay => 'Nothing to play here.';

  @override
  String get emptyContainer => 'Nothing here yet.';

  @override
  String get sectionSeasons => 'Seasons';

  @override
  String get sectionEpisodes => 'Episodes';

  @override
  String get sectionAlbums => 'Albums';

  @override
  String get sectionTracks => 'Tracks';

  @override
  String seasonNumber(int number) {
    return 'Season $number';
  }

  @override
  String seasonSelected(String season) {
    return '$season, selected';
  }

  @override
  String get specials => 'Specials';

  @override
  String episodeNumber(int number) {
    return 'Episode $number';
  }

  @override
  String trackNumber(int number) {
    return 'Track $number';
  }

  @override
  String get kindSeason => 'Season';

  @override
  String get kindEpisode => 'Episode';

  @override
  String get kindArtist => 'Artist';

  @override
  String get kindAlbum => 'Album';

  @override
  String get kindTrack => 'Track';

  @override
  String volumeLevel(int level) {
    return 'Volume $level%';
  }

  @override
  String get volumeMuted => 'Muted';

  @override
  String get playerClose => 'Exit player';

  @override
  String get playerMinimize => 'Minimize player';

  @override
  String get playerExpand => 'Expand player';

  @override
  String miniBarLabel(String title) {
    return 'Now playing: $title';
  }

  @override
  String get scanRunning => 'Scanning the library';

  @override
  String scanListing(int count) {
    return 'Looking for files… $count found';
  }

  @override
  String scanProcessing(int done, int total) {
    return 'Analyzing: $done / $total';
  }

  @override
  String scanProcessingSource(String source, int done, int total) {
    return 'Analyzing $source: $done / $total';
  }

  @override
  String get scanEnriching => 'Fetching info (posters, summaries)…';

  @override
  String get scanDone => 'Scan finished';

  @override
  String get scanCancelled => 'Scan cancelled';

  @override
  String get scanNothingNew => 'nothing new';

  @override
  String scanAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count added',
      one: '1 added',
    );
    return '$_temp0';
  }

  @override
  String scanUpdated(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count updated',
      one: '1 updated',
    );
    return '$_temp0';
  }

  @override
  String scanMissing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count missing',
      one: '1 missing',
    );
    return '$_temp0';
  }

  @override
  String scanErrors(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count errors',
      one: '1 error',
    );
    return '$_temp0';
  }

  @override
  String playerAudioUnsupported(String codec) {
    return '$codec audio track not supported: another track is used instead.';
  }

  @override
  String get extensionsTitle => 'Extensions';

  @override
  String get extensionsSubtitle =>
      'Install, configure, update — no restart needed';

  @override
  String get extensionsLoadError => 'Could not load extensions.';

  @override
  String get installFromFile => 'From a file…';

  @override
  String get installedExtensions => 'Installed';

  @override
  String get extensionCatalog => 'Catalog';

  @override
  String get noExtensions => 'No extension installed.';

  @override
  String get catalogEmpty => 'Everything in the catalog is already installed.';

  @override
  String get install => 'Install';

  @override
  String get uninstall => 'Uninstall';

  @override
  String get update => 'Update';

  @override
  String get enable => 'Enable';

  @override
  String get disable => 'Disable';

  @override
  String get configure => 'Settings';

  @override
  String get refuse => 'Decline';

  @override
  String get acceptAndInstall => 'Accept and install';

  @override
  String get noPermissions => 'This extension asks for no permission.';

  @override
  String get permissionsFootnote =>
      'Anything not listed here will be denied. You can disable or uninstall it at any time.';

  @override
  String get settingsSaved => 'Settings saved.';

  @override
  String get secretHint => 'Hidden. Leave as is to keep it.';

  @override
  String get statusRunning => 'Running';

  @override
  String get statusCrashed => 'Stopped (error)';

  @override
  String get statusDisabled => 'Disabled';

  @override
  String get statusStopped => 'Stopped';

  @override
  String get extTypeSource => 'Source';

  @override
  String get extTypeMetadata => 'Information';

  @override
  String get extTypeWidget => 'Widget';

  @override
  String get extTypeService => 'Service';

  @override
  String get permNetwork => 'Internet access';

  @override
  String get permLibrary => 'Read the library';

  @override
  String get permLibraryWrite => 'Add media';

  @override
  String get permPlaybackControl => 'Control playback';

  @override
  String get permPlaybackEvents => 'Know what is playing';

  @override
  String get permStorage => 'Keep its own data';

  @override
  String get permHome => 'Show a widget on the home screen';

  @override
  String get widgetUnavailable => 'Unavailable';

  @override
  String get themeTitle => 'Theme';

  @override
  String get themeSubtitle => 'Colours, font and home layout';

  @override
  String get themeLoadError => 'Could not load this theme.';

  @override
  String get themeCurrent => 'current theme';

  @override
  String get themeHint =>
      'The theme applies right away and is saved to your profile.';

  @override
  String get navOnline => 'Online sources';

  @override
  String get noOnlineSources =>
      'No online source. Install one from “Extensions”.';

  @override
  String get searchInSource => 'Search this source';

  @override
  String get loadMore => 'Load more';

  @override
  String get offlineCopy => 'Offline copy';

  @override
  String get heroTitle => 'Featured';

  @override
  String extensionInstalled(String name) {
    return '“$name” is installed and running.';
  }

  @override
  String extensionUpdated(String name, String version) {
    return '“$name” was updated to version $version.';
  }

  @override
  String extensionEnabled(String name) {
    return '“$name” is enabled.';
  }

  @override
  String extensionDisabled(String name) {
    return '“$name” is disabled.';
  }

  @override
  String extensionUninstalled(String name) {
    return '“$name” was uninstalled.';
  }

  @override
  String uninstallConfirm(String name) {
    return 'Uninstall “$name”? Its settings and data will be deleted.';
  }

  @override
  String updateAvailable(String version) {
    return 'Version $version available';
  }

  @override
  String lastError(String message) {
    return 'Last error: $message';
  }

  @override
  String byAuthor(String author) {
    return 'by $author';
  }

  @override
  String permissionsTitle(String name) {
    return '“$name” asks for:';
  }

  @override
  String networkDomains(String domains) {
    return 'Only: $domains';
  }

  @override
  String settingsOf(String name) {
    return '“$name” settings';
  }

  @override
  String settingNumberInvalid(String label) {
    return '“$label” must be a number.';
  }

  @override
  String resultsFor(String query) {
    return 'Results for “$query”';
  }

  @override
  String heroLabel(String title) {
    return 'Featured: $title';
  }

  @override
  String extraFrom(String provider) {
    return 'From $provider';
  }

  @override
  String boxOffice(String amount) {
    return 'Box office: $amount';
  }

  @override
  String get extraAwards => 'Awards';

  @override
  String get extraBoxOffice => 'Box office';

  @override
  String get extraCertification => 'Rating';

  @override
  String get settingHelpScan =>
      'No key yet? Scan this code with your phone to get one:';

  @override
  String get readMore => 'Read more';

  @override
  String get readLess => 'Show less';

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
      other: 'Nominated for $count Oscars',
      one: 'Nominated for 1 Oscar',
    );
    return '$_temp0';
  }

  @override
  String extraWins(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count wins',
      one: '1 win',
    );
    return '$_temp0';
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
    return '\$${amount}M (US)';
  }
}
