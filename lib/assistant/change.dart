/// Modifier, retirer, réunir : ce qu'un assistant propose sur l'existant.
part of 'proposal.dart';

enum Op { person, fact, bond, source, merge, mergeSources, replace, witness, image, remove, proof, register, reading }

/// Ce qui peut se retirer.
enum Gone { person, couple, parent, partner, fact, other_name, note, citation, witness, research, image, source } // ignore: constant_identifier_names

/// L'état d'une fiche, sans ses liens : retirer un proche n'y change rien.
String stamp(Rec r) {
  final s = [for (final c in r.node.children) if (!const {'FAMC', 'FAMS', 'HUSB', 'WIFE', 'CHIL', 'CHAN', 'ASSO', '_ASSO'}.contains(c.tag) && !(c.tag == 'REFN' && isPersonRef(c.value))) flatNode(c)].join('\n');
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return '${s.length}-${h.toRadixString(16)}';
}

/// Retrouve un fait par son contenu : sa place a pu glisser depuis.
Event? factLike(Rec r, String key, String? was) {
  final e = factOf(r, key);
  if (was == null || (e != null && flatNode(e.node) == was)) return e;
  return r.events.where((x) => x.tag == key.split('#').first && flatNode(x.node) == was).firstOrNull ?? e;
}

class Change {
  final Proposal x;
  Change._(this.x);

  Map<String, dynamic> get data => x.data;
  String? _s(String k) => x._s(k);
  late final Op? op = Op.values.asNameMap()[_s('op')];
  late final Gone? gone = op == Op.remove ? Gone.values.asNameMap()[_s('what')] : null;
  bool get removes => op == Op.remove;
  Set<String> get _clear => {...(data['clear'] as List? ?? const []).cast<String>()};
  Set<String> get _from => {...(data['from'] as List? ?? const []).cast<String>()};

  Rec? _rec(FamilyTree t) => t.persons[x.owner] ?? t.families[x.owner];
  Source? _source(FamilyTree t, [String? id]) => t.sources[id ?? x.owner];
  Event? _fact(FamilyTree t) {
    final r = _rec(t);
    return r == null || _s('fact') == null ? null : factLike(r, _s('fact')!, _s('was'));
  }

  bool _sameFact(FamilyTree t) => _fact(t) != null && flatNode(_fact(t)!.node) == _s('was');

  /// La ligne qui porte ce qu'on vise : un fait, ou la fiche.
  GedNode? _holder(FamilyTree t) => _s('fact') == null ? _rec(t)?.node : _fact(t)?.node;
  GedNode _open(TreeEdit e, FamilyTree t) => _s('fact') == null ? e.rec(x.owner) : e.rec(x.owner).children[_fact(t)!.index];

  int _citation(FamilyTree t) =>
      _holder(t)?.children.indexWhere((c) => c.tag == 'SOUR' && c.pointer == _s('source_id') && (_s('page') == null || (c.text('PAGE') ?? '') == _s('page'))) ?? -1;
  int _witness(FamilyTree t) => _holder(t)?.children.indexWhere((c) {
        final w = Witness.read(t, c);
        return w != null && (w.person?.id == _s('name') || fold(w.name) == fold(_s('name') ?? '') || fold(w.person?.name ?? '') == fold(_s('name') ?? ''));
      }) ?? -1;
  int _image(FamilyTree t) => _rec(t)?.media.where((m) => m.label == _s('name') || m.file == _s('name')).firstOrNull?.index ?? -1;
  int _name(FamilyTree t) {
    final n = _rec(t)?.node, first = n?.child('NAME');
    return n?.children.indexWhere((c) => c.tag == 'NAME' && c != first && fold(c.value.replaceAll('/', '')) == fold(_s('name') ?? '')) ?? -1;
  }

  int _research(FamilyTree t) => _rec(t)?.research.where((r) => r.question == _s('was')).firstOrNull?.index ?? -1;

  /// Les familles où [child] a [parent] pour parent.
  static List<Family> _between(Person? child, Person? parent) => [for (final f in child?.parentFamilies ?? const <Family>[]) if (f.partners.contains(parent)) f];
  Person? _other(FamilyTree t) => t.persons[_s('other')];

