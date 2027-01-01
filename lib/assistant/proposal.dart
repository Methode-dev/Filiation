/// Une modification proposée par un assistant, à accepter ou à refuser.
library;

import 'dart:io';

import '../gedcom/date.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import '../model/bond.dart';
import '../model/bulk.dart' show ValueKind, ValueKindInfo, replaceValue;
import '../model/deed.dart';
import '../model/proof.dart';
import '../model/refs.dart' show isPersonRef;
import '../model/register.dart';
import '../model/research.dart';
import '../model/tree.dart';
import '../model/witness.dart';
import 'relation.dart';

part 'change.dart';

enum Verdict { pending, accepted, refused }

/// Un seul fait de ce genre par personne : la proposition complète celui qui existe.
const onceTags = {'BIRT', 'BAPM', 'CHR', 'DEAT', 'BURI', 'CREM', 'MARR'};

/// Désigne un fait sans dépendre de sa place dans la fiche : « OCCU#2 ».
String factKey(Rec r, Event e) => '${e.tag}#${r.events.where((x) => x.tag == e.tag).toList().indexWhere((x) => x.index == e.index) + 1}';
Event? factOf(Rec r, String key) {
  final m = RegExp(r'^([A-Z]+)#(\d+)$').firstMatch(key);
  return m == null ? null : r.events.where((e) => e.tag == m[1]).elementAtOrNull(int.parse(m[2]!) - 1);
}

String flatNode(GedNode n) => '${n.tag}|${n.value}|${n.children.map(flatNode).join(';')}';

class Proposal {
  final String id, kind, owner, reason, client;
  final Map<String, dynamic> data;
  final DateTime at;
  Verdict verdict;

  /// L'image de l'acte sur cet ordinateur, à comparer pendant la relecture.
  String? image;

  /// Qui accepte, dans un arbre partagé : une preuve porte son nom.
  String by = '';

  /// La fiche créée quand une nouvelle personne est acceptée.
  String? made;

  /// Les autres propositions : l'une peut s'appuyer sur une autre, « P_P_012 ».
  List<Proposal> peers = const [];
  Proposal({required this.id, required this.kind, required this.owner, required this.data, required this.reason, required this.client, required this.at, this.verdict = Verdict.pending, this.made, this.image});

  Map<String, dynamic> toJson() =>
      {'id': id, 'kind': kind, 'owner': owner, 'data': data, 'reason': reason, 'client': client, 'at': at.toIso8601String(), 'verdict': verdict.name, if (made != null) 'made': made, if (image != null) 'image': image};
  static Proposal? fromJson(Object? j) {
    try {
      final m = (j as Map).cast<String, dynamic>();
      return Proposal(
          id: m['id'] as String, kind: m['kind'] as String, owner: m['owner'] as String, data: (m['data'] as Map).cast(), reason: m['reason'] as String, //
          client: m['client'] as String, at: DateTime.parse(m['at'] as String), verdict: Verdict.values.byName(m['verdict'] as String), made: m['made'] as String?, image: m['image'] as String?);
    } catch (_) {
      return null;
    }
  }

  String? _s(String k) => (data[k] as String?)?.nonEmpty;
  Map<String, dynamic>? get source => (data['source'] as Map?)?.cast<String, dynamic>();

  // ------------------------------------------------- nouvelles personnes et liens

  /// Un acte entier : il se relit dans sa propre fenêtre.
  late final Deed? deed = kind == 'record' ? Deed.fromJson(data) : null;

  /// Modifier ou retirer ce qui existe déjà.
  late final Change? change = kind == 'change' ? Change._(this) : null;

  /// Ce qui a empêché de l'appliquer, à montrer sur la carte.
  String? failed;

  bool get creates => kind == 'person';
  bool get ties => _tie != null;
  Tie? get _tie => kind != 'person' && kind != 'link' ? null : Tie.values.where((x) => x.name == _s('relation')).firstOrNull;
  Bond get _bond => Bond.values.where((x) => x.name == _s('nature')).firstOrNull ?? Bond.birth;
  String get newName => [_s('given'), _s('surname')].nonNulls.join(' ');

  static bool isRef(String id) => RegExp(r'^P_[A-Z]_\d{3,}$').hasMatch(id);

