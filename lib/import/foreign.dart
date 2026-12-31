/// Arbres enregistrés par d'autres logiciels, repris sans passer par un export.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../gedcom/node.dart';
import '../i18n.dart';

/// Ce qu'une reprise a donné : l'arbre, et de quoi le contrôler.
class Imported {
  final List<GedNode> roots;

  /// La personne centrale choisie dans l'autre logiciel.
  final String? rootId;
  final String? mediaFolder;

  /// Quantités à comparer avec celles de l'autre logiciel.
  final List<(String, int)> counts;

  /// Ce qui n'a pas été repris, ou demande un contrôle.
  final List<String> remarks;
  Imported(this.roots, {this.rootId, this.mediaFolder, this.counts = const [], this.remarks = const []});
}

class ImportException implements Exception {
  final String message;
  ImportException(this.message);
  @override
  String toString() => message;
}

enum Origin { heredis, geneatique }

/// Le logiciel d'où vient [path], d'après son nom. Généatique change
/// d'extension selon l'année : .gw, .gw2, .gw3, .gwa, .gwc.
Origin? originOf(String path) => switch (p.extension(p.normalize(path)).toLowerCase()) {
      '.heredis' || '.hmw' => Origin.heredis,
      '.gw2' || '.gw3' || '.gwa' || '.gwc' => Origin.geneatique,
      '.gw' when FileSystemEntity.isDirectorySync(path) => Origin.geneatique,
      _ => null,
    };

/// Remonte de [path] vers le dossier de l'arbre : on choisit souvent un fichier
/// rangé à l'intérieur.
String treeFolder(String path) {
  for (var d = path, i = 0; i < 4 && d != p.dirname(d); d = p.dirname(d), i++) {
    if (originOf(d) != null) return d;
  }
  return path;
}

String get geneatiqueMessage => tr('Généatique ne publie pas la façon dont il range ses données. Son dossier ne peut donc pas être lu sans risque d’erreur.',
    'Généatique does not publish how it stores its data, so its folder cannot be read without risking mistakes.');
