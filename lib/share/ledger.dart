/// Le travail à plusieurs appareils, sans fichier disputé.
///
/// Chaque appareil note ses modifications dans son propre journal. Tous
/// rejouent l'ensemble, dans le même ordre, sur la même version d'origine :
/// ils arrivent donc au même arbre, quel que soit l'ordre d'arrivée.
library;

import 'dart:convert';

import '../gedcom/node.dart';

String flat(GedNode n) => '${n.tag}\u0001${n.value}\u0001${n.children.map(flat).join('\u0002')}\u0003';

List<Object?> _pack(GedNode n) => [n.tag, n.value, if (n.children.isNotEmpty) n.children.map(_pack).toList()];
GedNode _unpack(Object? j) {
  final l = j as List;
  return GedNode(l[0] as String, value: l[1] as String, children: l.length > 2 ? [for (final c in l[2] as List) _unpack(c)] : null);
}

/// Ce qui a changé sous une fiche ou une ligne.
class Kids {
  final List<GedNode> drops = [];
  final List<(int, GedNode)> adds = [];
  final List<(GedNode, GedNode)> mods = [];
  bool get isEmpty => drops.isEmpty && adds.isEmpty && mods.isEmpty;

  Kids();
  factory Kids.between(GedNode a, GedNode b) {
    final k = Kids(), left = <String, List<GedNode>>{};
    for (final c in a.children) {
      (left[flat(c)] ??= []).add(c);
    }
    final fresh = <(int, GedNode)>[];
    for (final (i, c) in b.children.indexed) {
      final same = left[flat(c)];
      same == null || same.isEmpty ? fresh.add((i, c)) : same.removeAt(0);
    }
    final gone = [for (final c in a.children) if (left[flat(c)]!.remove(c)) c];
    for (final (i, c) in fresh) {
      final was = gone.where((g) => g.tag == c.tag && g.value == c.value).firstOrNull ?? gone.where((g) => g.tag == c.tag).firstOrNull;
      if (was == null) {
        k.adds.add((i, c));
      } else {
        gone.remove(was);
        k.mods.add((was, c));
      }
    }
    k.drops.addAll(gone);
    return k;
  }

  Map<String, dynamic> toJson() => {
        if (drops.isNotEmpty) 'drop': drops.map(_pack).toList(),
        if (adds.isNotEmpty) 'add': [for (final (i, n) in adds) [i, _pack(n)]],
        if (mods.isNotEmpty) 'mod': [for (final (a, b) in mods) [_pack(a), _pack(b)]],
      };
  Kids.fromJson(Map<String, dynamic> j) {
    drops.addAll([for (final x in j['drop'] as List? ?? const []) _unpack(x)]);
    adds.addAll([for (final x in j['add'] as List? ?? const []) ((x as List)[0] as int, _unpack(x[1]))]);
    mods.addAll([for (final x in j['mod'] as List? ?? const []) (_unpack((x as List)[0]), _unpack(x[1]))]);
  }
}

class RecordChange {
  final String id;

  /// La fiche entière quand elle est créée.
  final GedNode? made;
  final bool gone;
  final Kids? kids;

  /// Nouveau texte d'une note partagée.
  final String? value;
  const RecordChange(this.id, {this.made, this.gone = false, this.kids, this.value});

  Map<String, dynamic> toJson() => {'id': id, if (made != null) 'new': _pack(made!), if (gone) 'del': true, if (value != null) 'value': value, ...?kids?.toJson()};
  factory RecordChange.fromJson(Map<String, dynamic> j) {
    if (j['del'] == true) return RecordChange(j['id'] as String, gone: true);
    if (j['new'] != null) return RecordChange(j['id'] as String, made: _unpack(j['new'])..xref = j['id'] as String);
    return RecordChange(j['id'] as String, kids: Kids.fromJson(j), value: j['value'] as String?);
  }
}

/// D'une version de l'arbre à l'autre. L'en-tête du fichier ne compte pas.
List<RecordChange> changesBetween(List<GedNode> a, List<GedNode> b) {
  final old = {for (final r in a) if (r.xref != null) r.xref!: r}, out = <RecordChange>[];
  final now = <String>{};
  for (final r in b) {
    final id = r.xref;
    if (id == null) continue;
    now.add(id);
    final was = old[id];
    if (identical(was, r)) continue;
    if (was == null) {
      out.add(RecordChange(id, made: r));
      continue;
    }
    final k = Kids.between(was, r), v = was.value == r.value ? null : r.value;
    if (!k.isEmpty || v != null) out.add(RecordChange(id, kids: k, value: v));
  }
  for (final id in old.keys) {
    if (!now.contains(id)) out.add(RecordChange(id, gone: true));
  }
  return out;
}

/// Une modification, telle qu'un appareil l'a notée.
class Entry {
  final String device;

  /// Rang dans le journal de l'appareil, puis dans l'ordre commun.
  final int n, turn;

