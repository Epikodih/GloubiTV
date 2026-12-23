import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../api/api.dart';
import '../l10n/app_localizations.dart';
import '../player/server_player.dart';
import '../widgets/pill_button.dart';
import '../widgets/tv_page.dart';

/// Choix d'un paquet d'extension (`.zip` / `.mcx`) sur la machine.
typedef PackagePicker = Future<String?> Function();

Future<String?> _systemPackagePicker() async {
  final r = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['zip', 'mcx'],
  );
  return r.isEmpty ? null : r.first.path;
}

/// Gestion des extensions, sans redémarrer le media center :
/// - installées : statut, activer / désactiver, réglages, mise à jour,
///   désinstallation ;
/// - catalogue local : installer après avoir accepté les permissions ;
/// - « Depuis un fichier… » : un paquet `.zip` / `.mcx`.
///
/// Réservé aux comptes sans restriction (le cœur répond `admin_required`
/// sinon). Les changements de statut (plantage, arrêt) arrivent en direct
/// (`extension.status`).
class ExtensionsScreen extends StatefulWidget {
  const ExtensionsScreen({
    super.key,
    required this.api,
    PackagePicker? pickPackage,
  }) : pickPackage = pickPackage ?? _systemPackagePicker;

  final Api api;
  final PackagePicker pickPackage;

  @override
  State<ExtensionsScreen> createState() => _ExtensionsScreenState();
}

typedef _Data = ({
  List<Map<String, dynamic>> installed,
  List<Map<String, dynamic>> catalog,
});

class _ExtensionsScreenState extends State<ExtensionsScreen> {
  late Future<_Data> _future = _load();
  StreamSubscription<Map<String, dynamic>>? _events;
  String? _message;
  bool _error = false;
  bool _busy = false;