  /// La lettre de sa référence : ce sur quoi elle porte.
  String get letter {
    String fact(Object? key) => switch ('$key'.split('#').first) {
          'BIRT' => 'N',
          'BAPM' || 'CHR' => 'B',
          'MARR' || 'MARB' || 'MARC' || 'MARL' || 'ENGA' => 'M',
          'DEAT' => 'D',
          'BURI' || 'CREM' => 'S',
          _ => 'F'
        };
    final c = change;
    return switch (kind) {
      'person' => 'P',
      'link' => 'L',
      'research' || 'progress' => 'R',
      'record' => switch (deed?.kind) { DeedKind.birth => 'N', DeedKind.baptism => 'B', DeedKind.marriage => 'M', DeedKind.death => 'D', DeedKind.burial => 'S', null => 'F' },
      'fact' => fact(data['tag']),
      _ => switch (c?.op) {
          Op.person || Op.merge => 'P',
          Op.fact => fact(data['tag'] ?? data['fact']),
          Op.bond || Op.proof => 'L',
          Op.register || Op.reading => 'G',
          Op.witness => 'T',
          Op.image => 'I',
          Op.source || Op.mergeSources || Op.replace => 'C',
          Op.remove => switch (Gone.values.where((g) => g.name == data['what']).firstOrNull) {
              Gone.couple || Gone.parent || Gone.partner => 'L',
              Gone.fact => fact(data['fact']),
              Gone.citation || Gone.source => 'C',
              Gone.witness => 'T',
              Gone.research => 'R',
              Gone.image => 'I',
              _ => 'P'
            },
          null => 'F'
        }
    };
  }

  String get letterLabel => switch (letter) {
        'N' => tr('N : naissance', 'N: birth'),
        'B' => tr('B : baptême', 'B: baptism'),
        'M' => tr('M : mariage', 'M: marriage'),
        'D' => tr('D : décès', 'D: death'),
        'S' => tr('S : sépulture', 'S: burial'),
        'P' => tr('P : personne', 'P: person'),
        'L' => tr('L : lien de famille', 'L: family link'),
        'R' => tr('R : recherche', 'R: search'),
        'G' => tr('G : registre', 'G: register'),
        'T' => tr('T : témoin', 'T: witness'),
        'I' => tr('I : image', 'I: image'),
        'C' => tr('C : source ou correction générale', 'C: source or general correction'),
        _ => tr('F : autre fait', 'F: other event'),
      };
  String get verdictLabel => switch (verdict) {
        Verdict.pending => tr('à relire', 'to review'),
        Verdict.accepted => tr('acceptée', 'accepted'),
        Verdict.refused => tr('refusée', 'refused'),
      };

  /// Ce que l'utilisateur tape : « p_n_4 » ou « PN4 » désigne P_N_004. Sans
  /// numéro, le début suffit : « p_n ».
  static String? readRef(String q) {
    final m = RegExp(r'^p[\s_-]*([a-z])(?:[\s_-]*0*(\d{1,7}))?[\s_-]*$').firstMatch(fold(q.trim()));
    if (m == null || (m[2] == null && !RegExp('[_-]').hasMatch(q))) return null;
    return 'P_${m[1]!.toUpperCase()}_${m[2]?.padLeft(3, '0') ?? ''}';
  }

  /// La même sous une autre référence, pour celles numérotées « P12 » avant.
  Proposal renamed(Map<String, String> to) {
    String as(String v) => to[v] ?? v;
    return Proposal(
        id: as(id), kind: kind, owner: kind == 'link' || kind == 'person' ? as(owner) : owner, reason: reason, client: client, at: at, verdict: verdict, made: made, image: image, //
        data: {for (final e in data.entries) e.key: kind != 'record' && kind != 'change' && const {'relative', 'other_parent'}.contains(e.key) ? as('${e.value}') : e.value});
  }
  Proposal? _peer(String ref) => peers.where((x) => x.id == ref && x.creates).firstOrNull;

  /// Les personnes citées : fiches de l'arbre ou propositions.
  List<String> get refs => [if (kind == 'link') owner, _s('relative'), _s('other_parent')].nonNulls.where((r) => r != 'unknown').toList();

  /// La fiche désignée, si elle existe déjà. Un numéro repris par une autre
  /// personne après une annulation ne compte pas.
  Person? resolve(FamilyTree t, String? ref) {
    if (ref == null || ref == 'unknown') return null;
    if (!isRef(ref)) return t.persons[ref];
    final x = _peer(ref), p = x?.made == null ? null : t.persons[x!.made];
    if (p == null) return null;
    bool same(String? a, String b) => a != null && fold(a) == fold(b);
    return same(x!._s('given'), p.given) || same(x._s('surname'), p.surname) ? p : null;
  }

