// Infos OMDb écrites dans la langue de l'app (nombres donnés à part).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:epikodi_remote/features/browse/extra_format.dart';
import 'package:epikodi_remote/l10n/app_localizations.dart';

Future<ExtraFormat> fmt(WidgetTester tester, String lang) async {
  late ExtraFormat f;
  await tester.pumpWidget(MaterialApp(
    locale: Locale(lang),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Builder(builder: (context) {
      f = ExtraFormat(context);
      return const SizedBox();
    }),
  ));
  return f;
}

const awards = {
  'display': '2 Oscars · 9 prix · 8 nominations', // ancien texte (faux)
  'oscars': 0,
  'oscar_nominations': 2,
  'wins': 9,
  'nominations': 8,
};
const box = {'amount': 136400000.0, 'currency': 'USD', 'display': 'x'};
const imdb = {'display': '8,2/10', 'value': 8.2, 'max': 10};
const rt = {'display': '95 %', 'value': 95.0, 'max': 0};

void main() {
  testWidgets('en anglais', (tester) async {
    final f = await fmt(tester, 'en');
    expect(f.awards(awards), 'Nominated for 2 Oscars · 9 wins · 8 nominations');
    expect(f.boxOffice(box), '\$136.4M (US)');
    expect(f.rating(imdb), ('8.2', '/10'));
    expect(f.rating(rt), ('95', ' %'));
  });

  testWidgets('en français', (tester) async {
    final f = await fmt(tester, 'fr');
    expect(
        f.awards(awards), '2 nominations aux Oscars · 9 prix · 8 nominations');
    expect(f.boxOffice(box), '136,4 M\$ (États-Unis)');
    expect(f.rating(imdb), ('8,2', '/10'));
    expect(f.awards({'oscars': 1, 'wins': 1, 'nominations': 1}),
        '1 Oscar · 1 prix · 1 nomination');
  });

  testWidgets('ancienne extension : son texte tel quel', (tester) async {
    final f = await fmt(tester, 'en');
    expect(f.awards({'display': '3 Oscars'}), '3 Oscars');
    expect(f.boxOffice({'display': '1,2 M\$ (États-Unis)'}),
        '1,2 M\$ (États-Unis)');
    expect(f.rating({'display': '8,8/10'}), ('8,8', '/10'));
    expect(f.rating({'display': '92 %'}), ('92 %', ''));
  });
}
