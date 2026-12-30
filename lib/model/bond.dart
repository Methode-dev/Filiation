/// Nature du lien entre un enfant et chacun de ses parents.
///
/// Le standard (`PEDI`) vaut pour le couple entier. Quand les deux parents
/// diffèrent, on écrit `_FREL` et `_MREL`, que plusieurs logiciels lisent.
library;

import '../gedcom/node.dart';
import '../i18n.dart';
import 'tree.dart';

enum Bond { birth, adopted, foster, step }

extension BondInfo on Bond {
  /// Les parents de sang ou par la loi forment la lignée ; pas les autres.
  bool get lineal => this == Bond.birth || this == Bond.adopted;

  String get label => switch (this) {
        Bond.birth => tr('Biologique', 'Biological'),
        Bond.adopted => tr('Adoptif', 'Adoptive'),
        Bond.foster => tr('D’accueil', 'Foster'),
        Bond.step => tr('Par remariage', 'By remarriage'),
      };

  /// « père adoptif », « belle-mère ».
  String parent(Person p) {
    String w(String m, String f, String n) => p.isMale ? m : p.isFemale ? f : n;
    return switch (this) {
      Bond.birth => tr(w('père de naissance', 'mère de naissance', 'parent de naissance'), w('birth father', 'birth mother', 'birth parent')),
      Bond.adopted => tr(w('père adoptif', 'mère adoptive', 'parent adoptif'), w('adoptive father', 'adoptive mother', 'adoptive parent')),
      Bond.foster => tr(w('père d’accueil', 'mère d’accueil', 'parent d’accueil'), w('foster father', 'foster mother', 'foster parent')),
      Bond.step => tr(w('beau-père', 'belle-mère', 'beau-parent'), w('stepfather', 'stepmother', 'stepparent')),
    };
  }

  /// « adoptée », vide pour un enfant biologique.
  String child(Person c) {
    final e = c.isFemale ? 'e' : '';
    return switch (this) {
      Bond.birth => '',
      Bond.adopted => tr('adopté$e', 'adopted'),
      Bond.foster => tr('accueilli$e', 'fostered'),
      Bond.step => tr('enfant du conjoint', 'stepchild'),
    };
  }
}

const _words = {
  'birth': Bond.birth, 'natural': Bond.birth, 'biological': Bond.birth, 'naturel': Bond.birth, 'biologique': Bond.birth, //
  'adopted': Bond.adopted, 'adoptive': Bond.adopted, 'adopte': Bond.adopted, 'adoptif': Bond.adopted,
  'foster': Bond.foster, 'guardian': Bond.foster, 'step': Bond.step, 'stepchild': Bond.step,
};
Bond? _read(String? s) => s == null ? null : _words[fold(s)];

GedNode? _famc(GedNode child, String famId) => child.all('FAMC').where((n) => n.pointer == famId).firstOrNull;
GedNode? _chil(GedNode fam, String childId) => fam.all('CHIL').where((n) => n.pointer == childId).firstOrNull;

/// L'acte d'adoption peut nommer la famille, et lequel des deux a adopté.
Iterable<GedNode> _deeds(GedNode child, String famId) => child.all('ADOP').expand((e) => e.all('FAMC')).where((n) => n.pointer == famId);

/// Lien dit par le fichier avec le premier puis le second parent.
(Bond?, Bond?) readBonds(GedNode fam, GedNode child) {
  final link = _famc(child, fam.xref!), at = _chil(fam, child.xref!);
  final both = _read(link?.child('PEDI')?.text('PHRASE') ?? link?.text('PEDI'));
  Bond? one(String own, String tag) {
    final stated = _read(at?.text(own));
    if (stated != null) return stated;
    final deed = _deeds(child, fam.xref!).firstOrNull;
    if (deed == null) return both;
    final by = deed.text('ADOP')?.toUpperCase();
    return by == null || by == 'BOTH' || by == tag ? Bond.adopted : Bond.birth;
  }

  return (one('_FREL', 'HUSB'), one('_MREL', 'WIFE'));
}

