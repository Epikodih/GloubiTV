import 'dart:async';

import 'package:epikodi_client/epikodi_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../locale.dart';
import '../library/library_screen.dart';
import '../player/server_player.dart';

/// Champ texte qui a le focus sur la TV, tel qu'il est annoncé au téléphone
/// (qui ouvre alors son clavier : la TV, elle, n'en a pas).
/// Code PIN demandé sur la TV (choix d'un compte, contrôle parental…) : le
/// téléphone affiche un pavé numérique à la place des flèches.
///
/// Chaque popup PIN en crée un à l'ouverture (et un nouveau après un code
/// faux, pour que le téléphone efface sa saisie) et le met dans
/// [remotePinEntry] ; elle le retire en se fermant.
class RemotePinEntry {
  RemotePinEntry({
    required this.label,
    required this.onDigits,
    this.length = 4,
  }) : id = _next++;

  static int _next = 1000000;

  /// Change à chaque demande : le téléphone repart d'une saisie vide.
  final int id;

  /// Titre affiché sur le téléphone (« Code PIN de Marc », « Code faux »…).
  final String label;
  final int length;

  /// Saisie complète tapée sur le téléphone (`"12"`, puis `"123"`…).
  final ValueChanged<String> onDigits;

  /// Annonce au téléphone (`POST /api/tv/text-input`, `keyboard: "pin"`).
  Map<String, Object?> toJson() => {
        'active': true,
        'id': id,
        'label': label,
        'value': '',
        'obscure': true,
        'keyboard': 'pin',
        'max_length': length,
      };
}

/// Code PIN en cours sur la TV (`null` : aucun).
final remotePinEntry = ValueNotifier<RemotePinEntry?>(null);

/// Ouvre / remplace la saisie PIN de la TV ([remotePinEntry]).
void showRemotePin(RemotePinEntry entry) => remotePinEntry.value = entry;

/// Retire [entry] si c'est encore la saisie en cours (popup fermée).
void hideRemotePin(RemotePinEntry? entry) {
  if (entry != null && remotePinEntry.value == entry) {
    remotePinEntry.value = null;
  }
}

class TextFieldInfo {
  const TextFieldInfo({
    required this.id,
    required this.label,
    required this.value,
    required this.obscure,
    required this.number,
    this.maxLength,
  });

  /// Identifie le champ : change quand le focus passe à un autre champ.
  final int id;
  final String label;
  final String value;
  final bool obscure;

  /// Vrai : clavier numérique sur le téléphone.
  final bool number;
  final int? maxLength;

  Map<String, Object?> toJson() => {
        'active': true,
        'id': id,
        'label': label,
        'value': value,
        'obscure': obscure,
        'keyboard': number ? 'number' : 'text',
        'max_length': maxLength,
      };
}

/// Retour à l'écran d'appairage, demandé par la télécommande (raccourci
/// `pairing`, quand le téléphone se désappaire). Rempli par l'écran
/// d'appairage quand il passe la main aux comptes ; `null` sur l'appairage.
VoidCallback? remoteBackToPairing;

/// Retour à « Qui regarde ? », demandé par la télécommande (raccourci
/// `switch_profile`). Rempli par l'écran des comptes ; `null` ailleurs
/// (appairage).
VoidCallback? remoteSwitchProfile;

/// Champ texte qui a le focus, ou `null`.
EditableTextState? focusedEditable() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null || !context.mounted) return null;
  if (context is StatefulElement && context.state is EditableTextState) {
    return context.state as EditableTextState;
  }
  final state = context.findAncestorStateOfType<EditableTextState>();
  // Seulement si le focus est bien celui du champ (pas un bouton dedans).
  return state != null &&
          state.widget.focusNode == FocusManager.instance.primaryFocus
      ? state
      : null;
}

/// Sort du champ [field] : focus en dessous, sinon à droite, sinon au suivant.
void leaveTextField(FocusNode field) {
  if (field.focusInDirection(TraversalDirection.down)) return;
  if (field.focusInDirection(TraversalDirection.right)) return;
  field.nextFocus();
}

