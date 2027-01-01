/// Les outils qui touchent à l'existant : modifier, retirer, réunir, relire.
part of 'tools.dart';

final _onWhat = <String, dynamic>{'person_id': _person, 'family_id': _str('Couple id, such as F3, for something held by a couple.')};
final _factId = _str('Event id as given by get_person, such as OCCU#1.');
final _sourceId = _str('Source id as given by get_person or list_sources, such as S4.');
Map<String, dynamic> _clearing(List<String> keys) => {'type': 'array', 'description': 'Fields to empty.', 'items': {'type': 'string', 'enum': keys}};
final _optionalSource = {..._source, 'description': 'The source behind this correction, if any. It is cited as well. Reuse the exact title when it is already in the tree.'};

final changeTools = <Map<String, dynamic>>[
  _tool('get_source', 'Lire une source', 'One source in full, and every record and event citing it.', {'source_id': _sourceId, 'limit': _limit, 'offset': _offset}, required: ['source_id']),
  _tool('get_proof_image', 'Voir l’image d’un acte', 'The image of a record already attached to an event\'s source (get_person shows "has_image"). Use it to check a reading.', {
    ..._onWhat, 'fact_id': _factId, 'number': _int('Which image, when there are several. Default 1.', 1, 50),
  }, required: ['fact_id']),
  _tool('list_values', 'Lire les lieux, professions ou noms', 'Places, occupations or surnames as they are written in the tree, with how often. Use only_variants to find the same one written in several ways, then propose_replace_value.', {
    'kind': _one('Which values.', [for (final k in ValueKind.values) k.name]), 'query': _str('Only those containing this text.'), 'only_variants': {'type': 'boolean', 'description': 'Groups of values that look like the same one.'}, 'limit': _limit, 'offset': _offset,
  }, required: ['kind']),
  _tool('propose_person_change', 'Proposer de modifier une fiche', 'Propose to correct a person\'s name, sex or note, or to add another name. Only give what changes. For dates and places, use propose_fact_change.', {
    'person_id': _person, 'given': _str('All given names, replacing the current ones.'), 'surname': _str('Birth surname, replacing the current one.'), 'sex': _one('New value.', ['M', 'F', 'U']), //
    'add_other_name': _str('Another name they were known by, in full. Put the surname between slashes: "Jehan /Morel/".'), 'note': _str('Replaces the whole note. Read the current one first and keep what matters.'),
    'add_birth_status': _one('Circumstance of birth to record.', [for (final s in BirthStatus.values) s.name]), 'remove_birth_status': _one('Circumstance of birth to remove.', [for (final s in BirthStatus.values) s.name]),
    'clear': _clearing(['note']), 'source': _optionalSource, 'reason': _reason,
  }, required: ['person_id', 'reason'], reads: false),
  _tool('propose_fact_change', 'Proposer de corriger un fait', 'Propose to correct an existing event: replace or empty its date, place, detail, title or note, or change its type. Only give what changes. To add a source or complete an event, propose_fact is enough.', {
    ..._onWhat, 'fact_id': _factId, 'type': _one('New event type, if the current one is wrong.', eventTags.keys), 'title': _str('Title of an EVEN or FACT event.'), 'date': _str(_date), 'place': _str('Town first, then area: "Cluny, 71".'), //
    'detail': _str('For an occupation, title or property: what it is.'), 'note': _str('Replaces the whole note.'), 'clear': _clearing(['date', 'place', 'detail', 'title', 'note']), 'source': _optionalSource, 'reason': _reason,
  }, required: ['fact_id', 'reason'], reads: false),
  _tool('propose_link_change', 'Proposer de changer un lien', 'Propose to change the kind of link between a child and a parent: birth, adopted, foster or step. To remove the link, use propose_removal.', {
    'person_id': _str('The child.'), 'parent_id': _str('The parent.'), 'nature': _one('New kind of link.', [for (final b in Bond.values) b.name]), 'source': _optionalSource, 'reason': _reason,
  }, required: ['person_id', 'parent_id', 'nature', 'reason'], reads: false),
  _tool('propose_witness', 'Proposer un témoin', 'Propose to add someone named in an existing event: witness, godparent, informant, officiant. Without fact_id, it is a general tie to the person.', {
    ..._onWhat, 'fact_id': _factId, 'witness_id': _str('Their id, if they are in the tree. Otherwise give name.'), 'name': _str('Full name as written, if they are not in the tree.'), //
    'role': _one('Their role.', [for (final r in Role.values) r.name]), 'other_role': _str('For other: the role, in the language of the tree.'), 'source': _optionalSource, 'reason': _reason,
  }, required: ['role', 'reason'], reads: false),
  _tool('propose_image', 'Proposer une image', 'Propose to attach an image file of this computer: to an event\'s source, as proof, or to a person. Once accepted, Filiation copies it next to the tree.', {
    ..._onWhat, 'fact_id': _str('The event it proves. Without it, the image goes to the person\'s record.'), 'source_id': _str('Which cited source, when the event has several.'), 'page': _str('Which page of that source, when it is cited several times.'), //
    'image_path': _str('Absolute path of the image on this computer (jpg, png, gif, webp or bmp).'), 'reason': _reason,
  }, required: ['image_path', 'reason'], reads: false),
  _tool('propose_source_change', 'Proposer de modifier une source', 'Propose to correct a source: title, author, publication, repository, call number or text. Every citation follows. Only give what changes.', {
    'source_id': _sourceId, 'title': _str('New title.'), 'author': _str('Author or originator.'), 'publication': _str('Publication.'), 'repository': _str('Archive or institution.'), 'call_number': _str('Call number.'), 'text': _str('Replaces the text or remarks.'), //
    'clear': _clearing(['author', 'publication', 'repository', 'call_number', 'text']), 'reason': _reason,
  }, required: ['source_id', 'reason'], reads: false),
  _tool('propose_merge', 'Proposer de réunir des doublons', 'Propose to merge two records of the same person, or two records of the same source. Everything from the second joins the first. Check dates, parents and partners first.', {
    'keep_id': _str('Record to keep: person I12 or source S4.'), 'drop_id': _str('Record merged into it, of the same kind.'), 'reason': _reason,
  }, required: ['keep_id', 'drop_id', 'reason'], reads: false),
  _tool('propose_replace_value', 'Proposer une correction partout', 'Propose to write a place, an occupation or a surname the same way everywhere it appears. Use the exact values of list_values.', {
    'kind': _one('Which values.', [for (final k in ValueKind.values) k.name]), 'from': {'type': 'array', 'description': 'Values to replace, exactly as written.', 'items': {'type': 'string'}}, 'to': _str('The value to write instead.'), 'reason': _reason,
  }, required: ['kind', 'from', 'to', 'reason'], reads: false),
  _tool('propose_removal', 'Proposer un retrait', 'Propose to remove something. Nothing disappears unless the user accepts, and they can undo it. Prefer correcting or merging when that is enough. '
      'person: person_id. couple: family_id, children lose their link to it. parent: person_id is the child, other_id the parent. partner: family_id and other_id. fact: fact_id. other_name: person_id and name. note: the note of the record. '
      'citation: source_id, with fact_id if the source is cited on an event, and page if cited several times. witness: fact_id and name. research: question. image: name. source: source_id, everywhere.', {
    'what': _one('What to remove.', [for (final g in Gone.values) g.name]), ..._onWhat, 'other_id': _str('The parent or partner to unlink.'), 'fact_id': _factId, 'source_id': _sourceId, 'page': _str('Page of the citation.'), //
    'name': _str('The other name, the person named in the record, or the image, as given by get_person.'), 'question': _str('Exact question of the journal entry.'), 'reason': _reason,
  }, required: ['what', 'reason'], reads: false),
  _tool('withdraw_proposal', 'Retirer une proposition', 'Take back your own proposals that are still waiting, for instance when you found a mistake.', {'proposal_ids': {'type': 'array', 'description': 'Such as ["P_N_004"].', 'items': {'type': 'string'}}}, required: ['proposal_ids'], reads: false),
];

