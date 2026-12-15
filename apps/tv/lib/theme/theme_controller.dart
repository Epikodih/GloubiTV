import 'dart:convert';
import 'dart:io' hide BytesBuilder;
import 'dart:typed_data';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config.dart';

/// Disposition de l'accueil choisie par le thème (`home` de `theme.json`).
class HomeLayout {
  const HomeLayout({
    this.hero = false,
    this.widgets = WidgetPlacement.top,
    this.rows = const ['movie', 'series', 'artist', 'podcast'],
    this.posterScale = 1.0,
    this.showMascot = false,
  });

  /// `hero` : grande affiche à la une au-dessus des rangées.
  final bool hero;
  final WidgetPlacement widgets;

  /// Ordre des rangées de l'accueil (champ `kind` des médias).
  final List<String> rows;
  final double posterScale;
  final bool showMascot;

  static HomeLayout fromJson(Map<String, dynamic> j) => HomeLayout(
        hero: j['layout'] == 'hero',
        widgets: switch (j['widgets']) {
          'bottom' => WidgetPlacement.bottom,
          'hidden' => WidgetPlacement.hidden,
          _ => WidgetPlacement.top,
        },
        rows: (j['rows'] as List?)?.map((e) => '$e').toList() ??
            const ['movie', 'series', 'artist', 'podcast'],
        posterScale: (j['poster_scale'] as num?)?.toDouble() ?? 1.0,
        showMascot: j['show_mascot'] == true,
      );
}

enum WidgetPlacement { top, bottom, hidden }

/// Thème actif de la TV, chargé depuis le cœur (`GET /api/themes/{id}`).
///
/// Appliquer un thème change les couleurs, la typographie et les formes du
/// design system, puis reconstruit toute l'interface **sans redémarrer** et
/// sans perdre l'écran en cours (voir `rebuildAll` dans `app.dart`).
class ThemeController extends ChangeNotifier {
  ThemeController({this.baseUrl = serverUrl});

  final String baseUrl;

  String _id = 'default';
  String get id => _id;

  /// Thème vraiment chargé depuis le cœur (polices comprises), `null` tant
  /// qu'aucun ne l'a été (cœur pas encore joignable au démarrage).
  String? _loaded;
  String? get loaded => _loaded;

  String _name = 'Nuit';
  String get name => _name;

  HomeLayout _home = const HomeLayout();
  HomeLayout get home => _home;

  /// URL de l'image de la mascotte du thème, si elle en a une.
  String? _mascotUrl;
  String? get mascotUrl => _mascotUrl;