/// Décrit le champ texte qui a le focus (libellé, valeur…), ou `null`.
TextFieldInfo? focusedTextField() {
  final state = focusedEditable();
  if (state == null) return null;
  final field = state.context.findAncestorWidgetOfExactType<TextField>();
  final decoration = field?.decoration;
  final w = state.widget;
  return TextFieldInfo(
    id: identityHashCode(w.focusNode),
    label: decoration?.labelText ?? decoration?.hintText ?? '',
    value: w.controller.text,
    obscure: w.obscureText,
    number: w.keyboardType == TextInputType.number ||
        w.keyboardType == TextInputType.phone,
    maxLength: field?.maxLength,
  );
}

/// Touches de la télécommande -> mêmes effets que le clavier de la TV.
///
/// Chaque touche est d'abord proposée au widget qui a le focus, comme une
/// vraie touche (`FocusableCard` réagit à Entrée, les écrans à Échap…).
/// Si personne ne la prend :
///  - flèches : focus dans cette direction, sinon focus suivant / précédent
///    (comme Tab / Maj+Tab) ;
///  - OK : active l'élément qui a le focus ;
///  - Retour : écran précédent ;
///  - Accueil : premier écran.
///
/// Dans un champ texte, les flèches font toujours sortir du champ (le champ,
/// lui, les garderait pour son curseur) : on tape sur le téléphone, pas avec
/// les flèches. OK sur un champ texte rouvre le clavier du téléphone.
class RemoteKeyHandler {
  RemoteKeyHandler(this.navigator, {this.onTextFieldOk});

  final GlobalKey<NavigatorState> navigator;

  /// OK sur un champ texte : redemander le clavier au téléphone.
  final VoidCallback? onTextFieldOk;

  static const _arrows = {
    'up': (
      LogicalKeyboardKey.arrowUp,
      PhysicalKeyboardKey.arrowUp,
      TraversalDirection.up
    ),
    'down': (
      LogicalKeyboardKey.arrowDown,
      PhysicalKeyboardKey.arrowDown,
      TraversalDirection.down
    ),
    'left': (
      LogicalKeyboardKey.arrowLeft,
      PhysicalKeyboardKey.arrowLeft,
      TraversalDirection.left
    ),
    'right': (
      LogicalKeyboardKey.arrowRight,
      PhysicalKeyboardKey.arrowRight,
      TraversalDirection.right
    ),
  };

  /// Événement du serveur : `{"key": "up"}`, `{"text": "Léa", "done": false}`
  /// ou `{"shortcut": "language", "language": "en"}`.
  void handle(Map<String, dynamic> event) {
    final key = event['key'];
    if (key is String) press(key);
    final text = event['text'];
    if (text is String) {
      // Popup PIN ouverte : les chiffres du téléphone vont dans ses points.
      final pin = remotePinEntry.value;
      if (pin != null) {
        pin.onDigits(text.replaceAll(RegExp(r'[^0-9]'), ''));
      } else {
        typeText(text, done: event['done'] == true);
      }
    }
    if (event['shortcut'] == 'language') setLanguage(event['language']);
    if (event['shortcut'] == 'pairing') remoteBackToPairing?.call();
    if (event['shortcut'] == 'switch_profile') remoteSwitchProfile?.call();
  }

  /// Vrai pendant qu'une langue reçue du téléphone est appliquée : la TV ne
  /// la renvoie pas au cœur (pas d'aller-retour sans fin).
  static bool applyingRemoteLanguage = false;

  /// Raccourci « langue » : change la langue de la TV (fr ou en).
  void setLanguage(Object? code) {
    if (code is! String) return;
    final supported =
        AppLocalizations.supportedLocales.any((l) => l.languageCode == code);
    if (!supported) return;
    applyingRemoteLanguage = true;
    try {
      appLocale.value = Locale(code);
    } finally {
      applyingRemoteLanguage = false;
    }
  }

  /// Applique une touche : up, down, left, right, ok, back, home.
  void press(String key) {
    final inText = focusedEditable() != null;
    final arrow = _arrows[key];
    if (arrow != null) {
      final (logical, physical, direction) = arrow;
      if (!inText && _dispatch(logical, physical)) return;
      _move(direction);
      return;
    }
    switch (key) {
      case 'ok':
        if (inText) {
          onTextFieldOk?.call();
          return;
        }
        if (_dispatch(LogicalKeyboardKey.enter, PhysicalKeyboardKey.enter)) {
          return;
        }
        final context = FocusManager.instance.primaryFocus?.context;
        if (context != null) {
          Actions.maybeInvoke(context, const ActivateIntent());
        }
      case 'back':
        if (_dispatch(LogicalKeyboardKey.escape, PhysicalKeyboardKey.escape)) {
          return;
        }
        navigator.currentState?.maybePop();
      case 'home':
        // Retour au media center (médiathèque) : ferme ce qui est par-dessus
        // (fiche, lecteur, paramètres…). Sans médiathèque ouverte (comptes,
        // appairage) : premier écran.
        navigator.currentState?.popUntil((route) =>
            route.settings.name == LibraryScreen.routeName || route.isFirst);
    }
  }