extension ChangeTools on Tools {
  FutureOr<Object>? change(String name, Map<String, dynamic> args, String client) => switch (name) {
        'get_source' => _oneSource(args),
        'get_proof_image' => _proof(args),
        'list_values' => _values(args),
        'propose_person_change' => _personChange(args, client),
        'propose_fact_change' => _factChange(args, client),
        'propose_link_change' => _linkChange(args, client),
        'propose_witness' => _addWitness(args, client),
        'propose_image' => _addImage(args, client),
        'propose_source_change' => _sourceChange(args, client),
        'propose_merge' => _merge(args, client),
        'propose_replace_value' => _replaceValue(args, client),
        'propose_removal' => _removal(args, client),
        'withdraw_proposal' => _withdraw(args, client),
        _ => null,
      };

  // ------------------------------------------------------------------ lecture

  Source _src(Object? raw) => _shown.where((s) => s.id == Tools._id(raw)).firstOrNull ?? (throw ToolError('No source has the id "$raw". list_sources gives source_id.'));

  Map<String, dynamic> _oneSource(Map<String, dynamic> args) {
    final s = _src(args['source_id']);
    return {
      'source_id': s.id, 'title': s.title, if (s.author != null) 'author': s.author, if (s.publication != null) 'publication': s.publication, //
      if (s.repository != null) 'repository': s.repository, if (s.callNumber != null) 'call_number': s.callNumber, if (s.text != null) 'text': Tools._cut(s.text!, 6000),
      ..._page(s.uses, args, 'cited_by', (u) {
        final (r, c, e) = u;
        return {if (r is Family) 'family_id': r.id else 'person_id': r.id, 'record': recordTitle(r, e), if (e != null) 'fact_id': factKey(r, e), if (c.page != null) 'page': c.page, if (c.quality != null) 'reliability': c.quality, if (c.quote != null) 'has_transcription': true, if (c.hasImage) 'has_image': true};
      })
    };
  }