  /// Ce que l'appareil connaissait des autres à ce moment.
  final Map<String, int> seen;
  final DateTime at;
  final String by, label;
  final List<RecordChange> changes;

  /// Règles de l'appareil qui l'a écrite ; 0 avant la 1.0.
  final int rules;
  Entry({this.rules = mergeRules, required this.device, required this.n, required this.turn, required this.seen, required this.at, required this.by, required this.label, required this.changes});

  bool knew(Entry o) => o.device == device ? o.n <= n : (seen[o.device] ?? 0) >= o.n;
  bool apart(Entry o) => !knew(o) && !o.knew(this);

  String toLine() => jsonEncode({'n': n, 't': turn, 'seen': seen, 'at': at.toUtc().toIso8601String(), 'by': by, 'label': label, 'changes': changes, if (rules > 0) 'regles': rules});
  static Entry? fromLine(String device, String line) {
    try {
      final j = (jsonDecode(line) as Map).cast<String, dynamic>();
      return Entry(
          rules: j['regles'] as int? ?? 0, device: device, n: j['n'] as int, turn: j['t'] as int, seen: (j['seen'] as Map).cast(), at: DateTime.parse(j['at'] as String), by: j['by'] as String, label: j['label'] as String, //
          changes: [for (final c in j['changes'] as List) RecordChange.fromJson((c as Map).cast())]);
    } catch (_) {
      return null;
    }
  }
}

/// Un journal, jusqu'à la première ligne incomplète : la suite arrivera.
List<Entry> readLog(String device, String text) {
  final out = <Entry>[];
  for (final line in text.split('\n')) {
    if (line.trim().isEmpty) continue;
    final e = Entry.fromLine(device, line);
    if (e == null || e.n != out.length + 1) break;
    out.add(e);
  }
  return out;
}

/// Deux appareils ont changé la même ligne chacun de son côté.
class Dispute {
  final String id, byFirst, bySecond;
  final GedNode first, second;
  const Dispute(this.id, this.first, this.byFirst, this.second, this.bySecond);
}

class Replay {
  final List<GedNode> roots;
  final List<Dispute> disputes;

  /// Suppressions écartées : un autre appareil travaillait encore sur la fiche.
  final List<Entry> spared;
  const Replay(this.roots, this.disputes, this.spared);
}

const _links = {'HUSB', 'WIFE', 'CHIL', 'FAMC', 'FAMS'};

/// La façon de réunir les journaux. Elle doit rester la même partout : deux
/// règles différentes donnent deux arbres. 1 : de la 0.9.0 à la 0.10.0. 2 : depuis
/// la 0.11.0, deux valeurs contraires d'une preuve ou d'un registre se signalent.
const mergeRules = 2;
const _single1 = {'DATE', 'PLAC', 'TYPE', 'PAGE', 'QUAY', 'AGE', 'CAUS', 'PEDI', 'FILE', 'FORM', 'TITL', 'CALN', 'RELA', 'ROLE', 'MAP', 'LATI', 'LONG', 'DATA'};
const _single2 = {..._single1, '_ROLE', '_PARE', '_ASIDE', '_KNOWN', '_ACTS', '_IMGS', 'WWW', '_ID', '_EVEN', 'STAT'};

/// Réunit deux corrections de la même ligne, ou null si elles se contredisent.
GedNode? reconcile(GedNode was, GedNode a, GedNode b, [int rules = mergeRules]) {
  final String value;
  if (a.value == was.value || a.value == b.value) {
    value = b.value;
  } else if (b.value == was.value) {
    value = a.value;
  } else {
    return null;
  }
  final out = b.clone()..value = value, mine = Kids.between(was, a), theirs = Kids.between(was, b);
  int at(GedNode n) => out.children.indexWhere((c) => flat(c) == flat(n));
  for (final d in mine.drops) {
    final i = at(d);
    if (i >= 0) out.children.removeAt(i);
  }
  for (final (from, to) in mine.mods) {
    final i = at(from);
    if (i >= 0) {
      out.children[i] = to.clone();
      continue;
    }
    if (at(to) >= 0) continue;
    final other = theirs.mods.where((m) => flat(m.$1) == flat(from)).firstOrNull?.$2;
    if (other == null) {
      out.children.add(to.clone());
      continue;
    }
    final both = reconcile(from, to, other, rules), j = at(other);
    if (both == null || j < 0) return null;
    out.children[j] = both;
  }
  for (final (i, n) in mine.adds) {
    if (at(n) >= 0) continue;
    if ((rules < 2 ? _single1 : _single2).contains(n.tag) && out.child(n.tag) != null) return null;
    out.children.insert(i.clamp(0, out.children.length), n.clone());
  }
  return out;
}

class _Book {
  final int rules;
  _Book([this.rules = mergeRules]);
  final Map<String, GedNode> records = {};
  final Set<String> own = {};

  /// Ce qu'une ligne est devenue, et par qui.
  final Map<String, (GedNode, String)> became = {};
  final List<Dispute> disputes = [];

