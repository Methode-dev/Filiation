import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:archive/archive.dart';
import 'package:filiation/assistant/server.dart';
import 'package:filiation/assistant/tools.dart';
import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/proof.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/report/chain.dart';
import 'package:filiation/report/masked.dart' show discretion;
import 'package:filiation/report/picture.dart';
import 'package:filiation/report/print_tree.dart';
import 'package:filiation/report/report.dart';
import 'package:filiation/report/writers.dart';
import 'package:filiation/ui/state.dart';
import 'package:filiation/video/film.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' as screens;

/// Un arbre piégé : tout ce qui touche une personne peut-être en vie porte un
/// mot qui commence par « Viv » et n'existe nulle part ailleurs.
final int _now = DateTime.now().year;
final trap = '''
0 HEAD
1 GEDC
2 VERS 5.5.1
1 CHAR UTF-8
1 FILE Vivfichier.ged
1 NOTE Arbre de Vivnoteentete
1 SUBM @U1@
0 @U1@ SUBM
1 NAME Vivauteur /Tracepoix/
1 ADDR 3 rue Vivadresse
0 @R1@ INDI
1 NAME Vivracine Marie /Tracepoix/
1 SEX F
1 BIRT
2 DATE 12 MAR ${_now - 40}
2 PLAC Vivnaissance, 71
1 OCCU Vivmetier
1 NOTE Vivnote
1 OBJE
2 FILE Vivphoto.jpg
2 TITL Vivtitre
1 SOUR @S9@
1 FAMC @F1@
0 @A1@ INDI
1 NAME Ancien /Tracepoix/
1 SEX M
1 BIRT
2 DATE 4 MAY 1930
2 PLAC Cluny, 71
1 DEAT
2 DATE 9 JUN 1999
2 PLAC Tournus, 71
1 BURI
2 DATE 12 JUN 1999
2 _ASSO Vivtemoin Ducret
3 RELA Témoin
2 ASSO @R1@
3 RELA Témoin
3 NOTE Vivliaison
1 NOTE Recherches menées avec sa fille Vivracine Marie Tracepoix, puis TRACEPOIX Vivracine.
1 OBJE
2 FILE photos/Vivracine Tracepoix et son père.jpg
2 TITL Ancien et Vivracine Tracepoix
1 FAMS @F1@
1 FAMC @F2@
2 _PROOF @S1@
3 _PARE @B1@
3 _ROLE PROVES
3 TEXT fils de Basile, déclaré devant Vivracine Tracepoix
3 _BY Vivdeclarant
0 @A2@ INDI
1 NAME Vivepouse /Dumoulin/
1 SEX F
1 FAMS @F1@
0 @B1@ INDI
1 NAME Basile /Tracepoix/
1 SEX M
1 BIRT
2 DATE 1895
2 SOUR @S1@
3 PAGE acte 3
3 DATA
4 TEXT Copie remise à Vivracine Tracepoix
1 FAMS @F2@
0 @B2@ INDI
1 NAME Blanche /Perrin/
1 SEX F
1 BIRT
2 DATE 1900
1 DEAT
2 DATE 1980
1 FAMS @F2@
0 @C1@ INDI
1 NAME Vivcadette /Tracepoix/
1 SEX F
1 FAMC @F2@
0 @C2@ INDI
1 NAME Vivmari /Lenoble/
1 SEX M
1 FAMS @F3@
0 @C3@ INDI
1 NAME Vivmere /Lenoble/
1 SEX F
1 FAMS @F3@
0 @C4@ INDI
1 NAME Vivenfant /Lenoble/
1 BIRT
2 DATE ${_now - 60}
1 FAMC @F3@
0 @D1@ INDI
1 NAME Vivseul /Isolin/
0 @D2@ INDI
1 NAME Vivapres /Isolin/
1 BIRT
2 DATE AFT 1890
0 @E1@ INDI
1 NAME Lointain /Vieillard/
1 FAMS @F4@
0 @E2@ INDI
1 NAME Jadis /Vieillard/
1 BIRT
2 DATE 1850
2 ASSO @E3@
3 RELA Parrain
1 FAMC @F4@
0 @E3@ INDI
1 NAME Parrain /Dautrefois/
0 @F1@ FAM
1 HUSB @A1@
1 WIFE @A2@
1 CHIL @R1@
1 MARR
2 DATE ${_now - 45}
2 PLAC Vivnoce, 71
0 @F2@ FAM
1 HUSB @B1@
1 WIFE @B2@
1 CHIL @A1@
1 CHIL @C1@
0 @F3@ FAM
1 HUSB @C2@
1 WIFE @C3@
1 CHIL @C4@
0 @F4@ FAM
1 HUSB @E1@
1 CHIL @E2@
0 @S1@ SOUR
1 TITL Registre communiqué par Vivracine Tracepoix
1 _REGI
2 _COMM Cluny, 71
2 _READ 1-4
3 TYPE FULL
3 _BY Vivdeclarant
0 @S9@ SOUR
1 TITL Livret Vivlivret
0 @S8@ SOUR
1 TITL Carnet de Vivracine Tracepoix
0 @X1@ _HIST
1 NOTE Vivinconnu
0 TRLR
''';

