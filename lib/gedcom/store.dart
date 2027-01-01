/// Écrire un fichier sans jamais laisser l'ancien abîmé.
library;

import 'dart:convert';
import 'dart:io';

import '../i18n.dart';

/// Le vrai fichier derrière un raccourci : c'est lui qu'il faut remplacer.
String _behind(String path) {
  if (!FileSystemEntity.isLinkSync(path)) return path;
  try {
    return File(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    return path;
  }
}

/// Écrit à côté, puis remplace d'un coup. Une coupure, un disque plein ou un
/// fichier protégé laissent l'ancien contenu entier.
Future<void> writeSafely(String path, List<int> bytes) async {
  final target = _behind(path), tmp = File('$target.tmp');
  if (File(target).existsSync()) {
    try {
      // Ne change rien au fichier, mais échoue s'il est protégé ou verrouillé.
      await (await File(target).open(mode: FileMode.append)).close();
    } on FileSystemException catch (e) {
      throw FileSystemException(tr('Ce fichier est protégé, ou un autre programme l’utilise.', 'This file is protected, or another program is using it.'), target, e.osError);
    }
  }
  try {
    await tmp.writeAsBytes(bytes, flush: true);
    for (var i = 0;; i++) {
      try {
        await tmp.rename(target);
        return;
      } on FileSystemException {
        // Sous Windows, un antivirus ou OneDrive tient parfois le fichier un instant.
        if (!Platform.isWindows || i == 7) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  } on FileSystemException catch (e) {
    try {
      if (tmp.existsSync()) tmp.deleteSync();
    } on FileSystemException {
      // Le disque ne répond plus : l'ancien fichier, lui, n'a pas été touché.
    }
    // 28 sous macOS et Linux, 39 et 112 sous Windows.
    if ((Platform.isWindows ? const {39, 112} : const {28}).contains(e.osError?.errorCode)) throw FileSystemException(tr('Le disque est plein.', 'The disk is full.'), target, e.osError);
    rethrow;
  }
}

Future<void> writeTextSafely(String path, String text) => writeSafely(path, utf8.encode(text));

/// Pour les petits fichiers de réglages, écrits souvent.
void writeTextSafelySync(File file, String text) {
  final tmp = File('${file.path}.tmp')..writeAsStringSync(text, flush: true);
  tmp.renameSync(file.path);
}
