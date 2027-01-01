/// Une copie de l'arbre où les personnes peut-être en vie ne se lisent plus.
///
/// Toutes les sorties qui masquent les vivants partent d'ici : une seule règle,
/// [Person.maybeLiving], et un seul endroit où retirer ce qui les concerne.
library;

import '../gedcom/node.dart';
import '../i18n.dart';
import '../model/line.dart';
import '../model/proof.dart' show proofParentTag, proofTag;
import '../model/tree.dart';
import '../model/witness.dart';

/// Remplace, dans un texte libre, le nom complet d'une personne en vie.
///
/// Un prénom seul ou un surnom ne se reconnaît pas. Un nom que porte aussi une
/// personne décédée reste : rien ne dit de qui parle le texte.
class Discretion {
  final Map<String, List<RegExp>> _by = {};
  static final _word = RegExp(r'[^\s,;.:()/_-]+');

  Discretion(FamilyTree t) {
    String two(String given, String surname) => '${_first(given)} ${fold(surname)}';
    final known = {for (final p in t.persons.values) if (!p.maybeLiving) ...[two(p.given, p.surname), fold(p.name)]};
    for (final p in t.persons.values) {
      if (!p.maybeLiving || p.given.isEmpty || p.surname.isEmpty || known.contains(fold(p.name))) continue;
      final given = [for (final m in _word.allMatches(p.given)) RegExp.escape(m[0]!)], last = [for (final m in _word.allMatches(p.surname)) RegExp.escape(m[0]!)];
      if (given.isEmpty || last.isEmpty) continue;
      const gap = r'[\s,_-]+';
      final rest = given.skip(1).map((g) => '(?:$gap$g)').join(known.contains(two(p.given, p.surname)) ? '' : '?');
      final all = '${given.first}$rest${given.length > 1 && !known.contains(two(p.given, p.surname)) ? '?' : ''}', name = last.join(gap);
      (_by[_first(p.given)] ??= []).add(RegExp('(?<![\\p{L}\\p{N}])(?:$all$gap$name|$name$gap$all)(?![\\p{L}\\p{N}])', caseSensitive: false, unicode: true));
    }
  }

  static String _first(String given) => fold(_word.firstMatch(given)?[0] ?? '');

  String call(String s) {
    if (_by.isEmpty || s.length < 4) return s;
    var out = s;
    for (final w in {for (final m in _word.allMatches(s)) fold(m[0]!)}) {
      for (final r in _by[w] ?? const <RegExp>[]) {
        out = out.replaceAll(r, tr('[personne en vie]', '[living person]'));
      }
    }
    return out;
  }

  /// La même chose dans une réponse faite de listes et de champs.
  Object? deep(Object? v) => switch (v) {
        String s => call(s),
        List l => [for (final x in l) deep(x)],
        Map m => <String, dynamic>{for (final e in m.entries) '${e.key}': deep(e.value)},
        _ => v
      };
}

final _discreet = Expando<Discretion>(), _masked = Expando<FamilyTree>();
Discretion discretion(FamilyTree t) => _discreet[t] ??= Discretion(t);

/// Tout l'arbre, sans les vivants. Gardé tant que cette version de l'arbre sert.
FamilyTree maskedTree(FamilyTree t) => _masked[t] ??= partialTree(t, t.persons.values.toSet(), hideLiving: true);

const _people = {'HUSB', 'WIFE', 'CHIL'};

/// L'en-tête d'un export masqué ne garde que ce qui décrit le format.
const _head = {'SOUR', 'GEDC', 'CHAR', 'DEST', 'DATE', 'LANG', 'SUBM', '_FILI', 'PLAC', 'SCHMA'};
const _records = {'HEAD', 'TRLR', 'INDI', 'FAM', 'SOUR', 'REPO', 'NOTE', 'SNOTE', 'OBJE', 'SUBM', lineTag};