/// Pose le lien avec les parents nommés dans [bonds] ; les autres ne changent pas.
void writeBonds(TreeEdit e, String famId, String childId, Map<String, Bond?> bonds) {
  final fam = e.rec(famId), child = e.rec(childId);
  final h = fam.all('HUSB').map((n) => n.pointer).toList(), w = fam.all('WIFE').map((n) => n.pointer).toList();
  // Même ordre que dans le modèle, couples de même sexe compris.
  final first = h.firstOrNull ?? (w.length > 1 ? w[1] : null), second = w.firstOrNull ?? (h.length > 1 ? h[1] : null);
  final old = readBonds(fam, child);
  final a = bonds.containsKey(first) ? bonds[first] : old.$1, b = bonds.containsKey(second) ? bonds[second] : old.$2;
  if ((a, b) == old) return;
  final link = _famc(child, famId) ?? child.add('FAMC', '@$famId@'), at = _chil(fam, childId) ?? fam.add('CHIL', '@$childId@');
  link.children.removeWhere((c) => c.tag == 'PEDI');
  at.children.removeWhere((c) => c.tag == '_FREL' || c.tag == '_MREL');
  for (final d in _deeds(child, famId).toList()) {
    final by = [if (first != null && a == Bond.adopted) 'HUSB', if (second != null && b == Bond.adopted) 'WIFE'];
    if (by.isEmpty) {
      for (final ev in child.all('ADOP')) {
        ev.children.remove(d);
      }
    } else {
      d.setText('ADOP', by.length == 2 ? 'BOTH' : by.single);
    }
  }
  final said = {if (first != null) a, if (second != null) b};
  if (said.length == 1 && said.single != Bond.step) {
    if (said.single != null) link.children.insert(0, GedNode('PEDI', value: isVersion7(e.before.roots) ? said.single!.name.toUpperCase() : said.single!.name));
    return;
  }
  String word(Bond x) => switch (x) { Bond.birth => 'Natural', Bond.adopted => 'Adopted', Bond.foster => 'Foster', Bond.step => 'Step' };
  if (first != null && a != null) at.add('_FREL', word(a));
  if (second != null && b != null) at.add('_MREL', word(b));
}

/// La première famille citée est celle dont on suit la lignée.
void followLine(TreeEdit e, String childId, String famId) {
  final kids = e.rec(childId).children;
  final link = _famc(e.rec(childId), famId) ?? GedNode('FAMC', value: '@$famId@');
  kids.remove(link);
  final at = kids.indexWhere((c) => c.tag == 'FAMC');
  kids.insert(at < 0 ? kids.length : at, link);
}

/// Ajoute un parent adoptif, à côté du premier s'il en manque un, ou dans le
/// couple qu'il forme déjà avec un parent de l'enfant.
void adoptBy(TreeEdit e, String childId, String parentId) {
  final child = e.before.persons[childId]!, parent = e.before.persons[parentId];
  final open = child.parentFamilies.where((f) => f.partners.length == 1 && f.bond(child, f.partners.single) == Bond.adopted).firstOrNull;
  final couple = parent?.families.where((f) => f.other(parent) != null && child.parents.contains(f.other(parent))).firstOrNull;
  if (open != null) {
    e.addPartnerTo(open.id, parentId);
    writeBonds(e, open.id, childId, {parentId: Bond.adopted});
  } else if (couple != null) {
    final other = couple.other(parent!)!;
    e.addChildTo(couple.id, childId);
    writeBonds(e, couple.id, childId, {parentId: Bond.adopted, other.id: child.bondWith(other)});
  } else {
    final id = e.family(partners: [parentId], children: [childId]);
    writeBonds(e, id, childId, {parentId: Bond.adopted});
  }
}

/// Situations de naissance courantes dans les registres, notées comme un fait.
enum BirthStatus { natural, fatherUnknown, foundling }

extension BirthStatusInfo on BirthStatus {
  (String, String) get _names => switch (this) {
        BirthStatus.natural => ('Enfant naturel', 'Born out of wedlock'),
        BirthStatus.fatherUnknown => ('Père inconnu', 'Father unknown'),
        BirthStatus.foundling => ('Enfant trouvé', 'Foundling'),
      };
  String get label => tr(_names.$1, _names.$2);

  bool matches(GedNode n) {
    if (n.tag != 'FACT' && n.tag != 'EVEN') return false;
    // « enfant naturelle », « de père inconnu » : le mot clé suffit.
    final said = fold('${n.value} ${n.text('TYPE') ?? ''}');
    return switch (this) {
      BirthStatus.natural => said.contains('enfant naturel') || said.contains('fille naturelle') || said.contains('fils naturel') || said.contains('out of wedlock') || said.contains('illegitimate'),
      BirthStatus.fatherUnknown => said.contains('pere inconnu') || said.contains('father unknown') || said.contains('unknown father'),
      BirthStatus.foundling => said.contains('enfant trouve') || said.contains('foundling'),
    };
  }
}

void writeStatus(GedNode person, BirthStatus s, bool on) {
  if (person.children.any(s.matches) == on) return;
  if (on) {
    person.add('FACT', s.label).add('TYPE', 'Filiation');
  } else {
    person.children.removeWhere(s.matches);
  }
}
