/// Rapproche deux arbres et prépare la fusion du second dans le premier.
///
/// Rien n'est jamais retiré : ce qui n'existe que dans l'arbre ouvert y reste.
/// Quand les deux fichiers se contredisent, le choix revient à l'utilisateur.
library;

import '../gedcom/date.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import 'search.dart';
import 'tree.dart';
import 'line.dart';
import 'proof.dart' show proofParentTag, proofTag;
import 'bond.dart';
import 'research.dart';
import 'witness.dart';

/// Une différence que l'on peut prendre ou laisser.
class Change {
  /// Stable d'un calcul à l'autre : garde les choix quand un rapprochement change.
  final String key;
  final Person person;
  final String label, theirs;
  final String? mine;

  /// Vrai si les deux fichiers se contredisent.
  final bool conflict;
  bool take;
  final void Function(_Merger m) _apply;
  Change._(this.key, this.person, this.label, this.theirs, this._apply, {this.mine, this.conflict = false, bool? take}) : take = take ?? !conflict;
}

/// Une personne du second fichier absente du premier.
class Newcomer {
  final Person person;
  bool take;
  Newcomer(this.person, this.take);
}

/// Deux fiches qui se ressemblent sans que rien ne tranche.
class Doubt {
  final Person mine, theirs;
  Doubt(this.mine, this.theirs);
}

class Comparison {
  final FamilyTree mine, theirs;

  /// Dernière version lue sur le disque : dit qui, des deux, a changé.
  final FamilyTree? base;

  /// Décisions de l'utilisateur : fiche du second arbre → fiche du premier, ou null.
  final Map<String, String?> forced;

  final Map<String, Person> match = {}; // id du second → personne du premier
  final Map<String, Family> families = {};
  final List<Change> changes = [];
  final List<Newcomer> added = [];
  final List<Doubt> doubts = [];
  final Set<String> _used = {};

  Comparison(this.mine, this.theirs, {this.base, this.forced = const {}, Comparison? previous}) {
    _matchPersons();
    _matchFamilies();
    for (final e in match.entries) {
      _comparePerson(e.value, theirs.persons[e.key]!);
    }
    for (final e in families.entries) {
      _compareFamily(e.value, theirs.families[e.key]!);
    }
    _newLinks();
    _sheets();
    for (final p in theirs.persons.values) {
      if (match.containsKey(p.id)) continue;
      // Présent dans la version d'origine : c'est ici qu'il a été supprimé.
      final gone = base?.persons[p.id]?.sortKey == p.sortKey && !mine.persons.containsKey(p.id);
      added.add(Newcomer(p, !gone));
    }
    added.sort((a, b) => a.person.sortKey.compareTo(b.person.sortKey));
    if (previous != null) {
      final old = {for (final c in previous.changes) c.key: c.take}, people = {for (final n in previous.added) n.person.id: n.take};
      for (final c in changes) {
        c.take = old[c.key] ?? c.take;
      }
      for (final n in added) {
        n.take = people[n.person.id] ?? n.take;
      }
    }
  }

  Iterable<Change> get conflicts => changes.where((c) => c.conflict);
  Iterable<Change> get additions => changes.where((c) => !c.conflict);
  int get onlyMine => mine.persons.length - _used.length;
  int get identical => match.values.toSet().difference({for (final c in changes) c.person}).length;
  bool get isEmpty => changes.isEmpty && added.isEmpty && doubts.isEmpty;
  int get taken => changes.where((c) => c.take).length + added.where((n) => n.take).length;

  // ------------------------------------------------------------ personnes

  static final Map<String, String> _sounds = {};
  static String _sound(String s) => _sounds.putIfAbsent(s, () => phonetic(s));
  static String _first(Person p) => p.given.split(' ').first;
  static String _block(Person p) => '${_sound(p.surname)}|${_sound(_first(p))}';

  static bool _clash(Person a, Person b) {
    if (a.sex != b.sex && a.sex != 'U' && b.sex != 'U') return true;
    bool far(int? x, int? y) => x != null && y != null && (x - y).abs() > 2;
    return far(a.birthYear, b.birthYear) || far(a.deathYear, b.deathYear);
  }

  static int _shared(Iterable<Person> a, Iterable<Person> b) {
    final names = {for (final p in a) if (p.surname.isNotEmpty) _block(p)};
    return {for (final p in b) _block(p)}.where(names.contains).length;
  }

