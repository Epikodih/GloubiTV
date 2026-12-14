import 'package:web_socket/web_socket.dart';

import 'ws_connect.dart';

/// Ouvre le WebSocket [uri] ; le jeton part dans l'adresse (`?token=`).
Future<WsConnection> connectWs(Uri uri, String? token) async {
  final withToken = token == null
      ? uri
      : uri.replace(queryParameters: {...uri.queryParameters, 'token': token});
  return _WebConnection(await WebSocket.connect(withToken));
}

class _WebConnection implements WsConnection {
  _WebConnection(this._socket);

  final WebSocket _socket;

  @override
  Stream<Object?> get messages => _socket.events
      .takeWhile((e) => e is! CloseReceived)
      .map((e) => switch (e) {
            TextDataReceived(:final text) => text,
            _ => null,
          });

  @override
  Future<void> close() async {
    try {
      await _socket.close();
    } on WebSocketConnectionClosed {
      // déjà fermée
    }
  }
}
