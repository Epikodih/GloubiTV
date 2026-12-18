import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';
import '../widgets/buttons.dart';
import 'settings_api.dart';
import 'settings_page.dart';

typedef _Extensions = ({
  List<Map<String, dynamic>> installed,
  List<Map<String, dynamic>> catalog,
});

/// Gestion des extensions depuis le téléphone, comme sur la TV :
/// - installées : statut, activer / désactiver, réglages, mise à jour,
///   désinstallation ;
/// - catalogue : installer après avoir accepté les permissions.
///
/// Réservé aux comptes sans restriction : le cœur répond `admin_required`
/// sinon, et l'écran le dit.
class ExtensionsScreen extends StatefulWidget {
  const ExtensionsScreen({super.key, required this.api});

  final SettingsApi api;

  @override
  State<ExtensionsScreen> createState() => _ExtensionsScreenState();
}

class _ExtensionsScreenState extends State<ExtensionsScreen> {
  late Future<_Extensions> _future = _load();
  bool _busy = false;

  Future<_Extensions> _load() async {
    final installed = await widget.api.extensions();
    final catalog = await widget.api.catalog();
    return (installed: installed, catalog: catalog);
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  /// Exécute une action, affiche son résultat, recharge la liste.
  Future<void> _run(Future<void> Function() action, String done) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showResult(context, done);
    } on ApiException catch (e) {
      if (mounted) showResult(context, e.message, error: true);
    } catch (_) {
      if (mounted) showResult(context, l10n.extensionsLoadError, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
      _reload();
    }
  }