  /// Dates et proches en commun ; négatif si les fiches se contredisent.
  static int _score(Person a, Person b) {
    if (a.sex != b.sex && a.sex != 'U' && b.sex != 'U') return -9;
    var s = a.sortKey == b.sortKey ? 2 : 1;
    int dates(GedDate? x, GedDate? y) {
      if (x?.year == null || y?.year == null) return 0;
      if (x!.exact && y!.exact) return x.gedcom == y.gedcom ? 4 : ((x.year! - y.year!).abs() > 2 ? -4 : 0);
      final d = (x.year! - y!.year!).abs();
      return d == 0 ? 2 : d <= 2 ? 1 : -4;
    }

    s += dates(a.birthDate, b.birthDate) + dates(a.deathDate, b.deathDate);
    if (a.birthPlace != null && b.birthPlace != null && samePlace(a.birthPlace, b.birthPlace)) s += 1;
    s += 2 * _shared(a.parents, b.parents) + 2 * _shared(a.partners, b.partners);
    final kids = _shared(a.children, b.children);
    return s + (kids > 3 ? 3 : kids);
  }

  void _pair(Person m, Person t) {
    match[t.id] = m;
    _used.add(m.id);
  }

  bool _free(Person m, Person t) => !match.containsKey(t.id) && !_used.contains(m.id) && !forced.containsKey(t.id);

  void _matchPersons() {
    forced.forEach((t, m) {
      final a = mine.persons[m], b = theirs.persons[t];
      if (a != null && b != null) _pair(a, b);
    });
    // Même numéro et même nom : deux versions du même fichier.
    for (final t in theirs.persons.values) {
      final m = mine.persons[t.id];
      if (m == null || !_free(m, t) || m.sortKey != t.sortKey || m.surname.isEmpty) continue;
      if (!_clash(m, t) || _shared(m.parents, t.parents) + _shared(m.partners, t.partners) + _shared(m.children, t.children) > 0) _pair(m, t);
    }
    final blocks = <String, List<Person>>{};
    for (final m in mine.persons.values) {
      if (!_used.contains(m.id) && m.surname.isNotEmpty && m.given.isNotEmpty) (blocks[_block(m)] ??= []).add(m);
    }
    final pairs = <(int, Person, Person)>[];
    for (final t in theirs.persons.values) {
      if (match.containsKey(t.id) || t.surname.isEmpty || t.given.isEmpty) continue;
      for (final m in blocks[_block(t)] ?? const <Person>[]) {
        if (!_free(m, t)) continue;
        final s = _score(m, t);
        if (s >= 3) pairs.add((s, m, t));
      }
    }
    pairs.sort((a, b) => b.$1.compareTo(a.$1));
    // Un ex æquo ne tranche rien : il ira dans les rapprochements à vérifier.
    final best = <String, int>{}, ties = <String, int>{};
    for (final (s, m, t) in pairs) {
      for (final k in ['m${m.id}', 't${t.id}']) {
        final b = best.putIfAbsent(k, () => s);
        if (s == b) ties[k] = (ties[k] ?? 0) + 1;
      }
    }
    for (final (s, m, t) in pairs) {
      if (s >= 5 && _free(m, t) && ties['m${m.id}'] == 1 && ties['t${t.id}'] == 1) _pair(m, t);
    }
    _spread();
    final seen = <String>{};
    for (final (_, m, t) in pairs) {
      if (_free(m, t) && seen.add('t${t.id}') && seen.add('m${m.id}')) doubts.add(Doubt(m, t));
    }
  }

  /// De proche en proche : le père d'une même personne est le même père.
  void _spread() {
    final queue = [for (final e in match.entries) (e.value, theirs.persons[e.key]!)];
    bool close(Person m, Person t) =>
        _free(m, t) &&
        !_clash(m, t) &&
        (m.given.isEmpty || t.given.isEmpty || _sound(_first(m)) == _sound(_first(t)) || (m.surname.isNotEmpty && _sound(m.surname) == _sound(t.surname) && m.birthYear != null && m.birthYear == t.birthYear));
    void link(Person? m, Person? t) {
      if (m == null || t == null || !close(m, t)) return;
      _pair(m, t);
      queue.add((m, t));
    }

    void among(List<Person> a, List<Person> b) {
      for (final t in b) {
        final fit = [for (final m in a) if (close(m, t) && m.given.isNotEmpty == t.given.isNotEmpty) m];
        if (fit.length == 1 && b.where((x) => close(fit.first, x)).length == 1) link(fit.first, t);
      }
    }

    while (queue.isNotEmpty) {
      final (m, t) = queue.removeLast();
      if (m.parentFamilies.length < 2 && t.parentFamilies.length < 2) {
        link(m.father, t.father);
        link(m.mother, t.mother);
      }
      among(m.partners.toList(), t.partners.toList());
      among(m.children.toList(), t.children.toList());
    }
  }

