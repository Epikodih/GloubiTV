import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'deps.dart';
import 'storage/remote_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Télécommande : toujours en portrait.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);

  runApp(GloubiRemoteApp(
    deps: kIsWeb
        // Télécommande web, servie par le cœur : le serveur est celui qui
        // a donné la page, et le lien du QR porte le code d'appairage.
        ? RemoteDeps(
            store: DeviceRemoteStore(),
            defaultServer: '${Uri.base.host}:${Uri.base.port}',
            initialLink: Uri.base.toString(),
          )
        : RemoteDeps(store: DeviceRemoteStore()),
  ));
}
