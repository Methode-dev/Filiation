import 'dart:io';

import 'package:filiation/import/sqlite.dart';
import 'package:flutter_test/flutter_test.dart';

import 'heredis_sample.dart';

/// Compare le lecteur au vrai SQLite, là où il est installé.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('filiation-sqlite'));
  tearDown(() => dir.deleteSync(recursive: true));

  void make(String file, String sql) {
    File('${dir.path}/s.sql').writeAsStringSync(sql);
    final r = Process.runSync('sqlite3', [file, '.read ${dir.path}/s.sql']);
    expect('${r.stderr}', isEmpty);
  }

  for (final (page, encoding) in [(512, 'UTF-8'), (4096, 'UTF-8'), (1024, 'UTF-16le'), (65536, 'UTF-16be')]) {
    test('pages de $page, $encoding', () {
      final file = '${dir.path}/a.db';
      make(file, '''
PRAGMA page_size=$page; PRAGMA encoding='$encoding';
CREATE TABLE "Gens" ("CodeID" INTEGER PRIMARY KEY, -- la clé, avec une virgule
  Nom TEXT DEFAULT 'a,b)', Taille REAL, Grand integer, Vide TEXT, Image BLOB, CHECK (Grand > -9e18), UNIQUE (Nom));
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<3000)
INSERT INTO Gens SELECT i*3, 'Élise 🌳 '||i||CASE WHEN i%50=0 THEN hex(zeroblob(i*2)) ELSE '' END, i/4.0,
  CASE i%7 WHEN 0 THEN 0 WHEN 1 THEN 1 WHEN 2 THEN -5 WHEN 3 THEN 40000 WHEN 4 THEN -8000000 WHEN 5 THEN 5000000000 ELSE -9000000000000000 END, NULL, zeroblob(3) FROM n;
DELETE FROM Gens WHERE CodeID % 11 = 0;
ALTER TABLE Gens ADD COLUMN Ajout TEXT;
CREATE TABLE Autre (Lui integer, Elle integer, PRIMARY KEY (Lui, Elle));
INSERT INTO Autre VALUES (7, 8);
CREATE TABLE Cle (a TEXT, b INTEGER, PRIMARY KEY(b));
INSERT INTO Cle VALUES ('x', 42);
''');
      final db = Sqlite.open(File(file));
      final want = '${Process.runSync('sqlite3', ['-separator', '|', file, 'SELECT CodeID, length(Nom), Nom, Taille, Grand FROM Gens ORDER BY CodeID']).stdout}'.trim().split('\n');
      final got = [for (final r in db.rows('gens')) '${r['codeid']}|${r.text('Nom')!.runes.length}|${r['Nom']}|${r.number('Taille')}|${r['Grand']}'];
      expect(got.length, greaterThan(2500));
      expect(got, want);
      expect(db.rows('Gens').first['Ajout'], isNull);
      expect(db.rows('Autre').single['Elle'], 8);
      expect(db.rows('Autre').single.ref('Lui'), 7);
      expect(db.rows('Cle').single['b'], 42);
      expect(db.rows('Absente'), isEmpty);
      expect(db.rows('Gens', ['Nom']).first['Taille'], isNull);
      db.close();
    }, skip: !hasSqlite);
  }

  test('fichier abîmé : une erreur, jamais une boucle', () {
    final file = File('${dir.path}/b.db');
    make(file.path, "CREATE TABLE t(a TEXT); WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<2000) INSERT INTO t SELECT hex(zeroblob(40)) FROM n;");
    final good = file.readAsBytesSync();
    for (var k = 0; k < 300; k++) {
      final b = [...good];
      for (var j = 0; j < 20; j++) {
        b[100 + (k * 7919 + j * 104729) % (b.length - 100)] = (k * 31 + j * 17) % 256;
      }
      file.writeAsBytesSync(b);
      try {
        final db = Sqlite.open(file);
        try {
          db.rows('t').length;
        } finally {
          db.close();
        }
      } on SqliteException {
        // attendu
      } on RangeError {
        // attendu
      }
    }
    file.writeAsStringSync('0 HEAD');
    expect(() => Sqlite.open(file), throwsA(isA<SqliteException>()));
  }, skip: !hasSqlite);
}
