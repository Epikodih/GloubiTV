/// Connexion WebSocket au cœur, sur Android comme dans le navigateur.
///
/// Android (dart:io) : jeton dans l'en-tête `Authorization`. Navigateur :
/// un WebSocket ne peut pas poser d'en-tête, le jeton part dans l'adresse
/// (`?token=`, accepté par le cœur sur `/api/ws` seulement).
library;

export 'ws_connect_io.dart' if (dart.library.js_interop) 'ws_connect_web.dart';

/// Connexion ouverte : messages reçus (texte), fermeture.
abstract class WsConnection {
  Stream<Object?> get messages;
  Future<void> close();
}

/// Le cœur a refusé le jeton dès l'ouverture (401).
class WsUnauthorized implements Exception {
  const WsUnauthorized();
}