  /// L'acte cité chez l'enfant que vise une preuve.
  Act? act(FamilyTree t) => op != Op.proof || t.persons[x.owner] == null
      ? null
      : Proofs.of(t).acts(t.persons[x.owner]!).where((a) => a.cite.sourceId == _s('source_id') && (a.cite.page ?? '') == (_s('page') ?? '')).firstOrNull;
  Register? _register(FamilyTree t) => switch (_source(t)) { final Source s => Register.of(s), _ => null };
  List<Map<String, dynamic>> _maps(String k) => [for (final m in data[k] as List? ?? const []) (m as Map).cast<String, dynamic>()];
  List<String> _list(String k) => (data[k] as List? ?? const []).cast<String>();

  /// Ce que vise une recherche de lecture : un acte manquant, ou une ligne du journal.
  Object? _search(FamilyTree t, Map<String, dynamic> s) => s['event'] != null
      ? Registers.of(t).missing.where((m) => m.owner.id == s['owner'] && m.sought.name == s['event']).firstOrNull
      : (t.persons[s['owner']] ?? t.families[s['owner']])?.research.where((r) => r.question == s['question']).firstOrNull;
  String _tellSearch(FamilyTree t, Map<String, dynamic> s) => switch (_search(t, s)) {
        final Missing m => '${m.name}, ${m.sought.label.toLowerCase()}',
        final Research r => '${r.subject}, ${r.question}',
        _ => tr('recherche terminée', 'search over'),
      };

  // ----------------------------------------------------------------- contrôle

  String? problem(FamilyTree t) {
    final lost = tr('Cette fiche n’existe plus.', 'This record no longer exists.');
    final moved = tr('La fiche a changé depuis cette proposition. Demandez-en une nouvelle à l’assistant.', 'The record has changed since this proposal. Ask the assistant for a new one.');
    final r = _rec(t);
    switch (op) {
      case null:
        return tr('Cette proposition demande une version plus récente de Filiation.', 'This proposal needs a newer version of Filiation.');
      case Op.source:
        return _source(t) == null ? lost : null;
      case Op.mergeSources:
        return _source(t) == null || _source(t, _s('other')) == null ? lost : null;
      case Op.replace:
        return _count(t) == 0 ? tr('Cette valeur n’est plus dans l’arbre.', 'This value is no longer in the tree.') : null;
      case Op.merge:
        final a = t.persons[x.owner], b = _other(t);
        if (a == null || b == null) return lost;
        if (stamp(b) != _s('was')) return moved;
        if ({a.sex, b.sex}.containsAll({'M', 'F'})) return tr('Ces deux fiches n’ont pas le même sexe.', 'These two records have different sexes.');
        if (a.parents.contains(b) || a.children.contains(b) || a.partners.contains(b)) return tr('Ces deux personnes sont parentes ou en couple : ce ne sont pas des doublons.', 'These two people are parent and child, or a couple: they are not duplicates.');
        return null;
      case Op.remove:
        if (gone == null) return moved;
        if (gone == Gone.source) return _source(t) == null ? lost : null;
        if (r == null) return lost;
        final ok = switch (gone!) {
          Gone.person || Gone.couple => stamp(r) == _s('was'),
          Gone.parent => _between(r as Person, _other(t)).isNotEmpty,
          Gone.partner => (r as Family).partners.contains(_other(t)),
          Gone.fact => _sameFact(t),
          Gone.other_name => _name(t) >= 0,
          Gone.note => r.note != null && r.note == _s('was'),
          Gone.citation => _citation(t) >= 0,
          Gone.witness => _witness(t) >= 0,
          Gone.research => _research(t) >= 0,
          Gone.image => _image(t) >= 0,
          Gone.source => true,
        };
        if (!ok) return moved;
        return gone == Gone.person && t.persons.length == 1 ? tr('C’est la seule personne de l’arbre.', 'This is the only person in the tree.') : null;
      case Op.person:
        if (r is! Person) return lost;
        return data.containsKey('was') && (r.note ?? '') != data['was'] ? moved : null;
      case Op.fact:
        if (r == null) return lost;
        if (!_sameFact(t)) return moved;
        final tag = _s('tag');
        return tag != null && onceTags.contains(tag) && r.event(tag) != null ? tr('Cette fiche a déjà ce fait : ${eventLabel(tag)}.', 'This record already has this event: ${eventLabel(tag)}.') : null;
      case Op.bond:
        return r is! Person || _between(r, _other(t)).isEmpty ? moved : null;
      case Op.witness:
        if (r == null || (_s('other') != null && _other(t) == null)) return lost;
        if (_holder(t) == null) return moved;
        return _witness(t) >= 0 ? tr('Cette personne est déjà nommée dans cet acte.', 'This person is already named in this record.') : null;
      case Op.proof:
        if (r is! Person || !r.parents.contains(_other(t))) return moved;
        return act(t) == null ? tr('Cet acte n’est plus cité sur la fiche.', 'This record is no longer cited there.') : null;
      case Op.register:
        return x.owner.isNotEmpty && _source(t) == null ? lost : null;
      case Op.reading:
        if (_register(t) == null) return lost;
        return _maps('searches').any((s) => _search(t, s) == null) ? tr('Une de ces recherches n’est plus en cours.', 'One of these searches is no longer open.') : null;
      case Op.image:
        if (r == null) return lost;
        if (_s('fact') != null && _citation(t) < 0) return moved;
        return x.image == null || !File(x.image!).existsSync() ? tr('L’image n’est plus à sa place sur cet ordinateur.', 'The image is no longer where it was on this computer.') : null;
    }
  }