/// Aucun mot piégé. Dit lesquels ont fui, et autour de quoi.
void clean(String text, String where) {
  final m = [for (final x in RegExp(r'.{0,24}Viv[a-zé]+.{0,12}', caseSensitive: false).allMatches(text.replaceAll('\n', ' '))) if (RegExp(r'viv(?!re|ant|e\b|es\b)[a-z]+', caseSensitive: false).hasMatch(x[0]!)) x[0]!];
  expect(m, isEmpty, reason: where);
}

String words(Report r) => [
      r.title, r.subtitle,
      for (final b in r.blocks) switch (b) { Grid() => [b.head, ...b.rows].expand((x) => x).join(' | '), Picture() => '${b.caption} ${b.path}', Heading() => b.text, Para() => b.plain }
    ].join('\n');

void main() {
  setUp(() => isFrench = true);
  FamilyTree tree() => FamilyTree(parseGedcom(trap));
  const living = {'R1', 'A2', 'C1', 'C2', 'C3', 'C4', 'D1', 'D2'};

  test('la règle : qui peut être en vie', () {
    final t = tree();
    expect({for (final p in t.persons.values) if (p.maybeLiving) p.id}, living);
  });

  test('GEDCOM : tout l’arbre, une branche sans vivant', () {
    final t = tree(), all = t.persons.values.toSet();
    final g = writeGedcom(partialTree(t, all, hideLiving: true).roots);
    clean(g, 'GEDCOM');
    for (final kept in ['Ancien', 'Basile', 'acte 3', '4 MAY 1930', 'Cluny, 71', 'Lointain', 'Jadis', 'Dautrefois', 'Registre communiqué', '_PROOF']) {
      expect(g, contains(kept));
    }
    clean(writeGedcom(partialTree(t, {t.persons['B1']!, t.persons['B2']!, t.persons['A1']!}, hideLiving: true).roots), 'GEDCOM d’une branche');
    // Relu, l'export ne fait pas passer un vivant pour mort.
    final again = FamilyTree(parseGedcom(g));
    expect(again.persons['R1']!.maybeLiving, isTrue);
    // Sans masquage, rien ne change.
    expect(writeGedcom(partialTree(t, all).roots), contains('Vivracine'));
  });

  test('rapports : chaque sorte, dans chaque format', () async {
    final t = tree();
    for (final id in ['R1', 'A1', 'B1', 'C4', 'D1']) {
      for (final k in ReportKind.values) {
        for (final s in Scope.values) {
          final r = ReportBuilder(t.persons[id]!, ReportOptions(generations: 0, scope: s, hideLiving: true), portrait: (p) => p.media.firstOrNull?.file).build(k);
          clean(words(r), '${k.name} de $id, ${s.name}');
        }
      }
    }
    final r = ReportBuilder(t.persons['B1']!, ReportOptions(generations: 0, scope: Scope.everyone, hideLiving: true)).build(ReportKind.person);
    expect(words(r), contains('acte 3'));
    for (final f in [ReportFormat.html, ReportFormat.md, ReportFormat.txt]) {
      clean(utf8.decode(await writeReport(r, f)), f.name);
    }
    for (final f in ZipDecoder().decodeBytes(await writeReport(r, ReportFormat.docx))) {
      if (f.isFile && !f.name.startsWith('word/media')) clean('${f.name} ${utf8.decode(f.content as List<int>, allowMalformed: true)}', 'docx ${f.name}');
    }
    clean(utf8.decode(await writeReport(peopleTable(t.persons.values, const {}, hideLiving: true), ReportFormat.csv)), 'tableur');
  });

  test('impression : textes et titre', () {
    final t = tree(), fonts = PrintFonts([for (final n in ['AlegreyaSans-Regular', 'AlegreyaSans-Bold', 'AlfaSlabOne']) File('assets/fonts/$n.ttf').readAsBytesSync()]);
    for (final id in ['R1', 'A1', 'B1', 'C2']) {
      for (final k in PrintKind.values) {
        final plan = PrintPlan(t.persons[id]!, PrintRequest()
          ..kind = k
          ..hideLiving = true, fonts);
        final text = plan.marks.whereType<Label>().map((l) => l.text).join('\n');
        clean(text, 'impression ${k.name} de $id');
        expect(text, isNot(contains('${_now - 45}')), reason: 'mariage d’une personne en vie');
      }
    }
  });

  test('chemin de preuve', () {
    final t = tree(), all = Proofs.of(t);
    for (final (a, b) in [('A1', 'B1'), ('R1', 'B1'), ('R1', 'A2')]) {
      final from = t.persons[a]!, way = all.paths(from, t.persons[b]!).first;
      clean(words(chainReport(all, way, from, (m) => m.file, hideLiving: true)), 'chemin de $a à $b');
    }
  });

  test('la règle, cas par cas', () {
    bool alive(String facts, [String more = '']) => FamilyTree(parseGedcom('0 HEAD\n0 @X@ INDI\n1 NAME A /B/\n$facts\n$more\n0 TRLR\n')).persons['X']!.maybeLiving;
    String born(int y) => '1 BIRT\n2 DATE $y';
    expect((alive(born(_now - 109)), alive(born(_now - 110))), (true, false));
    expect(alive('${born(_now - 30)}\n1 DEAT Y'), isFalse);
    expect(alive('1 SEX U'), isTrue, reason: 'aucune date');
    expect(alive('1 RESI\n2 DATE 1850'), isFalse, reason: 'vécu en 1850');
    expect(alive('1 BIRT\n2 DATE BET 1890 AND ${_now - 90}'), isTrue, reason: 'la date la plus tardive compte');
    expect(alive('1 BIRT\n2 DATE AFT 1750'), isFalse);
    String wed(int y) => '0 @F@ FAM\n1 HUSB @X@\n1 MARR\n2 DATE $y';
    expect((alive('1 FAMS @F@', wed(_now - 97)), alive('1 FAMS @F@', wed(_now - 98))), (true, false), reason: 'douze ans au moins au mariage');
    String child(int y) => '0 @F@ FAM\n1 WIFE @X@\n1 CHIL @C@\n0 @C@ INDI\n1 NAME C /B/\n1 BIRT\n2 DATE $y';
    expect((alive('1 SEX F', child(_now - 97)), alive('1 SEX F', child(_now - 98))), (true, false));
    String mother(int y) => '0 @F@ FAM\n1 WIFE @M@\n1 CHIL @X@\n0 @M@ INDI\n1 NAME M /B/\n1 SEX F\n1 BIRT\n2 DATE $y';
    expect((alive('1 SEX F', mother(_now - 159)), alive('1 SEX F', mother(_now - 160))), (true, false), reason: 'mère jusqu’à cinquante ans');
    // Une boucle de parenté ne vieillit personne.
    const loop = '0 @F@ FAM\n1 HUSB @X@\n1 CHIL @Y@\n0 @G@ FAM\n1 HUSB @Y@\n1 CHIL @X@\n1 MARR\n2 DATE';
    expect(alive('1 SEX M', '$loop ${_now - 20}\n0 @Y@ INDI\n1 NAME D /B/'), isTrue);
  });

  test('textes libres : le nom d’un vivant, pas celui d’un homonyme', () {
    final t = FamilyTree(parseGedcom('0 HEAD\n0 @A@ INDI\n1 NAME Jean Paul /Le Roy/\n1 BIRT\n2 DATE ${_now - 30}\n0 @B@ INDI\n1 NAME Luc /Morel/\n1 BIRT\n2 DATE ${_now - 30}\n0 @C@ INDI\n1 NAME Luc /Morel/\n1 BIRT\n2 DATE 1800\n0 TRLR'));
    final d = discretion(t);
    const x = '[personne en vie]';
    expect(d('Merci à Jean Paul Le Roy, à LE ROY Jean-Paul et à Jean Le Roy.'), 'Merci à $x, à $x et à $x.');
    expect(d('Luc Morel, Jeanne Le Royer, Paul Le Roy'), 'Luc Morel, Jeanne Le Royer, Paul Le Roy');
  });

  test('photos d’un rapport : rien de caché, bien tournées', () {
    final tiff = [0x49, 0x49, 42, 0, 8, 0, 0, 0, 1, 0, 0x12, 1, 3, 0, 1, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0, ...utf8.encode('Vivgps')];
    List<int> part(int m, List<int> d) => [0xFF, m, (d.length + 2) >> 8, (d.length + 2) & 255, ...d];
    final body = [...part(0xDB, [1, 2, 3]), 0xFF, 0xDA, 0, 2, 9, 9, 0xFF, 0xD9];
    final jpeg = Uint8List.fromList([0xFF, 0xD8, ...part(0xE0, utf8.encode('JFIF')), ...part(0xE1, [...utf8.encode('Exif'), 0, 0, ...tiff]), ...part(0xE1, utf8.encode('http://ns.adobe.com/xap Vivxmp')), ...part(0xFE, utf8.encode('Vivcommentaire')), ...body]);
    final out = plainPicture(jpeg);
    clean(latin1.decode(out), 'jpeg');
    expect(out.sublist(out.length - body.length), body);
    // L'orientation reste : six, « à tourner d'un quart ».
    expect(out.sublist(2, 38), [0xFF, 0xE1, 0, 34, ...utf8.encode('Exif'), 0, 0, 0x4D, 0x4D, 0, 42, 0, 0, 0, 8, 0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0, 0, 0, 0, 0]);
    expect(plainPicture(out), out);
    final png = File('assets/icone.png').existsSync() ? File('assets/icone.png').readAsBytesSync() : base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
    final text = utf8.encode('Auteur\u0000Vivpng'), fat = Uint8List.fromList([...png.sublist(0, 33), 0, 0, 0, text.length, ...utf8.encode('tEXt'), ...text, 0, 0, 0, 0, ...png.sublist(33)]);
    expect(latin1.decode(plainPicture(fat)).contains('Vivpng'), isFalse);
  });

  testWidgets('vidéo : ni trace, ni titre, ni légende', (t) async {
    final st = await screens.start(t, const Size(1440, 900), open: false);
    final dir = Directory.systemTemp.createTempSync('filiation-film'), f = File('${dir.path}/arbre.ged')..writeAsStringSync(trap);
    addTearDown(() => dir.deleteSync(recursive: true));
    await t.runAsync(() => st.open(f.path));
    for (final id in ['R1', 'A1', 'C4']) {
      st.center(st.tree.persons[id]!);
      final m = Film(st);
      await t.runAsync(m.prepare);
      clean([m.title, m.note ?? '', for (final c in m.captions) c.title, ...m.lineNames, for (final e in m.trip.travels.of.entries) '${e.key.name} ${e.value.map((x) => x.spot.name)}'].join('\n'), 'vidéo depuis $id');
      m.dispose();
    }
  });

  test('réseau : une adresse, aucune donnée, et rien sans réseau', () async {
    // Un nouvel accès au réseau doit être décrit dans docs/VIE-PRIVEE.md, puis ajouté ici.
    final uses = {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (RegExp(r'\b(HttpClient\(|HttpServer\.bind|Socket\.connect|RawSocket|WebSocket|NetworkImage|Image\.network|package:http)').hasMatch(f.readAsStringSync())) f.path.replaceAll('\\', '/')
    };
    expect(uses, {'lib/update.dart', 'lib/assistant/server.dart'});
    expect(File('lib/assistant/server.dart').readAsStringSync(), contains('InternetAddress.loopbackIPv4'));

    final asked = <Uri>[], dir = Directory.systemTemp.createTempSync('filiation-reseau');
    addTearDown(() => dir.deleteSync(recursive: true));
    await HttpOverrides.runWithHttpOverrides(() async {
      final st = AppState(Prefs(File('${dir.path}/reglages.json')));
      isFrench = true;
      final f = File('${dir.path}/arbre.ged')..writeAsStringSync(trap);
      await st.open(f.path);
      st.edit('note', (e) => e.rec('A1').add('NOTE', 'Ajout'));
      await st.flush();
      expect(st.status, SaveStatus.saved);
      expect(asked, isEmpty, reason: 'ouvrir, modifier et enregistrer ne demandent rien');
      expect(await st.updater.check(), isNull, reason: 'sans réseau, aucune erreur');
    }, _NoNetwork(asked));
    expect(asked.map((u) => u.host), ['api.github.com']);
    expect(asked.single.hasQuery, isFalse);
  });

  group('assistant', () {
    late Directory dir;
    late AppState st;
    late Tools tools;
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('filiation-vivants');
      st = AppState(Prefs(File('${dir.path}/reglages.json')));
      isFrench = true;
      final f = File('${dir.path}/arbre.ged')..writeAsStringSync(trap);
      await st.open(f.path);
      st.center(st.tree.persons['A1']!);
      tools = Tools(st.assistant);
    });
    tearDown(() async {
      await st.flush();
      dir.deleteSync(recursive: true);
    });

    Future<String> ask(String name, Map<String, dynamic> args) async {
      try {
        final r = await tools.run(name, {...args}, 'essai');
        return r is ImageAnswer ? r.text : jsonEncode(r);
      } on ToolError catch (e) {
        return 'ERREUR ${e.message}';
      }
    }

    /// De quoi remplir chaque champ de chaque outil, avec les numéros de l'arbre.
    List<Map<String, dynamic>> calls(Map<String, dynamic> schema, String person, String other, String family) {
      final props = (schema['properties'] as Map).cast<String, Map<String, dynamic>>();
      final need = {...(schema['required'] as List? ?? const []).cast<String>()};
      Object value(String k, Map<String, dynamic> p) {
        if (p['enum'] case final List l) return l.first as Object;
        return switch (p['type']) {
          'integer' => p['minimum'] as int,
          'boolean' => true,
          'array' => switch ((p['items'] as Map).cast<String, dynamic>()) {
              {'type': 'object'} && final m => [calls(m, person, other, family).last],
              {'enum': final List l} => [l.first],
              _ => [k.endsWith('ids') || k == 'distinct_from' ? other : 'Tracepoix']
            },
          'object' => calls(p, person, other, family).last,
          _ => switch (k) {
              'person_id' || 'keep_id' => person,
              'other_id' || 'relative_id' || 'parent_id' || 'drop_id' || 'witness_id' || 'other_parent_id' => other,
              'family_id' => family,
              'source_id' || 'register_id' => 'S1',
              'fact_id' => 'BIRT#1',
              'url' => 'https://example.org/1',
              'date' || 'birth_date' || 'death_date' || 'marriage_date' || 'born' => '1901',
              'given' => 'Ancien', 'surname' => 'Tracepoix', 'query' => 'tracepoix', _ => 'Essai'
            }
        };
      }

      final base = {for (final k in need) if (props[k] != null) k: value(k, props[k]!)};
      return [
        base,
        for (final e in props.entries)
          if (!need.contains(e.key)) ...[
            for (final v in e.value['enum'] as List? ?? [value(e.key, e.value)]) {...base, e.key: v},
            for (final v in e.value['enum'] as List? ?? const []) if (props['person_id'] != null) {...base, 'person_id': person, e.key: v},
          ],
        {...base, for (final e in props.entries) if (!const {'family_id', 'distinct_from'}.contains(e.key)) e.key: value(e.key, e.value)},
      ];
    }

    test('chaque outil, chaque champ, erreurs comprises', () async {
      var n = 0, fine = 0;
      final leaks = <String, String>{};
      for (final t in toolList) {
        for (final (p, o, f) in [('A1', 'B1', 'F2'), ('R1', 'A1', 'F1'), ('A1', 'R1', 'F1'), ('B1', 'C1', 'F2'), ('C2', 'C3', 'F3'), ('D1', 'B2', 'F4'), ('B1', 'A2', 'F1')]) {
          for (final args in calls(t['inputSchema'] as Map<String, dynamic>, p, o, f)) {
            final r = await ask(t['name'] as String, args);
            n++;
            if (!r.startsWith('ERREUR')) fine++;
            try {
              clean(r, '');
            } on TestFailure catch (e) {
              leaks['${t['name']}'] ??= '$args : ${'$e'.split('\n')[1]}';
            }
          }
        }
      }
      expect(n, greaterThan(1000));
      expect(fine, greaterThan(300));
      expect(leaks, isEmpty);
      for (final q in ['vivracine', 'vivseul', 'vivnoce', 'vivtemoin', 'vivadresse']) {
        expect(jsonDecode(await ask('search_people', {'query': q}))['total'], 0, reason: q);
      }
    });
  });
}

class _NoNetwork extends HttpOverrides {
  final List<Uri> asked;
  _NoNetwork(this.asked);
  @override
  HttpClient createHttpClient(SecurityContext? context) => super.createHttpClient(context)
    ..connectionFactory = (url, _, __) {
      asked.add(url);
      throw const SocketException('pas de réseau');
    };
}
