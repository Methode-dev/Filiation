/// Témoins, parrains et autres personnes nommées dans un acte.
///
/// Chaque logiciel écrit ces liens à sa façon : `ASSO` avec `RELA` (5.5.1),
/// `ASSO` avec `ROLE` (7.0), `_WITN`… On lit toutes ces formes, et une ligne
/// existante garde la sienne ainsi que tout ce qu'elle porte de plus.
library;

import '../gedcom/node.dart';
import '../i18n.dart';
import 'tree.dart';

enum Role { witness, godfather, godmother, officiant, informant, other }

extension RoleInfo on Role {
  String get label => switch (this) {
        Role.witness => tr('Témoin', 'Witness'),
        Role.godfather => tr('Parrain', 'Godfather'),
        Role.godmother => tr('Marraine', 'Godmother'),
        Role.officiant => tr('Officiant', 'Officiant'),
        Role.informant => tr('Déclarant', 'Informant'),
        Role.other => tr('Autre rôle', 'Other role'),
      };
  String get plural => switch (this) {
        Role.witness => tr('Témoins', 'Witnesses'),
        Role.godfather => tr('Parrains', 'Godfathers'),
        Role.godmother => tr('Marraines', 'Godmothers'),
        Role.officiant => tr('Officiants', 'Officiants'),
        Role.informant => tr('Déclarants', 'Informants'),
        Role.other => tr('Présents', 'Present'),
      };
}

const _tags = {'ASSO', '_ASSO', 'WITN', '_WITN', '_GODP'};
bool isWitness(GedNode n) => _tags.contains(n.tag);

const _words = {
  'temoin': Role.witness, 'temoins': Role.witness, 'witness': Role.witness, 'witn': Role.witness, //
  'parrain': Role.godfather, 'godfather': Role.godfather, 'godf': Role.godfather,
  'marraine': Role.godmother, 'godmother': Role.godmother, 'godm': Role.godmother,
  'officiant': Role.officiant, 'officiator': Role.officiant, 'celebrant': Role.officiant, 'clergy': Role.officiant,
  'declarant': Role.informant, 'declarante': Role.informant, 'informant': Role.informant,
};
const _either = {'godp', 'godparent', '_godp'};

class Witness {
  final GedNode node;

  /// Null quand la personne est seulement nommée, sans fiche.
  final Person? person;
  final String _name;
  final Role role;

  /// Le rôle tel qu'écrit, quand il sort des rôles usuels.
  final String roleText;
  Witness._(this.node, this.person, this._name, this.role, this.roleText);

  String get name => person?.name ?? _name;
  String get label => role != Role.other
      ? role.label
      : roleText.isEmpty
          ? tr('Présent', 'Present')
          : '${roleText[0].toUpperCase()}${roleText.substring(1)}';

  static Witness? read(FamilyTree t, GedNode n) {
    if (!isWitness(n)) return null;
    final id = n.pointer, person = t.persons[id];
    // Un lien vers une fiche absente reste dans le fichier sans être affiché.
    if (id != null && id != 'VOID' && person == null) return null;
    final name = (id == null ? n.value.trim().nonEmpty : null) ?? n.text('PHRASE') ?? n.text('NAME')?.replaceAll('/', '').trim() ?? '';
    if (person == null && name.isEmpty) return null;
    final code = n.text('RELA') ?? n.text('ROLE');
    // Certains logiciels ajoutent l'acte visé : « Témoin@INDI:MARR ».
    final raw = n.child('ROLE')?.text('PHRASE') ?? code?.split('@').first.trim() ?? switch (n.tag) { 'WITN' || '_WITN' => 'witness', '_GODP' => 'godp', _ => '' };
    final key = fold(raw);
    if (_either.contains(key)) {
      final role = person == null ? null : person.isFemale ? Role.godmother : person.isMale ? Role.godfather : null;
      return Witness._(n, person, name, role ?? Role.other, role == null ? tr('Parrain ou marraine', 'Godparent') : '');
    }
    final role = _words[key];
    return Witness._(n, person, name, role ?? Role.other, role != null || key == 'other' ? '' : raw);
  }
}