  int _count(FamilyTree t) {
    var n = 0;
    t.rehearse((e) => n = _replace(e, t));
    return n;
  }

  /// Une valeur à la fois : une position ne reste que si la commune est la même.
  int _replace(TreeEdit e, FamilyTree t) {
    final kind = ValueKind.values.byName(_s('kind')!), to = _s('to')!;
    var n = 0;
    for (final f in _from) {
      n += replaceValue(e, t, kind, {f}, to, sameSpot: (_) => fold(shortPlace(f)) == fold(shortPlace(to)));
    }
    return n;
  }

  // ---------------------------------------------------------------- affichage

  String subject(FamilyTree t) => switch (op) {
        Op.replace => ValueKind.values.byName(_s('kind')!).label,
        Op.register => _source(t)?.title ?? _s('title') ?? '',
        Op.source || Op.mergeSources || Op.reading => _source(t)?.title ?? tr('Source supprimée', 'Deleted source'),
        Op.remove when gone == Gone.source => _source(t)?.title ?? tr('Source supprimée', 'Deleted source'),
        _ => switch (_rec(t)) { Person p => p.name, Family f => f.partners.map((p) => p.name).join(tr(' et ', ' and ')), _ => tr('Fiche supprimée', 'Deleted record') },
      };

  String title(FamilyTree t) {
    final fact = _fact(t)?.label ?? '';
    return switch (op) {
      Op.person => tr('Modifier la fiche', 'Change the record'),
      Op.fact => tr('Corriger : $fact', 'Correct: $fact'),
      Op.bond => tr('Changer la nature du lien', 'Change the kind of link'),
      Op.source => tr('Modifier la source', 'Change the source'),
      Op.merge || Op.mergeSources => tr('Réunir deux fiches', 'Merge two records'),
      Op.replace => tr('Corriger partout', 'Correct everywhere'),
      Op.witness => tr('Ajouter une personne nommée dans l’acte', 'Add someone named in the record'),
      Op.image => tr('Ajouter une image', 'Add an image'),
      Op.proof => switch (_role) {
          ProofRole.proves => tr('Lien à déclarer prouvé', 'Link to declare proven'),
          ProofRole.supports => tr('Acte qui appuie un lien', 'Record supporting a link'),
          ProofRole.contradicts => tr('Acte qui contredit un lien', 'Record contradicting a link'),
          ProofRole.silent => tr('Acte relu, sans rien sur ce lien', 'Record read, nothing about this link'),
        },
      Op.register => _register(t) == null ? tr('Décrire un registre', 'Describe a register') : tr('Compléter le registre', 'Complete the register'),
      Op.reading => data['from'] == data['to'] ? tr('Image ${data['from']} lue', 'Image ${data['from']} read') : tr('Images ${data['from']} à ${data['to']} lues', 'Images ${data['from']} to ${data['to']} read'),
      Op.remove => switch (gone) {
          Gone.person => tr('Supprimer cette personne', 'Delete this person'),
          Gone.couple => tr('Supprimer ce couple', 'Delete this couple'),
          Gone.parent => tr('Retirer un parent', 'Remove a parent'),
          Gone.partner => tr('Retirer du couple', 'Remove from the couple'),
          Gone.fact => tr('Retirer : $fact', 'Remove: $fact'),
          Gone.other_name => tr('Retirer un autre nom', 'Remove another name'),
          Gone.note => tr('Retirer la note', 'Remove the note'),
          Gone.citation => tr('Ne plus citer une source', 'Stop citing a source'),
          Gone.witness => tr('Retirer une personne nommée dans l’acte', 'Remove someone named in the record'),
          Gone.research => tr('Retirer une recherche du journal', 'Remove a search from the journal'),
          Gone.image => tr('Retirer une image', 'Remove an image'),
          Gone.source => tr('Supprimer la source', 'Delete the source'),
          null => tr('Retirer', 'Remove'),
        },
      null => tr('Proposition inconnue', 'Unknown proposal'),
    };
  }