  String _nameOf(FamilyTree t, String? ref) => ref == null ? '' : resolve(t, ref)?.name.nonEmpty ?? _peer(ref)?.newName ?? tr('Fiche supprimée', 'Deleted record');

  /// Les propositions à accepter d'abord, dans l'ordre.
  List<Proposal> get waitsFor {
    final out = <Proposal>[];
    void add(Proposal x) {
      for (final r in x.refs.where(isRef)) {
        final y = x._peer(r);
        if (y == null || y.verdict != Verdict.pending || out.contains(y) || y == this) continue;
        add(y);
        out.add(y);
      }
    }

    add(this);
    return out;
  }

  String? _tieProblem(FamilyTree t) {
    for (final r in refs) {
      if (resolve(t, r) != null) continue;
      final y = isRef(r) ? _peer(r) : null;
      return switch (y?.verdict) {
        Verdict.pending => tr('Acceptez d’abord cette personne proposée : ${y?.newName}.', 'Accept the proposed record of ${y?.newName} first.'),
        Verdict.refused => tr('Vous avez refusé une personne dont celle-ci dépend : ${y?.newName}.', 'You refused the record of ${y?.newName}, which this one needs.'),
        _ => tr('Une des personnes à lier n’est plus dans l’arbre.', 'One of the people to link is no longer in the tree.'),
      };
    }
    final to = resolve(t, _s('relative'));
    return _tie == null || to == null ? null : tieProblem(_tie!, creates ? null : resolve(t, owner), to, other: resolve(t, _s('other_parent')), bond: _bond);
  }

  /// Des fiches de l'arbre qui pourraient être cette nouvelle personne.
  List<Person> lookalikes(FamilyTree t) {
    if (!creates || _s('given') == null || _s('surname') == null) return const [];
    int? year(String k) => _s(k) == null ? null : GedDate.fromInput(_s(k)!)?.year;
    final first = fold(_s('given')!).split(' ').first, last = fold(_s('surname')!), born = year('birth_date'), died = year('death_date');
    bool near(int? a, int? b) => a == null || b == null || (a - b).abs() <= 3;
    return [
      for (final p in t.persons.values)
        if (fold(p.surname) == last && fold(p.given).split(' ').contains(first) && near(born, p.birthYear) && near(died, p.deathDate?.year)) p
    ];
  }

  Rec? rec(FamilyTree t) => t.persons[owner] ?? t.families[owner] ?? (isRef(owner) ? resolve(t, owner) : null);
  Person? person(FamilyTree t) => switch (rec(t)) { Person p => p, Family f => f.partners.firstOrNull ?? f.children.firstOrNull, _ => null };
  String subject(FamilyTree t) => change != null ? change!.subject(t) : deed != null ? [Who.main, if (deed!.kind == DeedKind.marriage) Who.spouse].map(deed!.nameOf).join(tr(' et ', ' and ')) : creates ? newName : isRef(owner) ? _nameOf(t, owner) : switch (rec(t)) { Person p => p.name, Family f => f.partners.map((p) => p.name).join(tr(' et ', ' and ')), _ => tr('Fiche supprimée', 'Deleted record') };

  Event? _target(FamilyTree t) {
    final r = rec(t), tag = _s('tag');
    if (r == null || tag == null) return null;
    if (_s('fact') != null) return factLike(r, _s('fact')!, _s('was'));
    if (!onceTags.contains(tag)) return null;
    return r.event(tag) ?? (tag == 'BAPM' ? r.event('CHR') : tag == 'CHR' ? r.event('BAPM') : null);
  }

  Research? _research(FamilyTree t) => rec(t)?.research.where((r) => r.question == _s('was')).firstOrNull;

  /// Pourquoi elle ne peut plus s'appliquer, sinon null.
  String? problem(FamilyTree t) {
    if (change != null) return change!.problem(t);
    if (creates || kind == 'link') return _tieProblem(t);
    if (kind == 'record') return deed == null ? tr('Cet acte est illisible.', 'This record cannot be read.') : null;
    if (rec(t) == null) return tr('Cette fiche n’existe plus.', 'This record no longer exists.');
    final e = _s('fact') == null ? null : _target(t);
    if (kind == 'progress' ? _research(t) == null : _s('fact') != null && (e == null || flatNode(e.node) != _s('was'))) {
      return tr('La fiche a changé depuis cette proposition. Demandez-en une nouvelle à l’assistant.', 'The record has changed since this proposal. Ask the assistant for a new one.');
    }
    return null;
  }

