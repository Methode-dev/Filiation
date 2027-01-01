/// Ce qui prouve un lien entre un enfant et un parent.
///
/// Le GEDCOM 5.5.1 ne prévoit pas de source sur ce lien. Chaque preuve est une
/// ligne `_PROOF` sous `FAMC`, que les autres logiciels gardent ou ignorent :
///
///     1 FAMC @F1@
///     2 _PROOF @S1@
///     3 _PARE @I5@
///     3 _ROLE PROVES
library;

import '../i18n.dart';
import '../gedcom/date.dart';
import '../gedcom/node.dart';
import 'research.dart' show plainText;
import 'tree.dart';

const proofTag = '_PROOF', proofParentTag = '_PARE', _roleTag = '_ROLE', _asideTag = '_ASIDE', _knownTag = '_KNOWN', _byTag = '_BY';

/// [silent] : l'acte a été relu et ne dit rien de ce parent.
enum ProofRole { proves, supports, contradicts, silent }

extension ProofRoleInfo on ProofRole {
  String get code => switch (this) { ProofRole.proves => 'PROVES', ProofRole.supports => 'SUPPORTS', ProofRole.contradicts => 'CONTRADICTS', ProofRole.silent => 'SILENT' };
  String get label => switch (this) { ProofRole.proves => tr('Prouve', 'Proves'), ProofRole.supports => tr('Appuie', 'Supports'), ProofRole.contradicts => tr('Contredit', 'Contradicts'), ProofRole.silent => tr('Ne dit rien', 'Says nothing') };
}

/// Du plus faible au plus fort : l'ordre sert à comparer deux liens.
enum LinkState { contested, none, review, supported, proven }

extension LinkStateInfo on LinkState {
  String get label => switch (this) {
        LinkState.contested => tr('Contesté', 'Contested'),
        LinkState.none => tr('Sans acte', 'No record'),
        LinkState.review => tr('À relire', 'To review'),
        LinkState.supported => tr('Appuyé', 'Supported'),
        LinkState.proven => tr('Prouvé', 'Proven'),
      };
}

/// Un enfant et l'un de ses parents : chacun se prouve séparément.
typedef Link = (Person child, Person parent);

/// Un acte cité sur la fiche de l'enfant ou sur une de ses unions.
typedef Act = ({Rec owner, Event event, Citation cite});

class Proof {
  final Person child;
  final String famId;

  /// Rang parmi les `_PROOF` de ce lien de famille.
  final int index;
  final GedNode node;

  /// La même citation ailleurs sur la fiche : elle porte l'image et le texte.
  final Act? act;
  Proof(this.child, this.famId, this.index, this.node, this.act);

  String? get parentId => node.child(proofParentTag)?.pointer;
  ProofRole get role => ProofRole.values.where((r) => r.code == node.text(_roleTag)?.toUpperCase()).firstOrNull ?? ProofRole.supports;
  Source? get source => child.tree.sources[node.pointer];
  String get title => knownByFamily ? tr('Connu de la famille', 'Known in the family') : source?.title ?? (node.pointer == null ? node.value.trim().nonEmpty : null) ?? tr('Source sans titre', 'Untitled source');
  String? get page => node.text('PAGE');
  String? get passage => node.text('TEXT');
  String? get remark => node.text('NOTE');

  /// La fiabilité corrigée sur la citation l'emporte sur celle notée ici.
  int? get quality => act?.cite.quality ?? switch (int.tryParse(node.text('QUAY') ?? '')) { final int q when q >= 0 && q <= 3 => q, _ => null };

  /// Pourquoi cette contradiction a été écartée ; nul si elle compte encore.
  String? get aside => node.text(_asideTag);
  bool get knownByFamily => node.text(_knownTag) == 'Y';
  String? get by => node.text(_byTag);
  GedDate? get date => GedDate.parse(node.text('DATE'));
  bool get firm => role == ProofRole.proves && (quality ?? 0) >= 2;
  List<Media> get images => act == null ? const [] : child.tree.mediaOf(act!.cite);
  String? get transcript => act?.cite.quote ?? source?.text;
}

/// Tous les liens d'un arbre et leurs preuves. Se refait à chaque version.
class Proofs {
  final FamilyTree tree;
  Proofs(this.tree);
  static final Expando<Proofs> _known = Expando();
  static Proofs of(FamilyTree t) => _known[t] ??= Proofs(t);

