/// Les outils des preuves et des registres : ce qui est fragile, où chercher,
/// ce qui est déjà lu. Comme les autres, ils ne font que proposer.
part of 'tools.dart';

final _registerId = _str('Source id of the register, as given by list_registers, such as S4.');

final proofTools = <Map<String, dynamic>>[
  _tool('get_proof_path', 'Lire un chemin de preuve', 'The parent-child links between two people, and for each one whether a record proves it. A path is worth its weakest link. States: contested, none (no record), review (a record is cited but nobody said what it proves), supported, proven.', {
    'person_id': _person, 'other_id': _str('The other end of the path. Default: the central person of the tree.'),
  }, required: ['person_id']),
  _tool('list_weak_links', 'Lire les liens à consolider', 'Records that would strengthen the ancestry of the central person, most useful first: how many ancestors depend on each, which register may hold it and how many images are left to read there. "review" means a record is already cited and only needs reading.', {
    'only': _one('Only records to find, or only records to review.', ['missing', 'review']), 'limit': _limit, 'offset': _offset,
  }),
  _tool('list_registers', 'Lire les registres', 'Registers described in the tree: towns, period, number of images, how many were read, how many records are still to be looked for.', {'query': _str('Words in the title or town.'), 'limit': _limit, 'offset': _offset}),
  _tool('get_register', 'Lire un registre', 'One register: date markers, images already read and for whom, unreadable images, and the people to look for with the range of images where they may be.', {
    'register_id': _registerId, 'limit': _limit, 'offset': _offset,
  }, required: ['register_id']),
  _tool('propose_link_proof', 'Proposer une preuve', 'Propose what a cited record says about the link between a child and one parent. The user alone decides that a link is proven. The record must already be cited on an event of the child. Propose each parent separately.', {
    'person_id': _str('The child.'), 'parent_id': _str('The parent.'),
    'role': _one('proves: the record names this parent of this child. supports: it points that way without saying it. contradicts: it names someone else. silent: you read it and it says nothing about this parent.', [for (final r in ProofRole.values) r.name]),
    'source_id': _str('The cited source, as given by get_person.'), 'page': _str('Its page, when this source is cited several times.'),
    'passage': _str('Exact words of the record that name the parent, as written. Required for proves, supports and contradicts. If you cannot read them, do not propose "proves".'), 'remark': _str('A short remark for the user.'), 'reason': _reason,
  }, required: ['person_id', 'parent_id', 'role', 'source_id', 'reason'], reads: false),
  _tool('propose_register', 'Proposer un registre', 'Propose to describe a register, or to complete one. Give source_id for a source already in the tree, or title for a new one. Only give what changes. Filiation never downloads the images.', {
    'source_id': _str('Existing source, such as S4.'), 'title': _str('Title of a new register.'),
    'towns': {'type': 'array', 'description': 'Towns or parishes it covers, each "Cluny, 71".', 'items': {'type': 'string'}},
    'records': {'type': 'array', 'description': 'Kinds of records in it.', 'items': {'type': 'string', 'enum': [for (final a in ActType.values) a.name]}},
    'from_year': _int('First year.', 0, 3000), 'to_year': _int('Last year.', 0, 3000), 'images': _int('Total number of images.', 1, 99999), 'url': _str('Address of the online viewer (http or https).'),
    'repository': _str('Archive or institution, for a new register.'), 'call_number': _str('Call number, for a new register.'), 'reason': _reason,
  }, required: ['reason'], reads: false),
  _tool('propose_register_reading', 'Proposer une lecture', 'Propose to record which images of a register were read. Only for images actually read, by you or as the research journal says: then propose one range at a time and quote the entry in reason; its text stays as it is. '
      'targeted: only the given searches were looked for, the images stay unread for everyone else. complete: every record on every image was looked at.', {
    'register_id': _registerId, 'from_image': _int('First image.', 1, 99999), 'to_image': _int('Last image.', 1, 99999), 'type': _one('Default targeted. Choose complete only if every record was looked at.', ['targeted', 'complete']),
    'searches': {
      'type': 'array',
      'description': 'For targeted: what was looked for. Give event, or the exact question of a journal entry.',
      'items': {
        'type': 'object',
        'properties': {..._onWhat, 'event': _one('The missing record.', [for (final s in Sought.values) s.name]), 'question': _str('Exact question, as given by list_research.')},
        'additionalProperties': false
      }
    },
    'markers': {
      'type': 'array',
      'description': 'Dates seen on some images. They let Filiation estimate where other dates fall.',
      'items': {
        'type': 'object',
        'properties': {'image': _int('Image number.', 1, 99999), 'date': _str('Date of the first record on it. $_date')},
        'required': ['image', 'date'],
        'additionalProperties': false
      }
    },
    'result': _str('What was found or not.'), 'reason': _reason,
  }, required: ['register_id', 'from_image', 'to_image', 'reason'], reads: false),
];

