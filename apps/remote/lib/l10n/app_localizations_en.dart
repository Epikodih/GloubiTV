// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'GloubiTV Remote';

  @override
  String get welcomeTitle => 'Connect to your TV';

  @override
  String get welcomeBody =>
      'Scan the QR code shown on the TV, or type the 6-digit code.';

  @override
  String get scanQr => 'Scan the QR code on the TV';

  @override
  String get addressHint => '192.168.1.42';

  @override
  String get addressInvalid =>
      'Invalid address. Example: 192.168.1.42 or 192.168.1.42:7878';

  @override
  String get scanTitle => 'Point at the QR code on the TV';

  @override
  String get scanNotTv => 'This QR code does not come from a GloubiTV TV.';

  @override
  String get scanNoPermission =>
      'GloubiTV needs the camera to read the QR code. Allow it in settings, or type the code shown on the TV.';

  @override
  String get scanUnavailable =>
      'The camera is not available. Type the code shown on the TV.';

  @override
  String get codeSemantics => '6-digit pairing code';

  @override
  String get connect => 'Connect';

  @override
  String get changeTv => 'Change TV';

  @override
  String get pairing => 'Connecting to the TV…';

  @override
  String errorCodeInvalid(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tries',
      one: '1 try',
    );
    return 'Wrong code. $_temp0 left.';
  }

  @override
  String get errorCodeInvalidNoCount =>
      'Wrong code. Check the code shown on the TV.';

  @override
  String get errorCodeExpired =>
      'This code has expired. Type the new code shown on the TV.';

  @override
  String errorTooManyAttempts(int seconds) {
    return 'Too many tries. Try again in $seconds s.';
  }

  @override
  String get errorTooManyAttemptsNoDelay =>
      'Too many tries. Wait a bit, then type the new code from the TV.';

  @override
  String errorUnreachable(String address) {
    return 'Cannot reach the TV at $address. Make sure the phone and the TV are on the same Wi-Fi.';
  }

  @override
  String errorUnexpected(String message) {
    return 'Something went wrong: $message';
  }

  @override
  String get retry => 'Try again';

  @override
  String get checking => 'Connecting to your TV…';

  @override
  String get guestProfile => 'Guest';

  @override
  String get cancel => 'Cancel';

  @override
  String get sessionExpired =>
      'The TV no longer knows this phone. Connect again.';

  @override
  String get tvUnreachableTitle => 'Your TV does not answer';

  @override
  String tvUnreachableBody(String address) {
    return 'Make sure it is on and on the same Wi-Fi as this phone ($address).';
  }

  @override
  String get gloubiLabel => 'Gloubi, the mascot';

  @override
  String serverLabel(String address) {
    return 'Server: $address';
  }

  @override
  String get changeServer => 'Change';

  @override
  String changeServerSemantics(String address) {
    return 'Change the server address, currently $address';
  }

  @override
  String get serverTitle => 'Server address';

  @override
  String get serverBody =>
      'The address of the media center server on your network.';

  @override
  String get save => 'Save';

  @override
  String resetServer(String address) {
    return 'Default address ($address)';
  }

  @override
  String get orTypeCode => 'or type the code';

  @override
  String get qrNoCode =>
      'QR code read. Now type the 6-digit code shown under the QR.';

  @override
  String get connectingServer => 'Connecting to the server…';

  @override
  String get serverOfflineTitle => 'Server unreachable';

  @override
  String serverOfflineBody(String address) {
    return 'Cannot reach the server at $address. Scan the QR code shown on the TV (it has the right address) or check the address and the Wi-Fi.';
  }

  @override
  String get changeAddress => 'Change the address';

  @override
  String get typeCodeInstead => 'Type the code';

  @override
  String get profile => 'Profile';

  @override
  String get switchProfile => 'Switch profile';

  @override
  String get pairingMenu => 'Pairing';

  @override
  String profileMenuSemantics(String name) {
    return 'Profile menu of $name';
  }

  @override
  String get closeMenu => 'Close the menu';

  @override
  String get noProfile => 'Choose a profile';

  @override
  String get keyUp => 'Up';

  @override
  String get keyDown => 'Down';

  @override
  String get keyLeft => 'Left';

  @override
  String get keyRight => 'Right';

  @override
  String get keyOk => 'OK';

  @override
  String get keyBack => 'Back';

  @override
  String get keyHome => 'Home';

  @override
  String get pairingConfirmTitle => 'Back to pairing?';

  @override
  String get pairingConfirmBody =>
      'The TV goes back to its pairing screen and this phone disconnects from it. You will need to scan the QR code or type the code again.';

  @override
  String get confirm => 'Continue';

  @override
  String get infoMenu => 'Info';

  @override
  String get infoTitle => 'Info';

  @override
  String get infoServer => 'Server';

  @override
  String get infoPhone => 'This phone';

  @override
  String get infoProfile => 'Active profile';

  @override
  String get infoVersion => 'App version';

  @override
  String get changeServerConfirmTitle => 'Change server?';

  @override
  String get changeServerConfirmBody =>
      'This phone will be disconnected from the current TV, then connect to the new server.';

  @override
  String get keyboardTitle => 'Type on the TV';

  @override
  String get keyboardDone => 'Done';

  @override
  String get keyboardClose => 'Close the keyboard';

  @override
  String languageToggle(String language) {
    return 'Language: switch the TV and the phone to $language';
  }

  @override
  String get pinPadTitle => 'PIN';

  @override
  String pinPadProgress(int count, int total) {
    return '$count of $total digits entered';
  }

  @override
  String get pinPadErase => 'Delete';

  @override
  String get tabRemote => 'Remote';

  @override
  String get tabLibrary => 'Library';

  @override
  String get tabHome => 'Home';

  @override
  String get tabMovies => 'Movies';

  @override
  String get tabSeries => 'TV shows';

  @override
  String get tabMusic => 'Music';

  @override
  String get tabPodcasts => 'Podcasts';

  @override
  String get libraryNeedsProfile =>
      'Pick a profile on the TV to browse the library.';

  @override
  String get searchHint => 'Search for a title';

  @override
  String get searchLabel => 'Search the library';

  @override
  String get searchClear => 'Clear search';

  @override
  String get noResults => 'No results.';

  @override
  String get emptyCategory => 'Nothing here yet.';

  @override
  String get noMediaYet => 'Nothing to resume and nothing new yet.';

  @override
  String get libraryLoadError => 'Couldn\'t load the library.';

  @override
  String get homeResume => 'Continue watching';

  @override
  String get homeRecent => 'Recently added';

  @override
  String get emptyContainer => 'This item is empty.';

  @override
  String get sectionSeasons => 'Seasons';

  @override
  String get sectionEpisodes => 'Episodes';

  @override
  String get sectionArtists => 'Artists';

  @override
  String get sectionAlbums => 'Albums';

  @override
  String get sectionTracks => 'Tracks';

  @override
  String get kindMovie => 'Movie';

  @override
  String get kindSeries => 'TV show';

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
  String get kindPodcast => 'Podcast';

  @override
  String get kindPodcastEpisode => 'Podcast episode';

  @override
  String seasonNumber(int number) {
    return 'Season $number';
  }

  @override
  String episodeNumber(int number) {
    return 'Episode $number';
  }

  @override
  String trackNumber(int number) {
    return 'Track $number';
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
  String get unavailable => 'Unavailable';

  @override
  String get fileMissing => 'The file is gone: it can\'t be played.';

  @override
  String get allAges => 'All ages';

  @override
  String ageRating(int age) {
    return '$age+';
  }

  @override
  String get play => 'Play';

  @override
  String get pause => 'Pause';

  @override
  String get playOnTv => 'Play on TV';

  @override
  String playTitleOnTv(String title) {
    return 'Play $title on TV';
  }

  @override
  String resumeAt(String time) {
    return 'Resume at $time';
  }

  @override
  String get restart => 'Start over';

  @override
  String get playShuffle => 'Shuffle play';

  @override
  String get playNext => 'Play next';

  @override
  String get addToQueue => 'Add to queue';

  @override
  String get playingOnTv => 'Playing on the TV.';

  @override
  String get addedNext => 'Will play next.';

  @override
  String get addedToQueue => 'Added to the queue.';

  @override
  String get nothingToPlay => 'Nothing to play here.';

  @override
  String get playRequestError => 'The TV couldn\'t start playback.';

  @override
  String get nowPlaying => 'Now playing';

  @override
  String get nothingPlaying => 'Nothing is playing.';

  @override
  String get playerMinimize => 'Minimize player';

  @override
  String get playerReconnecting => 'Reconnecting…';

  @override
  String miniPlayerSemantics(String title, String position, String duration) {
    return 'Now playing: $title, $position of $duration. Open player';
  }

  @override
  String spokenTime(int minutes, int seconds) {
    return '$minutes min $seconds s';
  }

  @override
  String positionSemantics(String position, String duration) {
    return '$position of $duration';
  }

  @override
  String get previous => 'Previous';

  @override
  String get next => 'Next';

  @override
  String seekBack(int seconds) {
    return 'Back $seconds seconds';
  }

  @override
  String seekForward(int seconds) {
    return 'Forward $seconds seconds';
  }

  @override
  String get mute => 'Mute';

  @override
  String get unmute => 'Unmute';

  @override
  String volumeSemantics(int level) {
    return 'Volume $level%';
  }

  @override
  String get shuffleOn => 'Shuffle on';

  @override
  String get shuffleOff => 'Shuffle off';

  @override
  String get repeatOff => 'Repeat off';

  @override
  String get repeatAll => 'Repeat all';

  @override
  String get repeatOne => 'Repeat one';

  @override
  String get audioTrack => 'Audio track';

  @override
  String get subtitles => 'Subtitles';

  @override
  String get subtitlesOff => 'Subtitles off';

  @override
  String get queueTitle => 'Queue';

  @override
  String get queueEmpty => 'The queue is empty.';

  @override
  String get queueClear => 'Clear all';

  @override
  String get queueCurrent => 'Playing';

  @override
  String queueRemove(String title) {
    return 'Remove $title from queue';
  }

  @override
  String queueWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Queue · $count items',
      one: 'Queue · 1 item',
    );
    return '$_temp0';
  }

  @override
  String get queuePlayInOrder => 'Play in order';

  @override
  String get playerTvToggle => 'Minimize or expand the player on the TV';

  @override
  String get tabFavorites => 'Favorites';

  @override
  String get tabWatchlist => 'My list';

  @override
  String moreOptionsFor(String title) {
    return 'More options for $title';
  }
}
