import 'dart:convert';
import 'dart:io';

import 'package:filiation/i18n.dart';
import 'package:filiation/model/context.dart';
import 'package:filiation/model/travels.dart';
import 'package:filiation/ui/context_book.dart';
import 'package:flutter_test/flutter_test.dart';

import 'travels_test.dart' as travels;

const zones = {'59', '67', '68', '71', '2A', 'FR', 'BE', 'DE'};
Spot spot(String name, String zone) => Spot(name, 50, 3, zone);
Era era(String id, int a, int b, List<String> places, {bool country = false}) => Era(id: id, country: country, from: a, to: b, places: places, title: id);
History history(List<Era> l) => History(l, (z) => zones.contains(z) && z != 'BE' && z != 'DE');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => isFrench = true);
  final shipped = File('assets/contexte-historique.json').readAsStringSync();
  final all = {for (final l in File('assets/geo/departements.tsv').readAsLinesSync()) l.split('\t').first, 'BE'};

  test('la liste fournie est valide, traduite et sourcée', () {
    final (l, errors) = readEras(shipped, all);
    expect(errors, isEmpty);
    expect((l.where((e) => !e.country).length, l.where((e) => e.country).length), (48, 28));
    expect(l.every((e) => e.titleEn != null && webSource(e.source)), isTrue);
    final (again, _) = readEras(writeEras(l), all);
    expect(writeEras(again), writeEras(l));
  });

  test('pays à une date : la commune l’emporte sur le département', () {
    final h = history(readEras(shipped, all).$1);
    String? of(String n, String z, int y) => h.countryAt(spot(n, z), y)?.title;
    expect(of('Lille', '59', 1660), 'Pays-Bas espagnols');
    expect(of('Lille', '59', 1670), isNull);
    expect(of('Solesmes', '59', 1670), 'Pays-Bas espagnols');
    expect(of('Mulhouse', '68', 1600), startsWith('République de Mulhouse'));
    expect(of('Colmar', '68', 1600), 'Saint-Empire romain germanique');
    expect(of('Metz', '57', 1900), 'Empire allemand');
    expect(of('Metz', '57', 1919), isNull);
    expect(of('Tournai', 'BE', 1800), 'France (départements réunis)');
    expect(of('Grasse', '06', 1750), isNull, reason: 'Grasse était en Provence');
    expect(of('NICE', '06', 1750), 'États de Savoie');
  });

  test('un événement de France ne touche pas un lieu alors étranger', () {
    final h = history([era('FR', 1900, 1900, ['FR']), era('empire', 1871, 1918, ['67'], country: true), era('partout', 1900, 1900, ['*']), era('ville', 1900, 1900, ['59:Lille']), era('belge', 1900, 1900, ['BE'])]);
    List<String> at(String n, String z) => [for (final (e, k) in h.of(1900, [spot(n, z)])) if (k > 0) e.id];
    expect(at('Strasbourg', '67'), ['partout']);
    expect(at('Roubaix', '59'), unorderedEquals(['FR', 'partout']));
    expect(at('Lille', '59'), unorderedEquals(['FR', 'partout', 'ville']));
    expect(at('Mons', 'BE'), unorderedEquals(['partout', 'belge']));
    expect(h.of(1901, [spot('Lille', '59')]), isEmpty);
    expect(h.of(1900, [spot('Lille', '59'), spot('Lille', '59'), spot('Mons', 'BE')]).first.$2, 3);
  });

  test('vécu : au bon endroit, à l’année la plus sûre', () {
    final t = Travels(travels.tree('0 @I1@ INDI\n1 NAME Jean /Test/\n${travels.ev('BIRT', '1800', 'Cluny')}${travels.ev('RESI', '1830', 'Lille')}${travels.ev('DEAT', '1840', 'Lille')}'), travels.locate);
    final h = history([era('a', 1825, 1832, ['59']), era('b', 1805, 1805, ['59']), era('c', 1700, 1900, ['71']), era('d', 1841, 1850, ['*'])]);
    final l = h.lived(t, t.tree.persons['I1']!, 10);
    expect([for (final x in l) (x.era.id, x.year, x.at.sure)], [('c', 1800, Sure.proven), ('a', 1825, Sure.probable)]);
  });

  group('lecture d’un fichier', () {
    String file(List<Object?> l, {Object? format = 'filiation-contexte', Object? version = 1}) => jsonEncode({'format': format, 'version': version, 'entrees': l});
    final good = {'id': 'a', 'debut': 1800, 'titre': 'Un', 'lieux': ['59']};
    List<String> errors(String s) {
      final (l, e) = readEras(s, zones);
      if (e.isNotEmpty) expect(l, isEmpty);
      return e;
    }

    test('valeurs par défaut et codes normalisés', () {
      final (l, e) = readEras(file([good, {'type': 'pays', 'debut': 1, 'fin': 2, 'titre': ' X ', 'lieux': ['*', 'be', '59: Solesmes']}]), zones);
      expect(e, isEmpty);
      expect((l[0].from, l[0].to, l[0].country), (1800, 1800, false));
      expect((l[1].title, l[1].places.join('|'), l[1].id.isNotEmpty), ('X', '*|BE|59:Solesmes', true));
    });
    test('tout est refusé, chaque faute est dite', () {
      expect(errors('{'), hasLength(1));
      expect(errors('[]'), hasLength(1));
      expect(errors(file([good], format: 'x')), hasLength(1));
      expect(errors(file([good], version: 2)), hasLength(1));
      final e = errors(file([
        good,
        {...good},
        {...good, 'id': 'b', 'fin': 1700},
        {...good, 'id': 'c', 'lieux': ['99', '59:', 12]},
        {...good, 'id': 'd', 'debut': '1800'},
        {...good, 'id': 'e', 'source': 'javascript:alert(1)'},
        {...good, 'id': 'f', 'source': 'file:///etc/passwd'},
        {...good, 'id': 'g', 'titre': ' ', 'type': 'autre'},
        'texte',
        {...good, 'id': 'h', 'lieux': []},
      ]));
      expect(e, hasLength(12));
      expect(e.first, 'Entrée 2 (Un) : l’identifiant « a » est déjà pris.');
    });
    test('fusion par identifiant', () {
      final l = mergeEras([era('a', 1, 1, ['*']), era('b', 2, 2, ['*'])], [era('b', 9, 9, ['*']), era('c', 3, 3, ['*'])]);
      expect([for (final e in l) (e.id, e.from)], [('a', 1), ('b', 9), ('c', 3)]);
    });
  });

  test('la liste modifiée se garde, s’annule et se restaure', () async {
    final dir = Directory.systemTemp.createTempSync('filiation');
    addTearDown(() => dir.deleteSync(recursive: true));
    final prefs = File('${dir.path}/reglages.json');
    final b = ContextBook(prefs);
    await b.load(all);
    final n = b.eras.length;
    b.set(b.eras.sublist(1), 'retrait');
    expect(b.isOriginal, isFalse);
    final again = ContextBook(prefs);
    await again.load(all);
    expect(again.eras.length, n - 1);
    b.undo();
    expect((b.eras.length, b.isOriginal, b.undoLabel), (n, true, null));
    b.file!.writeAsStringSync('abîmé');
    final broken = ContextBook(prefs);
    await broken.load(all);
    expect((broken.eras.length, broken.problem != null), (n, true));
    expect(File('${b.file!.path}.illisible').readAsStringSync(), 'abîmé');
  });

  test('modifier en anglais ne touche pas au français', () {
    const e = Era(id: 'a', from: 1, to: 1, places: ['*'], title: 'Grand hiver', titleEn: 'Great Frost', text: 'Froid', textEn: 'Cold');
    isFrench = false;
    final x = e.rewrite(country: false, from: 1, to: 1, places: ['*'], source: '', title: 'Big Frost', text: 'Cold');
    expect(x.title, 'Big Frost');
    isFrench = true;
    expect((x.title, x.text), ('Grand hiver', 'Froid'));
  });
}