extension ProofTools on Tools {
  FutureOr<Object>? proof(String name, Map<String, dynamic> args, String client) => switch (name) {
        'get_proof_path' => _path(args),
        'list_weak_links' => _weak(args),
        'list_registers' => _registers(args),
        'get_register' => _register(args),
        'propose_link_proof' => _linkProof(args, client),
        'propose_register' => _newRegister(args, client),
        'propose_register_reading' => _reading(args, client),
        _ => null,
      };

  // ------------------------------------------------------------------ lecture

  Map<String, dynamic> _link(Proofs all, Link l) {
    final (child, parent) = l;
    final ends = {'child': _brief(child), 'parent': _brief(parent)};
    if (a.hides(child.id) || a.hides(parent.id)) return {...ends, 'state': 'hidden'};
    return {
      ...ends, 'state': all.state(l).name, if (all.known(l)) 'known_in_the_family': true, //
      if (all.proofs(l).isNotEmpty)
        'proofs': [
          for (final p in all.proofs(l))
            {'role': p.role.name, 'title': p.title, if (p.page != null) 'page': p.page, if (p.quality != null) 'reliability': p.quality, if (p.passage != null) 'passage': Tools._cut(p.passage!, 1000), if (p.remark != null) 'remark': p.remark, if (p.aside != null) 'set_aside': p.aside}
        ],
      if (all.unread(l).isNotEmpty)
        'records_to_review': [
          for (final x in all.unread(l))
            {if (x.owner is Family) 'family_id': x.owner.id, 'fact_id': factKey(x.owner, x.event), ..._cites([x.cite]).single, if (Proofs.passage(x.cite.quote, parent) case final s?) 'seems_to_name_the_parent': s}
        ],
    };
  }

  Map<String, dynamic> _path(Map<String, dynamic> args) {
    final p = _who(args['person_id']), q = _who(args['other_id'] ?? a.st.root.id), all = Proofs.of(_t);
    if (p == q) throw ToolError('Give two different people.');
    final ways = all.paths(q, p);
    if (ways.isEmpty) return {'paths': const [], 'message': 'No parent-child links connect these two people.'};
    return {
      'total': ways.length,
      'paths': [
        for (final w in ways.take(5))
          () {
            final seen = [for (final l in w) if (!a.hides(l.$1.id) && !a.hides(l.$2.id)) l];
            return {if (seen.isNotEmpty) 'weakest': all.weakest(seen).name, if (seen.length < w.length) 'hidden_links': w.length - seen.length, 'links': [for (final l in w) _link(all, l)]};
          }()
      ]
    };
  }

  List<Register> get _regs => [for (final s in _shown) if (Register.of(s) case final r?) r]..sort((x, y) => fold(x.title).compareTo(fold(y.title)));
  Iterable<Expected> _wanted(Register r) => Registers.of(_t).expected(r).where((e) => !e.missing.people.any((p) => a.hides(p.id)));

  Map<String, dynamic> _weak(Map<String, dynamic> args) {
    final all = Proofs.of(_t), look = <(String, String), List<Expected>>{};
    for (final r in _regs) {
      for (final e in _wanted(r)) {
        if (!e.done) (look[(e.missing.owner.id, e.missing.sought.tag)] ??= []).add(e);
      }
    }
    final only = args['only'];
    final l = [
      for (final w in wanted(all, _t.persons[a.st.root.id]!))
        if (w.links.every((l) => !a.hides(l.$1.id) && !a.hides(l.$2.id)) && (only == null || w.review == (only == 'review'))) w
    ];
    return _page(l, args, 'records', (w) => {
          'record': w.title, if (w.owner is Family) 'family_id': w.owner.id else 'person_id': w.owner.id, 'action': w.review ? 'review' : 'find', 'ancestors_depending_on_it': w.impact, //
          'links': [for (final l in w.links) {'child': '${l.$1.id} ${l.$1.name}', 'parent': '${l.$2.id} ${l.$2.name}', 'state': all.state(l).name}],
          if (!w.review)
            'registers': [
              for (final e in (look[(w.owner.id, w.tag)] ?? const <Expected>[]).toList()..sort((x, y) => x.rank != y.rank ? x.rank - y.rank : (x.left ?? 99999) - (y.left ?? 99999)))
                {'register_id': e.register.source.id, 'title': e.register.title, if (e.useful != null) 'images': '${e.useful!.$1}-${e.useful!.$2}', if (e.left != null) 'left_to_read': e.left}
            ],
        });
  }