  ProofRole get _role => ProofRole.values.byName(_s('role')!);

  static String _tell(Event e) => [e.label, e.date?.label, e.place, e.detail].nonNulls.join(', ');
  static String _names(Iterable<Person> l) => l.map((p) => '${p.name} ${p.span}'.trim()).join(' ; ');

  List<(String, String?, String)> lines(FamilyTree t) {
    final r = _rec(t), e = _fact(t), empty = tr('(rien)', '(nothing)'), other = _other(t);
    (String, String?, String)? turn(String label, String key, String? now, {String? shown}) => _clear.contains(key)
        ? (now == null ? null : (label, now, empty))
        : _s(key) == null
            ? null
            : (label, now ?? empty, shown ?? _s(key)!);
    String day(String s) => GedDate.fromInput(s)?.label ?? s;
    final on = e == null ? null : (tr('Fait', 'Event'), null, _tell(e));
    final all = <(String, String?, String)?>[
      ...switch (op) {
        Op.person => [
            if (r is Person && (_s('given') != null || _s('surname') != null)) (tr('Nom', 'Name'), r.name, '${_s('given') ?? r.given} ${_s('surname') ?? r.surname}'.trim()),
            if (r is Person && _s('sex') != null) (tr('Sexe', 'Sex'), _sex(r.sex), _sex(_s('sex')!)),
            if (_s('other_name') != null) (tr('Autre nom', 'Other name'), null, _s('other_name')!),
            for (final (k, on) in [('status_add', true), ('status_remove', false)])
              if (_s(k) != null) (tr('Naissance', 'Birth'), on ? null : BirthStatus.values.byName(_s(k)!).label, on ? BirthStatus.values.byName(_s(k)!).label : empty),
            turn(tr('Note', 'Note'), 'note', r?.note),
          ],
        Op.fact => [
            on,
            if (_s('tag') != null) (tr('Nature', 'Kind'), e?.label, eventLabel(_s('tag')!)),
            turn(tr('Intitulé', 'Title'), 'title', e?.type),
            turn(tr('Date', 'Date'), 'date', e?.date?.label ?? e?.node.text('DATE'), shown: _s('date') == null ? null : day(_s('date')!)),
            turn(tr('Lieu', 'Place'), 'place', e?.place),
            turn(tr('Précision', 'Detail'), 'detail', e?.detail),
            turn(tr('Note', 'Note'), 'note', e?.note),
          ],
        Op.bond => [if (r is Person && other != null) (other.name, r.bondWith(other).label, Bond.values.byName(_s('nature')!).label)],
        Op.source => [
            turn(tr('Titre', 'Title'), 'title', _source(t)?.title), turn(tr('Auteur', 'Author'), 'author', _source(t)?.author), //
            turn(tr('Publication', 'Publication'), 'publication', _source(t)?.publication), turn(tr('Dépôt', 'Repository'), 'repository', _source(t)?.repository),
            turn(tr('Cote', 'Call number'), 'call_number', _source(t)?.callNumber), turn(tr('Texte', 'Text'), 'text', _source(t)?.text),
          ],
        Op.merge => [
            if (r is Person) (tr('Fiche gardée', 'Record kept'), null, _names([r])),
            if (other != null) (tr('Fiche réunie', 'Record merged'), null, _names([other])),
            if (other != null) (tr('Ses faits', 'Its events'), null, other.events.map(_tell).take(8).join(' ; ').nonEmpty ?? empty),
            (tr('À savoir', 'Note'), null, tr('Rien n’est perdu : deux dates différentes restent toutes les deux.', 'Nothing is lost: two different dates are both kept.')),
          ],
        Op.mergeSources => [
            (tr('Source réunie', 'Source merged'), null, _source(t, _s('other'))?.title ?? ''),
            (tr('Citations', 'Citations'), null, tr('${_source(t, _s('other'))?.uses.length ?? 0} à rattacher', '${_source(t, _s('other'))?.uses.length ?? 0} to move')),
          ],
        Op.replace => [
            (tr('Valeur', 'Value'), _from.join(' ; '), _s('to')!),
            (tr('Endroits', 'Places changed'), null, '${_count(t)}'),
          ],
        Op.witness => [
            on,
            (Role.values.byName(_s('role')!) == Role.other ? _s('role_text') ?? tr('Présent', 'Present') : Role.values.byName(_s('role')!).label, null, other?.name ?? _s('name') ?? ''),
          ],
        Op.proof => [
            if (other != null) (r is Person && other.isFemale ? tr('Mère', 'Mother') : other.isMale ? tr('Père', 'Father') : tr('Parent', 'Parent'), null, '${other.name} ${other.span}'.trim()),
            (tr('Ce que dit l’acte', 'What it says'), null, _role.label),
            if (_s('passage') != null) (tr('Passage', 'Passage'), null, '« ${_s('passage')} »'),
            if (_s('passage') != null && _role != ProofRole.contradicts && other != null && Proofs.passage(_s('passage'), other) == null) (tr('À vérifier', 'To check'), null, tr('Le nom de ${other.name} n’apparaît pas tel quel dans ce passage.', 'The name ${other.name} does not appear as such in this passage.')),
            (tr('Acte', 'Record'), null, [if (act(t) != null) act(t)!.event.label, _source(t, _s('source_id'))?.title, _s('page')].nonNulls.join(', ')),
            if (_role == ProofRole.proves && (act(t)?.cite.quality ?? 0) < 2) (tr('À savoir', 'Note'), null, tr('La fiabilité de cette source n’est pas celle d’un acte ou d’une copie : le lien sera appuyé, pas prouvé.', 'This source is not rated as a record or a copy: the link will be supported, not proven.')),
            if (_s('remark') != null) (tr('Remarque', 'Remark'), null, _s('remark')!),
          ],
        Op.register => () {
            final g = _register(t);
            String years(int? a, int? b) => a == null && b == null ? '' : a == null || b == null || a == b ? '${a ?? b}' : '$a–$b';
            String acts(Iterable<ActType> l) => [for (final a in ActType.values) if (l.contains(a)) a.label.toLowerCase()].join(', ');
            (String, String?, String)? on(String label, String key, String? now, String then) => data[key] == null ? null : (label, now?.nonEmpty, then);
            return [
              on(tr('Communes', 'Towns'), 'towns', g?.places.join(' ; '), _list('towns').join(' ; ')),
              on(tr('Actes', 'Records'), 'records', acts(g?.acts ?? const {}), acts(_list('records').map(ActType.values.byName))),
              if (data['from'] != null || data['to'] != null) (tr('Période', 'Period'), years(g?.from, g?.to).nonEmpty, years(data['from'] as int?, data['to'] as int?)),
              on(tr('Images', 'Images'), 'images', g?.images?.toString(), '${data['images']}'),
              on(tr('Visionneuse', 'Viewer'), 'url', g?.address, '${data['url']}'),
              if (_s('repository') != null || _s('call_number') != null) (tr('Dépôt', 'Repository'), null, [_s('repository'), _s('call_number')].nonNulls.join(', ')),
            ];
          }(),
        Op.reading => [
            (tr('Lecture', 'Reading'), null, _maps('searches').isEmpty ? tr('complète : chaque acte a été regardé', 'complete: every record was looked at') : tr('ciblée, à lire encore pour les autres', 'targeted, still unread for others')),
            if (_maps('searches').isNotEmpty) (tr('Cherchés', 'Looked for'), null, _maps('searches').map((s) => _tellSearch(t, s)).join(' ; ')),
            if (_maps('markers').isNotEmpty) (tr('Repères', 'Markers'), null, [for (final m in _maps('markers')) tr('image ${m['image']} : ${day('${m['date']}')}', 'image ${m['image']}: ${day('${m['date']}')}')].join(' ; ')),
            if (_s('result') != null) (tr('Résultat', 'Result'), null, _s('result')!),
          ],
        Op.image => [on, (tr('Fichier', 'File'), null, x.image?.split(RegExp(r'[/\\]')).last ?? '')],
        Op.remove => switch (gone) {
            Gone.person when r is Person => [
                (tr('Faits perdus', 'Events lost'), null, r.events.map(_tell).take(12).join(' ; ').nonEmpty ?? empty),
                if (r.note != null) (tr('Note perdue', 'Note lost'), null, r.note!),
                if (r.parents.isNotEmpty) (tr('Parents détachés', 'Parents unlinked'), null, _names(r.parents)),
                if (r.partners.isNotEmpty) (tr('Conjoints détachés', 'Partners unlinked'), null, _names(r.partners)),
                if (r.children.isNotEmpty) (tr('Enfants détachés', 'Children unlinked'), null, _names(r.children)),
              ],
            Gone.couple when r is Family => [
                (tr('Faits perdus', 'Events lost'), null, r.events.map(_tell).join(' ; ').nonEmpty ?? empty),
                if (r.children.isNotEmpty) (tr('Enfants détachés', 'Children unlinked'), null, _names(r.children)),
              ],
            Gone.parent => [if (other != null) (tr('Parent retiré', 'Parent removed'), null, _names([other]))],
            Gone.partner => [
                if (other != null) (tr('Retiré', 'Removed'), null, _names([other])),
                if (r is Family && r.children.isNotEmpty) (tr('Perdent ce parent', 'Lose this parent'), null, _names(r.children)),
              ],
            Gone.fact => [
                on,
                if (e?.note != null) (tr('Note perdue', 'Note lost'), null, e!.note!),
                if (e != null && e.citations.isNotEmpty) (tr('Sources citées', 'Sources cited'), null, [for (final c in e.citations) [t.sources[c.sourceId]?.title ?? c.inline, c.page].nonNulls.join(', ')].join(' ; ')),
              ],
            Gone.note => [(tr('Note perdue', 'Note lost'), null, r?.note ?? '')],
            Gone.citation => [on, (tr('Source', 'Source'), null, [_source(t, _s('source_id'))?.title, _s('page')].nonNulls.join(', '))],
            Gone.research => [(tr('Recherche', 'Search'), null, _s('was') ?? '')],
            Gone.source => [(tr('Citations perdues', 'Citations lost'), null, '${_source(t)?.uses.length ?? 0}')],
            Gone.witness => [on, (tr('Nom', 'Name'), null, t.persons[_s('name')]?.name ?? _s('name') ?? '')],
            _ => [(tr('Retiré', 'Removed'), null, _s('name') ?? '')],
          },
        null => const <(String, String?, String)?>[],
      }
    ];
    return all.nonNulls.where((l) => l.$2 != l.$3).toList();
  }