  String title(FamilyTree t) {
    if (change != null) return change!.title(t);
    if (creates) return tr('Nouvelle personne', 'New person');
    if (kind == 'link') return tr('Nouveau lien', 'New link');
    if (deed != null) return tr('Acte : ${deed!.kind.label.toLowerCase()}', 'Record: ${deed!.kind.label.toLowerCase()}');
    if (kind != 'fact') return kind == 'research' ? tr('Recherche à noter', 'Search to note') : tr('Avancée d’une recherche', 'Progress on a search');
    final e = _target(t), tag = _s('tag')!;
    final name = _s('title') ?? e?.label ?? eventLabel(tag);
    return e == null ? tr('Nouveau : $name', 'New: $name') : tr('Modifier : $name', 'Change: $name');
  }

  /// Ce qui change : intitulé, valeur actuelle, valeur proposée.
  List<(String, String?, String)> lines(FamilyTree t) {
    if (change != null) return change!.lines(t);
    final d = deed;
    if (d != null) {
      return [
        if (d.date.isNotEmpty) (tr('Date', 'Date'), null, d.day?.label ?? d.date),
        if (d.place.isNotEmpty) (tr('Lieu', 'Place'), null, d.place),
        for (final w in d.kind.people)
          if (!d[w].isEmpty) (d.roleOf(w), null, [d.nameOf(w), d[w].born, d[w].job].where((s) => s.isNotEmpty).join(', ')),
        if (d.present.isNotEmpty) (tr('Présents', 'Present'), null, d.present.map((x) => x.name).join(', ')),
      ];
    }
    if (creates || kind == 'link') {
      String when(String k) => [_s('${k}_date') == null ? null : GedDate.fromInput(_s('${k}_date')!)?.label ?? _s('${k}_date'), _s('${k}_place')].nonNulls.join(', ');
      final sex = creates ? _s('sex') ?? 'U' : resolve(t, owner)?.sex ?? _peer(owner)?._s('sex') ?? 'U';
      return [
        if (_tie != null) (tr('Lien', 'Link'), null, '${tieLabel(_tie!, sex, _bond)} ${_nameOf(t, _s('relative'))}'),
        if (_s('other_parent') != null)
          (tr('Autre parent', 'Other parent'), null, _s('other_parent') == 'unknown' ? tr('inconnu', 'unknown') : _nameOf(t, _s('other_parent'))),
        if (when('marriage').isNotEmpty) (tr('Mariage', 'Marriage'), null, when('marriage')),
        if (creates && sex != 'U') (tr('Sexe', 'Sex'), null, sex == 'M' ? tr('Homme', 'Male') : tr('Femme', 'Female')),
        if (when('birth').isNotEmpty) (tr('Naissance', 'Birth'), null, when('birth')),
        if (when('death').isNotEmpty) (tr('Décès', 'Death'), null, when('death')),
        if (_s('occupation') != null) (tr('Profession', 'Occupation'), null, _s('occupation')!),
        if (_s('note') != null) (tr('Note', 'Note'), null, _s('note')!),
      ];
    }
    final e = kind == 'fact' ? _target(t) : null, r = kind == 'progress' ? _research(t) : null;
    final date = _s('date') == null ? null : GedDate.fromInput(_s('date')!)?.label ?? _s('date')!;
    final state = ResearchState.values.where((s) => s.name == _s('state')).firstOrNull;
    return [
      if (_s('question') != null) (tr('Question', 'Question'), _s('was'), _s('question')!),
      if (kind == 'progress' && _s('question') == null) (tr('Recherche', 'Search'), null, _s('was')!),
      if (state != null) (tr('État', 'State'), r?.state.label, state.label),
      if (date != null) (tr('Date', 'Date'), r?.date?.label ?? e?.date?.label, date),
      if (_s('place') != null) (tr('Lieu', 'Place'), e?.place, _s('place')!),
      if (_s('detail') != null) (tr('Précision', 'Detail'), e?.detail, _s('detail')!),
      if (_s('document') != null) (tr('Document', 'Document'), null, _s('document')!),
      if (_s('repository') != null) (tr('Dépôt', 'Repository'), null, [_s('repository'), _s('call_number')].nonNulls.join(', ')),
      if (_s('note') != null) (kind == 'fact' ? tr('Note ajoutée', 'Note added') : tr('Résultat', 'Result'), r?.result, _s('note')!),
    ].where((l) => l.$2 != l.$3).toList();
  }