  Map<String, dynamic> _sheet(Register r) => {
        'register_id': r.source.id, 'title': r.title, 'towns': r.places, if (r.acts.isNotEmpty) 'records': [for (final x in r.acts) x.name], //
        if (r.from != null) 'from_year': r.from, if (r.to != null) 'to_year': r.to, if (r.images != null) 'images': r.images, if (r.address != null) 'url': r.address, if (r.source.where != null) 'kept_at': r.source.where,
        'records_to_look_for': _wanted(r).where((e) => !e.done).length,
      };

  Map<String, dynamic> _registers(Map<String, dynamic> args) {
    final words = fold(args['query'] as String? ?? '').split(' ').where((w) => w.isNotEmpty);
    return _page([for (final r in _regs) if (words.every(fold([r.title, ...r.places].join(' ')).contains)) r], args, 'registers', _sheet);
  }

  Register _reg(Object? id) => Register.of(_src(id)) ?? (throw ToolError('The source "$id" is not described as a register. Use propose_register first.'));

  Map<String, dynamic> _register(Map<String, dynamic> args) {
    final r = _reg(args['register_id']);
    String about(String id) {
      final q = _t.research.where((x) => x.node.text(researchIdTag) == id).firstOrNull;
      return q == null ? 'another search' : '${q.subject}: ${q.question}';
    }

    return {
      ..._sheet(r),
      if (r.marks.isNotEmpty) 'markers': [for (final (i, d) in r.marks) {'image': i, 'date': d.label}],
      if (r.marks.length > 1 && !r.ordered) 'markers_out_of_order': true,
      'readings': [
        for (final x in r.readings)
          {'images': x.from == x.to ? '${x.from}' : '${x.from}-${x.to}', 'type': x.complete ? 'complete' : 'targeted', if (!x.complete) 'searches': x.questions.map(about).toList(), if (x.date != null) 'date': x.date!.label, if (x.remark != null) 'result': x.remark}
      ],
      if (r.flaws.isNotEmpty) 'unreadable': [for (final e in r.flaws.entries) {'image': e.key, 'problem': e.value ? 'missing' : 'illegible'}],
      if (r.later.isNotEmpty) 'noted_for_later': [for (final (i, s) in r.later) {'image': i, 'note': s}],
      ..._page(_wanted(r).toList(), args, 'people_to_look_for', (e) => {
            if (e.missing.owner is Family) 'family_id': e.missing.owner.id else 'person_id': e.missing.owner.id, 'name': e.missing.name, 'event': e.missing.sought.name, 'period': e.missing.period, 'why': e.why, //
            if (spellings(e.missing).length > 1) 'spellings': spellings(e.missing),
            if (e.useful != null) 'images': '${e.useful!.$1}-${e.useful!.$2}', if (e.left != null) 'left_to_read': e.left, 'status': e.absent ? 'not in this register' : e.done ? 'searched, some images unreadable' : e.read > 0 ? 'partly searched' : 'not searched',
          }),
    };
  }

  // ------------------------------------------------------------- propositions