  /// Polices déjà chargées (famille de thème → nom enregistré).
  final _loadedFonts = <String, String>{};

  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 5);

  Future<Object?> _getJson(String path) async {
    final req = await _http.getUrl(Uri.parse('$baseUrl$path'));
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final res = await req.close().timeout(const Duration(seconds: 10));
    final body = await utf8.decodeStream(res);
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(path));
    }
    return jsonDecode(body);
  }

  Future<Uint8List> _getBytes(String path) async {
    final req = await _http.getUrl(Uri.parse('$baseUrl$path'));
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(path));
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in res) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  /// Thèmes proposés par le cœur : `[{id, name, description}]`.
  Future<List<Map<String, dynamic>>> available() async {
    final json = await _getJson('/api/themes');
    final list = json is Map ? json['themes'] as List? : null;
    return (list ?? const []).whereType<Map<String, dynamic>>().toList();
  }

  /// Contenu d'un thème (`theme.json` validé par le cœur), pour l'aperçu.
  Future<Map<String, dynamic>> describe(String id) async {
    final json = await _getJson('/api/themes/${Uri.encodeComponent(id)}');
    return json is Map<String, dynamic> ? json : const {};
  }

  /// Charge et applique le thème [id]. Un thème introuvable ou invalide
  /// laisse le thème actuel en place (renvoie faux).
  Future<bool> load(String id) async {
    try {
      final json = await _getJson('/api/themes/${Uri.encodeComponent(id)}');
      if (json is! Map<String, dynamic>) return false;
      await _apply(json);
      return true;
    } catch (e) {
      debugPrint('thème « $id » : $e');
      return false;
    }
  }

  /// Thème de base, sans réseau (avant le choix du profil, et en test).
  void reset() {
    _id = 'default';
    _loaded = null;
    _name = 'Nuit';
    _home = const HomeLayout();
    _mascotUrl = null;
    AppColors.palette = AppPalette.night;
    AppText.typography = AppTypography.system;
    AppRadius.base = 12;
    AppFocus.borderWidth = 4;
    notifyListeners();
  }

  static Color _color(Object? hex, Color fallback) {
    if (hex is! String) return fallback;
    final h = hex.replaceFirst('#', '');
    final v = int.tryParse(h, radix: 16);
    if (v == null) return fallback;
    return switch (h.length) {
      6 => Color(0xFF000000 | v),
      8 => Color(v),
      _ => fallback,
    };
  }

  Future<void> _apply(Map<String, dynamic> t) async {
    final id = '${t['id']}';
    final c = (t['colors'] as Map?)?.cast<String, dynamic>() ?? const {};
    const n = AppPalette.night;
    final palette = AppPalette(
      background: _color(c['background'], n.background),
      surface: _color(c['surface'], n.surface),
      surfaceHigh: _color(c['surface_high'], n.surfaceHigh),
      primary: _color(c['primary'], n.primary),
      onPrimary: _color(c['on_primary'], n.onPrimary),
      accent: _color(c['accent'], n.accent),
      text: _color(c['text'], n.text),
      textMuted: _color(c['text_muted'], n.textMuted),
      error: _color(c['error'], n.error),
      focus: _color(c['focus'], n.focus),
    );

    final ty = (t['typography'] as Map?)?.cast<String, dynamic>() ?? const {};
    String? family = ty['font_family'] as String?;
    // Polices du thème : téléchargées une fois, puis enregistrées sous un
    // nom propre au thème (deux thèmes peuvent nommer pareil des polices
    // différentes).
    for (final f in (ty['fonts'] as List? ?? const [])) {
      if (f is! Map) continue;
      final fam = '${f['family']}';
      final key = '$id/$fam';
      if (!_loadedFonts.containsKey(key)) {
        try {
          final bytes = await _getBytes(
              '/api/themes/${Uri.encodeComponent(id)}/files/${f['file']}');
          final loader = FontLoader('theme-$id-$fam')
            ..addFont(Future.value(ByteData.sublistView(bytes)));
          await loader.load();
          _loadedFonts[key] = 'theme-$id-$fam';
        } catch (e) {
          debugPrint('police $fam : $e'); // repli : police du système
        }
      }
    }
    if (family != null) family = _loadedFonts['$id/$family'];

    final weight = (ty['heading_weight'] as num?)?.toInt() ?? 700;
    final typography = AppTypography(
      fontFamily: family,
      scale: (ty['scale'] as num?)?.toDouble() ?? 1.0,
      headingWeight: FontWeight.values
          .firstWhere((w) => w.value == weight, orElse: () => FontWeight.w700),
      displayLetterSpacing:
          (ty['display_letter_spacing'] as num?)?.toDouble() ?? 8,
    );
    final shape = (t['shape'] as Map?)?.cast<String, dynamic>() ?? const {};

    _id = id;
    _loaded = id;
    _name = '${t['name'] ?? id}';
    _home = HomeLayout.fromJson(
        (t['home'] as Map?)?.cast<String, dynamic>() ?? const {});
    final mascot = t['mascot'];
    _mascotUrl = mascot is String
        ? '$baseUrl/api/themes/${Uri.encodeComponent(id)}/files/$mascot'
        : null;

    AppColors.palette = palette;
    AppText.typography = typography;
    AppRadius.base = (shape['radius'] as num?)?.toDouble() ?? 12;
    AppFocus.borderWidth = (shape['focus_width'] as num?)?.toDouble() ?? 4;
    notifyListeners();
  }

  @override
  void dispose() {
    _http.close(force: true);
    super.dispose();
  }
}

/// Thème de toute l'app (comme `appLocale`).
final appTheme = ThemeController();