  GedNode? rec(String id) {
    final r = records[id];
    if (r == null || !own.add(id)) return r;
    return records[id] = r.clone();
  }

  static int _at(GedNode r, String f) => r.children.indexWhere((c) => flat(c) == f);

  void _put(GedNode r, int i, GedNode n) {
    if (_at(r, flat(n)) >= 0) return;
    if (n.tag == 'SEX') {
      r.children.removeWhere((c) => c.tag == 'SEX');
    } else if (_links.contains(n.tag)) {
      final same = r.children.indexWhere((c) => c.tag == n.tag && c.value == n.value);
      if (same >= 0) {
        r.children[same] = n.clone();
        return;
      }
    }
    r.children.insert(i.clamp(0, r.children.length), n.clone());
  }

  void apply(RecordChange c, String by) {
    if (c.gone) {
      records.remove(c.id);
      return;
    }
    final made = c.made;
    if (made != null && !records.containsKey(c.id)) {
      records[c.id] = made.clone();
      own.add(c.id);
      return;
    }
    final r = rec(c.id);
    if (r == null) return;
    if (made != null) {
      for (final (i, n) in made.children.indexed) {
        _put(r, i, n);
      }
      return;
    }
    if (c.value != null) r.value = c.value!;
    final k = c.kids!;
    for (final d in k.drops) {
      final i = _at(r, flat(d));
      if (i >= 0) r.children.removeAt(i);
    }
    for (final (was, now) in k.mods) {
      final key = '${c.id}\u0004', f = flat(was), i = _at(r, f);
      if (i >= 0) {
        if (_at(r, flat(now)) >= 0) {
          r.children.removeAt(i);
        } else {
          r.children[i] = now.clone();
        }
        became['$key$f'] = (now, by);
        continue;
      }
      if (_at(r, flat(now)) >= 0) continue;
      // Changée ailleurs entre-temps : suit ce qu'elle est devenue.
      var next = became['$key$f'];
      final met = <String>{f};
      while (next != null && _at(r, flat(next.$1)) < 0 && met.add(flat(next.$1))) {
        next = became['$key${flat(next.$1)}'];
      }
      final j = next == null ? -1 : _at(r, flat(next.$1));
      if (j < 0) {
        _put(r, r.children.length, now);
        continue;
      }
      final both = now.tag == 'SEX' ? now.clone() : reconcile(was, now, next!.$1, rules);
      if (both != null) {
        became['$key${flat(next!.$1)}'] = (both, by);
        r.children[j] = both;
      } else {
        disputes.add(Dispute(c.id, next!.$1, next.$2, now, by));
        r.children.insert(j + 1, now.clone());
      }
    }
    for (final (i, n) in k.adds) {
      _put(r, i, n);
    }
  }
}

int _order(Entry a, Entry b) => a.turn != b.turn ? a.turn.compareTo(b.turn) : a.device != b.device ? a.device.compareTo(b.device) : a.n.compareTo(b.n);

/// L'arbre commun, à partir de la version d'origine et de tous les journaux.
Replay replay(List<GedNode> origin, Iterable<Entry> all, {int rules = mergeRules}) {
  final list = all.toList()..sort(_order);
  // Une fiche sur laquelle quelqu'un travaille encore ne disparaît pas.
  final touched = <String, List<Entry>>{}, spared = <Entry>{};
  for (final e in list) {
    for (final c in e.changes) {
      if (!c.gone) (touched[c.id] ??= []).add(e);
    }
  }
  for (final e in list) {
    if (e.changes.any((c) => c.gone && (touched[c.id]?.any(e.apart) ?? false))) spared.add(e);
  }
  final b = _Book(rules);
  final head = <GedNode>[], tail = <GedNode>[];
  for (final r in origin) {
    r.xref != null ? b.records[r.xref!] = r : (r.tag == 'TRLR' ? tail : head).add(r);
  }
  for (final e in list) {
    if (spared.contains(e)) continue;
    for (final c in e.changes) {
      b.apply(c, e.by);
    }
  }
  bool here(Dispute d, GedNode n) => b.records[d.id]?.children.any((c) => flat(c) == flat(n)) ?? false;
  return Replay([...head, ...b.records.values, ...tail], [for (final d in b.disputes) if (here(d, d.first) && here(d, d.second)) d], spared.toList());
}

/// Porte les mêmes changements sur une autre version, pour garder l'annulation.
List<GedNode> patched(List<GedNode> roots, List<RecordChange> changes) {
  if (changes.isEmpty) return roots;
  final b = _Book();
  final head = <GedNode>[], tail = <GedNode>[];
  for (final r in roots) {
    r.xref != null ? b.records[r.xref!] = r : (r.tag == 'TRLR' ? tail : head).add(r);
  }
  for (final c in changes) {
    b.apply(c, '');
  }
  return [...head, ...b.records.values, ...tail];
}