  void _matchFamilies() {
    final taken = <String>{};
    for (final f in theirs.families.values) {
      final near = <Family>{
        for (final p in f.partners) ...?match[p.id]?.families,
        for (final c in f.children) ...?match[c.id]?.parentFamilies,
      };
      Family? best;
      var top = 0;
      for (final g in near) {
        if (taken.contains(g.id)) continue;
        final theirsIn = {for (final p in f.partners) match[p.id]};
        final common = theirsIn.nonNulls.where(g.partners.contains).length;
        // Un conjoint connu des deux côtés et différent : deux couples distincts.
        if (f.partners.length + g.partners.length - common > 2) continue;
        final kids = f.children.where((c) => g.children.contains(match[c.id])).length;
        if (common < 2 && kids == 0) continue;
        final s = common * 10 + kids + (g.id == f.id ? 1 : 0);
        if (s > top) (best, top) = (g, s);
      }
      if (best != null) {
        families[f.id] = best;
        taken.add(best.id);
      }
    }
  }

  // ----------------------------------------------------------- différences

  static String _text(Event e) => [e.detail, e.date?.label, e.place].nonNulls.join(', ');

  static bool _sameEvent(Event a, Event b) =>
      a.tag == b.tag && fold(a.detail ?? '') == fold(b.detail ?? '') && fold(a.type ?? '') == fold(b.type ?? '') && (a.date?.gedcom ?? '') == (b.date?.gedcom ?? '') && samePlace(a.place, b.place);

  /// Le second dit la même chose que le premier, en plus précis.
  static bool _finer(GedDate a, GedDate b) => b.exact && !a.exact && a.year != null && (a.year! - b.year!).abs() <= (a.qualifier.isEmpty ? 0 : 3);

  static const _once = {'BIRT', 'DEAT', 'BAPM', 'CHR', 'BURI', 'CREM', 'MARR', 'DIV'};

  void _facts(Rec m, Rec t, Person who, String prefix) {
    final id = '${m.id}/${t.id}';
    final Rec? old = base == null ? null : (m is Person ? base!.persons[m.id] : base!.families[m.id]);
    for (final e in t.events) {
      final label = '$prefix${e.symbol == null ? '' : '${e.symbol} '}${e.label}';
      final same = m.events.where((x) => _sameEvent(x, e)).firstOrNull;
      if (same != null) {
        _extras(same.node, e.node, who, label, '$id/${e.index}', (mg) => mg.eventOf(m.id, same.index));
        continue;
      }
      // Inchangé depuis la dernière lecture : la différence vient d'ici.
      if (old != null && old.events.any((x) => _sameEvent(x, e))) continue;
      final close = m.events.where((x) =>
          x.tag == e.tag && (_once.contains(e.tag) || (fold(x.detail ?? '') == fold(e.detail ?? '') && fold(x.type ?? '') == fold(e.type ?? '')))).toList();
      final twin = close.length == 1 && (_once.contains(e.tag) || _compatible(close.first, e)) ? close.first : null;
      if (twin == null) {
        changes.add(Change._('$id/${e.index}/new', who, label, _text(e).isEmpty ? tr('connu, sans date', 'known, undated') : _text(e), (mg) => mg.e.rec(m.id).children.add(mg.copy(e.node))));
        continue;
      }
      final a = twin.date, b = e.date;
      final dateGain = b != null && (a == null || _finer(a, b)), dateClash = a != null && b != null && a.gedcom != b.gedcom && !_finer(a, b) && !_finer(b, a);
      final placeGain = e.place != null && twin.place == null, placeClash = e.place != null && twin.place != null && !samePlace(twin.place, e.place);
      final textGain = e.detail != null && twin.detail == null, textClash = e.detail != null && twin.detail != null && fold(e.detail!) != fold(twin.detail!);
      final clash = dateClash || placeClash || textClash;
      if (clash || dateGain || placeGain || textGain) {
        final untouched = old != null && old.events.any((x) => _sameEvent(x, twin));
        changes.add(Change._('$id/${e.index}/fix', who, label, _text(e), (mg) {
          final n = mg.eventOf(m.id, twin.index);
          if (dateGain || dateClash) {
            n.children.removeWhere((c) => c.tag == 'DATE');
            n.children.insert(0, e.node.child('DATE')!.clone());
          }
          if (placeGain || placeClash) {
            n.children.removeWhere((c) => c.tag == 'PLAC');
            n.children.add(mg.copy(e.node.child('PLAC')!));
          }
          if (textGain || textClash) n.value = e.node.value;
        }, mine: _text(twin).isEmpty ? tr('connu, sans date', 'known, undated') : _text(twin), conflict: clash, take: clash ? untouched : null));
      }
      _extras(twin.node, e.node, who, label, '$id/${e.index}', (mg) => mg.eventOf(m.id, twin.index));
    }
    _extras(m.node, t.node, who, prefix.trim(), id, (mg) => mg.e.rec(m.id));
    for (final r in t.research) {
      String say(Research x) => [x.question, x.state.label, x.result].nonNulls.join(', ');
      final here = m.research.where(r.same).firstOrNull;
      if (here != null && say(here) == say(r)) continue;
      if (old != null && old.research.any((x) => x.same(r) && say(x) == say(r))) continue;
      // Une recherche encore ouverte ici et terminée là-bas a simplement avancé.
      final clash = here != null && !(here.state.open && here.result == null);
      changes.add(Change._('$id/research/${r.index}', who, '$prefix${tr('Recherche', 'Research')}', say(r), (mg) {
        final kids = mg.e.rec(m.id).children;
        here == null ? kids.add(mg.copy(r.node)) : kids[here.index] = mg.copy(r.node);
      }, mine: here == null ? null : say(here), conflict: clash));
    }
  }

