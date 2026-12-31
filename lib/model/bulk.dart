/// Corrections en masse : une valeur écrite partout, ou un ajout à plusieurs fiches.
library;

import '../gedcom/node.dart';
import '../i18n.dart';
import 'gazetteer.dart' show mapOf;
import 'tree.dart';

enum ValueKind { place, job, surname }

extension ValueKindInfo on ValueKind {
  String get label => switch (this) { ValueKind.place => tr('Lieux', 'Places'), ValueKind.job => tr('Professions', 'Occupations'), ValueKind.surname => tr('Noms de famille', 'Surnames') };
}

/// Une valeur telle qu'elle est écrite dans l'arbre.
class Value {
  final String text;
  int uses = 0;
  final Set<Rec> records = {};
  Value(this.text);

  Set<Person> get people => {for (final r in records) ...switch (r) { Person p => [p], Family f => f.partners, _ => const <Person>[] }};
}

String? _jobOf(Event e) => e.tag == 'OCCU' ? e.detail ?? e.type : null;

/// Toutes les valeurs, de la plus à la moins utilisée.
List<Value> valuesOf(FamilyTree t, ValueKind kind) {
  final m = <String, Value>{};
  void add(String? s, Rec r) {
    if (s == null || s.isEmpty) return;
    final v = m[s] ??= Value(s);
    v.uses++;
    v.records.add(r);
  }

  for (final p in t.persons.values) {
    if (kind == ValueKind.surname) add(p.surname, p);
  }
  if (kind != ValueKind.surname) {
    for (final Rec r in [...t.persons.values, ...t.families.values]) {
      for (final e in r.events) {
        add(kind == ValueKind.place ? e.place : _jobOf(e), r);
      }
    }
  }
  return m.values.toList()..sort((a, b) => b.uses != a.uses ? b.uses.compareTo(a.uses) : fold(a.text).compareTo(fold(b.text)));
}

/// Rapproche « St Malo » de « Saint-Malo, 35 », « LE ROUX » de « Leroux ».
String _likeness(ValueKind kind, String s) {
  var t = fold(kind == ValueKind.place ? s.split(',').first : s).replaceAll(RegExp(r"[-'’.]"), ' ');
  if (kind == ValueKind.place) t = t.replaceAll(RegExp(r'\bst\b'), 'saint').replaceAll(RegExp(r'\bste\b'), 'sainte').replaceAll(RegExp(r'\(.*?\)|\d+'), '');
  return t.replaceAll(RegExp(r'\s+'), '');
}

/// Les valeurs qui semblent être la même, écrite de plusieurs façons.
List<List<Value>> lookalikes(ValueKind kind, List<Value> all) {
  final m = <String, List<Value>>{};
  for (final v in all) {
    final k = _likeness(kind, v.text);
    if (k.isNotEmpty) (m[k] ??= []).add(v);
  }
  // « Saint-Denis, 93 » et « Saint-Denis, 974 » sont deux communes.
  String? area(Value v) => RegExp(r'\b(2[ABab]|\d{2,5})\b').firstMatch(v.text)?[1]?.toUpperCase();
  bool twoTowns(List<Value> g) => kind == ValueKind.place && {for (final v in g) area(v)}.length == g.length && !g.any((v) => area(v) == null);
  return [for (final g in m.values) if (g.length > 1 && !twoTowns(g)) g];
}

/// Écrit [to] partout où figure l'une des valeurs [from]. Rend le nombre
/// d'endroits changés. [sameSpot] dit si une position déjà notée convient
/// encore au nouveau nom de lieu.
int replaceValue(TreeEdit e, FamilyTree t, ValueKind kind, Set<String> from, String to, {bool Function((double, double) pin)? sameSpot}) {
  final text = to.trim();
  var n = 0;
  if (text.isEmpty) return 0;
  if (kind == ValueKind.surname) {
    final name = text.replaceAll('/', '');
    for (final p in t.persons.values.where((p) => from.contains(p.surname) && p.surname != name)) {
      final r = e.rec(p.id), line = r.child('NAME') ?? r.add('NAME');
      // Ce qui suit le nom, comme « fils », reste en place.
      final cut = RegExp(r'/[^/]*/?');
      line.value = cut.hasMatch(line.value) ? line.value.replaceFirstMapped(cut, (_) => '/$name/') : TreeEdit.nameValue(p.given, name);
      line.children.removeWhere((c) => c.tag == 'SPFX');
      if (line.child('SURN') != null) line.setText('SURN', name);
      n++;
    }
    return n;
  }
  final recs = <Rec>[...t.persons.values, ...t.families.values];
  final pin = kind != ValueKind.place ? null : [for (final r in recs) for (final x in r.events) if (x.place == text && mapOf(x) != null) x.node.child('PLAC')!.child('MAP')!].firstOrNull;
  for (final r in recs) {
    for (final x in r.events) {
      final now = kind == ValueKind.place ? x.place : _jobOf(x);
      if (now == null || now == text || !from.contains(now)) continue;
      final node = e.rec(r.id).children[x.index];
      if (kind == ValueKind.job) {
        x.detail != null ? node.value = text : node.setText('TYPE', text);
      } else {
        final place = node.child('PLAC')!..value = text;
        final old = mapOf(x);
        if (pin != null || (old != null && !(sameSpot?.call(old) ?? true))) place.children.removeWhere((c) => c.tag == 'MAP');
        if (pin != null) place.children.add(pin.clone());
      }
      n++;
    }
  }
  return n;
}

/// Où ranger une source commune à plusieurs personnes.
enum CiteOn { person, birth, marriage, death }

extension CiteOnInfo on CiteOn {
  String get label => switch (this) {
        CiteOn.person => tr('La fiche', 'The person'),
        CiteOn.birth => tr('La naissance', 'The birth'),
        CiteOn.marriage => tr('Les mariages', 'The marriages'),
        CiteOn.death => tr('Le décès', 'The death'),
      };

  /// Fiche et place du fait (-1 pour la fiche entière), sans doublon : deux
  /// époux choisis ne donnent qu'un mariage.
  List<(Rec, int)> targets(Iterable<Person> who) => {
        for (final p in who)
          ...switch (this) {
            CiteOn.person => [(p as Rec, -1)],
            CiteOn.birth => [if (p.birth != null) (p as Rec, p.birth!.index)],
            CiteOn.death => [if (p.death != null) (p as Rec, p.death!.index)],
            CiteOn.marriage => [for (final f in p.families) if (f.marriage != null) (f as Rec, f.marriage!.index)],
          }
      }.toList();
}

GedNode nodeAt(TreeEdit e, (Rec, int) at) => at.$2 < 0 ? e.rec(at.$1.id) : e.rec(at.$1.id).children[at.$2];
