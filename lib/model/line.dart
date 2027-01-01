/// Fiches de lignée : une image et quelques informations pour toute une branche.
///
/// Chaque fiche est un enregistrement à part, attaché à un ancêtre. Un logiciel
/// qui ne connaît pas ces étiquettes laisse l'arbre intact.
library;

import '../gedcom/node.dart';
import '../i18n.dart';
import 'tree.dart';

const lineTag = '_LINE', headTag = '_HEAD';

/// Les champs libres, dans l'ordre de la fiche.
enum LineField {
  origin('_ORIG'),
  trades('_JOBS'),
  arms('_ARMS');

  final String tag;
  const LineField(this.tag);
  String get label => switch (this) {
        LineField.origin => tr('Origine', 'Origin'),
        LineField.trades => tr('Professions', 'Occupations'),
        LineField.arms => tr('Blason', 'Coat of arms'),
      };
}

class LineSheet extends Rec {
  LineSheet(super.tree, super.node);

  /// L'ancêtre auquel la fiche est attachée ; nul s'il a été supprimé.
  Person? get head => tree.persons[node.child(headTag)?.pointer];
  String? get title => node.text('TITL');
  String? operator [](LineField f) => node.text(f.tag);

  String get name => title ?? (head == null ? tr('Fiche de lignée', 'Line sheet') : lineName(head!));
  bool get isBlank => title == null && note == null && media.isEmpty && citations.isEmpty && LineField.values.every((f) => this[f] == null);

  /// L'image principale est la première.
  Media? get image => media.where((m) => m.isImage).firstOrNull;
  List<String> get summary => [title, for (final f in LineField.values) this[f], note].nonNulls.toList();
}

String lineName(Person head) => head.surname.isEmpty ? tr('Lignée de ${head.name}', 'Line of ${head.name}') : tr('Lignée ${head.surname}', '${head.surname} line');

/// [p] puis ses ancêtres de même nom, du plus proche au plus lointain.
List<Person> nameLine(Person p) {
  final out = [p], name = fold(p.surname);
  while (name.isNotEmpty) {
    final up = out.last.lineParents.where((q) => fold(q.surname) == name && !out.contains(q));
    if (up.isEmpty) break;
    out.add(up.where((q) => q.isMale).firstOrNull ?? up.first);
  }
  return out;
}

/// La fiche de la lignée menée par [head]. Elle suit le nom de famille : une
/// fiche posée sur le grand-père vaut encore quand la branche part de son père.
LineSheet? sheetOf(FamilyTree t, Person head) {
  LineSheet? best;
  var least = 1 << 30;
  for (final s in t.lineSheets) {
    final h = s.head;
    if (h == null) continue;
    final up = nameLine(head).indexOf(h), d = up >= 0 ? up : nameLine(h).indexOf(head);
    if (d >= 0 && d < least) (best, least) = (s, d);
  }
  return best;
}

/// La fiche attachée à [head], créée au besoin.
GedNode openSheet(TreeEdit e, String? id, Person? head) {
  final to = id ?? e.create(lineTag), r = e.rec(to);
  if (id == null && head != null) r.add(headTag, '@${head.id}@');
  return r;
}