  static bool _compatible(Event a, Event b) =>
      (a.date == null || b.date == null || a.date!.gedcom == b.date!.gedcom || _finer(a.date!, b.date!) || _finer(b.date!, a.date!)) && (a.place == null || b.place == null || samePlace(a.place, b.place));

  /// Sources, notes et médias rattachés à une fiche ou à un fait.
  void _extras(GedNode m, GedNode t, Person who, String at, String id, GedNode Function(_Merger) target) {
    final where = at.isEmpty ? '' : ' ($at)';
    String note(FamilyTree of, GedNode n) => (n.pointer == null ? n.value : of.record(n.pointer!)?.value ?? '').trim();
    String cite(FamilyTree of, GedNode n) => [n.pointer == null ? n.value : of.sources[n.pointer]?.title ?? '', n.text('PAGE') ?? ''].where((s) => s.trim().isNotEmpty).join(', ');
    // Le nom du fichier suffit : le dossier change d'un ordinateur à l'autre.
    String media(FamilyTree of, GedNode n) {
      final f = (n.pointer == null ? n : of.record(n.pointer!))?.text('FILE')?.split(RegExp(r'[/\\]')).last ?? '';
      return isVersion7(of.roots) ? Uri.decodeFull(f) : f;
    }

    // Témoins : la même personne peut porter un nom un peu différent ici.
    String key(Witness w, Person? p) => '${fold(w.label)}|${p?.id ?? fold(w.name)}';
    final here = {
      for (final w in witnessesIn(mine, m)) ...[key(w, w.person), '${fold(w.label)}|${fold(w.name)}']
    };
    final more = [
      for (final w in witnessesIn(theirs, t))
        if (!here.contains(key(w, match[w.person?.id])) && !here.contains('${fold(w.label)}|${fold(w.name)}')) w
    ];
    if (more.isNotEmpty) {
      changes.add(Change._('$id/asso', who, '${tr('Personnes présentes', 'People present')}$where', more.map((w) => '${w.label}${isFrench ? ' ' : ''}: ${w.name}').join('\n'), (mg) {
        for (final w in more) {
          target(mg).children.add(mg.copy(w.node));
        }
      }));
    }
    // Une source déjà citée ici peut arriver avec son image ou sa transcription.
    final cited = m.all('SOUR').toList();
    for (final (i, n) in t.all('SOUR').indexed) {
      final at = cited.indexWhere((x) => fold(cite(mine, x)) == fold(cite(theirs, n)));
      if (at < 0 || cite(theirs, n).isEmpty) continue;
      final a = Citation(cited[at]), b = Citation(n);
      final images = {for (final x in a.node.all('OBJE')) fold(media(mine, x))};
      final news = [for (final x in n.all('OBJE')) if (media(theirs, x).isNotEmpty && !images.contains(fold(media(theirs, x)))) x];
      final quote = a.quote == null ? b.quote : null, quality = a.quality == null ? b.quality : null;
      if (news.isEmpty && quote == null && quality == null) continue;
      changes.add(Change._('$id/proof$i', who, '${tr('Preuve', 'Evidence')}$where', [cite(theirs, n), if (quality != null) qualityLabel(quality), ...news.map((x) => media(theirs, x)), quote].nonNulls.join('\n'), (mg) {
        final to = target(mg).all('SOUR').elementAt(at);
        for (final x in news) {
          to.children.add(mg.copy(x));
        }
        if (quote != null) writeQuote(to, quote);
        if (quality != null) to.setText('QUAY', '$quality');
      }));
    }
    for (final (tags, label, read) in [
      (const {'NOTE', 'SNOTE'}, tr('Note', 'Note'), note), (const {'SOUR'}, tr('Source', 'Source'), cite), //
      (const {'OBJE'}, tr('Média', 'Media'), media)
    ]) {
      final known = {for (final n in m.children) if (tags.contains(n.tag)) fold(read(mine, n))};
      final fresh = [
        for (final n in t.children)
          if (tags.contains(n.tag) && read(theirs, n).isNotEmpty && known.add(fold(read(theirs, n)))) n
      ];
      if (fresh.isEmpty) continue;
      changes.add(Change._('$id/$label', who, '$label$where', fresh.map((n) => read(theirs, n)).join('\n'), (mg) {
        for (final n in fresh) {
          target(mg).children.add(mg.copy(n));
        }
      }));
    }
  }

