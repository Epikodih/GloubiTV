import 'dart:io';

import 'ws_connect.dart';

/// Ouvre le WebSocket [uri] avec le jeton en en-tête.
Future<WsConnection> connectWs(Uri uri, String? token) async {
  try {
    final socket = await WebSocket.connect(uri.toString(), headers: {
      if (token != null) HttpHeaders.authorizationHeader: 'Bearer $token',
    });
    return _IoConnection(socket);
  } on WebSocketException catch (e) {
    if (e.message.contains('401')) throw const WsUnauthorized();
    rethrow;
  }
}

class _IoConnection implements WsConnection {
  _IoConnection(this._socket);

  final WebSocket _socket;

  @override
  Stream<Object?> get messages => _socket;

  @override
  Future<void> close() => _socket.close();
}
