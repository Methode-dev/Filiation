import 'dart:io';

import 'package:filiation/news.dart';
import 'package:filiation/ui/look.dart';
import 'package:filiation/ui/theme.dart';
import 'package:filiation/update.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Les couples réellement affichés, avec le seuil WCAG AA de chacun.
void check(Look l) {
  final lifted = Color.lerp(l.panel, l.text, .11)!;
  void need(String what, Color a, Color b, double least) => expect(contrast(a, b), greaterThanOrEqualTo(least - .01), reason: '${l.name} : $what');
  for (final (name, bg) in [('panneau', l.panel), ('fond', l.ground), ('bandeau', l.banner)]) {
    need('texte sur $name', l.text, bg, 4.5);
    need('texte secondaire sur $name', l.text2, bg, 4.5);
    need('accent en texte sur $name', l.accentText, bg, 4.5);
    need('accent sur $name', l.accent, bg, 3);
  }
  need('texte secondaire sur bouton', l.text2, lifted, 4.5);
  need('icône sur bouton', l.accent, lifted, 3);
  need('texte sur bouton', l.text, lifted, 4.5);
  need('étiquette choisie', l.panel, l.accent, 4.5);
  need('menu', l.panel, l.text, 4.5);
  need('menu, secondaire', l.inkDim, l.text, 4.5);
  need('menu, accent', l.accentInk, l.text, 4.5);
  need('carte', l.ground, l.text, 4.5);
  for (final c in [...l.lines, l.neutral, l.trunk]) {
    need('fil', c, l.ground, 3);
    for (final t in [.16, .30, .44]) {
      final tint = Color.lerp(c, l.text, t)!;
      need('roue', l.on(tint), tint, 4.5);
    }
  }
}

void main() {
  for (final l in builtInLooks) {
    test('contrastes : ${l.name}', () {
      expect(l.fixes, isEmpty, reason: 'les couleurs fournies passent sans correction');
      check(l);
      expect({...l.lines}.length, 6);
    });
    test('fichier : ${l.name}', () {
      final back = Look.parse(l.toJson(), 'x');
      expect(back.fixes, isEmpty);
      expect(back.toJson(), l.toJson());
    });
  }
  test('le modèle du dépôt est à jour', () {
    final f = File('themes/modele.json'), want = builtInLooks.first.toJson(as: 'Mon thème');
    if (Platform.environment['MODELE'] == '1') f.writeAsStringSync(want);
    expect(f.readAsStringSync(), want);
  });
  test('un thème illisible est corrigé et le dit', () {
    final l = Look.parse('{"nom":"Pâle","fond":"#FFFFFF","panneau":"#F4F4F4","texte":"#CCCCCC","accent":"#FFF000","lignees":["#FFFFFF","#EEEEEE","#DDDDDD","#FFFF00","#00FFFF","#FFCCCC"]}', 'x');
    check(l);
    expect(l.fixes.length, greaterThanOrEqualTo(8));
    expect(l.fixes.first, startsWith('texte : #CCCCCC → '));
  });
  test('cinq champs suffisent, sur tout fond', () {
    for (final (g, p) in [('#FFF8E7', '#FFFFFF'), ('#001020', '#000000'), ('#A8A8A8', '#B0B0B0'), ('#4A4A4A', '#404040')]) {
      check(Look.parse('{"nom":"Court","fond":"$g","panneau":"$p","texte":"#888888","accent":"#8888FF"}', 'x'));
    }
  });
  test('erreurs nommées', () {
    void bad(String json, String says) => expect(() => Look.parse(json, 'x'), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(says))));
    bad('{"nom":"A",\n"fond":}', 'ligne 2');
    bad('[]', 'pas un thème');
    bad('{"nom":"A","fond":"rouge"}', 'rouge');
    bad('{"nom":"A","fond":"#000000"}', 'panneau');
    bad('{"fond":"#000000"}', 'nom');
    bad('{"nom":"A","fond":"#000000","panneau":"#000000","texte":"#FFFFFF","accent":"#FF0000","lignees":["#FF0000"]}', 'six');
    bad('{"nom":"A","fond":"#FFFFFF","panneau":"#000000","texte":"#FFFFFF","accent":"#FF0000"}', 'nettement');
    bad('{"nom":"A","fond":"#808080","panneau":"#808080","texte":"#FFFFFF","accent":"#FF0000"}', 'nettement');
  });
  test('nouveautés', () {
    expect(news.first.$1, appVersion, reason: 'chaque version a ses nouveautés');
    for (final n in news) {
      expect(n.$2.length, inInclusiveRange(1, 6));
    }
    expect(newsSince(null, known: false), isEmpty, reason: 'première installation');
    expect(newsSince(null, known: true).map((n) => n.$1), ['1.3.2', '1.3.1', '1.3.0', '1.2.0', '1.1.0', '1.0.0', '0.11.0', '0.10.0', '0.9.8', '0.9.7', '0.9.6', '0.9.5', '0.9.2', '0.9.1', '0.9.0', '0.8.3', '0.8.2', '0.8.1', '0.8.0', '0.7.0', '0.6.0', '0.5.1', '0.5.0']);
    expect(newsSince('0.4.0', known: true).map((n) => n.$1), ['1.3.2', '1.3.1', '1.3.0', '1.2.0', '1.1.0', '1.0.0', '0.11.0', '0.10.0', '0.9.8', '0.9.7', '0.9.6', '0.9.5', '0.9.2', '0.9.1', '0.9.0', '0.8.3', '0.8.2', '0.8.1', '0.8.0', '0.7.0', '0.6.0', '0.5.1', '0.5.0', '0.4.2']);
    expect(newsSince(appVersion, known: true), isEmpty);
  });

  testWidgets('les menus déroulants se lisent dans tous les thèmes', (t) async {
    final before = C.look;
    for (final l in builtInLooks) {
      C.look = l;
      await t.pumpWidget(MaterialApp(
          key: ValueKey(l.id),
          theme: appTheme(),
          home: Scaffold(body: PopupMenuButton<int>(initialValue: 1, itemBuilder: (_) => const [PopupMenuItem(value: 1, child: Text('10 ans'))], child: const Text('ouvrir')))));
      await t.tap(find.text('ouvrir'));
      await t.pumpAndSettle();
      final ink = t.renderObject<RenderParagraph>(find.descendant(of: find.text('10 ans'), matching: find.byType(RichText))).text.style!.color!;
      final paper = t.widget<Material>(find.ancestor(of: find.text('10 ans'), matching: find.byType(Material)).first).color ?? C.wool;
      expect(contrast(ink, paper), greaterThan(4.5), reason: l.name);
      expect(contrast(ink, Color.alphaBlend(appTheme().highlightColor, paper)), greaterThan(4.5), reason: '${l.name}, ligne choisie');
    }
    C.look = before;
  });
}
