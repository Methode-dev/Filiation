import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/gazetteer.dart';
import 'package:filiation/model/kinship.dart';
import 'package:filiation/model/layout.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/report/report.dart';
import 'package:filiation/report/writers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  isFrench = true;
  final out = Platform.environment['SHOTS'];
  final t = FamilyTree(parseGedcom(File('assets/exemple.ged').readAsStringSync()));
  final root = defaultRoot(t)!;

  for (final k in ReportKind.values) {
    test('rapport ${k.name}, tous formats', () async {
      final r = ReportBuilder(root, ReportOptions(generations: 5)).build(k);
      expect(r.blocks, isNotEmpty);
      for (final f in ReportFormat.values) {
        if (f == ReportFormat.csv && !r.hasGrid) continue;
        final b = await writeReport(r, f);
        expect(b.length, greaterThan(40), reason: f.name);
        if (f == ReportFormat.pdf) expect(ascii.decode(b.sublist(0, 5)), '%PDF-');
        if (f == ReportFormat.docx) {
          final z = ZipDecoder().decodeBytes(b);
          for (final e in z.files.where((e) => e.name.endsWith('.xml') || e.name.endsWith('.rels'))) {
            XmlDocument.parse(utf8.decode(e.content as List<int>));
          }
        }
        if (out != null) File('$out/rapport-${k.name}.${f.name}').writeAsBytesSync(b);
      }
    });
  }

  test('une génération de plus ajoute des ancêtres', () {
    int n(int g) => ReportBuilder(root, ReportOptions(generations: g)).build(ReportKind.ahnentafel).blocks.length;
    expect(n(3) < n(4) && n(4) < n(6) && n(6) <= n(0), isTrue);
  });

  test('vivants masqués dans les rapports et le GEDCOM', () {
    final living = t.persons.values.where((p) => p.maybeLiving).toList();
    expect(living, isNotEmpty);
    for (final k in ReportKind.values) {
      final r = ReportBuilder(root, ReportOptions(generations: 0, scope: Scope.everyone, hideLiving: true)).build(k);
      final all = r.title + r.subtitle + r.blocks.map((b) => switch (b) { Heading() => b.text, Para() => b.plain, Grid() => b.rows.expand((x) => x).join(' '), Picture() => b.caption }).join('\n');
      for (final p in living) {
        // Un ancêtre mort peut porter un nom qui contient celui-ci : on ne contrôle que les noms uniques.
        if (t.persons.values.where((q) => q.name.contains(p.name)).length == 1) expect(all, isNot(contains(p.name)), reason: '${k.name} : ${p.name}');
      }
    }
    final g = writeGedcom(partialTree(t, t.persons.values.toSet(), living.toSet()).roots);
    for (final p in living) {
      expect(g, isNot(contains('${p.given} /')), reason: p.name, skip: t.persons.values.any((q) => !q.maybeLiving && q.given == p.given));
    }
  });

  test('branche seule', () {
    final keep = ancestorsWithin(root, 3);
    final b = FamilyTree(parseGedcom(writeGedcom(partialTree(t, keep, {}).roots)));
    expect(b.persons.length, keep.length);
    expect(b.persons[root.id]!.parents.length, 2);
  });

  test('lieux', () {
    final g = Gazetteer.parse(File('assets/geo/lieux.tsv.gz').readAsBytesSync(), File('assets/geo/departements.tsv').readAsStringSync());
    void near(String s, double lat, double lon) {
      final x = g.locate(s);
      expect(x, isNotNull, reason: s);
      expect((x!.lat - lat).abs() + (x.lon - lon).abs() < .3, isTrue, reason: '$s ${x.lat} ${x.lon}');
    }

    near('Tourcoing, 59, Nord, France', 50.72, 3.16);
    near('Cluny, 71', 46.43, 4.66);
    near('Saint-Denis, 93200, Seine-Saint-Denis, France', 48.94, 2.36);
    near('Bruxelles, Belgique', 50.85, 4.35);
    near('Solutré, 71', 46.30, 4.72);
    near('Lille Saint Maurice, 59', 50.63, 3.06);
    expect(g.locate('Griesheim, 67'), isNull, reason: 'deux communes possibles');
    expect(g.locate('Lieu qui n’existe pas'), isNull);
  });
}