  static const _acts = {'BIRT', 'CHR', 'BAPM', 'MARR', 'DEAT', 'BURI'};
  final Map<Person, List<Act>> _cited = {};
  final Map<Person, List<Proof>> _proofs = {};
  final Map<Link, LinkState> _states = {};

  /// Actes cités sur la naissance, le baptême, le mariage ou le décès.
  List<Act> acts(Person child) => _cited[child] ??= [
        for (final Rec r in [child, ...child.families])
          for (final e in r.events)
            if (_acts.contains(e.tag)) for (final c in e.citations) (owner: r, event: e, cite: c)
      ];

  List<Proof> _all(Person child) => _proofs[child] ??= [
        for (final f in child.node.all('FAMC'))
          if (f.pointer != null) for (final (i, n) in f.all(proofTag).indexed) Proof(child, f.pointer!, i, n, _match(child, n))
      ];

  Act? _match(Person child, GedNode n) {
    final page = fold(n.text('PAGE') ?? '');
    bool same(Citation c) => (n.pointer != null ? c.sourceId == n.pointer : n.value.trim().isNotEmpty && c.inline == n.value.trim()) && fold(c.page ?? '') == page;
    return acts(child).where((a) => same(a.cite)).firstOrNull ??
        [for (final Rec r in [child, ...child.families]) for (final e in r.events) for (final c in e.citations) if (same(c)) (owner: r, event: e, cite: c)].firstOrNull;
  }

  List<Proof> proofs(Link l) => [for (final p in _all(l.$1)) if (p.parentId == l.$2.id) p];

  LinkState state(Link l) => _states[l] ??= _state(l);
  LinkState _state(Link l) {
    final said = [for (final p in proofs(l)) if (p.aside == null && p.role != ProofRole.silent) p];
    if (said.any((p) => p.role == ProofRole.contradicts)) return LinkState.contested;
    if (said.any((p) => p.firm)) return LinkState.proven;
    if (said.isNotEmpty) return LinkState.supported;
    return unread(l).isNotEmpty ? LinkState.review : LinkState.none;
  }

  /// Les actes cités dont personne n'a encore dit ce qu'ils apportent à ce lien.
  List<Act> unread(Link l) {
    final read = {for (final p in proofs(l)) if (p.act != null) p.act!.cite.node};
    return [for (final a in acts(l.$1)) if (!read.contains(a.cite.node)) a];
  }

  /// La famille en témoigne : pas une urgence, pas une preuve non plus.
  bool known(Link l) => state(l) == LinkState.supported && proofs(l).any((p) => p.knownByFamily && p.aside == null);

  /// Le passage de la transcription où le parent semble nommé.
  static String? passage(String? text, Person parent) {
    if (text == null || parent.surname.isEmpty) return null;
    final last = _words(parent.surname), first = {for (final w in _words(parent.given)) ...w.split('-')}..removeWhere((w) => w.length < 3);
    if (last.isEmpty || first.isEmpty) return null;
    final m = RegExp(r"[^\s,;:.()]+").allMatches(text).toList(), said = [for (final x in m) fold(x[0]!)];
    for (var i = 0; i + last.length <= said.length; i++) {
      if (![for (var k = 0; k < last.length; k++) said[i + k] == last[k]].every((x) => x)) continue;
      // Le prénom est proche du nom, devant ou derrière.
      final from = i - 5 < 0 ? 0 : i - 5, to = i + last.length + 3 > said.length ? said.length : i + last.length + 3;
      if (!said.sublist(from, to).any((w) => first.any((f) => w == f || w.split('-').contains(f)))) continue;
      final a = i - 9 < 0 ? 0 : i - 9, b = i + last.length + 9 > m.length ? m.length : i + last.length + 9;
      return text.substring(m[a].start, m[b - 1].end).replaceAll(RegExp(r'\s+'), ' ');
    }
    return null;
  }

  static List<String> _words(String s) => fold(s).split(RegExp(r'[\s,]+')).where((w) => w.isNotEmpty).toList();

  /// L'acte cité qui semble nommer le parent, à relire en premier.
  (Act, String)? hint(Link l) {
    for (final a in unread(l)) {
      if (passage(a.cite.quote, l.$2) case final p?) return (a, p);
    }
    return null;
  }

  // ------------------------------------------------------------------ chemins