  /// Texte tapé sur le téléphone : remplace celui du champ qui a le focus
  /// (avec ses limites : longueur max, filtres). [done] : le texte est
  /// validé, le focus passe à l'élément d'en dessous (sinon à droite, sinon
  /// au suivant). Pas de « Entrée » : sur certains écrans, il renverrait le
  /// focus tout en haut de la page.
  void typeText(String text, {bool done = false}) {
    final state = focusedEditable();
    if (state == null) return;
    state.userUpdateTextEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
      SelectionChangedCause.keyboard,
    );
    if (!done) return;
    // La barre de recherche va sur le premier résultat.
    final submit = state.widget.onEditingComplete;
    submit != null ? submit() : leaveTextField(state.widget.focusNode);
  }

  /// Vrai pendant qu'une touche de la télécommande est distribuée : les
  /// raccourcis du clavier de l'ordinateur (Z Q S D, volume…) l'ignorent.
  static bool fromRemote = false;

  /// Envoie une fausse touche au focus, puis à ses parents, comme le
  /// clavier. Vrai si un widget l'a prise.
  bool _dispatch(LogicalKeyboardKey logical, PhysicalKeyboardKey physical) {
    final event = KeyDownEvent(
      physicalKey: physical,
      logicalKey: logical,
      timeStamp: Duration.zero,
    );
    final wasRemote = fromRemote;
    fromRemote = true;
    try {
      for (var node = FocusManager.instance.primaryFocus;
          node != null;
          node = node.parent) {
        final result = node.onKeyEvent?.call(node, event);
        if (result == KeyEventResult.handled) return true;
        if (result == KeyEventResult.skipRemainingHandlers) return false;
      }
      return false;
    } finally {
      fromRemote = wasRemote;
    }
  }

  /// Déplace le focus. Rien de focalisé : premier élément. Rien dans cette
  /// direction : élément suivant / précédent (ordre de tabulation).
  void _move(TraversalDirection direction) {
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node is FocusScopeNode) {
      (node ?? FocusManager.instance.rootScope).nextFocus();
      return;
    }
    if (node.focusInDirection(direction)) return;
    if (direction == TraversalDirection.down ||
        direction == TraversalDirection.right) {
      node.nextFocus();
    } else {
      node.previousFocus();
    }
  }
}

/// Suit le focus : appelle [onChanged] quand un champ texte le prend ou le
/// perd (`null`). La TV prévient ainsi le téléphone d'ouvrir son clavier.
class TextFieldWatcher {
  TextFieldWatcher(this.onChanged) {
    FocusManager.instance.addListener(_check);
  }

  final void Function(TextFieldInfo? field) onChanged;
  int? _current;

  void _check() {
    final field = focusedTextField();
    if (field?.id == _current) return;
    _current = field?.id;
    onChanged(field);
  }

  /// Annonce de nouveau le champ actuel (OK sur un champ texte).
  void resend() => onChanged(focusedTextField());

  void dispose() => FocusManager.instance.removeListener(_check);
}

/// Pendant toute la vie de l'app :
///  - écoute la télécommande sur le WebSocket du cœur (`GET /api/ws`) :
///    touches, texte tapé sur le téléphone et raccourcis (langue) ;
///  - annonce le champ texte qui a le focus (`POST /api/tv/text-input`),
///    pour que le téléphone ouvre son clavier ;
///  - annonce la langue choisie sur la TV (`POST /api/remote/shortcut`
///    `{"shortcut": "language"}`) : le cœur la relaie aux téléphones
///    (`remote.shortcut`), qui changent de langue aussi.
class RemoteKeyListener extends StatefulWidget {
  const RemoteKeyListener({
    super.key,
    required this.baseUrl,
    required this.navigator,
    required this.child,
    this.createLink,
    this.createClient,
  });