  Map<String, dynamic> _linkProof(Map<String, dynamic> args, String client) {
    final child = _who2(args['person_id']), parent = _who2(args['parent_id']), role = ProofRole.values.byName(args['role'] as String);
    if (!child.parents.contains(parent)) throw ToolError('${parent.id} is not a parent of ${child.id}.');
    final said = args['passage'] as String? ?? '', id = _src(args['source_id']).id;
    if (role != ProofRole.silent && said.isEmpty) throw ToolError('Give the exact "passage" naming the parent. Without a readable passage, do not propose this role.');
    final l = [for (final x in Proofs.of(a.st.tree).acts(child)) if (x.cite.sourceId == id && (args['page'] == null || (x.cite.page ?? '') == args['page'])) x];
    final pages = {for (final x in l) x.cite.page ?? ''};
    if (l.isEmpty) throw ToolError('This source is not cited on a birth, baptism, marriage or death of this child. Cite it with propose_fact first, and wait for the user to accept.');
    if (pages.length > 1) throw ToolError('Cited several times. Give "page": ${pages.map((s) => '"$s"').join(', ')}.');
    String flat(String s) => fold(s).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    final text = l.map((x) => x.cite.quote).nonNulls.firstOrNull;
    if (said.isNotEmpty && text != null && !flat(text).contains(flat(said))) throw ToolError('These words are not in the transcription of this record. Quote it exactly, without dots for skipped words.');
    return _change(Op.proof, child.id, {'other': parent.id, 'role': role.name, 'source_id': id, 'page': pages.single, 'passage': said, 'remark': args['remark']}, args, client);
  }

  Map<String, dynamic> _newRegister(Map<String, dynamic> args, String client) {
    final s = args['source_id'] == null ? null : _src(args['source_id']), old = s == null ? null : Register.of(s);
    final title = args['title'] as String? ?? '';
    if ((s == null) == title.isEmpty) throw ToolError('Give either source_id or title. To rename a source, use propose_source_change.');
    final same = s != null ? null : _shown.where((x) => fold(x.title) == fold(title)).firstOrNull;
    if (same != null) throw ToolError('A source already has this title: give source_id "${same.id}".');
    if (s != null && (args['repository'] != null || args['call_number'] != null)) throw ToolError('Use propose_source_change for the repository or call number of an existing source.');
    if (old == null && (args['towns'] as List? ?? const []).isEmpty) throw ToolError('Give at least one town.');
    final from = args['from_year'] as int? ?? old?.from, to = args['to_year'] as int? ?? old?.to;
    if (from != null && to != null && to < from) throw ToolError('"to_year" is before "from_year".');
    final url = Uri.tryParse(args['url'] as String? ?? '');
    if (args['url'] != null && !(url != null && (url.isScheme('http') || url.isScheme('https')))) throw ToolError('"url" must start with http:// or https://.');
    return _change(Op.register, s?.id ?? '', {
      'title': title, 'towns': args['towns'], 'records': args['records'], 'images': args['images'], 'url': args['url'], 'repository': args['repository'], 'call_number': args['call_number'], //
      if (args['from_year'] != null || args['to_year'] != null) ...{'from': from, 'to': to},
    }, args, client);
  }

  Map<String, dynamic> _reading(Map<String, dynamic> args, String client) {
    final r = _reg(args['register_id']), from = args['from_image'] as int, to = args['to_image'] as int, whole = args['type'] == 'complete';
    if (to < from) throw ToolError('"to_image" is before "from_image".');
    if (r.images != null && to > r.images!) throw ToolError('This register has ${r.images} images.');
    final asked = (args['searches'] as List? ?? const []).cast<Map<String, dynamic>>();
    if (whole == asked.isNotEmpty) throw ToolError(whole ? '"searches" is only for a targeted reading.' : 'Give "searches": who was looked for on these images.');
    final searches = [
      for (final s in asked)
        () {
          final o = _owner({'person_id': s['person_id'], 'family_id': s['family_id']}), q = s['question'] as String?, e = s['event'] as String?;
          if ((q == null) == (e == null)) throw ToolError('Give either "event" or "question" for each search.');
          if (q != null) {
            final x = o.research.where((x) => fold(x.question) == fold(q)).firstOrNull ?? (throw ToolError('No journal entry "$q" on this record.'));
            return {'owner': o.id, 'question': x.question};
          }
          if (!Registers.of(a.st.tree).missing.any((m) => m.owner.id == o.id && m.sought.name == e)) throw ToolError('No "$e" is being looked for on ${o.id}: it is already sourced, or its period or place is unknown. Give the question of a journal entry instead.');
          return {'owner': o.id, 'event': e};
        }()
    ];
    final marks = (args['markers'] as List? ?? const []).cast<Map<String, dynamic>>();
    for (final m in marks) {
      _checkDate(m);
      if (r.images != null && (m['image'] as int) > r.images!) throw ToolError('This register has ${r.images} images.');
    }
    return _change(Op.reading, r.source.id, {'from': from, 'to': to, 'searches': searches, 'markers': marks, 'result': args['result']}, args, client);
  }
}