  Map<String, dynamic> _values(Map<String, dynamic> args) {
    final kind = ValueKind.values.byName(args['kind'] as String), q = fold(args['query'] as String? ?? '');
    final all = valuesOf(_t, kind);
    Map<String, dynamic> tell(Value v) => {'value': v.text, 'uses': v.uses};
    if (args['only_variants'] == true) {
      return _page([for (final g in lookalikes(kind, all)) if (g.any((v) => fold(v.text).contains(q))) g], args, 'groups', (g) => g.map(tell).toList());
    }
    return _page([for (final v in all) if (fold(v.text).contains(q)) v], args, 'values', tell);
  }

  /// Seulement les images d'actes : les portraits restent sur l'ordinateur.
  Future<Object> _proof(Map<String, dynamic> args) async {
    final r = _owner(args), e = _event(r, args);
    final files = [for (final c in e.citations) for (final m in a.st.tree.mediaOf(c)) if (m.isImage) a.st.mediaPath(m)].nonNulls.toList();
    final n = args['number'] as int? ?? 1;
    if (files.isEmpty) throw ToolError('No image of this record can be opened on this computer.');
    if (n > files.length) throw ToolError('This event has only ${files.length} image(s).');
    final jpeg = await compute(shrink, files[n - 1]).catchError((Object _) => null);
    if (jpeg == null) throw ToolError('This image cannot be read.');
    return ImageAnswer(jpeg, 'Image $n of ${files.length} for: ${recordTitle(r, e, (p) => a.view.persons[p.id]?.name ?? '')}.');
  }

  // ------------------------------------------------------------- propositions

  Event _event(Rec r, Map<String, dynamic> args) => factOf(r, '${args['fact_id']}') ?? (throw ToolError('No event "${args['fact_id']}" on this record. get_person gives fact_id.'));

  /// Le fait visé et son contenu actuel, s'il y en a un.
  Map<String, dynamic> _at(Rec r, Map<String, dynamic> args) => args['fact_id'] == null ? {} : {'fact': args['fact_id'], 'was': flatNode(_event(r, args).node)};

  Map<String, dynamic> _change(Op op, String owner, Map<String, dynamic> data, Map<String, dynamic> args, String client, {String? image}) {
    if (args['source'] != null) _checkUrl(args);
    final all = {'op': op.name, ...data, 'source': args['source']}..removeWhere((_, v) => v == null || v == '' || (v is List && v.isEmpty));
    final both = {...(all['clear'] as List? ?? const [])}.where(all.containsKey);
    if (both.isNotEmpty) throw ToolError('"${both.first}" is both given and cleared.');
    final x = Proposal(id: 'P0', kind: 'change', owner: owner, data: all, reason: '', client: '', at: DateTime.now(), image: image);
    final stop = x.problem(a.st.tree);
    if (stop != null) throw ToolError(stop);
    if (!x.change!.changes(a.st.tree)) throw ToolError('This would change nothing: the tree already says so.');
    final p = a.propose('change', owner, all, args['reason'] as String, client, image: image);
    return {'proposal_id': p.id, 'state': 'pending', 'message': 'Waiting for the user, who will accept or refuse it in Filiation. The tree has not changed.'};
  }