  Future<_Data> _load() async {
    final installed = await widget.api.fetchExtensions();
    final catalog = await widget.api.fetchCatalog();
    return (installed: installed, catalog: catalog);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _events ??= PlaybackHost.eventsOf(context)
        ?.where((e) => e['type'] == 'extension.status')
        .listen((_) => _reload());
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  void _say(String text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = text;
      _error = error;
    });
  }

  /// Exécute une action, affiche son résultat, recharge la liste.
  Future<void> _run(Future<void> Function() action, String done) async {
    if (_busy) return;
    final failed = AppLocalizations.of(context)!.extensionsLoadError;
    setState(() => _busy = true);
    try {
      await action();
      _say(done);
    } on ApiException catch (e) {
      _say(e.message, error: true);
    } catch (_) {
      _say(failed, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
      _reload();
    }
  }

  /// Dialogue des permissions (comme sur un téléphone) : rien n'est
  /// installé sans un « Accepter » explicite.
  Future<void> _install(Map<String, dynamic> entry, {String? updateOf}) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showPermissionDialog(context, entry);
    if (!ok || !mounted) return;
    final perms = [
      for (final p in (entry['permissions'] as List? ?? const []))
        if (p is Map) '${p['id']}',
    ];
    final path = '${entry['path']}';
    await _run(
      () => updateOf == null
          ? widget.api.installExtension(path, perms)
          : widget.api.updateExtension(updateOf, path, perms),
      updateOf == null
          ? l10n.extensionInstalled('${entry['name']}')
          : l10n.extensionUpdated('${entry['name']}', '${entry['version']}'),
    );
  }

  Future<void> _fromFile() async {
    final l10n = AppLocalizations.of(context)!;
    String? path;
    try {
      path = await widget.pickPackage();
    } catch (_) {
      _say(l10n.folderPickError, error: true);
      return;
    }
    if (path == null || !mounted) return;
    try {
      final entry = await widget.api.inspectExtension(path);
      if (!mounted) return;
      final installed = entry['installed_version'];
      await _install(entry,
          updateOf: installed == null ? null : '${entry['id']}');
    } on ApiException catch (e) {
      _say(e.message, error: true);
    }
  }

  Future<void> _toggle(Map<String, dynamic> e) {
    final l10n = AppLocalizations.of(context)!;
    final enable = e['enabled'] != true;
    return _run(
      () => widget.api.patchExtension('${e['id']}', enabled: enable),
      enable
          ? l10n.extensionEnabled('${e['name']}')
          : l10n.extensionDisabled('${e['name']}'),
    );
  }

  Future<void> _uninstall(Map<String, dynamic> e) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await confirm(context,
        text: l10n.uninstallConfirm('${e['name']}'),
        confirmText: l10n.uninstall,
        icon: Icons.delete_outline_rounded);
    if (!ok || !mounted) return;
    await _run(() => widget.api.uninstallExtension('${e['id']}'),
        l10n.extensionUninstalled('${e['name']}'));
  }

  Future<void> _settings(Map<String, dynamic> e) async {
    final l10n = AppLocalizations.of(context)!;
    final values = await showExtensionSettings(context, e);
    if (values == null || !mounted) return;
    await _run(() => widget.api.patchExtension('${e['id']}', settings: values),
        l10n.settingsSaved);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return TvPage(
      title: l10n.extensionsTitle,
      subtitle: l10n.extensionsSubtitle,
      actions: [
        PillButton(
          key: const ValueKey('extensions-from-file'),
          icon: Icons.file_open_rounded,
          text: l10n.installFromFile,
          onTap: _fromFile,
        ),
      ],
      child: FutureBuilder<_Data>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData && !snap.hasError) {
            return const Padding(
              padding: EdgeInsets.all(AppSpacing.xl),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snap.hasError) {
            final err = snap.error;
            return Row(children: [
              Expanded(
                child: Text(
                    err is ApiException
                        ? err.message
                        : l10n.extensionsLoadError,
                    style: AppText.body.copyWith(color: AppColors.error)),
              ),
              PillButton(text: l10n.retry, onTap: _reload),
            ]);
          }
          final data = snap.data!;
          final available = [
            for (final c in data.catalog)
              if (c['installed_version'] == null) c,
          ];
          Map<String, dynamic>? updateFor(Map<String, dynamic> e) {
            for (final c in data.catalog) {
              if (c['id'] == e['id'] && c['version'] == e['update_available']) {
                return c;
              }
            }
            return null;
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_message != null) ...[
                Text(_message!,
                    key: const ValueKey('extensions-message'),
                    style: AppText.body.copyWith(
                        color: _error ? AppColors.error : AppColors.text)),
                const SizedBox(height: AppSpacing.md),
              ],
              Text(l10n.installedExtensions, style: AppText.title),
              const SizedBox(height: AppSpacing.sm),
              if (data.installed.isEmpty)
                Text(l10n.noExtensions, style: AppText.label),
              for (final (i, e) in data.installed.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _InstalledRow(
                    key: ValueKey('extension-${e['id']}'),
                    ext: e,
                    autofocus: i == 0,
                    onToggle: () => _toggle(e),
                    onSettings:
                        (e['settings_schema'] as List? ?? const []).isEmpty
                            ? null
                            : () => _settings(e),
                    onUpdate: switch (updateFor(e)) {
                      final c? => () => _install(c, updateOf: '${e['id']}'),
                      null => null,
                    },
                    onUninstall: () => _uninstall(e),
                  ),
                ),
              const SizedBox(height: AppSpacing.lg),
              Text(l10n.extensionCatalog, style: AppText.title),
              const SizedBox(height: AppSpacing.sm),
              if (available.isEmpty)
                Text(l10n.catalogEmpty, style: AppText.label),
              for (final c in available)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _CatalogRow(
                    key: ValueKey('catalog-${c['id']}'),
                    entry: c,
                    onInstall: () => _install(c),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

String extensionTypeLabel(AppLocalizations l10n, Object? type) =>
    switch (type) {
      'source' => l10n.extTypeSource,
      'metadata' => l10n.extTypeMetadata,
      'widget' => l10n.extTypeWidget,
      _ => l10n.extTypeService,
    };

IconData _typeIcon(Object? type) => switch (type) {
      'source' => Icons.cloud_rounded,
      'metadata' => Icons.info_rounded,
      'widget' => Icons.widgets_rounded,
      _ => Icons.settings_suggest_rounded,
    };

class _InstalledRow extends StatelessWidget {
  const _InstalledRow({
    super.key,
    required this.ext,
    required this.onToggle,
    required this.onUninstall,
    this.onSettings,
    this.onUpdate,
    this.autofocus = false,
  });

  final Map<String, dynamic> ext;
  final VoidCallback onToggle;
  final VoidCallback onUninstall;
  final VoidCallback? onSettings;
  final VoidCallback? onUpdate;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    final enabled = ext['enabled'] == true;
    final status = enabled ? ext['status'] : 'disabled';
    final (statusText, statusColor, statusIcon) = switch (status) {
      'ok' => (
          l10n.statusRunning,
          AppColors.primary,
          Icons.check_circle_rounded
        ),
      'crashed' => (l10n.statusCrashed, AppColors.error, Icons.error_rounded),
      'disabled' => (
          l10n.statusDisabled,
          AppColors.textMuted,
          Icons.pause_circle_rounded
        ),
      _ => (l10n.statusStopped, AppColors.textMuted, Icons.stop_circle_rounded),
    };
    final error = ext['last_error'];
    final perms = (ext['permissions'] as List? ?? const []).whereType<Map>();
    final update = ext['update_available'];

    return TvPanel(
      borderColor: status == 'crashed' ? AppColors.error : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_typeIcon(ext['type']),
              size: scaler.scale(48), color: AppColors.primary),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('${ext['name']}', style: AppText.title),
                    TvChip(text: 'v${ext['version']}'),
                    TvChip(text: extensionTypeLabel(l10n, ext['type'])),
                    TvChip(
                        text: statusText, color: statusColor, icon: statusIcon),
                    if (update != null)
                      TvChip(
                          text: l10n.updateAvailable('$update'),
                          color: AppColors.accent,
                          icon: Icons.upgrade_rounded),
                  ],
                ),
                if ('${ext['description'] ?? ''}'.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text('${ext['description']}',
                        style: AppText.label, maxLines: 2),
                  ),
                if (error is String && error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(l10n.lastError(error),
                        style: AppText.label.copyWith(color: AppColors.error)),
                  ),
                if (perms.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        for (final p in perms)
                          TvChip(
                            text: permissionLabel(l10n, p['id']),
                            icon: permissionIcon(p['id']),
                            color: p['granted'] == true
                                ? AppColors.text
                                : AppColors.textMuted,
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    _SmallButton(
                      key: ValueKey('ext-toggle-${ext['id']}'),
                      autofocus: autofocus,
                      icon: enabled
                          ? Icons.toggle_on_rounded
                          : Icons.toggle_off_outlined,
                      text: enabled ? l10n.disable : l10n.enable,
                      onTap: onToggle,
                    ),
                    if (onSettings != null)
                      _SmallButton(
                        key: ValueKey('ext-settings-${ext['id']}'),
                        icon: Icons.tune_rounded,
                        text: l10n.configure,
                        onTap: onSettings!,
                      ),
                    if (onUpdate != null)
                      _SmallButton(
                        key: ValueKey('ext-update-${ext['id']}'),
                        icon: Icons.upgrade_rounded,
                        text: l10n.update,
                        onTap: onUpdate!,
                      ),
                    _SmallButton(
                      key: ValueKey('ext-uninstall-${ext['id']}'),
                      icon: Icons.delete_outline_rounded,
                      text: l10n.uninstall,
                      onTap: onUninstall,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CatalogRow extends StatelessWidget {
  const _CatalogRow({super.key, required this.entry, required this.onInstall});

  final Map<String, dynamic> entry;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    return TvPanel(
      child: Row(
        children: [
          Icon(_typeIcon(entry['type']),
              size: scaler.scale(48), color: AppColors.textMuted),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('${entry['name']}', style: AppText.title),
                    TvChip(text: 'v${entry['version']}'),
                    TvChip(text: extensionTypeLabel(l10n, entry['type'])),
                  ],
                ),
                Text(l10n.byAuthor('${entry['author']}'), style: AppText.label),
                Text('${entry['description']}',
                    style: AppText.label.copyWith(color: AppColors.text),
                    maxLines: 2),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          _SmallButton(
            key: ValueKey('ext-install-${entry['id']}'),
            icon: Icons.download_rounded,
            text: l10n.install,
            onTap: onInstall,
          ),
        ],
      ),
    );
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({
    super.key,
    required this.icon,
    required this.text,
    required this.onTap,
    this.autofocus = false,
  });

  final IconData icon;
  final String text;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return FocusableCard(
      autofocus: autofocus,
      borderRadius: 999,
      onTap: onTap,
      semanticLabel: text,
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.xs),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: scaler.scale(28), color: AppColors.text),
          const SizedBox(width: AppSpacing.xs),
          Text(text,
              style: AppText.label.copyWith(
                  color: AppColors.text, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ permissions

IconData permissionIcon(Object? id) => switch (id) {
      'network' => Icons.public_rounded,
      'library.read' => Icons.video_library_rounded,
      'playback.control' => Icons.play_circle_rounded,
      'playback.events' => Icons.sensors_rounded,
      'storage' => Icons.save_rounded,
      'ui.home' => Icons.dashboard_rounded,
      'library.write' => Icons.library_add_rounded,
      _ => Icons.lock_rounded,
    };

String permissionLabel(AppLocalizations l10n, Object? id) => switch (id) {
      'network' => l10n.permNetwork,
      'library.read' => l10n.permLibrary,
      'playback.control' => l10n.permPlaybackControl,
      'playback.events' => l10n.permPlaybackEvents,
      'storage' => l10n.permStorage,
      'ui.home' => l10n.permHome,
      'library.write' => l10n.permLibraryWrite,
      _ => '$id',
    };

/// « [name] demande : … » avec chaque permission et les domaines réseau.
/// « Refuser » a le focus. Vrai si l'utilisateur accepte.
Future<bool> showPermissionDialog(
    BuildContext context, Map<String, dynamic> entry) async {
  final l10n = AppLocalizations.of(context)!;
  final perms = (entry['permissions'] as List? ?? const []).whereType<Map>();
  final domains = (entry['domains'] as List? ?? const []).map((d) => '$d');
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) {
      final scaler = MediaQuery.textScalerOf(context);
      return Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: scaler.scale(900)),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              key: const ValueKey('permission-dialog'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.permissionsTitle('${entry['name']}'),
                    style: AppText.title),
                Text(
                    '${l10n.byAuthor('${entry['author']}')} · v${entry['version']}',
                    style: AppText.label),
                const SizedBox(height: AppSpacing.md),
                if (perms.isEmpty)
                  Text(l10n.noPermissions, style: AppText.body),
                for (final p in perms)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(permissionIcon(p['id']),
                            size: scaler.scale(36), color: AppColors.primary),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(permissionLabel(l10n, p['id']),
                                  style: AppText.body
                                      .copyWith(fontWeight: FontWeight.w600)),
                              if (p['id'] == 'network' && domains.isNotEmpty)
                                Text(l10n.networkDomains(domains.join(', ')),
                                    style: AppText.label
                                        .copyWith(color: AppColors.accent)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: AppSpacing.sm),
                Text(l10n.permissionsFootnote,
                    style: AppText.label.copyWith(fontStyle: FontStyle.italic)),
                const SizedBox(height: AppSpacing.lg),
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.sm,
                  children: [
                    FocusableCard(
                      autofocus: true,
                      borderRadius: 999,
                      onTap: () => Navigator.of(context).pop(false),
                      semanticLabel: l10n.refuse,
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
                      child: Text(l10n.refuse,
                          style: AppText.body
                              .copyWith(fontWeight: FontWeight.w600)),
                    ),
                    PillButton(
                      key: const ValueKey('permissions-accept'),
                      icon: Icons.verified_user_rounded,
                      text: l10n.acceptAndInstall,
                      onTap: () => Navigator.of(context).pop(true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  return ok == true;
}

// --------------------------------------------------------------- réglages

/// Valeur renvoyée par le cœur à la place d'un secret déjà rempli.
const secretMask = '••••••••';

/// Formulaire généré depuis `settings_schema` (texte, secret, case à
/// cocher, nombre, choix). Renvoie les valeurs modifiées, ou null.
/// Un secret déjà rempli est affiché masqué ; laissé tel quel, il n'est
/// pas renvoyé (le cœur garde l'ancien).
Future<Map<String, dynamic>?> showExtensionSettings(
    BuildContext context, Map<String, dynamic> ext) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => _SettingsDialog(ext: ext),
  );
}

class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog({required this.ext});

  final Map<String, dynamic> ext;

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  late final List<Map<String, dynamic>> _schema = [
    for (final s in (widget.ext['settings_schema'] as List? ?? const []))
      if (s is Map<String, dynamic>) s,
  ];
  late final Map<String, dynamic> _values = {
    ...?(widget.ext['settings'] as Map?)?.cast<String, dynamic>(),
  };
  final _controllers = <String, TextEditingController>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final s in _schema) {
      final key = '${s['key']}';
      final type = s['type'];
      if (type == 'text' || type == 'secret' || type == 'number') {
        final v = _values[key] ?? s['default'];
        _controllers[key] = TextEditingController(text: v == null ? '' : '$v');
      }
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final l10n = AppLocalizations.of(context)!;
    final out = <String, dynamic>{};
    for (final s in _schema) {
      final key = '${s['key']}';
      switch (s['type']) {
        case 'number':
          final n = num.tryParse(_controllers[key]!.text.trim());
          if (n == null) {
            setState(() => _error = l10n.settingNumberInvalid('${s['label']}'));
            return;
          }
          out[key] = n;
        case 'text' || 'secret':
          out[key] = _controllers[key]!.text;
        default:
          if (_values.containsKey(key)) out[key] = _values[key];
      }
    }
    Navigator.of(context).pop(out);
  }

  Widget _field(Map<String, dynamic> s) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    final key = '${s['key']}';
    final label = '${s['label'] ?? key}';
    switch (s['type']) {
      case 'bool':
        final on = (_values[key] ?? s['default']) == true;
        return FocusableCard(
          key: ValueKey('setting-$key'),
          borderRadius: AppRadius.md,
          semanticLabel: '$label : ${on ? l10n.yes : l10n.no}',
          onTap: () => setState(() => _values[key] = !on),
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              Icon(on ? Icons.check_box_rounded : Icons.check_box_outline_blank,
                  size: scaler.scale(36),
                  color: on ? AppColors.primary : AppColors.textMuted),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(label, style: AppText.body)),
            ],
          ),
        );
      case 'choice':
        final current = _values[key] ?? s['default'];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppText.label),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                for (final o in (s['options'] as List? ?? const []))
                  FocusableCard(
                    key: ValueKey('setting-$key-$o'),
                    borderRadius: 999,
                    semanticLabel: '$label : $o',
                    onTap: () => setState(() => _values[key] = o),
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                    child: Text('$o',
                        style: AppText.label.copyWith(
                            color: o == current
                                ? AppColors.primary
                                : AppColors.text,
                            fontWeight: o == current
                                ? FontWeight.w700
                                : FontWeight.w500)),
                  ),
              ],
            ),
          ],
        );
      default:
        final secret = s['type'] == 'secret';
        return TextField(
          key: ValueKey('setting-$key'),
          controller: _controllers[key],
          obscureText: secret,
          keyboardType:
              s['type'] == 'number' ? TextInputType.number : TextInputType.text,
          style: AppText.body,
          decoration: InputDecoration(
            labelText: label,
            labelStyle: AppText.label,
            // « Masqué » seulement si une clé est déjà enregistrée.
            helperText:
                secret && _values[key] == secretMask ? l10n.secretHint : null,
            helperStyle: AppText.label,
            filled: true,
            fillColor: AppColors.surfaceHigh,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: BorderSide(color: AppColors.focus, width: 3),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: scaler.scale(900)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.settingsOf('${widget.ext['name']}'),
                  style: AppText.title),
              const SizedBox(height: AppSpacing.md),
              for (final s in _schema) ...[
                _field(s),
                if (helpUrl(s) case final url?) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _HelpQr(settingKey: '${s['key']}', url: url),
                ],
                const SizedBox(height: AppSpacing.md),
              ],
              if (_error != null)
                Text(_error!,
                    style: AppText.label.copyWith(color: AppColors.error)),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.md,
                children: [
                  FocusableCard(
                    borderRadius: 999,
                    onTap: () => Navigator.of(context).pop(),
                    semanticLabel: l10n.cancel,
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
                    child: Text(l10n.cancel,
                        style:
                            AppText.body.copyWith(fontWeight: FontWeight.w600)),
                  ),
                  PillButton(
                    key: const ValueKey('settings-save'),
                    icon: Icons.save_rounded,
                    text: l10n.save,
                    onTap: _save,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Page où obtenir la valeur d'un réglage (`help_url`), https seulement.
String? helpUrl(Map<String, dynamic> spec) {
  final u = spec['help_url'];
  return u is String && u.startsWith('https://') ? u : null;
}

/// Sur la TV on ne navigue pas : un QR code à scanner avec le téléphone,
/// et l'adresse écrite en clair.
class _HelpQr extends StatelessWidget {
  const _HelpQr({required this.settingKey, required this.url});

  final String settingKey;
  final String url;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final size = MediaQuery.textScalerOf(context).scale(120);
    return Row(
      key: ValueKey('setting-help-$settingKey'),
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.xs),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: QrImageView(
            data: url,
            size: size,
            padding: EdgeInsets.zero,
            backgroundColor: Colors.white,
            semanticsLabel: url,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.settingHelpScan, style: AppText.label),
              const SizedBox(height: AppSpacing.xs),
              Text(url,
                  style: AppText.body.copyWith(
                      color: AppColors.primary, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Icône de type d'extension, réutilisée ailleurs (sources en ligne).
Widget extensionTypeIcon(Object? type, double size) =>
    Icon(_typeIcon(type), size: size, color: AppColors.primary);