/// Personnes citées par un fait, ou par la fiche elle-même.
List<Witness> witnessesIn(FamilyTree t, GedNode n) => [for (final c in n.children) Witness.read(t, c)].nonNulls.toList();

/// Désigne la fiche [id], ou à défaut un simple nom.
void writeWho(GedNode n, {String? id, required String name, required bool v7}) {
  n.children.removeWhere((c) => c.tag == 'PHRASE' || c.tag == 'NAME');
  if (id != null) {
    if (n.tag == '_ASSO') n.tag = 'ASSO';
    n.value = '@$id@';
  } else if (v7 && (n.tag == 'ASSO' || n.tag == '_ASSO')) {
    n
      ..tag = 'ASSO'
      ..value = '@VOID@'
      ..children.insert(0, GedNode('PHRASE', value: name));
  } else {
    // La version 5.5.1 ne prévoit rien pour une personne sans fiche.
    if (n.tag == 'ASSO') n.tag = '_ASSO';
    n.value = name;
    n.children.removeWhere((c) => c.tag == 'TYPE' && c.value == 'INDI');
  }
}

void writeRole(GedNode n, Role role, String text, {required bool v7}) {
  n.children.removeWhere((c) => c.tag == 'RELA' || c.tag == 'ROLE');
  final word = role == Role.other ? text.trim() : role.label;
  final at = n.children.isNotEmpty && n.children.first.tag == 'PHRASE' ? 1 : 0;
  if (!v7) {
    n.children.insert(at, GedNode('RELA', value: word.isEmpty ? tr('Présent', 'Present') : word));
    return;
  }
  final code = switch (role) { Role.witness => 'WITN', Role.godfather || Role.godmother => 'GODP', Role.officiant => 'OFFICIATOR', _ => 'OTHER' };
  final r = GedNode('ROLE', value: code);
  if ((code == 'GODP' || code == 'OTHER') && word.isNotEmpty) r.add('PHRASE', word);
  n.children.insert(at, r);
}

/// « Témoins : Jean Morel, Paul Petit », un groupe par rôle.
List<(String, List<Witness>)> byRole(List<Witness> l) {
  final groups = <String, List<Witness>>{};
  for (final w in l) {
    (groups[w.label] ??= []).add(w);
  }
  return [for (final g in groups.entries) (g.value.length > 1 && g.value.first.role != Role.other ? g.value.first.role.plural : g.key, g.value)];
}

String ofName(String who) => !isFrench ? 'of $who' : RegExp(r'^[aeiouyh]').hasMatch(fold(who)) ? 'd’$who' : 'de $who';

/// « Mariage de Jean Morel et Anne Petit ». [name] peut masquer les vivants.
String recordTitle(Rec owner, Event? e, [String Function(Person)? name]) {
  final who = switch (owner) { Person p => [p], Family f => f.partners.isEmpty ? f.children.take(1).toList() : f.partners, _ => const <Person>[] };
  final names = who.map(name ?? (p) => p.name).join(tr(' et ', ' and '));
  return e == null ? names : '${e.label} ${ofName(names)}';
}

/// Une personne seulement nommée n'a pas de dates : on se fie à celle de l'acte.
bool witnessMaybeLiving(FamilyTree t, Witness w, Rec owner, Event? e) {
  if (w.person != null) return w.person!.maybeLiving;
  final near = switch (owner) { Person p => p, Family f => f.partners.firstOrNull ?? f.children.firstOrNull, _ => null };
  // Sans acte daté, la personne liée peut avoir soixante ans de moins.
  final year = e?.date?.year ?? switch (near == null ? null : t.latestBirth(near.id)) { final y? => y + 60, _ => null };
  return year == null || year > DateTime.now().year - 95;
}