  Map<String, dynamic> _personChange(Map<String, dynamic> args, String client) {
    final r = _owner(args) as Person, other = args['add_other_name'] as String?;
    if (args['given'] == '' && args['surname'] == '') throw ToolError('A person needs a given name or a surname.');
    if (args['surname'] != null && (args['surname'] as String).contains('/')) throw ToolError('"surname" must not contain slashes.');
    final rewrites = args['note'] != null || (args['clear'] as List? ?? const []).contains('note');
    return _change(Op.person, r.id, {
      'given': args['given'], 'surname': args['surname'], 'sex': args['sex'], 'other_name': other, 'note': args['note'], if (rewrites) 'was': r.note ?? '', //
      'status_add': args['add_birth_status'], 'status_remove': args['remove_birth_status'], 'clear': args['clear']
    }, args, client);
  }

  Map<String, dynamic> _factChange(Map<String, dynamic> args, String client) {
    final r = _owner(args), e = _event(r, args), tag = args['type'] == e.tag ? null : args['type'] as String?, now = tag ?? e.tag;
    if (tag != null) Tools._checkTag(r, tag);
    if (args['title'] != null && now != 'EVEN' && now != 'FACT') throw ToolError('"title" is only for EVEN and FACT.');
    if (now == 'EVEN' && ((args['clear'] as List? ?? const []).contains('title') || (tag != null && args['title'] == null && e.type == null))) throw ToolError('Give a "title" for this event.');
    _checkDate(args);
    return _change(Op.fact, r.id, {..._at(r, args), 'tag': tag, for (final k in const ['title', 'date', 'place', 'detail', 'note', 'clear']) k: args[k]}, args, client);
  }

  Map<String, dynamic> _linkChange(Map<String, dynamic> args, String client) {
    final child = _who2(args['person_id']), parent = _who2(args['parent_id']);
    if (!child.parents.contains(parent)) throw ToolError('${parent.id} is not a parent of ${child.id}. Use propose_link to add a link.');
    return _change(Op.bond, child.id, {'other': parent.id, 'nature': args['nature']}, args, client);
  }

  Map<String, dynamic> _addWitness(Map<String, dynamic> args, String client) {
    final r = _owner(args), who = args['witness_id'] == null ? null : _who2(args['witness_id']);
    if ((who == null) == ((args['name'] ?? '') == '')) throw ToolError('Give either witness_id or name.');
    if (who == r) throw ToolError('A person cannot be their own witness.');
    if (args['role'] == 'other' && (args['other_role'] ?? '') == '') throw ToolError('Give "other_role".');
    // Le nom sert aussi à voir si la personne est déjà citée.
    return _change(Op.witness, r.id, {..._at(r, args), 'other': who?.id, 'name': who?.id ?? args['name'], 'role': args['role'], 'role_text': args['other_role']}, args, client);
  }

  Map<String, dynamic> _addImage(Map<String, dynamic> args, String client) {
    final r = _owner(args), file = _picture(args['image_path'] as String?) ?? (throw ToolError('Missing "image_path".'));
    if (a.st.path == null) throw ToolError('The user must save the tree first: images are stored next to it.');
    if (args['fact_id'] == null) {
      if (r is! Person) throw ToolError('Give "fact_id" for a couple.');
      return _change(Op.image, r.id, {}, args, client, image: file);
    }
    final e = _event(r, args), want = args['source_id'] == null ? null : Tools._id(args['source_id']);
    final l = [for (final c in e.citations) if (c.sourceId != null && (want == null || c.sourceId == want) && (args['page'] == null || (c.page ?? '') == args['page'])) c];
    if (l.isEmpty) throw ToolError('This event has no such source. Cite one first with propose_fact, wait for the user to accept it, then attach the image.');
    if (l.length > 1) throw ToolError('Several citations match. Give source_id and page: ${[for (final c in l) '${c.sourceId} "${c.page ?? ''}"'].join('; ')}.');
    return _change(Op.image, r.id, {..._at(r, args), 'source_id': l.single.sourceId, 'page': l.single.page}, args, client, image: file);
  }

