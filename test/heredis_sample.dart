/// Fabrique une base au schéma d'Heredis 2023, avec le SQLite du système.
library;

import 'dart:io';

final hasSqlite = Process.runSync(Platform.isWindows ? 'where' : 'which', ['sqlite3']).exitCode == 0;

const schema = '''
CREATE TABLE Noms (CodeID INTEGER PRIMARY KEY, DateCreation TEXT, DateModification TEXT, Nom TEXT, NomTri TEXT, NomUCD TEXT, XrefRattachementNom INTEGER, UppercaseByUser INTEGER, XrefNote INTEGER);
CREATE TABLE Notes (CodeID INTEGER PRIMARY KEY, DateCreation TEXT, DateModification TEXT, Note TEXT, NoteRTF TEXT, Private INTEGER);
CREATE TABLE Lieux (CodeID INTEGER PRIMARY KEY, DateCreation TEXT, DateModification TEXT, CodeLieu TEXT, Ville TEXT, Departement TEXT, Region TEXT, Pays TEXT, Latitude REAL, Longitude REAL, XrefNote INTEGER);
CREATE TABLE Subdivisions (CodeID INTEGER PRIMARY KEY, DateCreation TEXT, DateModification TEXT, Titre TEXT, TitreUCD TEXT, Latitude REAL, Longitude REAL, XrefLieu INTEGER);
CREATE TABLE Professions (CodeID INTEGER PRIMARY KEY, NomProfession TEXT, NomProfessionUCD TEXT);
CREATE TABLE LiensProfessionsIndi (XrefIndividu INTEGER, XrefProfession INTEGER);
CREATE TABLE Individus (CodeID INTEGER PRIMARY KEY, DateCreation TEXT, DateModification TEXT, XrefUnionParents INTEGER, XrefPere INTEGER, XrefMere INTEGER, XrefNom INTEGER, NomTri TEXT, Prenoms TEXT, PrenomsUCD TEXT, Profession TEXT, ProfessionUCD TEXT, Sexe INTEGER, Numero TEXT, Filiation INTEGER DEFAULT 0, Confidentiel INTEGER, Prefixe TEXT, Suffixe TEXT, Surnom TEXT, Titre TEXT, MainEventNaissanceTri INTEGER, XrefNote INTEGER, XrefNoteRecherche INTEGER);
CREATE TABLE AlternateNames (CodeID INTEGER PRIMARY KEY, XrefIndividu INTEGER, XrefNom INTEGER, Type INTEGER, TypeString TEXT, Prenoms TEXT, Surnom TEXT, XrefNote INTEGER);
CREATE TABLE Unions (CodeID INTEGER PRIMARY KEY, XrefEpoux INTEGER, XrefEpouse INTEGER, TypeUnion INTEGER, TypeUnionUCD TEXT, XrefNote INTEGER);
CREATE TABLE OrdreUnions (XrefIndividu INTEGER, XrefUnion INTEGER, Ordre INTEGER);
CREATE TABLE OrdreEnfants (XrefIndividu INTEGER, Ordre INTEGER);
CREATE TABLE Evenements (CodeID INTEGER PRIMARY KEY, EventType INTEGER, XrefLieu INTEGER, DateTri INTEGER, DateGed TEXT, TimeGed TEXT, XrefSubdivision INTEGER, Titre TEXT, TriTypeUCD TEXT, AgeSurActe TEXT, AgeLui TEXT, AgeElle TEXT, Cause TEXT, Private INTEGER, XrefNote INTEGER, XrefIndividuProprio INTEGER, XrefUnionProprio INTEGER);
CREATE TABLE LienIndividuEvenement (CodeID INTEGER PRIMARY KEY, XrefEvenement INTEGER, XrefIndividuOrig INTEGER, TypeLienIndividu INTEGER, Commentaire TEXT, Age TEXT, Titre TEXT);
CREATE TABLE LienIndividuIndividu (CodeID INTEGER PRIMARY KEY, XrefIndividuOrig INTEGER, XrefIndividuDest INTEGER, TypeLienIndividu INTEGER, Commentaire TEXT, Titre TEXT);
CREATE TABLE Repositories (CodeID INTEGER PRIMARY KEY, Titre TEXT, Adresse TEXT, Telephone TEXT, Email TEXT, Url TEXT, XrefNote INTEGER);
CREATE TABLE Sources (CodeID INTEGER PRIMARY KEY, TypeSource INTEGER, NatureActe TEXT, Certitude INTEGER, Titre TEXT, Document TEXT, Cote TEXT, Archivage TEXT, Numero TEXT, Auteur TEXT, Email TEXT, Url TEXT, DateGED TEXT, XrefRepository INTEGER, XrefNote INTEGER, XrefNoteTranscription INTEGER);
CREATE TABLE LiensSourceEvenement (CodeID INTEGER PRIMARY KEY, XrefSource INTEGER, XrefEvenement INTEGER, Citation TEXT, XrefNote INTEGER, XrefNoteTranscription INTEGER);
CREATE TABLE LiensSourceIndividu (CodeID INTEGER PRIMARY KEY, XrefSource INTEGER, XrefIndividu INTEGER, Citation TEXT, XrefNote INTEGER, XrefNoteTranscription INTEGER);
CREATE TABLE Medias (CodeID INTEGER PRIMARY KEY, FilePath TEXT, FileName TEXT, XrefNote INTEGER);
CREATE TABLE LiensMediaIndividu (CodeID INTEGER PRIMARY KEY, XrefMedia INTEGER, Ordre INTEGER, MediaPrincipal INTEGER, XrefIndividu INTEGER);
CREATE TABLE LiensMediaLiensSourceEvenement (CodeID INTEGER PRIMARY KEY, XrefMedia INTEGER, Ordre INTEGER, MediaPrincipal INTEGER, XrefSourceEvenement INTEGER);
CREATE TABLE NumerosSosa (XrefIndividu INTEGER, Multiple INTEGER, Generation INTEGER, XrefDeCujus INTEGER, SosaNumStr TEXT);
CREATE TABLE Taches (CodeID INTEGER PRIMARY KEY, Titre TEXT);
''';