  Future<void> _install(Map<String, dynamic> entry, {String? updateOf}) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showPermissionSheet(context, entry);
    if (!ok || !mounted) return;
    final perms = [
      for (final p in (entry['permissions'] as List? ?? const []))
        if (p is Map) '${p['id']}',
    ];
    final path = '${entry['path']}';
    await _run(
      () => updateOf == null
          ? widget.api.install(path, perms)
          : widget.api.update(updateOf, path, perms),
      updateOf == null
          ? l10n.extensionInstalled('${entry['name']}')
          : l10n.extensionUpdated('${entry['name']}', '${entry['version']}'),
    );
  }

  Future<void> _toggle(Map<String, dynamic> e) {
    final l10n = AppLocalizations.of(context)!;
    final enable = e['enabled'] != true;
    return _run(
      () => widget.api.patch('${e['id']}', enabled: enable),
      enable
          ? l10n.extensionEnabled('${e['name']}')
          : l10n.extensionDisabled('${e['name']}'),
    );
  }

  Future<void> _uninstall(Map<String, dynamic> e) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content:
            Text(l10n.uninstallConfirm('${e['name']}'), style: RemoteText.body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            key: const ValueKey('confirm-uninstall'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: Text(l10n.uninstall),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() => widget.api.uninstall('${e['id']}'),
        l10n.extensionUninstalled('${e['name']}'));
  }

  Future<void> _settings(Map<String, dynamic> e) async {
    final l10n = AppLocalizations.of(context)!;
    final values = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (_) => _SettingsSheet(ext: e),
    );
    if (values == null || values.isEmpty || !mounted) return;
    await _run(() => widget.api.patch('${e['id']}', settings: values),
        l10n.settingsSaved);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SettingsPage(
      title: l10n.extensionsTitle,
      hint: l10n.extensionsHint,
      child: LoadingView<_Extensions>(
        future: _future,
        errorText: l10n.extensionsLoadError,
        onRetry: _reload,
        builder: (context, data) {
          final installedIds = {for (final e in data.installed) '${e['id']}'};
          final newOnes = data.catalog
              .where((c) => !installedIds.contains('${c['id']}'))
              .toList();
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              key: const ValueKey('extensions-list'),
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              children: [
                SettingsSection(l10n.installedExtensions),
                if (data.installed.isEmpty)
                  _Empty(l10n.noExtensionInstalled)
                else
                  for (final e in data.installed)
                    _InstalledCard(
                      ext: e,
                      update: _updateFor(e, data.catalog),
                      busy: _busy,
                      onToggle: () => _toggle(e),
                      onSettings: () => _settings(e),
                      onUninstall: () => _uninstall(e),
                      onUpdate: (entry) =>
                          _install(entry, updateOf: '${e['id']}'),
                    ),
                SettingsSection(l10n.extensionCatalog),
                if (newOnes.isEmpty)
                  _Empty(l10n.catalogEmpty)
                else
                  for (final c in newOnes)
                    _CatalogCard(
                      entry: c,
                      busy: _busy,
                      onInstall: () => _install(c),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Paquet du catalogue plus récent que l'extension installée.
  static Map<String, dynamic>? _updateFor(
      Map<String, dynamic> e, List<Map<String, dynamic>> catalog) {
    for (final c in catalog) {
      if ('${c['id']}' == '${e['id']}' &&
          '${c['version']}' != '${e['version']}') {
        return c;
      }
    }
    return null;
  }
}

/// Icône du type d'extension (source, infos, widget).
IconData extensionIcon(Object? type) => switch (type) {
      'source' => Icons.cloud_rounded,
      'metadata' => Icons.info_rounded,
      'widget' => Icons.dashboard_rounded,
      _ => Icons.extension_rounded,
    };

/// Icône d'une permission.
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

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.xs),
        child: Text(text, style: RemoteText.muted),
      );
}

/// Carte commune : icône du type dans un carré coloré, nom, sous-titre.
class _ExtensionCard extends StatelessWidget {
  const _ExtensionCard({
    super.key,
    required this.type,
    required this.name,
    required this.subtitle,
    this.subtitleColor,
    this.trailing,
    this.footer,
    this.dimmed = false,
  });

  final Object? type;
  final String name;
  final String subtitle;
  final Color? subtitleColor;
  final Widget? trailing;
  final Widget? footer;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.xs),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.surfaceHigh),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm + 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Opacity(
                    opacity: dimmed ? 0.5 : 1,
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        gradient: AppBrand.gradient,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Icon(extensionIcon(type),
                          color: AppColors.onPrimary, size: 26),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: RemoteText.body
                                .copyWith(fontWeight: FontWeight.w700)),
                        Text(subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: RemoteText.muted
                                .copyWith(fontSize: 13, color: subtitleColor)),
                      ],
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
              if (footer != null) ...[
                const SizedBox(height: AppSpacing.xs),
                footer!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _InstalledCard extends StatelessWidget {
  const _InstalledCard({
    required this.ext,
    required this.update,
    required this.busy,
    required this.onToggle,
    required this.onSettings,
    required this.onUninstall,
    required this.onUpdate,
  });

  final Map<String, dynamic> ext;
  final Map<String, dynamic>? update;
  final bool busy;
  final VoidCallback onToggle;
  final VoidCallback onSettings;
  final VoidCallback onUninstall;
  final ValueChanged<Map<String, dynamic>> onUpdate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final id = '${ext['id']}';
    final name = '${ext['name']}';
    final enabled = ext['enabled'] == true;
    final crashed = ext['status'] == 'crashed';
    final status = !enabled
        ? l10n.statusDisabled
        : switch (ext['status']) {
            'crashed' => l10n.statusCrashed,
            'stopped' => l10n.statusStopped,
            _ => l10n.statusRunning,
          };
    final error = ext['last_error'];
    final hasSettings =
        (ext['settings_schema'] as List? ?? const []).isNotEmpty;
    final up = update;
    return _ExtensionCard(
      key: ValueKey('ext-$id'),
      type: ext['type'],
      name: name,
      subtitle: [
        'v${ext['version']}',
        status,
        if (crashed && error is String && error.isNotEmpty) error,
      ].join(' · '),
      subtitleColor: crashed ? AppColors.error : null,
      dimmed: !enabled,
      trailing: Semantics(
        label: l10n.extensionEnabledSwitch(name),
        child: Switch(
          key: ValueKey('ext-toggle-$id'),
          value: enabled,
          onChanged: busy ? null : (_) => onToggle(),
          activeThumbColor: AppColors.onPrimary,
          activeTrackColor: AppColors.primary,
        ),
      ),
      footer: Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          if (up != null)
            _Chip(
              key: ValueKey('ext-update-$id'),
              icon: Icons.system_update_rounded,
              text: l10n.updateAvailable('${up['version']}'),
              primary: true,
              onTap: busy ? null : () => onUpdate(up),
            ),
          if (hasSettings)
            _Chip(
              key: ValueKey('ext-settings-$id'),
              icon: Icons.tune_rounded,
              text: l10n.extensionSettings,
              onTap: busy ? null : onSettings,
            ),
          _Chip(
            key: ValueKey('ext-uninstall-$id'),
            icon: Icons.delete_outline_rounded,
            text: l10n.uninstall,
            danger: true,
            onTap: busy ? null : onUninstall,
          ),
        ],
      ),
    );
  }
}

