import 'dart:io';

import 'package:filiation/gedcom/date.dart';
import 'package:filiation/ui/forms.dart' show dateValue;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// La documentation suit le programme : liens vivants, boutons qui existent,
/// mêmes pages dans les deux langues.
void main() {
  final pages = [
    File('README.md'), File('CONTRIBUTING.md'), //
    for (final f in Directory('docs').listSync(recursive: true).whereType<File>()) if (f.path.endsWith('.md')) f
  ];
  // Comme GitHub : minuscules, sans ponctuation, tirets pour les espaces.
  String anchor(String title) => title.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}\s_-]', unicode: true), '').replaceAll(' ', '-');

  test('chaque lien et chaque image mènent quelque part', () {
    final lost = <String>[];
    for (final f in pages) {
      final text = f.readAsStringSync();
      for (final m in RegExp(r'\]\(([^)\s]+)\)|(?:href|src)="([^"]+)"').allMatches(text)) {
        final to = (m[1] ?? m[2])!;
        if (to.startsWith('http')) continue;
        final [path, ...rest] = to.split('#');
        final target = path.isEmpty ? f : File(p.normalize(p.join(f.parent.path, Uri.decodeComponent(path))));
        if (!target.existsSync()) {
          lost.add('${f.path} → $to');
        } else if (rest.isNotEmpty) {
          final t = target.readAsStringSync(), a = rest.single.contains('%') ? Uri.decodeComponent(rest.single) : rest.single;
          final known = {for (final h in RegExp(r'^#+ (.+)$', multiLine: true).allMatches(t)) anchor(h[1]!), for (final h in RegExp('<a id="([^"]+)"').allMatches(t)) h[1]!};
          if (!known.contains(a)) lost.add('${f.path} → $to');
        }
      }
    }
    expect(lost, isEmpty);
  });

  test('chaque page a sa traduction, et chaque image est utilisée', () {
    final pairs = <String, String>{};
    for (final (lang, other) in [('fr', 'en'), ('en', 'fr')]) {
      final dir = Directory('docs/guide/$lang');
      var all = '';
      for (final f in dir.listSync().whereType<File>()) {
        final text = f.readAsStringSync(), to = RegExp('\\]\\(\\.\\./$other/([^)]+)\\)').firstMatch(text)?[1];
        all += text;
        expect(to, isNotNull, reason: '${f.path} : lien vers l’autre langue');
        pairs['$lang/${p.basename(f.path)}'] = '$other/$to';
      }
      for (final i in Directory('${dir.path}/images').listSync()) {
        expect(all, contains('images/${p.basename(i.path)}'));
      }
    }
    for (final e in pairs.entries) {
      expect(pairs[e.value], e.key);
    }
  });

  test('chaque bouton cité existe dans le programme', () {
    String plain(String s) => s.replaceAll(r"\'", "'").replaceAll('’', "'").replaceAll(RegExp(r'[\u00A0\u202F]'), ' ');
    final code = plain([for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) if (f.path.endsWith('.dart')) f.readAsStringSync()].join('\n'));
    // Des mots du texte, pas des boutons.
    const words = {
      'fr': {'prouvé', 'probable', 'appuyé', 'sauvegardes', 'médias', 'Chemin de preuve', 'Déjà dans l\'arbre', 'Non trouvé', 'Partager', 'ou', 'sauf'},
      'en': {'proven', 'probable', 'supported', 'sauvegardes', 'médias', 'Proof chain', 'Already in the tree', 'Not found', 'Share', 'or', 'except'},
    };
    final lost = <String>[];
    for (final (lang, quote) in [('fr', r'«\s?([^»]+?)\s?»'), ('en', '“([^”]+)”')]) {
      for (final f in Directory('docs/guide/$lang').listSync().whereType<File>()) {
        for (final m in RegExp(quote).allMatches(plain(f.readAsStringSync()))) {
          final s = m[1]!.trim();
          if (!words[lang]!.contains(s) && !code.contains("'$s'")) lost.add('${p.basename(f.path)} : $s');
        }
      }
    }
    expect(lost, isEmpty);
  });

  test('les dates données en exemple se lisent', () {
    for (final (text, gedcom) in [
      ('12 mars 1874', '12 MAR 1874'), ('vers 1850', 'ABT 1850'), ('avant 1900', 'BEF 1900'), //
      ('12 March 1874', '12 MAR 1874'), ('about 1850', 'ABT 1850'), ('before 1900', 'BEF 1900'),
    ]) {
      expect(dateValue(text), gedcom);
    }
    expect(GedDate.parse(dateValue('3 brumaire an XII'))!.first!.gregorian.year, 1803);
  });
}
