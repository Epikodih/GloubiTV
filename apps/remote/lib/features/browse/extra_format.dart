import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';

/// Infos d'une extension (OMDb…) écrites dans la langue de l'app : les
/// extensions récentes donnent les nombres à part ; sinon, leur texte tel
/// quel (`display`).
class ExtraFormat {
  ExtraFormat(BuildContext context)
      : l10n = AppLocalizations.of(context)!,
        _comma = Localizations.localeOf(context).languageCode == 'fr';

  final AppLocalizations l10n;
  final bool _comma;

  /// « 8,3 » en français, « 8.3 » en anglais ; « 95 » sans décimale.
  String number(num v, {int decimals = 1}) {
    var s = v.toStringAsFixed(decimals);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'\.?0+$'), '');
    }
    return _comma ? s.replaceAll('.', ',') : s;
  }

  /// « 3 Oscars · 45 prix · 67 nominations » (ou en anglais).
  String? awards(Map? a) {
    if (a == null) return null;
    int n(String k) => (a[k] as num?)?.toInt() ?? 0;
    if (a.containsKey('wins') || a.containsKey('oscars')) {
      final parts = [
        if (n('oscars') > 0) l10n.extraOscars(n('oscars')),
        if (n('oscar_nominations') > 0)
          l10n.extraOscarNominations(n('oscar_nominations')),
        if (n('wins') > 0) l10n.extraWins(n('wins')),
        if (n('nominations') > 0) l10n.extraNominations(n('nominations')),
      ];
      if (parts.isNotEmpty) return parts.join(' · ');
    }
    final d = a['display'];
    return d is String ? d : null;
  }

  /// « 136,4 M$ (États-Unis) » / « $136.4M (US) ».
  String? boxOffice(Map? b) {
    if (b == null) return null;
    final amount = b['amount'];
    if (amount is num && b['currency'] == 'USD') {
      return l10n.extraBoxOfficeUs(number(amount / 1e6));
    }
    final d = b['display'];
    return d is String ? d : null;
  }

  /// Note en deux morceaux : (« 8,3 », « /10 ») ou (« 95 », « % »).
  (String, String) rating(Map r) {
    final value = r['value'];
    final max = r['max'];
    if (value is num && max is num) {
      return max > 0
          ? (number(value), '/${max.toInt()}')
          : (number(value, decimals: 0), ' %');
    }
    final display = '${r['display'] ?? ''}';
    final slash = display.indexOf('/');
    return slash > 0
        ? (display.substring(0, slash), display.substring(slash))
        : (display, '');
  }
}
