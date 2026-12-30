/// Journal de recherches : ce qu'il reste à chercher, et ce qui l'a déjà été.
///
/// Le GEDCOM ne prévoit rien pour cela. Chaque recherche est une ligne `_TODO`
/// de la fiche ; les autres logiciels la gardent ou l'ignorent.
library;

import '../gedcom/date.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import 'tree.dart';

const researchTag = '_TODO';

enum ResearchState { todo, asked, found, nothing }

extension ResearchStateInfo on ResearchState {
  String get code => switch (this) { ResearchState.todo => 'OPEN', ResearchState.asked => 'ASKED', ResearchState.found => 'FOUND', ResearchState.nothing => 'NOTHING' };
  String get label => switch (this) {
        ResearchState.todo => tr('À faire', 'To do'),
        ResearchState.asked => tr('Demandé', 'Requested'),
        ResearchState.found => tr('Trouvé', 'Found'),
        ResearchState.nothing => tr('Rien trouvé', 'Nothing found'),
      };

  /// Attend encore quelque chose.
  bool get open => this == ResearchState.todo || this == ResearchState.asked;
}

class Research {
  final Rec owner;
  final int index;
  final GedNode node;
  Research(this.owner, this.index, this.node);

  String get question => node.value.trim().nonEmpty ?? node.text('DESC') ?? document ?? tr('Recherche', 'Research');
  ResearchState get state => ResearchState.values.where((s) => s.code == node.text('STAT')?.toUpperCase()).firstOrNull ?? ResearchState.todo;
  GedDate? get date => GedDate.parse(node.text('DATE'));

  /// Registre, livre ou site consulté.
  String? get document => node.text('TITL');
  String? get repository => node.text('REPO');
  String? get callNumber => node.child('REPO')?.text('CALN');
  String? get result => node.text('NOTE');
  String? get where => [document, repository, callNumber].nonNulls.join(', ').nonEmpty;

  /// Personne sous laquelle la ranger.
  Person? get person => switch (owner) { Person p => p, Family f => f.partners.firstOrNull ?? f.children.firstOrNull, _ => null };
  String get subject => switch (owner) { Person p => p.name, Family f => f.partners.map((p) => p.name).join(tr(' et ', ' and ')), _ => '' };

  /// Reste vrai quand l'état ou le résultat change.
  bool same(Research o) => fold(question) == fold(o.question) && fold(where ?? '') == fold(o.where ?? '');
}

/// Un texte entre arobases serait lu comme un lien vers une fiche.
String plainText(String s) {
  final t = s.replaceAll(RegExp(r'[\u0000-\u0009\u000B-\u001F\u007F]'), ' ').trim();
  return RegExp(r'^@.*@$', dotAll: true).hasMatch(t) ? t.substring(1, t.length - 1) : t;
}

/// Écrit les champs donnés ; un champ nul ne change pas, un champ vide s'efface.
void writeResearch(GedNode n, {String? question, ResearchState? state, String? date, String? document, String? repository, String? callNumber, String? result}) {
  if (question != null) n.value = plainText(question);
  if (state != null) n.setText('STAT', state.code);
  if (date != null) n.setText('DATE', date);
  if (document != null) n.setText('TITL', plainText(document));
  if (repository != null || callNumber != null) {
    final r = n.child('REPO') ?? n.add('REPO');
    if (repository != null) r.value = plainText(repository);
    if (callNumber != null) r.setText('CALN', plainText(callNumber));
    if (r.value.isEmpty && r.children.isEmpty) n.children.remove(r);
  }
  if (result != null) n.setText('NOTE', plainText(result));
}

/// D'abord ce qui attend une réponse, le plus ancien en tête, puis ce qui est à faire.
int byUrgency(Research a, Research b) {
  const order = [ResearchState.asked, ResearchState.todo, ResearchState.nothing, ResearchState.found];
  final s = order.indexOf(a.state).compareTo(order.indexOf(b.state));
  if (s != 0) return s;
  final d = (a.date?.ordinal ?? 9999).compareTo(b.date?.ordinal ?? 9999);
  return d != 0 ? (a.state.open ? d : -d) : fold(a.subject).compareTo(fold(b.subject));
}