  /// Les chemins de filiation entre deux personnes, du plus court au plus long.
  /// Chacun est une suite de liens ; vide si rien ne les relie par le sang.
  List<List<Link>> paths(Person a, Person b, {int most = 12}) {
    if (a == b) return const [];
    final up = _up(a, {b}, most), down = up.isNotEmpty ? const <List<Link>>[] : _up(b, {a}, most);
    final direct = up.isNotEmpty ? up : down;
    if (direct.isNotEmpty) return direct;
    // Par les ancêtres communs les plus proches : on monte, puis on redescend.
    final x = _above(a), both = _above(b).intersection(x);
    final near = {for (final p in both) if (!p.children.any((c) => both.contains(c) && c.lineParents.contains(p))) p};
    final out = <List<Link>>[];
    for (final top in near) {
      for (final l in _up(a, {top}, most)) {
        for (final r in _up(b, {top}, most)) {
          final seen = {for (final k in l) k.$1};
          if (r.every((k) => !seen.contains(k.$1))) out.add([...l, ...r.reversed]);
        }
      }
    }
    return (out..sort((p, q) => p.length - q.length)).take(most).toList();
  }

  static Set<Person> _above(Person p) {
    final out = {p}, todo = [p];
    while (todo.isNotEmpty) {
      for (final q in todo.removeLast().lineParents) {
        if (out.add(q)) todo.add(q);
      }
    }
    return out;
  }

  static List<List<Link>> _up(Person from, Set<Person> to, int most) {
    // Seules les personnes qui mènent au but sont suivies.
    final useful = <Person, bool>{};
    bool leads(Person p) {
      if (to.contains(p)) return true;
      final k = useful[p];
      if (k != null) return k;
      useful[p] = false;
      return useful[p] = p.lineParents.any(leads);
    }

    final out = <List<Link>>[];
    void climb(Person p, List<Link> way) {
      if (out.length >= most) return;
      if (to.contains(p)) return out.add(way);
      for (final q in p.lineParents) {
        if (leads(q) && !way.any((l) => l.$1 == q)) climb(q, [...way, (p, q)]);
      }
    }

    if (!to.contains(from)) climb(from, const []);
    return out..sort((a, b) => a.length - b.length);
  }

  /// Une chaîne vaut son maillon le plus faible.
  LinkState weakest(List<Link> way) => way.map(state).reduce((a, b) => a.index <= b.index ? a : b);
}

/// Combien d'ancêtres d'une personne dépendent d'un lien.
class Impact {
  final Person root;
  final Map<Person, int> _ways = {};

  /// Du plus proche au plus lointain.
  final List<Link> links = [];
  Impact(this.root) {
    final todo = [root], seen = {root};
    for (var i = 0; i < todo.length; i++) {
      for (final q in todo[i].lineParents) {
        links.add((todo[i], q));
        _ways[q] = (_ways[q] ?? 0) + 1;
        if (seen.add(q)) todo.add(q);
      }
    }
    _looped = _peel({for (final l in links) if (l.$1 == root) l}) < _ways.length;
  }

  /// Quelqu'un est son propre ancêtre : une erreur du fichier, qui fausse le
  /// décompte rapide. On refait alors la montée entière.
  late final bool _looped;

  bool has(Person p) => p == root || _ways.containsKey(p);

  /// Ancêtres qui ne seraient plus reliés si tous ces liens tombaient ensemble.
  int of(Iterable<Link> cut) {
    final gone = {for (final l in cut) if (_ways.containsKey(l.$2) && has(l.$1)) l};
    if (!_looped) return _peel(gone);
    final kept = {root}, todo = [root];
    while (todo.isNotEmpty) {
      final p = todo.removeLast();
      for (final q in p.lineParents) {
        if (!gone.contains((p, q)) && kept.add(q)) todo.add(q);
      }
    }
    return {root, ..._ways.keys}.length - kept.length;
  }

  int _peel(Set<Link> gone) {
    final left = <Person, int>{}, lost = <Person>{}, todo = <Person>[];
    void less(Person p) {
      final n = left[p] = (left[p] ?? _ways[p]!) - 1;
      if (n == 0 && p != root && lost.add(p)) todo.add(p);
    }

    for (final l in gone) {
      less(l.$2);
    }
    while (todo.isNotEmpty) {
      final p = todo.removeLast();
      for (final q in p.lineParents) {
        if (!gone.contains((p, q))) less(q);
      }
    }
    return lost.length;
  }
}

/// Un acte à trouver, ou à relire s'il est déjà cité.
class ActWanted {
  /// BIRT pour une naissance ou un baptême, MARR pour un mariage.
  final String tag;
  final Rec owner;
  final List<Link> links;
  final int impact;