class _CatalogCard extends StatelessWidget {
  const _CatalogCard({
    required this.entry,
    required this.busy,
    required this.onInstall,
  });

  final Map<String, dynamic> entry;
  final bool busy;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final id = '${entry['id']}';
    final desc = '${entry['description'] ?? ''}';
    return _ExtensionCard(
      key: ValueKey('catalog-$id'),
      type: entry['type'],
      name: '${entry['name']}',
      subtitle: desc.isEmpty ? 'v${entry['version']}' : desc,
      trailing: _Chip(
        key: ValueKey('install-$id'),
        icon: Icons.download_rounded,
        text: l10n.install,
        primary: true,
        onTap: busy ? null : onInstall,
      ),
    );
  }
}

/// Petit bouton arrondi (actions d'une extension).
class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.icon,
    required this.text,
    required this.onTap,
    this.primary = false,
    this.danger = false,
  });

  final IconData icon;
  final String text;
  final VoidCallback? onTap;
  final bool primary;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final fg = primary
        ? AppColors.onPrimary
        : danger
            ? AppColors.error
            : AppColors.text;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: text,
      excludeSemantics: true,
      child: Material(
        color: primary ? AppColors.primary : AppColors.surfaceHigh,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 6),
                Text(text,
                    style: RemoteText.muted.copyWith(
                        fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// « [name] demande : … » avec chaque permission et les domaines réseau.
/// Rien n'est installé sans un « Accepter » explicite. Vrai si accepté.
Future<bool> showPermissionSheet(
    BuildContext context, Map<String, dynamic> entry) async {
  final l10n = AppLocalizations.of(context)!;
  final perms = (entry['permissions'] as List? ?? const []).whereType<Map>();
  final domains = (entry['domains'] as List? ?? const []).map((d) => '$d');
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        key: const ValueKey('permission-sheet'),
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.permissionsTitle('${entry['name']}'),
                style: RemoteText.title),
            const SizedBox(height: AppSpacing.sm),
            if (perms.isEmpty)
              Text(l10n.permissionsNone, style: RemoteText.body),
            for (final p in perms)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(permissionIcon(p['id']), color: AppColors.primary),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${p['description'] ?? p['id']}',
                              style: RemoteText.body),
                          if (p['id'] == 'network' && domains.isNotEmpty)
                            Text(l10n.networkDomains(domains.join(', ')),
                                style: RemoteText.muted.copyWith(fontSize: 13)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            Text(l10n.permissionsFootnote,
                style: RemoteText.muted
                    .copyWith(fontSize: 13, fontStyle: FontStyle.italic)),
            const SizedBox(height: AppSpacing.md),
            BrandButton(
              key: const ValueKey('permissions-accept'),
              label: l10n.accept,
              onPressed: () => Navigator.of(sheet).pop(true),
            ),
            const SizedBox(height: AppSpacing.xs),
            GhostButton(
              key: const ValueKey('permissions-refuse'),
              label: l10n.refuse,
              onPressed: () => Navigator.of(sheet).pop(false),
            ),
          ],
        ),
      ),
    ),
  );
  return ok == true;
}

/// Valeur renvoyée par le cœur à la place d'un secret déjà rempli.
const _secretMask = '••••';