/// Une copie de l'arbre réduite à [keep]. Avec [hideLiving], une personne
/// peut-être en vie ne garde que son nom de famille, son sexe et ses liens.
FamilyTree partialTree(FamilyTree t, Set<Person> keep, {bool hideLiving = false}) {
  final kept = {for (final p in keep) p.id}, masked = {if (hideLiving) for (final p in keep) if (p.maybeLiving) p.id};
  final gone = {for (final id in t.persons.keys) if (!kept.contains(id)) id};
  final hush = hideLiving ? discretion(t) : null;
  // Une image dont le fichier porte le nom d'un vivant ne part pas.
  bool named(GedNode n) => hush != null && [n, ...n.children].any((c) => c.tag == 'FILE' && (c.value.contains('%') ? hush(Uri.decodeFull(_safe(c.value))) != Uri.decodeFull(_safe(c.value)) : hush(c.value) != c.value));
  final out = <GedNode>[];
  for (final r in t.roots) {
    if (hideLiving && !_records.contains(r.tag)) continue;
    if (r.tag == 'INDI') {
      if (!kept.contains(r.xref)) continue;
      final n = GedNode('INDI', xref: r.xref);
      if (masked.contains(r.xref)) {
        final p = t.persons[r.xref]!;
        n.add('NAME', TreeEdit.nameValue(tr('En vie', 'Living'), p.surname));
        n.children.addAll(r.children.where((c) => {'SEX', 'FAMC', 'FAMS'}.contains(c.tag)).map((c) => GedNode(c.tag, value: c.value)));
      } else {
        n.children.addAll(r.children.map((c) => c.clone()));
      }
      out.add(n);
    } else if (r.tag == 'FAM') {
      final f = t.families[r.xref]!;
      final n = r.clone();
      n.children.removeWhere((c) => _people.contains(c.tag) && gone.contains(c.pointer));
      if (n.children.where((c) => _people.contains(c.tag)).length < 2) {
        gone.add(r.xref!);
        continue;
      }
      if (f.partners.any((p) => masked.contains(p.id))) n.children.removeWhere((c) => !_people.contains(c.tag));
      out.add(n);
    } else if (hideLiving && r.tag == 'SUBM') {
      // Le GEDCOM 5.5.1 exige un auteur : il reste, sans nom ni adresse.
      out.add(GedNode('SUBM', xref: r.xref)..add('NAME', 'Filiation'));
    } else if (hideLiving && r.tag == 'OBJE' && named(r)) {
      gone.add(r.xref!);
    } else {
      final n = r.clone();
      if (hideLiving && r.tag == 'HEAD') n.children.removeWhere((c) => !_head.contains(c.tag));
      out.add(n);
    }
  }
  // Une fiche de lignée ne part qu'avec son ancêtre, et jamais pour un vivant.
  out.removeWhere((r) => r.tag == lineTag && (!kept.contains(r.child(headTag)?.pointer) || masked.contains(r.child(headTag)?.pointer)));
  // Retire les liens vers ce qui n'est plus là, puis les fiches orphelines.
  final v7 = isVersion7(t.roots);
  void strip(GedNode n) {
    for (final c in n.children) {
      // Un témoin hors du choix reste nommé dans l'acte, sauf s'il peut être en vie.
      final p = isWitness(c) && gone.contains(c.pointer) ? t.persons[c.pointer] : null;
      if (p != null && !p.maybeLiving) writeWho(c, name: p.name, v7: v7);
      // Un lien vers un vivant dit son rôle, jamais ses détails.
      if (masked.contains(c.pointer)) c.children.removeWhere((x) => !{'RELA', 'ROLE', 'TYPE'}.contains(x.tag));
    }
    n.children.removeWhere((c) => gone.contains(c.pointer) || (hideLiving && (c.tag == '_BY' || c.tag == 'OBJE' && named(c))));
    // Une preuve cite le parent par son nom : elle ne part pas sans lui.
    n.children.removeWhere((c) => c.tag == proofTag && (gone.contains(c.child(proofParentTag)?.pointer) || masked.contains(c.child(proofParentTag)?.pointer)));
    n.children.forEach(strip);
  }

  out.forEach(strip);
  if (hush != null) {
    for (final r in out) {
      final Rec? owner = t.persons[r.xref] ?? t.families[r.xref];
      if (owner == null) continue;
      bool secret(GedNode n, Event? e) {
        final w = Witness.read(t, n);
        return w != null && w.person == null && witnessMaybeLiving(t, w, owner, e);
      }

      r.children.removeWhere((c) => secret(c, null));
      for (final c in r.children) {
        if (eventTags.containsKey(c.tag)) c.children.removeWhere((x) => secret(x, Event(c, owner.id, 0)));
      }
    }
    void quiet(GedNode n) {
      for (final c in n.children) {
        // Un nom de fiche est déjà traité ; un témoin nommé est jugé à la date de l'acte.
        if (c.tag == 'NAME' && n.xref != null || isWitness(c)) continue;
        if (c.pointer == null && c.value.isNotEmpty) c.value = hush(c.value);
        quiet(c);
      }
    }

    for (final r in out) {
      if (r.value.isNotEmpty && r.pointer == null) r.value = hush(r.value);
      quiet(r);
    }
  }
  final used = <String>{};
  void see(GedNode n) {
    if (n.pointer != null) used.add(n.pointer!);
    n.children.forEach(see);
  }

  out.forEach(see);
  out.removeWhere((r) => {'OBJE', 'NOTE', 'SNOTE', 'SOUR'}.contains(r.tag) && !used.contains(r.xref));
  return FamilyTree(out, veiled: masked);
}

/// Un « % » isolé n'est pas un codage d'adresse.
String _safe(String s) => s.replaceAll(RegExp(r'%(?![0-9A-Fa-f]{2})'), '%25');