  void _comparePerson(Person m, Person t) {
    final id = '${m.id}/${t.id}';
    final old = base?.persons[m.id];
    if (m.sortKey != t.sortKey && t.name.trim().isNotEmpty && old?.sortKey != t.sortKey) {
      final a = fold('${m.given} ${m.surname}').split(RegExp(r'[\s-]+')).where((w) => w.isNotEmpty).toSet();
      final b = fold('${t.given} ${t.surname}').split(RegExp(r'[\s-]+')).where((w) => w.isNotEmpty).toSet();
      final known = m.otherNames.any((n) => fold(n) == fold(t.name));
      if (!known && !a.containsAll(b)) {
        final gain = b.containsAll(a);
        changes.add(Change._('$id/name', m, tr('Nom', 'Name'), t.name, (mg) => mg.e.rename(m.id, t.given, t.surname), mine: m.name, conflict: !gain, take: gain ? null : old?.sortKey == m.sortKey));
      }
    }
    if (m.sex != t.sex && t.sex != 'U') {
      String word(String s) => s == 'F' ? tr('femme', 'female') : s == 'M' ? tr('homme', 'male') : s;
      changes.add(Change._('$id/sex', m, tr('Sexe', 'Sex'), word(t.sex), (mg) => mg.e.rec(m.id).setText('SEX', t.sex), mine: m.sex == 'U' ? null : word(m.sex), conflict: m.sex != 'U'));
    }
    _facts(m, t, m, '');
  }

  void _compareFamily(Family m, Family t) {
    final who = m.partners.firstOrNull ?? m.children.firstOrNull;
    if (who == null) return;
    final other = m.other(who);
    _facts(m, t, who, other == null ? '' : tr('avec ${other.firstName} : ', 'with ${other.firstName}: '));
  }

  void _sheets() {
    String flat(LineSheet s) => [...s.summary, for (final m in s.media) m.file.split(RegExp(r'[/\\]')).last, for (final c in s.citations) s.tree.sources[c.sourceId]?.title].join('|');
    for (final s in theirs.lineSheets) {
      final m = match[s.head?.id];
      if (m == null || s.isBlank) continue;
      final own = mine.lineSheets.where((x) => x.head == m).firstOrNull;
      if (own != null && flat(own) == flat(s)) continue;
      final free = own == null || own.isBlank;
      String say(LineSheet x) => [...x.summary, if (x.media.isNotEmpty) count(x.media.length, tr('image', 'image'), tr('images', 'images'))].join(', ');
      changes.add(Change._('${m.id}/${s.id}/ligne', m, tr('Fiche de lignée', 'Line sheet'), say(s), (g) => g.sheet(s, m.id, own?.id), mine: free ? null : say(own), conflict: !free));
    }
  }