  static String get _today => GedDate.fromInput(DateTime.now().toIso8601String().substring(0, 10))!.gedcom;
  static String _sex(String s) => s == 'M' ? tr('Homme', 'Male') : s == 'F' ? tr('Femme', 'Female') : tr('Inconnu', 'Unknown');

  /// Vrai si la proposition changerait quelque chose.
  bool changes(FamilyTree t) => !const {Op.person, Op.fact, Op.bond, Op.source, Op.register}.contains(op) || lines(t).any((l) => l.$1 != tr('Fait', 'Event')) || x.source != null;

  // -------------------------------------------------------------- application

  /// [image] : la fiche du média déjà rangé à côté de l'arbre.
  void apply(TreeEdit e, FamilyTree t, {String? image}) {
    void set(GedNode n, String key, String tag) {
      if (_clear.contains(key)) n.children.removeWhere((c) => c.tag == tag);
      if (_s(key) != null) n.setText(tag, _s(key));
    }

    void note(GedNode n) {
      if (!_clear.contains('note') && _s('note') == null) return;
      n.children.removeWhere((c) => c.tag == 'NOTE' || c.tag == 'SNOTE');
      if (_s('note') != null) n.add('NOTE', _s('note')!);
    }

    switch (op!) {
      case Op.person:
        final p = t.persons[x.owner]!;
        if (_s('given') != null || _s('surname') != null) e.rename(p.id, _s('given') ?? p.given, _s('surname') ?? p.surname);
        final n = e.rec(p.id);
        if (_s('sex') != null) n.setText('SEX', _s('sex') == 'U' ? null : _s('sex'));
        if (_s('other_name') != null) {
          final at = n.children.lastIndexWhere((c) => c.tag == 'NAME') + 1;
          n.children.insert(at, GedNode('NAME', value: _s('other_name')!));
        }
        if (_s('status_add') != null) writeStatus(n, BirthStatus.values.byName(_s('status_add')!), true);
        if (_s('status_remove') != null) writeStatus(n, BirthStatus.values.byName(_s('status_remove')!), false);
        note(n);
        if (x.source != null) x._cite(e, t, n);
      case Op.fact:
        final old = _fact(t)!, n = e.rec(x.owner).children[old.index];
        if (_s('tag') != null) n.tag = _s('tag')!;
        set(n, 'title', 'TYPE');
        if (_s('date') != null || _clear.contains('date')) {
          n.children.removeWhere((c) => c.tag == 'DATE');
          if (_s('date') != null) n.children.insert(0, GedNode('DATE', value: GedDate.fromInput(_s('date')!)!.gedcom));
        }
        if (_s('place') != null && _s('place') != old.place) n.child('PLAC')?.children.removeWhere((c) => c.tag == 'MAP');
        set(n, 'place', 'PLAC');
        if (_clear.contains('detail')) n.value = '';
        if (_s('detail') != null) n.value = _s('detail')!;
        note(n);
        if (x.source != null) x._cite(e, t, n);
        if (n.children.isEmpty && n.value.isEmpty) n.value = 'Y';
        if (n.children.isNotEmpty && n.value == 'Y') n.value = '';
      case Op.bond:
        for (final f in _between(t.persons[x.owner], _other(t))) {
          writeBonds(e, f.id, x.owner, {_s('other')!: Bond.values.byName(_s('nature')!)});
        }
        if (x.source != null) x._cite(e, t, e.rec(x.owner));
      case Op.source:
        final n = e.rec(x.owner), s = _source(t)!;
        for (final (k, tag) in [('title', 'TITL'), ('author', 'AUTH'), ('publication', 'PUBL'), ('text', 'TEXT')]) {
          set(n, k, tag);
        }
        String kept(String k, String? now) => _clear.contains(k) ? '' : _s(k) ?? now ?? '';
        if ({'repository', 'call_number'}.any((k) => _s(k) != null || _clear.contains(k))) e.keptAt(x.owner, kept('repository', s.repository), kept('call_number', s.callNumber));
      case Op.merge:
        e.merge(x.owner, _s('other')!);
      case Op.mergeSources:
        final drop = _s('other')!;
        bool cites(GedNode n) => (n.tag == 'SOUR' && n.pointer == drop) || n.children.any(cites);
        void repoint(GedNode n) {
          if (n.tag == 'SOUR' && n.pointer == drop) n.value = '@${x.owner}@';
          n.children.forEach(repoint);
        }

        for (final r in t.roots) {
          if (r.xref != null && r.xref != drop && r.children.any(cites)) e.rec(r.xref!).children.forEach(repoint);
        }
        // Ce que la seconde fiche disait de plus rejoint la première.
        final keep = e.rec(x.owner);
        for (final c in t.sources[drop]!.node.children) {
          if (c.tag == 'NOTE' || c.tag == 'OBJE' ? !keep.children.any((k) => flatNode(k) == flatNode(c)) : keep.child(c.tag) == null) keep.children.add(c.clone());
        }
        e.delete(drop);
      case Op.replace:
        _replace(e, t);
      case Op.witness:
        final v7 = isVersion7(t.roots), n = GedNode('ASSO'), to = _open(e, t);
        writeWho(n, id: _s('other'), name: _s('name') ?? '', v7: v7);
        writeRole(n, Role.values.byName(_s('role')!), _s('role_text') ?? '', v7: v7);
        to.children.add(n);
        if (to.value == 'Y') to.value = '';
        if (x.source != null) x._cite(e, t, to);
      case Op.image:
        final to = _s('fact') == null ? e.rec(x.owner) : _open(e, t).children[_citation(t)];
        to.add('OBJE', '@$image@');
      case Op.proof:
        final l = (t.persons[x.owner]!, _other(t)!), a = act(t)!, all = Proofs.of(t);
        // Le même acte déjà jugé : l'avis est remplacé, pas ajouté.
        final old = all.proofs(l).where((p) => p.act?.cite.node == a.cite.node).firstOrNull;
        writeProof(e, l, old: old, source: a.cite.sourceId!, page: a.cite.page ?? '', quality: a.cite.quality, role: _role, passage: _s('passage') ?? '', remark: _s('remark') ?? '', by: x.by, date: _today);
      case Op.register:
        var id = x.owner;
        if (id.isEmpty) {
          id = e.create('SOUR');
          e.rec(id).add('TITL', _s('title')!);
          e.keptAt(id, _s('repository') ?? '', _s('call_number') ?? '');
        }
        writeRegister(e, id,
            places: data['towns'] == null ? null : _list('towns'), acts: data['records'] == null ? null : _list('records').map(ActType.values.byName).toSet(), //
            from: data['from'] as int?, to: data['to'] as int?, images: data['images'] as int?, address: _s('url'));
      case Op.reading:
        addReading(e, x.owner, data['from'] as int, data['to'] as int,
            questions: [for (final s in _maps('searches')) switch (_search(t, s)) { final Missing m => questionFor(e, m), final Research r => researchId(e, r.owner, r.index), _ => throw StateError('recherche') }], //
            date: _today, by: x.by, remark: _s('result') ?? '');
        for (final m in _maps('markers')) {
          setMark(e, x.owner, m['image'] as int, GedDate.fromInput('${m['date']}')!.gedcom);
        }
      case Op.remove:
        _remove(e, t);
    }
  }