/// Formulaire généré depuis `settings_schema` (texte, secret, case à
/// cocher, nombre, choix). Renvoie les valeurs modifiées. Un secret laissé
/// vide n'est pas renvoyé (le cœur garde l'ancien).
class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({required this.ext});

  final Map<String, dynamic> ext;

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late final List<Map<String, dynamic>> _schema = [
    for (final s in (widget.ext['settings_schema'] as List? ?? const []))
      if (s is Map<String, dynamic>) s,
  ];
  late final Map<String, dynamic> _current =
      (widget.ext['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
  final _values = <String, dynamic>{};
  final _text = <String, TextEditingController>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final s in _schema) {
      final key = '${s['key']}';
      final v = _current[key] ?? s['default'];
      switch (s['type']) {
        case 'bool':
          _values[key] = v == true;
        case 'choice':
          _values[key] = v is String ? v : null;
        case 'secret':
          _text[key] = TextEditingController();
        default:
          _text[key] = TextEditingController(text: v == null ? '' : '$v');
      }
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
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
        case 'bool':
          if (_values[key] != (_current[key] ?? s['default'])) {
            out[key] = _values[key];
          }
        case 'choice':
          if (_values[key] != null && _values[key] != _current[key]) {
            out[key] = _values[key];
          }
        case 'number':
          final t = _text[key]!.text.trim();
          if (t.isEmpty) break;
          final n = num.tryParse(t.replaceAll(',', '.'));
          if (n == null) {
            setState(() => _error = l10n.settingNumberInvalid('${s['label']}'));
            return;
          }
          if (n != _current[key]) out[key] = n;
        case 'secret':
          final t = _text[key]!.text;
          if (t.isNotEmpty && t != _secretMask) out[key] = t;
        default:
          final t = _text[key]!.text;
          if (t != (_current[key] ?? '')) out[key] = t;
      }
    }
    Navigator.of(context).pop(out);
  }

  Widget _field(Map<String, dynamic> s) {
    final l10n = AppLocalizations.of(context)!;
    final key = '${s['key']}';
    final label = '${s['label'] ?? key}';
    switch (s['type']) {
      case 'bool':
        return SwitchListTile(
          key: ValueKey('setting-$key'),
          contentPadding: EdgeInsets.zero,
          title: Text(label, style: RemoteText.body),
          value: _values[key] == true,
          activeThumbColor: AppColors.onPrimary,
          activeTrackColor: AppColors.primary,
          onChanged: (v) => setState(() => _values[key] = v),
        );
      case 'choice':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: RemoteText.muted),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in (s['options'] as List? ?? const []))
                  ChoiceChip(
                    key: ValueKey('setting-$key-$o'),
                    label: Text('$o'),
                    selected: _values[key] == '$o',
                    selectedColor: AppColors.primary,
                    labelStyle: RemoteText.muted.copyWith(
                        color: _values[key] == '$o'
                            ? AppColors.onPrimary
                            : AppColors.text),
                    onSelected: (_) => setState(() => _values[key] = '$o'),
                  ),
              ],
            ),
          ],
        );
      default:
        final secret = s['type'] == 'secret';
        final filled = secret && _current[key] == _secretMask;
        return TextField(
          key: ValueKey('setting-$key'),
          controller: _text[key],
          obscureText: secret,
          keyboardType: s['type'] == 'number'
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          style: RemoteText.body,
          decoration: InputDecoration(
            labelText: label,
            helperText: filled ? l10n.secretKept : null,
            hintText: filled ? _secretMask : null,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('settings-sheet'),
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.settingsOf('${widget.ext['name']}'),
                  style: RemoteText.title),
              const SizedBox(height: AppSpacing.sm),
              for (final s in _schema) ...[
                _field(s),
                if (_helpUrl(s) case final url?)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: ValueKey('setting-help-${s['key']}'),
                      onPressed: () => openLink(Uri.parse(url)),
                      icon: Icon(Icons.open_in_new_rounded,
                          size: 18, color: AppColors.primary),
                      label: Text(l10n.settingHelpLink,
                          style: RemoteText.body.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600)),
                    ),
                  ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (_error != null)
                Text(_error!,
                    style: RemoteText.muted.copyWith(color: AppColors.error)),
              const SizedBox(height: AppSpacing.xs),
              BrandButton(
                key: const ValueKey('settings-save'),
                label: l10n.save,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Page où obtenir la valeur d'un réglage (`help_url`), https seulement.
String? _helpUrl(Map<String, dynamic> spec) {
  final u = spec['help_url'];
  return u is String && u.startsWith('https://') ? u : null;
}

/// Ouvre une page dans le navigateur (remplacée dans les tests).
@visibleForTesting
Future<bool> Function(Uri) openLink =
    (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