  /// La source créée pendant cette modification, citée ensuite plusieurs fois.
  String? _cited;

  void apply(TreeEdit e, FamilyTree t, {String? image}) {
    _cited = null;
    if (change != null) return change!.apply(e, t, image: image);
    if (creates || kind == 'link') return _join(e, t);
    final to = e.rec(owner);
    final date = _s('date') == null ? null : GedDate.fromInput(_s('date')!)?.gedcom;
    if (kind != 'fact') {
      final n = kind == 'research' ? to.add(researchTag) : to.children[_research(t)!.index];
      return writeResearch(n,
          question: _s('question'), state: ResearchState.values.where((s) => s.name == _s('state')).firstOrNull, date: date, //
          document: _s('document'), repository: _s('repository'), callNumber: _s('call_number'), result: _s('note'));
    }
    final old = _target(t);
    final n = old == null ? to.add(_s('tag')!) : to.children[old.index];
    if (date != null) n.setText('DATE', date);
    if (_s('place') != null && _s('place') != old?.place) {
      n.child('PLAC')?.children.removeWhere((c) => c.tag == 'MAP');
      n.setText('PLAC', _s('place'));
    }
    if (_s('title') != null && (n.tag == 'EVEN' || n.tag == 'FACT')) n.setText('TYPE', _s('title'));
    if (_s('detail') != null) n.value = _s('detail')!;
    if (_s('note') != null) n.add('NOTE', _s('note')!);
    if (source != null) _cite(e, t, n);
    if (n.children.isEmpty && n.value.isEmpty) n.value = 'Y';
    if (n.children.isNotEmpty && n.value == 'Y') n.value = '';
  }

  void _join(TreeEdit e, FamilyTree t) {
    void fact(GedNode r, String tag, String k) {
      final d = _s('${k}_date') == null ? null : GedDate.fromInput(_s('${k}_date')!)?.gedcom;
      if (d == null && _s('${k}_place') == null) return;
      final n = r.child(tag) ?? r.add(tag);
      if (n.value == 'Y') n.value = '';
      if (d != null && n.text('DATE') == null) n.setText('DATE', d);
      if (_s('${k}_place') != null && n.text('PLAC') == null) n.setText('PLAC', _s('${k}_place'));
      _cite(e, t, n);
    }

    final String id;
    if (creates) {
      id = made = e.person(given: _s('given') ?? '', surname: _s('surname') ?? '', sex: _s('sex') ?? 'U');
      fact(e.rec(id), 'BIRT', 'birth');
      fact(e.rec(id), 'DEAT', 'death');
      if (_s('occupation') != null) e.rec(id).add('OCCU', _s('occupation')!);
      if (_s('note') != null) e.rec(id).add('NOTE', _s('note')!);
      _cite(e, t, e.rec(id));
    } else {
      id = resolve(t, owner)!.id;
    }
    final tie = _tie;
    if (tie == null) return;
    final to = resolve(t, _s('relative'))!.id;
    final fam = tieTogether(e, tie, id, to, other: resolve(t, _s('other_parent'))?.id, bond: _bond);
    if (tie == Tie.partner) fact(e.rec(fam), 'MARR', 'marriage');
    // La source du lien va au couple, ou à l'enfant dont elle nomme les parents.
    if (!creates) _cite(e, t, e.rec(tie == Tie.partner ? fam : tie == Tie.parent ? to : id));
  }

  void _cite(TreeEdit e, FamilyTree t, GedNode n) {
    String? v(String k) => (source![k] as String?)?.nonEmpty;
    var id = _cited ?? t.sources.values.where((s) => fold(s.title) == fold(v('title')!)).firstOrNull?.id;
    if (id == null) {
      id = _cited = e.create('SOUR');
      e.rec(id).add('TITL', v('title')!);
      e.keptAt(id, v('repository') ?? '', v('call_number') ?? '');
    }
    final page = [v('page'), v('url')].nonNulls.join(', ');
    final same = n.all('SOUR').where((c) => c.pointer == id && (c.text('PAGE') ?? '') == page).firstOrNull;
    final c = same ?? n.add('SOUR', '@$id@');
    if (same == null && page.isNotEmpty) c.add('PAGE', page);
    if (v('transcription') != null && Citation(c).quote == null) writeQuote(c, v('transcription')!);
    final q = source!['reliability'] as int?;
    if (q != null && Citation(c).quality == null) c.setText('QUAY', '$q');
  }
}
