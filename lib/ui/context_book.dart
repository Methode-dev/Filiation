/// La liste du contexte historique, telle que l'utilisateur l'a arrangée.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../gedcom/store.dart';
import '../i18n.dart';
import '../model/context.dart';

class ContextBook extends ChangeNotifier {
  /// À côté des réglages ; nul quand rien ne doit être gardé.
  final File? file;
  ContextBook(File? prefs) : file = prefs == null ? null : File(p.join(prefs.parent.path, 'contexte.json'));

  List<Era> original = const [], eras = const [];
  Set<String> zones = const {};
  bool loaded = false;
  Future<void>? _loading;
  final _past = <(String, List<Era>)>[];

  /// Un souci de lecture ou d'écriture, à montrer dans la fenêtre.
  String? problem;

  /// Un second appel attend la même lecture.
  Future<void> load(Set<String> zones) => _loading ??= _load(zones);

  Future<void> _load(Set<String> zones) async {
    this.zones = zones;
    original = readEras(await rootBundle.loadString('assets/contexte-historique.json', cache: false), zones).$1;
    eras = original;
    try {
      if (file?.existsSync() ?? false) {
        final (l, errors) = readEras(await file!.readAsString(), zones);
        if (errors.isEmpty) {
          eras = l;
        } else {
          // Le fichier abîmé reste disponible : il ne sera pas écrasé.
          final aside = '${file!.path}.illisible';
          await file!.copy(aside);
          problem = tr('Votre liste n’a pas pu être lue. La liste d’origine la remplace, et l’ancien fichier est gardé ici : $aside', 'Your list could not be read. The original list replaces it, and the old file is kept here: $aside');
        }
      }
    } on FileSystemException catch (e) {
      problem = tr('Votre liste n’a pas pu être lue : ${e.message}', 'Your list could not be read: ${e.message}');
    }
    loaded = true;
    notifyListeners();
  }

  String? get undoLabel => _past.lastOrNull?.$1;
  bool get isOriginal => listEquals(eras, original) || writeEras(eras) == writeEras(original);

  void set(List<Era> next, String label) {
    _past.add((label, eras));
    if (_past.length > 50) _past.removeAt(0);
    _put(next);
  }

  void undo() {
    if (_past.isNotEmpty) _put(_past.removeLast().$2);
  }

  void _put(List<Era> next) {
    eras = next;
    problem = null;
    try {
      file?.parent.createSync(recursive: true);
      if (file != null) writeTextSafelySync(file!, writeEras(next));
    } on FileSystemException catch (e) {
      problem = tr('La liste n’a pas pu être enregistrée : ${e.message}. Exportez-la pour ne pas la perdre.', 'The list could not be saved: ${e.message}. Export it so you do not lose it.');
    }
    notifyListeners();
  }
}
