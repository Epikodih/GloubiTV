import 'package:design_system/design_system.dart';
import 'package:epikodi_client/epikodi_client.dart' show ApiException;
import 'package:flutter/material.dart';

import '../api/api.dart';
import '../l10n/app_localizations.dart';

/// Ce qui a été fait du média choisi.
enum PlayChoice {
  now,
  next,
  last;

  String message(AppLocalizations l10n) => switch (this) {
        PlayChoice.now => l10n.playStarted,
        PlayChoice.next => l10n.addedNext,
        PlayChoice.last => l10n.addedToQueue,
      };
}

/// Musique d'un album (morceau, album, artiste) : la lancer remplace la
/// file, comme sur Apple Music. Le reste (film, épisode, morceau seul) passe
/// devant, et le média en cours revient juste après.
bool _replacesQueue(Map<String, dynamic> media) => switch (media['kind']) {
      'album' || 'artist' => true,
      'track' => (media['ancestors'] as List? ?? const [])
          .any((a) => a is Map && a['kind'] == 'album'),
      _ => false,
    };

/// « Lecture » de [media]. Si des médias ajoutés exprès (« Lire ensuite »,
/// « Ajouter à la file ») attendent, demande d'abord : lire maintenant, lire ensuite, ou ajouter à la fin. Renvoie ce
/// qui a été fait, `null` si annulé. Lève [ApiException] comme [Api.play].
Future<PlayChoice?> playOrAsk(
    BuildContext context, Api api, Map<String, dynamic> media,
    {bool resume = true, bool shuffle = false}) async {
  final id = media['id'] as Object;
  final replace = _replacesQueue(media);
  var waiting = 0;
  Map<String, dynamic>? playing;
  try {
    final q = await api.fetchQueue();
    final items = q['items'] as List? ?? const [];
    final at =
        items.indexWhere((i) => i is Map && i['id'] == q['current_item_id']);
    // La suite d'un album ou d'une saison, entrée toute seule, ne compte
    // pas : le cœur la remplace.
    waiting =
        items.skip(at + 1).where((i) => i is Map && i['manual'] == true).length;
    if (waiting > 0 && !replace && !shuffle) playing = await api.nowPlaying();
  } on ApiException {
    // File illisible : on lit sans demander.
  }
  Future<void> play({bool asked = false}) => shuffle
      ? api.playShuffled(id, replaceQueue: asked && replace)
      : api.play(id,
          resume: resume,
          // Morceau : l'aléatoire, s'il est actif, le reste.
          keepShuffle: media['kind'] == 'track',
          replaceQueue: asked && replace,
          currentNext: asked && !replace);

  if (waiting <= 0) {
    await play();
    return PlayChoice.now;
  }
  if (!context.mounted) return null;
  final current = playing?['media'];
  // Relancer le média en cours : rien à faire passer derrière lui.
  final after = current is Map && current['id'] == id ? null : playing;
  final choice = await showDialog<PlayChoice>(
    context: context,
    builder: (_) => _PlayChoiceDialog(
      waiting: waiting,
      replace: replace,
      album: media['kind'] == 'track',
      playingTitle: after == null ? null : '${after['title'] ?? ''}',
    ),
  );
  switch (choice) {
    case PlayChoice.now:
      await play(asked: true);
    case PlayChoice.next:
      await api.enqueue(id, next: true);
    case PlayChoice.last:
      await api.enqueue(id);
    case null:
  }
  return choice;
}

class _PlayChoiceDialog extends StatelessWidget {
  const _PlayChoiceDialog(
      {required this.waiting,
      required this.replace,
      required this.album,
      this.playingTitle});

  final int waiting;

  /// « Lire maintenant » vide la file.
  final bool replace;

  /// Morceau : c'est tout son album qui se lance, à partir de lui.
  final bool album;

  /// Média en cours, qui passera juste après. Absent : rien n'est lu.
  final String? playingTitle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final title = playingTitle;
    final now = replace
        ? (album ? l10n.playChoiceAlbumClears : l10n.playChoiceClears)
        : title == null || title.isEmpty
            ? null
            : l10n.playChoiceCurrentAfter(title);
    return Dialog(
      key: const ValueKey('play-choice'),
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: MediaQuery.textScalerOf(context).scale(820)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                  header: true,
                  child: Text(l10n.playChoiceTitle, style: AppText.title)),
              Text(l10n.playChoiceWaiting(waiting),
                  style: AppText.label.copyWith(color: AppColors.textMuted)),
              const SizedBox(height: AppSpacing.md),
              _Choice(
                choice: PlayChoice.now,
                icon: Icons.play_arrow_rounded,
                text: l10n.playChoiceNow,
                detail: now,
                autofocus: true,
              ),
              const SizedBox(height: AppSpacing.sm),
              _Choice(
                choice: PlayChoice.next,
                icon: Icons.playlist_play_rounded,
                text: l10n.playNext,
                detail: l10n.playChoiceNextDetail,
              ),
              const SizedBox(height: AppSpacing.sm),
              _Choice(
                choice: PlayChoice.last,
                icon: Icons.playlist_add_rounded,
                text: l10n.addToQueue,
                detail: l10n.playChoiceLastDetail,
              ),
              const SizedBox(height: AppSpacing.sm),
              _Choice(
                  choice: null, icon: Icons.close_rounded, text: l10n.cancel),
            ],
          ),
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.choice,
    required this.icon,
    required this.text,
    this.detail,
    this.autofocus = false,
  });

  /// `null` : annuler.
  final PlayChoice? choice;
  final IconData icon;
  final String text;

  /// Ce que devient la file.
  final String? detail;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => FocusableCard(
        key: ValueKey('play-choice-${choice?.name ?? 'cancel'}'),
        autofocus: autofocus,
        focusScale: 1,
        onTap: () => Navigator.of(context).pop(choice),
        semanticLabel: [text, if (detail != null) detail!].join(', '),
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        child: Row(children: [
          Icon(icon,
              size: MediaQuery.textScalerOf(context).scale(36),
              color: AppColors.text),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text,
                    style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                if (detail != null)
                  Text(detail!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          AppText.label.copyWith(color: AppColors.textMuted)),
              ],
            ),
          ),
        ]),
      );
}