  /// Liens entre deux personnes déjà connues ici ; les nouveaux venus se
  /// rattachent d'eux-mêmes à la fusion.
  void _newLinks() {
    for (final f in theirs.families.values) {
      final g = families[f.id];
      final parents = f.partners.map((p) => match[p.id]?.name ?? p.name).join(tr(' et ', ' and '));
      for (final c in f.children) {
        final m = match[c.id];
        if (m == null || f.partners.isEmpty) continue;
        if (g != null && g.children.contains(m)) {
          final news = <Person, Bond>{}; // parent d'ici → lien dit là-bas
          for (final p in f.partners) {
            final q = match[p.id], said = f.stated(c, p);
            if (q == null || said == null || !g.partners.contains(q) || said == g.bond(m, q)) continue;
            news[q] = said;
          }
          if (news.isNotEmpty) {
            String say(Person q, Bond b) => '${q.name}, ${b.parent(q)}';
            final clash = news.keys.any((q) => g.stated(m, q) != null);
            changes.add(Change._('${f.id}/bond/${c.id}', m, tr('Filiation', 'Parentage'), [for (final x in news.entries) say(x.key, x.value)].join('\n'),
                (mg) => writeBonds(mg.e, g.id, m.id, {for (final x in news.entries) x.key.id: x.value}),
                mine: clash ? [for (final q in news.keys) say(q, g.bond(m, q))].join('\n') : null, conflict: clash));
          }
          continue;
        }
        if (base?.persons[m.id]?.parentFamilies.any((x) => x.id == f.id) ?? false) continue;
        final has = m.parents.toList();
        // Une seconde famille expliquée s'ajoute, elle ne contredit pas la première.
        final others = has.isNotEmpty && !f.explained(c) && !m.parentFamilies.any((x) => x.explained(m));
        changes.add(Change._('${f.id}/child/${c.id}', m, tr('Parents', 'Parents'), parents, (mg) {
          if (others) {
            for (final x in m.parentFamilies) {
              mg.e.unlink(x.id, m.id);
            }
          }
          mg.children.add((f.id, c.id));
        }, mine: others ? has.map((p) => p.name).join(tr(' et ', ' and ')) : null, conflict: others));
      }
      // Un couple entièrement connu, mais pas encore uni ici.
      if (g == null && f.partners.length == 2 && f.partners.every((p) => match.containsKey(p.id))) {
        final m = match[f.partners.first.id]!;
        changes.add(Change._('${f.id}/couple', m, tr('Union', 'Union'), match[f.partners.last.id]!.name, (mg) => mg.couples.add(f.id)));
      }
    }
  }

  /// Applique les choix. [media] reçoit le chemin d'un fichier joint et rend
  /// celui à écrire dans l'arbre ouvert.
  void applyTo(TreeEdit e, {String Function(String file)? media}) => _Merger(this, e, media ?? (f) => f).run();
}

class _Merger {
  final Comparison c;
  final TreeEdit e;
  final String Function(String) media;

  /// Fiches du second arbre déjà présentes ou recopiées : ancien → nouvel identifiant.
  final Map<String, String> ids = {};
  final Set<(String, String)> children = {};
  final Set<String> couples = {};
  late final bool _to7 = isVersion7(c.mine.roots), _from7 = isVersion7(c.theirs.roots);
  late final Map<String, String> _known = {
    for (final r in c.mine.roots)
      if (r.xref != null && _identity(r) != null) _identity(r)!: r.xref!
  };

  _Merger(this.c, this.e, this.media);

  /// Ce qui fait qu'une source ou un média est « le même » dans deux fichiers.
  static String? _identity(GedNode r) {
    final s = switch (r.tag) {
      'SOUR' => [r.text('TITL') ?? r.text('ABBR'), r.text('AUTH'), r.text('PUBL')].nonNulls.join('|'),
      'REPO' => r.text('NAME'),
      'OBJE' => r.text('FILE'),
      'NOTE' || 'SNOTE' => r.value.trim(),
      _ => null
    };
    return s == null || s.isEmpty ? null : '${r.tag == 'SNOTE' ? 'NOTE' : r.tag}:${fold(s)}';
  }

  GedNode eventOf(String recId, int index) => e.rec(recId).children[_index(recId, index)];