  /// L'acte est cité : il reste à dire ce qu'il prouve.
  final List<Act> cited;

  /// La transcription semble nommer au moins un des parents.
  final bool named;
  const ActWanted(this.tag, this.owner, this.links, this.impact, this.cited, this.named);
  bool get review => cited.isNotEmpty;
  String get title => switch (owner) {
        Family f => tr('Mariage de ${f.partners.map((p) => p.name).join(' et ')}', 'Marriage of ${f.partners.map((p) => p.name).join(' and ')}'),
        final Rec r => tr('Naissance ou baptême de ${(r as Person).name}', 'Birth or baptism of ${r.name}'),
      };
}

/// Les actes qui consolideraient l'ascendance de [root], le plus utile d'abord.
/// Un lien connu de la famille n'y figure pas.
List<ActWanted> wanted(Proofs all, Person root) {
  final impact = Impact(root), weak = <Person, List<Link>>{};
  for (final l in impact.links) {
    if (all.state(l) != LinkState.proven && !all.known(l)) (weak[l.$1] ??= []).add(l);
  }
  final out = <ActWanted>[], couples = <Family>{};
  void add(String tag, Rec owner, List<Link> links) {
    final cited = [for (final l in links) for (final a in all.unread(l)) if (a.owner == owner && (tag == 'MARR' ? a.event.tag == 'MARR' : !const {'DEAT', 'BURI', 'MARR'}.contains(a.event.tag))) a];
    out.add(ActWanted(tag, owner, links, impact.of(links), {for (final a in cited) a.cite.node: a}.values.toList(), links.any((l) => cited.any((a) => Proofs.passage(a.cite.quote, l.$2) != null))));
  }

  for (final MapEntry(key: child, value: links) in weak.entries) {
    add('BIRT', child, links);
    for (final f in child.families) {
      if (f.partners.length == 2 && couples.add(f)) add('MARR', f, [for (final p in f.partners) ...?weak[p]]);
    }
  }
  return out..sort((a, b) => a.impact != b.impact ? b.impact - a.impact : a.named != b.named ? (a.named ? -1 : 1) : a.title.compareTo(b.title));
}

// ------------------------------------------------------------------- écriture

/// Ajoute une preuve au lien, ou remplace [old].
/// [source] est l'identifiant d'une source, ou le texte d'une source sans fiche.
void writeProof(TreeEdit e, Link l, {Proof? old, String source = '', String page = '', int? quality, required ProofRole role, String passage = '', String remark = '', String aside = '', bool known = false, String by = '', String date = ''}) {
  final (child, parent) = l;
  final r = e.rec(child.id);
  GedNode famc(String id) => r.all('FAMC').where((n) => n.pointer == id).firstOrNull ?? r.add('FAMC', '@$id@');
  final fam = old?.famId ?? (child.lineFamilies.where((f) => f.partners.contains(parent)).firstOrNull ?? child.parentFamilies.firstWhere((f) => f.partners.contains(parent))).id;
  final link = famc(fam);
  final n = old == null ? link.add(proofTag) : link.all(proofTag).elementAt(old.index);
  n.value = e.before.sources.containsKey(source) || e.has(source) ? '@$source@' : plainText(source);
  n.children.removeWhere((c) => c.tag == proofParentTag);
  n.children.insert(0, GedNode(proofParentTag, value: '@${parent.id}@'));
  n.setText(_roleTag, role.code);
  n.setText('PAGE', plainText(page));
  n.setText('QUAY', quality?.toString());
  n.setText('TEXT', plainText(passage));
  n.setText('NOTE', plainText(remark));
  n.setText(_asideTag, plainText(aside));
  n.setText(_knownTag, known ? 'Y' : '');
  n.setText(_byTag, plainText(by));
  n.setText('DATE', date);
}

/// Écarte une contradiction, avec la raison ; une raison vide la rétablit.
void setAside(TreeEdit e, Proof p, String why) => _node(e, p).setText(_asideTag, plainText(why));

void dropProof(TreeEdit e, Proof p) {
  final link = e.rec(p.child.id).all('FAMC').firstWhere((n) => n.pointer == p.famId);
  link.children.remove(_node(e, p));
}

GedNode _node(TreeEdit e, Proof p) => e.rec(p.child.id).all('FAMC').firstWhere((n) => n.pointer == p.famId).all(proofTag).elementAt(p.index);