  void _remove(TreeEdit e, FamilyTree t) {
    void cut(GedNode n, int at) => n.children.removeAt(at);
    switch (gone!) {
      case Gone.person || Gone.couple || Gone.source:
        e.delete(x.owner);
      case Gone.parent:
        final child = t.persons[x.owner]!, parent = _other(t)!;
        for (final f in _between(child, parent)) {
          final left = f.other(parent), bond = left == null ? null : f.bond(child, left);
          e.unlink(f.id, child.id);
          // L'autre parent reste ; les frères et sœurs ne changent pas.
          if (left == null || child.parentFamilies.any((g) => g != f && g.partners.contains(left) && !g.partners.contains(parent))) continue;
          final alone = left.families.where((g) => g.partners.length == 1).firstOrNull?.id;
          final to = alone ?? e.family(partners: [left.id]);
          e.addChildTo(to, child.id);
          if (bond != Bond.birth) writeBonds(e, to, child.id, {left.id: bond});
        }
      case Gone.partner:
        e.unlink(x.owner, _s('other')!);
      case Gone.fact:
        cut(e.rec(x.owner), _fact(t)!.index);
      case Gone.other_name:
        cut(e.rec(x.owner), _name(t));
      case Gone.note:
        e.rec(x.owner).children.removeWhere((c) => c.tag == 'NOTE' || c.tag == 'SNOTE');
      case Gone.citation:
        cut(_open(e, t), _citation(t));
      case Gone.witness:
        cut(_open(e, t), _witness(t));
      case Gone.research:
        cut(e.rec(x.owner), _research(t));
      case Gone.image:
        cut(e.rec(x.owner), _image(t));
    }
    if (_s('fact') != null && gone != Gone.fact) {
      final n = _open(e, t);
      if (n.children.isEmpty && n.value.isEmpty) n.value = 'Y';
    }
  }
}