  /// Les ajouts vont en fin de fiche ; un retrait décalerait les rangs.
  int _index(String recId, int index) {
    final before = (c.mine.persons[recId]?.node ?? c.mine.families[recId]!.node).children[index];
    final now = e.rec(recId).children;
    final rank = (c.mine.persons[recId]?.node ?? c.mine.families[recId]!.node).children.take(index).where((x) => x.tag == before.tag).length;
    var k = 0;
    for (var i = 0; i < now.length; i++) {
      if (now[i].tag == before.tag && k++ == rank) return i;
    }
    return index;
  }

  String? _bring(String id) {
    final done = ids[id];
    if (done != null) return done;
    final r = c.theirs.record(id);
    if (r == null || r.tag == 'INDI' || r.tag == 'FAM' || r.tag == 'SUBM' || r.tag == 'SUBN') return null;
    final known = _known[_identity(r)];
    if (known != null) return ids[id] = known;
    final tag = r.tag == 'SNOTE' && !_to7 ? 'NOTE' : (r.tag == 'NOTE' && _to7 ? 'SNOTE' : r.tag);
    final to = ids[id] = e.create(tag);
    final n = e.rec(to)..value = r.value;
    for (final k in r.children) {
      if (k.tag != 'CHAN') n.children.add(copy(k));
    }
    return to;
  }

  /// Copie une ligne et ce qu'elle désigne, pointeurs traduits.
  GedNode copy(GedNode n) {
    final w = Witness.read(c.theirs, n);
    if (w != null) {
      // Sans fiche reprise ici, la personne reste au moins nommée.
      final out = GedNode(n.tag, value: n.value);
      writeWho(out, id: ids[w.person?.id], name: w.name, v7: _to7);
      for (final k in n.children) {
        if (const {'PHRASE', 'NAME', 'RELA', 'ROLE'}.contains(k.tag)) continue;
        final x = copy(k);
        if (k.pointer == null || x.value.isNotEmpty) out.children.add(x);
      }
      writeRole(out, w.role, w.roleText, v7: _to7);
      return out;
    }
    final out = GedNode(n.tag, value: n.value);
    if (n.pointer != null) {
      final to = _bring(n.pointer!);
      out.value = to == null ? '' : '@$to@';
      if (n.tag == 'NOTE' || n.tag == 'SNOTE') out.tag = _to7 ? 'SNOTE' : 'NOTE';
    } else if (n.tag == 'FILE') {
      final plain = _from7 && !n.value.contains('://') ? Uri.decodeFull(n.value) : n.value;
      final link = media(plain.trim());
      out.value = _to7 && !link.contains('://') ? Uri.encodeFull(link) : link;
    }
    for (final k in n.children) {
      final x = copy(k);
      // Un lien vers une fiche qui n'est pas reprise ne mènerait nulle part.
      if (k.pointer != null && x.value.isEmpty) continue;
      out.children.add(x);
    }
    return out;
  }

  /// Recopie la fiche de lignée [s] sur [head], à la place de [own] s'il y en a une.
  void sheet(LineSheet s, String head, String? own) {
    final r = e.rec(own ?? e.create(lineTag));
    r.children
      ..clear()
      ..add(GedNode(headTag, value: '@$head@'));
    for (final k in s.node.children) {
      if (k.tag == headTag || k.tag == 'CHAN') continue;
      final x = copy(k);
      if (k.pointer == null || x.value.isNotEmpty) r.children.add(x);
    }
  }

