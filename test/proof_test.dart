import 'dart:io';

import 'package:filiation/gedcom/node.dart';
import 'package:filiation/i18n.dart';
import 'package:filiation/model/compare.dart';
import 'package:filiation/model/search.dart';
import 'package:filiation/model/tree.dart';
import 'package:filiation/report/report.dart';
import 'package:filiation/report/writers.dart';
import 'package:filiation/ui/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

FamilyTree tree(String cite, {String version = '5.5.1', String more = ''}) => FamilyTree(parseGedcom('0 HEAD\n1 GEDC\n2 VERS $version\n'
    '0 @A@ INDI\n1 NAME Jean /Roux/\n1 BIRT\n2 DATE 1850\n$cite\n1 DEAT Y\n0 @S@ SOUR\n1 TITL Registre de Cluny\n1 REPO @R@\n2 CALN 5 MI 12\n0 @R@ REPO\n1 NAME Archives de Saône-et-Loire\n$more\n0 TRLR'));
FamilyTree again(FamilyTree t) => FamilyTree(parseGedcom(writeGedcom(t.roots)));
Citation cited(FamilyTree t) => t.persons['A']!.birth!.citations.single;
const image = '0 @M@ OBJE\n1 FILE arbre - médias/acte.jpg';
const full = '2 SOUR @S@\n3 PAGE acte 4\n3 QUAY 3\n3 DATA\n4 DATE 1851\n4 TEXT ligne une\n5 CONT ligne deux Dubreuil\n3 OBJE @M@';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => isFrench = true);

  test('lecture : image, transcription, fiabilité, dépôt et cote', () {
    final t = tree(full, more: image), c = cited(t);
    expect((c.quality, c.quote, c.page), (3, 'ligne une\nligne deux Dubreuil', 'acte 4'));
    expect(t.mediaOf(c).single.file, 'arbre - médias/acte.jpg');
    expect(t.sources['S']!.where, 'Archives de Saône-et-Loire, 5 MI 12');
    expect(cited(tree('2 SOUR @S@\n3 QUAY 9')).quality, isNull);
    expect(cited(tree('2 SOUR Livre de raison\n3 TEXT né à Cluny')).quote, 'né à Cluny');
  });

  test('transcription : écrite, changée, retirée sans toucher au reste', () {
    FamilyTree write(FamilyTree t, String text) => again(t.edit((e) => writeQuote(e.rec('A').child('BIRT')!.child('SOUR')!, text)));
    expect(cited(write(tree('2 SOUR @S@'), 'un\ndeux')).quote, 'un\ndeux');
    expect(cited(write(tree('2 SOUR @S@\n3 TEXT ancien'), 'neuf')).quote, 'neuf');
    final gone = cited(write(tree(full, more: image), ''));
    expect(gone.quote, isNull);
    expect(gone.node.child('DATA')!.text('DATE'), '1851');
    expect(cited(write(write(tree('2 SOUR @S@'), 'un'), '')).node.children, isEmpty);
  });

  test('dépôt : réutilisé, créé, retiré', () {
    for (final version in ['5.5.1', '7.0']) {
      final t = tree('2 SOUR @S@', version: version, more: '0 @S2@ SOUR\n1 TITL Autre');
      final same = again(t.edit((e) => e.keptAt('S2', 'archives de saône-et-loire', '1 J 3')));
      expect(same.roots.where((r) => r.tag == 'REPO').length, 1);
      expect(same.sources['S2']!.where, 'Archives de Saône-et-Loire, 1 J 3');
      final other = again(t.edit((e) => e.keptAt('S2', 'Mairie de Cluny', '')));
      expect((other.sources['S2']!.where, other.sources['S']!.repository), ('Mairie de Cluny', 'Archives de Saône-et-Loire'));
      final alone = again(t.edit((e) => e.keptAt('S2', '', 'boîte 4')));
      expect((alone.sources['S2']!.repository, alone.sources['S2']!.callNumber), (null, 'boîte 4'));
      expect(again(t.edit((e) => e.keptAt('S', '', ''))).sources['S']!.where, isNull);
    }
  });

  test('filtre des sources imprécises et recherche dans les transcriptions', () {
    Set<String> loose(FamilyTree t) => {
          for (final q in SearchIndex(t).filter(PeopleFilter()..gaps.add(Gap.proof), lineOf: const {}, direct: (_) => true)) q.id
        };
    expect(loose(tree('2 SOUR @S@')), {'A'});
    expect(loose(tree('2 SOUR @S@\n3 PAGE 4')), isEmpty);
    expect(loose(tree('2 SOUR @S@\n3 OBJE @M@', more: image)), isEmpty);
    expect(SearchIndex(tree(full, more: image)).find('dubreuil').single.id, 'A');
  });

  test('fusion : la preuve complète une citation déjà présente', () {
    final bare = tree('2 SOUR @S@\n3 PAGE acte 4');
    for (final version in ['5.5.1', '7.0']) {
      final other = tree(full, version: version, more: version == '7.0' ? image.replaceAll(' - médias', '') : image);
      final x = again(bare.edit(Comparison(bare, other).applyTo)), c = cited(x);
      expect((c.quality, c.quote), (3, 'ligne une\nligne deux Dubreuil'));
      expect(p.basename(x.mediaOf(c).single.file), 'acte.jpg');
      expect(Comparison(x, other).isEmpty, isTrue, reason: version);
    }
  });

  test('rapport et export d’une branche', () {
    final t = tree(full, more: image), a = t.persons['A']!;
    final text = ReportBuilder(a, ReportOptions()).build(ReportKind.person).blocks.whereType<Para>().map((b) => b.plain).join('\n');
    expect(text, contains('Source : Registre de Cluny, Archives de Saône-et-Loire, 5 MI 12, acte 4 (acte original)'));
    expect(text, contains('ligne deux Dubreuil'));
    final part = again(partialTree(t, {a}, {}));
    expect(part.mediaOf(cited(part)), hasLength(1));
  });

  test('image copiée à côté de l’arbre, puis comptée et déplacée', () async {
    final dir = Directory.systemTemp.createTempSync('filiation preuve ');
    addTearDown(() => dir.deleteSync(recursive: true));
    final ged = File(p.join(dir.path, 'arbre.ged'))..writeAsStringSync(writeGedcom(tree('2 SOUR @S@\n3 OBJE\n4 FILE Z:/vieux/acte.jpg').roots));
    final scan = File(p.join(dir.path, 'ailleurs', 'acte.jpg'))
      ..parent.createSync()
      ..writeAsStringSync('x');
    final st = AppState(Prefs(File(p.join(dir.path, 'reglages.json'))));
    await st.open(ged.path);
    expect(st.mediaCount, (0, 1));
    expect(st.addMediaRoot(scan.parent.path), 1);
    st.writeMediaPaths();
    expect(st.tree.mediaOf(cited(st.tree)).single.file, 'ailleurs/acte.jpg');
    final links = await st.copyMedia([scan.path]);
    st.edit('image', (e) => e.rec('A').child('BIRT')!.child('SOUR')!.add('OBJE', '@${st.newMedia(e, links.values.single)}@'));
    final all = st.tree.mediaOf(cited(st.tree));
    expect(all.length, 2);
    expect(File(st.mediaPath(all.last)!).readAsStringSync(), 'x');
    await st.flush();
  });
}
