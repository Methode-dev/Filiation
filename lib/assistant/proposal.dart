/// Une modification proposée par un assistant, à accepter ou à refuser.
library;

import '../gedcom/date.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import '../model/research.dart';
import '../model/tree.dart';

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
  Proposal({required this.id, required this.kind, required this.owner, required this.data, required this.reason, required this.client, required this.at, this.verdict = Verdict.pending});

  Map<String, dynamic> toJson() =>
      {'id': id, 'kind': kind, 'owner': owner, 'data': data, 'reason': reason, 'client': client, 'at': at.toIso8601String(), 'verdict': verdict.name};
  static Proposal? fromJson(Object? j) {
    try {
      final m = (j as Map).cast<String, dynamic>();
      return Proposal(
          id: m['id'] as String, kind: m['kind'] as String, owner: m['owner'] as String, data: (m['data'] as Map).cast(), reason: m['reason'] as String, //
          client: m['client'] as String, at: DateTime.parse(m['at'] as String), verdict: Verdict.values.byName(m['verdict'] as String));
    } catch (_) {
      return null;
    }
  }

  String? _s(String k) => (data[k] as String?)?.nonEmpty;
  Map<String, dynamic>? get source => (data['source'] as Map?)?.cast<String, dynamic>();

  Rec? rec(FamilyTree t) => t.persons[owner] ?? t.families[owner];
  Person? person(FamilyTree t) => switch (rec(t)) { Person p => p, Family f => f.partners.firstOrNull ?? f.children.firstOrNull, _ => null };
  String subject(FamilyTree t) => switch (rec(t)) { Person p => p.name, Family f => f.partners.map((p) => p.name).join(tr(' et ', ' and ')), _ => tr('Fiche supprimée', 'Deleted record') };

  Event? _target(FamilyTree t) {
    final r = rec(t), tag = _s('tag');
    if (r == null || tag == null) return null;
    if (_s('fact') != null) return factOf(r, _s('fact')!);
    if (!onceTags.contains(tag)) return null;
    return r.event(tag) ?? (tag == 'BAPM' ? r.event('CHR') : tag == 'CHR' ? r.event('BAPM') : null);
  }

  Research? _research(FamilyTree t) => rec(t)?.research.where((r) => r.question == _s('was')).firstOrNull;

  /// Pourquoi elle ne peut plus s'appliquer, sinon null.
  String? problem(FamilyTree t) {
    if (rec(t) == null) return tr('Cette fiche n’existe plus.', 'This record no longer exists.');
    final e = _s('fact') == null ? null : _target(t);
    if (kind == 'progress' ? _research(t) == null : _s('fact') != null && (e == null || flatNode(e.node) != _s('was'))) {
      return tr('La fiche a changé depuis cette proposition. Demandez-en une nouvelle à l’assistant.', 'The record has changed since this proposal. Ask the assistant for a new one.');
    }
    return null;
  }

  String title(FamilyTree t) {
    if (kind != 'fact') return kind == 'research' ? tr('Recherche à noter', 'Search to note') : tr('Avancée d’une recherche', 'Progress on a search');
    final e = _target(t), tag = _s('tag')!;
    final name = _s('title') ?? e?.label ?? eventLabel(tag);
    return e == null ? tr('Nouveau : $name', 'New: $name') : tr('Modifier : $name', 'Change: $name');
  }

  /// Ce qui change : intitulé, valeur actuelle, valeur proposée.
  List<(String, String?, String)> lines(FamilyTree t) {
    final e = kind == 'fact' ? _target(t) : null, r = kind == 'progress' ? _research(t) : null;
    final date = _s('date') == null ? null : GedDate.fromInput(_s('date')!)?.label ?? _s('date')!;
    final state = ResearchState.values.where((s) => s.name == _s('state')).firstOrNull;
    return [
      if (_s('question') != null) (tr('Question', 'Question'), null, _s('question')!),
      if (kind == 'progress') (tr('Recherche', 'Search'), null, _s('was')!),
      if (state != null) (tr('État', 'State'), r?.state.label, state.label),
      if (date != null) (tr('Date', 'Date'), r?.date?.label ?? e?.date?.label, date),
      if (_s('place') != null) (tr('Lieu', 'Place'), e?.place, _s('place')!),
      if (_s('detail') != null) (tr('Précision', 'Detail'), e?.detail, _s('detail')!),
      if (_s('document') != null) (tr('Document', 'Document'), null, _s('document')!),
      if (_s('repository') != null) (tr('Dépôt', 'Repository'), null, [_s('repository'), _s('call_number')].nonNulls.join(', ')),
      if (_s('note') != null) (kind == 'fact' ? tr('Note ajoutée', 'Note added') : tr('Résultat', 'Result'), r?.result, _s('note')!),
    ].where((l) => l.$2 != l.$3).toList();
  }

  void apply(TreeEdit e, FamilyTree t) {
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

  void _cite(TreeEdit e, FamilyTree t, GedNode n) {
    String? v(String k) => (source![k] as String?)?.nonEmpty;
    var id = t.sources.values.where((s) => fold(s.title) == fold(v('title')!)).firstOrNull?.id;
    if (id == null) {
      id = e.create('SOUR');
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