  void run() {
    for (final m in c.match.entries) {
      ids[m.key] = m.value.id;
    }
    final fresh = <String>{};
    for (final n in c.added.where((n) => n.take)) {
      ids[n.person.id] = e.create('INDI');
      fresh.add(n.person.id);
    }
    for (final id in fresh) {
      final r = e.rec(ids[id]!);
      for (final k in c.theirs.persons[id]!.node.children) {
        if (const {'FAMC', 'FAMS', 'CHAN'}.contains(k.tag)) continue;
        final x = copy(k);
        if (k.pointer == null || x.value.isNotEmpty) r.children.add(x);
      }
    }
    for (final s in c.theirs.lineSheets) {
      if (fresh.contains(s.head?.id)) sheet(s, ids[s.head!.id]!, null);
    }
    for (final x in c.changes.where((x) => x.take)) {
      x._apply(this);
    }
    final created = <String>[];
    for (final f in c.theirs.families.values) {
      final mine = c.families[f.id];
      final partners = [for (final p in f.partners) if (ids.containsKey(p.id)) p.id];
      final kids = [for (final k in f.children) if (fresh.contains(k.id) || children.contains((f.id, k.id))) k.id];
      final news = partners.any(fresh.contains) || kids.isNotEmpty || couples.contains(f.id);
      if (!news) continue;
      if (mine == null) {
        if (partners.length + kids.length < 2) continue;
        final id = e.create('FAM');
        created.add(id);
        for (final k in f.node.children) {
          if (const {'HUSB', 'WIFE', 'CHIL', 'CHAN'}.contains(k.tag)) continue;
          final x = copy(k);
          if (k.pointer == null || x.value.isNotEmpty) e.rec(id).children.add(x);
        }
        for (final p in partners) {
          e.addPartnerTo(id, ids[p]!);
        }
        for (final k in kids) {
          e.addChildTo(id, ids[k]!);
          _bind(f, k, id);
        }
      } else {
        for (final p in partners.where(fresh.contains)) {
          e.addPartnerTo(mine.id, ids[p]!);
        }
        for (final k in kids) {
          e.addChildTo(mine.id, ids[k]!);
          _bind(f, k, mine.id);
        }
      }
    }
    _dropStrays(fresh);
    // Une famille dont tous les membres viennent d'être écartés n'a plus d'objet.
    for (final id in created) {
      if (!e.rec(id).children.any((k) => const {'HUSB', 'WIFE', 'CHIL'}.contains(k.tag))) e.delete(id);
    }
  }

  /// Le nouveau lien garde la nature qu'il avait dans le second arbre.
  void _bind(Family f, String child, String to) {
    final k = c.theirs.persons[child]!;
    final said = {for (final p in f.partners) if (ids[p.id] != null && f.stated(k, p) != null) ids[p.id]!: f.stated(k, p)};
    if (said.isNotEmpty) writeBonds(e, to, ids[child]!, said);
    // Et ses preuves, si le parent est repris.
    final link = e.rec(ids[child]!).all('FAMC').where((n) => n.pointer == to).firstOrNull;
    for (final x in k.node.all('FAMC').where((n) => n.pointer == f.id).expand((n) => n.all(proofTag))) {
      if (link != null && ids.containsKey(x.child(proofParentTag)?.pointer)) link.children.add(copy(x));
    }
  }

  /// Un lien refusé peut laisser derrière lui des proches sans attache : ils
  /// n'avaient de raison d'être ici que par ce lien.
  void _dropStrays(Set<String> fresh) {
    final near = <String, Set<String>>{};
    void join(Iterable<String> members) {
      for (final a in members) {
        (near[a] ??= {}).addAll(members);
      }
    }

    for (final id in fresh) {
      for (final tag in const ['FAMC', 'FAMS']) {
        for (final n in e.rec(ids[id]!).all(tag).toList()) {
          join([for (final k in e.rec(n.pointer!).children) if (const {'HUSB', 'WIFE', 'CHIL'}.contains(k.tag)) k.pointer].nonNulls);
        }
      }
    }
    bool anchored(String start, Set<String> Function(String) next, bool Function(String) home) {
      final seen = {start}, queue = [start];
      while (queue.isNotEmpty) {
        final x = queue.removeLast();
        if (home(x)) return true;
        for (final y in next(x)) {
          if (seen.add(y)) queue.add(y);
        }
      }
      return false;
    }

    final mine = c.mine.persons.keys.toSet();
    for (final id in fresh) {
      if (anchored(ids[id]!, (x) => near[x] ?? const {}, mine.contains)) continue;
      final was = anchored(id, (x) {
        final p = c.theirs.persons[x]!;
        return {for (final q in [...p.parents, ...p.partners, ...p.children]) q.id};
      }, c.match.containsKey);
      if (was) e.delete(ids[id]!);
    }
  }
}

/// La même commune, même écrite avec plus ou moins de détails.
bool samePlace(String? a, String? b) {
  if (a == null || b == null) return a == b;
  if (fold(a) == fold(b)) return true;
  // « Cluny, 71 » et « Cluny, 71250, Saône-et-Loire, France » se valent.
  String? dep(String s) => RegExp(r'\b(\d[\dAB])(?:\d{3})?\b').firstMatch(s)?[1];
  final x = dep(a), y = dep(b);
  return fold(shortPlace(a)).replaceAll('-', ' ') == fold(shortPlace(b)).replaceAll('-', ' ') && (x == null || y == null || x == y);
}