  Map<String, dynamic> _sourceChange(Map<String, dynamic> args, String client) {
    final s = _src(args['source_id']);
    if (args['title'] == '') throw ToolError('A source needs a title.');
    return _change(Op.source, s.id, {for (final k in const ['title', 'author', 'publication', 'repository', 'call_number', 'text', 'clear']) k: args[k]}, args, client);
  }

  Map<String, dynamic> _merge(Map<String, dynamic> args, String client) {
    final keep = Tools._id(args['keep_id']), drop = Tools._id(args['drop_id']), t = a.st.tree;
    if (keep == drop) throw ToolError('Give two different records.');
    if (t.sources.containsKey(keep) && t.sources.containsKey(drop)) return _change(Op.mergeSources, _src(keep).id, {'other': _src(drop).id}, args, client);
    final x = _who2(keep), y = _who2(drop);
    return _change(Op.merge, x.id, {'other': y.id, 'was': stamp(y)}, args, client);
  }

  Map<String, dynamic> _replaceValue(Map<String, dynamic> args, String client) {
    final kind = ValueKind.values.byName(args['kind'] as String), from = {...(args['from'] as List).cast<String>()}, to = (args['to'] as String).trim();
    from.remove(to);
    final seen = {for (final v in valuesOf(_t, kind)) v.text};
    for (final f in from) {
      if (!seen.contains(f)) throw ToolError('"$f" is not in the tree, written this way. list_values gives the exact values.');
    }
    if (from.isEmpty) throw ToolError('Give at least one value to replace.');
    if (kind == ValueKind.surname && to.contains('/')) throw ToolError('A surname must not contain slashes.');
    return _change(Op.replace, '', {'kind': kind.name, 'from': from.toList(), 'to': to}, args, client);
  }

  Map<String, dynamic> _removal(Map<String, dynamic> args, String client) {
    final what = Gone.values.byName(args['what'] as String);
    String need(String k) => (args[k] as String?)?.nonEmpty ?? (throw ToolError('Give "$k" to remove a ${what.name}.'));
    if (what == Gone.source) return _change(Op.remove, _src(need('source_id')).id, {'what': what.name}, args, client);
    if (const {Gone.person, Gone.parent, Gone.other_name}.contains(what)) need('person_id');
    if (const {Gone.couple, Gone.partner}.contains(what)) need('family_id');
    if (const {Gone.fact, Gone.witness}.contains(what) && (what == Gone.fact || args['person_id'] == null)) need('fact_id');
    final r = _owner(args);
    return _change(Op.remove, r.id, {
      'what': what.name, //
      ...switch (what) {
        Gone.person || Gone.couple => {'was': stamp(r)},
        Gone.parent || Gone.partner => {'other': _who2(need('other_id')).id},
        Gone.fact => _at(r, args),
        Gone.note => {'was': r.note},
        Gone.citation => {..._at(r, args), 'source_id': _src(need('source_id')).id, 'page': args['page']},
        Gone.witness => {..._at(r, args), 'name': need('name')},
        Gone.other_name || Gone.image => {'name': need('name')},
        Gone.research => {'was': r.research.where((x) => fold(x.question) == fold(need('question'))).firstOrNull?.question ?? (throw ToolError('No journal entry with this question on this record.'))},
        Gone.source => const {},
      }
    }, args, client);
  }

  Map<String, dynamic> _withdraw(Map<String, dynamic> args, String client) {
    final ids = {for (final i in args['proposal_ids'] as List) Tools._id(i)};
    final l = [for (final x in a.waiting) if (ids.contains(x.id)) x];
    if (l.length < ids.length) throw ToolError('Not waiting any more, or unknown: ${ids.difference({for (final x in l) x.id}).join(', ')}.');
    final others = [for (final x in l) if (x.client != client) x.id];
    if (others.isNotEmpty) throw ToolError('Proposed by another assistant: ${others.join(', ')}. Only the user can refuse them.');
    final held = [for (final x in a.waiting) if (!ids.contains(x.id) && x.refs.any(ids.contains)) x.id];
    if (held.isNotEmpty) throw ToolError('Other proposals rely on these: ${held.join(', ')}. Withdraw them together.');
    a.withdraw(l);
    return {'withdrawn': ids.toList()};
  }

  /// Une personne de l'arbre réel, visible de l'assistant.
  Person _who2(Object? id) => _owner({'person_id': id}) as Person;
}