/// Deux couples pour Jean, une fille connue par sa seule mère, un enfant dont
/// l'union n'est pas notée.
const family = '''
INSERT INTO Noms (CodeID, Nom) VALUES (1,'MOREL'),(2,'PETIT'),(3,'BLANC');
INSERT INTO Notes (CodeID, Note, Private) VALUES (1,'Première ligne' || char(13) || char(10) || 'mail@exemple.fr',0),(2,'Secret',1),(3,'L’an mil huit cent',0);
INSERT INTO Lieux VALUES (1,'','','71137','Cluny','Saône-et-Loire','Bourgogne','France',46.4343,4.6589,0),(2,'','','','?','','','',0,0,0);
INSERT INTO Subdivisions (CodeID, Titre, XrefLieu) VALUES (1,'Le Moulin',1);
INSERT INTO Professions (CodeID, NomProfession) VALUES (1,'Meunier'),(2,'Maire');
INSERT INTO LiensProfessionsIndi VALUES (10,1),(10,2);
INSERT INTO Individus (CodeID,XrefUnionParents,XrefPere,XrefMere,XrefNom,Prenoms,Profession,Sexe,Filiation,Surnom,XrefNote,XrefNoteRecherche,Confidentiel) VALUES
 (10,0,0,0,1,'Jean Marie','Meunier, Maire',109,0,'Le Grand',1,0,0),(11,0,0,0,2,'Anne','Couturière',102,0,NULL,0,0,0),(12,0,0,0,3,'Rose',NULL,102,0,NULL,0,2,1),
 (20,100,10,11,1,'Cadet',NULL,109,0,NULL,0,0,0),(21,100,10,11,1,'Aînée',NULL,102,2,NULL,0,0,0),(22,0,10,12,1,'Paul',NULL,109,0,NULL,0,0,0),
 (23,0,0,12,3,'Lise',NULL,102,0,NULL,0,0,0),(24,0,0,0,2,'Témoin Seul',NULL,63,0,NULL,0,0,0),(25,0,10,11,1,'Oublié',NULL,109,0,NULL,0,0,0);
INSERT INTO AlternateNames (CodeID,XrefIndividu,XrefNom,TypeString,Prenoms) VALUES (1,10,3,'Nom d’usage','Jehan');
INSERT INTO Unions (CodeID,XrefEpoux,XrefEpouse) VALUES (100,10,11),(101,10,12);
INSERT INTO OrdreUnions VALUES (10,101,1),(10,100,2);
INSERT INTO OrdreEnfants VALUES (21,1),(20,2),(25,3);
INSERT INTO Evenements (CodeID,EventType,XrefLieu,DateTri,DateGed,XrefSubdivision,Titre,TriTypeUCD,AgeSurActe,Cause,XrefIndividuProprio,XrefUnionProprio) VALUES
 (1,12,1,900,'ABT 1874',0,NULL,'DECES','62 ans','Fièvre',10,0),(2,4,1,100,'12 MAR 1812',1,NULL,'NAISSANCE',NULL,NULL,10,0),
 (3,61,1,500,'@#DFRENCH R@ 3 BRUM 12',0,NULL,'MARIAGE',NULL,NULL,0,100),(4,250,2,600,NULL,0,'Élu au conseil','DIVERS',NULL,NULL,10,0),
 (5,8,1,110,'BET 1812 AND 1813',0,NULL,'BAPTEME',NULL,NULL,10,0),(6,6,0,910,NULL,0,NULL,'INHUMATION',NULL,NULL,10,0),(7,4,1,50,'1790',0,NULL,'NAISSANCE',NULL,NULL,999,0);
INSERT INTO LienIndividuEvenement (CodeID,XrefEvenement,XrefIndividuOrig,TypeLienIndividu,Commentaire) VALUES (1,3,24,22,'voisin'),(2,5,12,20,NULL);
INSERT INTO LienIndividuIndividu (CodeID,XrefIndividuOrig,XrefIndividuDest,TypeLienIndividu) VALUES (1,24,23,14),(2,20,25,7);
INSERT INTO Repositories (CodeID,Titre) VALUES (1,'Archives de Saône-et-Loire');
INSERT INTO Sources (CodeID,Titre,Document,Cote,XrefRepository,XrefNoteTranscription,Url) VALUES (1,'Registre de Cluny','Naissances','4 E 137',1,0,'https://exemple.fr/vue/3');
INSERT INTO LiensSourceEvenement VALUES (1,1,2,'vue 3',0,3);
INSERT INTO LiensSourceIndividu VALUES (1,1,11,'vue 9',0,0);
INSERT INTO Medias (CodeID,FilePath,FileName) VALUES (1,'C:\\Heredis\\Photos','portrait.jpg'),(2,'','perdu.jpg');
INSERT INTO LiensMediaIndividu VALUES (1,2,1,0,10),(2,1,2,1,10);
INSERT INTO LiensMediaLiensSourceEvenement VALUES (1,1,1,1,1);
INSERT INTO NumerosSosa VALUES (20,0,1,20,'1');
INSERT INTO Taches VALUES (1,'Chercher');
''';

void writeBase(String file, String sql) {
  final script = File('$file.sql')..writeAsStringSync('BEGIN;\n$sql\nCOMMIT;');
  final r = Process.runSync('sqlite3', [file, '.read "${script.path}"']);
  script.deleteSync();
  if ('${r.stderr}'.isNotEmpty) throw StateError('${r.stderr}');
}

/// Un dossier .hmw complet dans [dir], tel qu'on le choisit dans la fenêtre.
String writeSample(Directory dir) {
  final d = Directory('${dir.path}/Morel.hmw')..createSync();
  Directory('${d.path}/Medias').createSync();
  File('${d.path}/Medias/portrait.jpg').writeAsBytesSync([255, 216]);
  writeBase('${d.path}/Morel.heredis', '$schema$family');
  return d.path;
}