  final String baseUrl;
  final GlobalKey<NavigatorState> navigator;
  final Widget child;

  /// Connexion temps réel au cœur (faux flux dans les tests).
  final PlayerLink Function()? createLink;

  /// Client HTTP des annonces au téléphone (faux serveur dans les tests).
  final EpikodiClient Function()? createClient;

  @override
  State<RemoteKeyListener> createState() => _RemoteKeyListenerState();
}

class _RemoteKeyListenerState extends State<RemoteKeyListener> {
  /// Événements de la télécommande relayés par le cœur :
  ///  - `input` `{"key": "up"}` : touche ;
  ///  - `remote.text` `{"text": "Léa", "done": false}` : clavier du téléphone ;
  ///  - `remote.shortcut` `{"shortcut": "language", "language": "en"}`.
  static const _remoteEvents = {'input', 'remote.text', 'remote.shortcut'};

  late final PlayerLink _link;
  StreamSubscription<Map<String, dynamic>>? _sub;
  late final TextFieldWatcher _watcher;
  late final RemoteKeyHandler _handler;
  late final EpikodiClient _client =
      widget.createClient?.call() ?? EpikodiClient(baseUrl: widget.baseUrl);

  @override
  void initState() {
    super.initState();
    _watcher = TextFieldWatcher(_announce);
    remotePinEntry.addListener(_pinChanged);
    appLocale.addListener(_languageChanged);
    final handler = _handler =
        RemoteKeyHandler(widget.navigator, onTextFieldOk: _watcher.resend);
    _link =
        widget.createLink?.call() ?? ServerPlayerLink(baseUrl: widget.baseUrl);
    _sub = _link.events.listen((event) {
      if (!_remoteEvents.contains(event['type'])) return;
      final data = event['data'];
      if (data is Map<String, dynamic>) handler.handle(data);
    });
  }

  /// Champ texte qui a le focus. Ignoré pendant une saisie PIN : le
  /// téléphone garde son pavé numérique.
  Future<void> _announce(TextFieldInfo? field) async {
    if (remotePinEntry.value != null) return;
    await _post(field?.toJson() ?? const {'active': false});
  }

  /// Popup PIN ouverte (pavé sur le téléphone) ou fermée (retour au champ
  /// texte qui a le focus, ou aux flèches).
  void _pinChanged() {
    final pin = remotePinEntry.value;
    if (pin != null) {
      _post(pin.toJson());
    } else {
      _post(focusedTextField()?.toJson() ?? const {'active': false});
    }
  }

  /// Langue changée sur la TV (bouton FR / EN, compte choisi) : le
  /// téléphone suit. Une langue venue du téléphone n'est pas renvoyée.
  void _languageChanged() {
    if (RemoteKeyHandler.applyingRemoteLanguage) return;
    _send('/api/remote/shortcut', {
      'shortcut': 'language',
      'language': appLocale.value.languageCode,
    });
  }

  Future<void> _post(Map<String, Object?> body) =>
      _send('/api/tv/text-input', body);

  Future<void> _send(String path, Map<String, Object?> body) async {
    try {
      await _client.http.post(path, body: body);
    } on ApiException {
      // Pas de serveur ou route absente : la TV reste utilisable au clavier.
    }
  }

  @override
  void dispose() {
    remotePinEntry.removeListener(_pinChanged);
    appLocale.removeListener(_languageChanged);
    _watcher.dispose();
    _sub?.cancel();
    _link.close();
    _client.close();
    super.dispose();
  }

  /// Z Q S D (clavier de l'ordinateur) : comme les flèches de la
  /// télécommande, haut / gauche / bas / droite. Rien dans un champ
  /// texte (on y tape ces lettres) ni avec Ctrl / Alt (Ctrl+Q ferme l'app).
  static final _zqsd = {
    LogicalKeyboardKey.keyZ: 'up',
    LogicalKeyboardKey.keyQ: 'left',
    LogicalKeyboardKey.keyS: 'down',
    LogicalKeyboardKey.keyD: 'right',
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final direction = _zqsd[event.logicalKey];
    final keyboard = HardwareKeyboard.instance;
    if (direction == null ||
        RemoteKeyHandler.fromRemote ||
        focusedEditable() != null ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    _handler.press(direction);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: widget.child,
      );
}
