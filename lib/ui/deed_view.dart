/// Saisir un acte : l'image d'un côté, l'acte de l'autre, dans l'ordre du registre.
library;

import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../assistant/proposal.dart';
import '../assistant/server.dart' show ImageAnswer;
import '../i18n.dart';
import '../model/deed.dart';
import '../model/proof.dart';
import '../model/tree.dart';
import '../model/witness.dart';
import 'guide.dart';
import 'batch.dart' show sayDone;
import 'forms.dart';
import 'person_card.dart' show MenuBtn;
import 'proof_view.dart' show askLinks;
import 'state.dart';
import 'theme.dart';

/// [about] : la personne dont on tient l'acte. [from] : l'acte lu par un assistant.
/// [start] : ce que l'on sait déjà de l'acte, avec son image [picture].
Future<void> showDeed(BuildContext context, AppState st, {Person? about, Proposal? from, Deed? start, String? picture}) {
  if (refuses(st)) return Future.value();
  final d = start ?? (from == null ? Deed(about == null || about.birth == null ? DeedKind.birth : DeedKind.marriage) : Deed.fromJson(from.data) ?? Deed(DeedKind.birth));
  if (about != null) fillParty(d, Who.main, about);
  return showDialog<void>(context: context, barrierDismissible: false, builder: (_) => HelpTopic('acte', child: DeedView(st, d, from: from, picture: [if (st.path != null) from?.image ?? picture].nonNulls.where((f) => File(f).existsSync()).firstOrNull, bar: ScaffoldMessenger.of(context))));
}

void fillParty(Deed d, Who w, Person p) => d[w]
  ..given = p.given
  ..surname = p.surname
  ..sex = p.isFemale || p.isMale ? p.sex : ''
  ..personId = p.id;

class DeedView extends StatefulWidget {
  final AppState st;
  final Deed start;
  final Proposal? from;
  final String? picture;
  final ScaffoldMessengerState bar;
  const DeedView(this.st, this.start, {super.key, this.from, this.picture, required this.bar});
  @override
  State<DeedView> createState() => _DeedViewState();
}

class _DeedViewState extends State<DeedView> {
  AppState get st => widget.st;
  late Deed d = widget.start;
  late Proposal? from = widget.from;
  DeedIndex? _index;
  Timer? _soon;
  bool _dirty = false, _saving = false, _transcribing = false;
  int _round = 0;
  final _scroll = ScrollController();

  /// L'image à copier, puis sa fiche une fois rangée : une page porte souvent
  /// plusieurs actes.
  late String? image = widget.picture;
  String? _stored;
  int _turn = 0;

  final Map<String, TextEditingController> _fields = {};
  List<WitnessEntry> _present = [];
  final Set<Who> _open = {}, _searching = {};

  Map<Who, Found> _found = {};
  List<String> _stops = [];
  List<(Effect, String)> _log = [];

  @override
  void initState() {
    super.initState();
    _dirty = from != null;
    st.assistant.addListener(_heard);
    _fill();
  }

  @override
  void dispose() {
    st.assistant.removeListener(_heard);
    if (_shared != null && st.assistant.shared == _shared) st.assistant.shared = null;
    _soon?.cancel();
    _scroll.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------- lecture par un assistant

  ImageAnswer? _shared;
  Set<Proposal> _before = {};
  Proposal? _read;
  bool _preparing = false;

  /// Propose l'image aux assistants reliés. Rien ne part tant qu'ils ne la demandent pas.
  Future<void> _offer() async {
    setState(() => _preparing = true);
    final jpeg = await compute(shrink, image!).catchError((Object _) => null);
    if (!mounted) return;
    setState(() => _preparing = false);
    if (jpeg == null) {
      widget.bar.showSnackBar(SnackBar(content: Text(tr('Cette image n’a pas pu être préparée pour l’assistant.', 'This image could not be prepared for the assistant.'))));
      return;
    }
    _before = {...st.assistant.waiting};
    _shared = ImageAnswer(jpeg, 'Image of the record open in Filiation. Read it, then call propose_record.', file: image);
    st.assistant.share(_shared);
    setState(() {});
  }

  void _withdraw() {
    if (_shared == null) return;
    final s = _shared;
    _shared = null;
    if (st.assistant.shared == s) st.assistant.share(null);
  }

  void _heard() {
    if (_shared == null || !mounted) return;
    final x = st.assistant.waiting.where((x) => x.kind == 'record' && !_before.contains(x)).lastOrNull;
    if (x != null && x != _read) setState(() => _read = x);
  }

  /// Remplit la fenêtre avec ce que l'assistant a lu. L'image reste.
  void _take(Proposal x) => setState(() {
        final read = Deed.fromJson(x.data)!;
        if (read.title.isEmpty) read.title = d.title;
        d = read;
        from = x;
        _read = null;
        _dirty = true;
        _withdraw();
        _fill();
      });

  /// Met la fenêtre au contenu de [d].
  void _fill() {
    final old = _fields.values.toList();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in old) {
        c.dispose();
      }
    });
    _fields.clear();
    _open.clear();
    _searching.clear();
    _round++;
    _transcribing = d.transcript.isNotEmpty;
    _present = [
      for (final x in d.present)
        WitnessEntry(x.role)
          ..name.text = x.name
          ..other.text = x.other
          ..person = st.tree.persons[x.personId]
    ];
    _check();
  }

  TextEditingController _c(String key, String now, void Function(String) set) => _fields.putIfAbsent(key, () {
        final c = TextEditingController(text: now);
        var last = now;
        c.addListener(() {
          // Le curseur bouge aussi : seul le texte compte.
          if (c.text == last) return;
          last = c.text;
          set(c.text);
          _changed();
        });
        return c;
      });

  void _changed() {
    _dirty = true;
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 140), () {
      if (mounted) setState(_check);
    });
    if (mounted) setState(() {});
  }

  void _check() {
    if (_index?.tree != st.tree) _index = DeedIndex(st.tree);
    final i = _index!;
    _readPresent();
    _found = {for (final w in d.kind.people) w: d.find(i, w)};
    _stops = d.problems(i);
    _log = _stops.isEmpty ? d.preview(i, images: image == null ? 0 : 1) : [];
  }

  void _readPresent() => d.present = [
        for (final w in _present)
          if (w.name.text.trim().isNotEmpty) Present(w.role, w.name.text.trim(), other: w.other.text.trim(), personId: w.person?.id)
      ];

  Future<void> _browse() async {
    final f = await openFile();
    if (f == null || !mounted) return;
    _withdraw();
    setState(() {
      image = f.path;
      _stored = null;
      _turn = 0;
      _dirty = true;
      _check();
    });
  }

  Future<void> _save({bool next = false}) async {
    if (_saving) return;
    _soon?.cancel();
    setState(_check);
    if (_stops.isNotEmpty) return;
    setState(() => _saving = true);
    String? link;
    var lost = false;
    final known = _stored != null && st.tree.record(_stored!) != null;
    if (image != null && !known) {
      try {
        link = (await st.copyMedia([image!]))[image!];
      } on FileSystemException {
        // La saisie n'est pas perdue pour une image illisible.
        lost = true;
      }
    }
    if (!mounted) return;
    _check();
    if (_stops.isNotEmpty) return setState(() => _saving = false);
    final what = '${d.kind.label} ${ofName(d.kind == DeedKind.marriage ? '${d.nameOf(Who.main)}${tr(' et ', ' and ')}${d.nameOf(Who.spouse)}' : d.nameOf(Who.main))}';
    st.edit(
        tr('Acte : $what', 'Record: $what'),
        (e) => d.apply(e, _index!,
            images: image == null || lost
                ? null
                : (e) {
                    if (!known) _stored = st.newMedia(e, link!);
                    return ['@$_stored@'];
                  }));
    if (from != null) st.assistant.settle(from!);
    from = null;
    final who = st.tree.persons[d.mainId];
    if (who != null) st.select(who);
    sayDone(widget.bar, st, '$what${tr(' : acte enregistré.', ': record saved.')}${lost ? tr(' L’image n’a pas pu être copiée.', ' The image could not be copied.') : ''}');
    final (links, act) = _named();
    if (!next) {
      setState(() => _dirty = false);
      final nav = Navigator.of(context)..pop();
      if (act != null) await askLinks(nav.context, st, links, act.cite);
      return;
    }
    setState(() {
      _saving = _dirty = false;
      d = d.next();
      _fill();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (act != null) await askLinks(context, st, links, act.cite);
  }

  /// Les liens de parenté que l'acte vient de nommer, et la citation qui le porte.
  (List<Link>, Act?) _named() {
    final t = st.tree, all = Proofs.of(t), id = t.sources.values.where((s) => fold(s.title) == fold(d.title.trim())).firstOrNull?.id;
    final links = <Link>[];
    Act? act;
    for (final (c, f, m) in d.houses) {
      final child = t.persons[d.saved[c]];
      if (child == null || id == null) continue;
      final a = all.acts(child).where((a) => a.cite.sourceId == id && (a.cite.page ?? '') == d.page.trim()).firstOrNull;
      if (a == null) continue;
      for (final w in [f, m]) {
        final parent = t.persons[d.saved[w]];
        if (parent == null || !child.parents.contains(parent) || all.proofs((child, parent)).any((p) => p.act?.cite.node == a.cite.node)) continue;
        links.add((child, parent));
        act ??= a;
      }
    }
    return (links, act);
  }

  Future<void> _leave() async {
    final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(tr('Abandonner cet acte ?', 'Discard this record?')),
                content: Text(tr('Ce que vous avez saisi ne sera pas gardé.', 'What you have entered will not be kept.')),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Abandonner', 'Discard'))),
                  FilledButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Continuer la saisie', 'Keep editing'))),
                ]));
    if (go != true || !mounted) return;
    setState(() => _dirty = false);
    Navigator.of(context).pop();
  }

  // -------------------------------------------------------------------- affichage

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (did, _) => did ? null : _leave(),
      child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context),
            SingleActivator(LogicalKeyboardKey.enter, meta: Platform.isMacOS, control: !Platform.isMacOS): () => _save(),
            SingleActivator(LogicalKeyboardKey.enter, meta: Platform.isMacOS, control: !Platform.isMacOS, shift: true): () => _save(next: true),
          },
          // Sans cela, Échap ne répond qu'après un premier clic dans la fenêtre.
          child: Focus(autofocus: true, skipTraversal: true, child: Dialog(
              insetPadding: const EdgeInsets.all(20),
              clipBehavior: Clip.antiAlias,
              child: LayoutBuilder(builder: (_, box) {
                final wide = box.maxWidth > 900;
                final form = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: SingleChildScrollView(controller: _scroll, padding: const EdgeInsets.fromLTRB(24, 20, 24, 24), child: KeyedSubtree(key: ValueKey(_round), child: _form()))),
                  _footer(),
                ]);
                return wide
                    ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: _picture()), SizedBox(width: box.maxWidth > 1250 ? 620 : 540, child: form)])
                    : Column(children: [SizedBox(height: image == null ? 120 : box.maxHeight * .34, child: _picture()), Expanded(child: form)]);
              })))));

  /// L'adresse donnée comme page de la source.
  Uri? get _web {
    final u = RegExp(r'https?://[^\s,]+').firstMatch(d.page)?[0];
    return u == null ? null : Uri.tryParse(u);
  }

  Widget _picture() {
    final f = image, shown = f != null && Media('', -1, null, f, null).isImage;
    return ColoredBox(
        color: C.lift,
        child: f == null
            ? Center(
                child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: SingleChildScrollView(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Btn(icon: Icons.add_photo_alternate_outlined, label: tr('Choisir l’image de l’acte', 'Choose the image of the record'), on: st.path != null, onTap: st.path == null ? null : _browse),
                      const SizedBox(height: 10),
                      Text(
                          st.path == null
                              ? tr('Enregistrez d’abord l’arbre : les images se rangent à côté de lui.', 'Save the tree first: images are stored next to it.')
                              : from != null
                              ? from!.image != null
                                  ? tr('L’image lue par l’assistant n’est plus à sa place. Choisissez-la de nouveau pour comparer.', 'The image the assistant read has moved. Choose it again to compare.')
                                  : tr('L’assistant n’a pas transmis l’image. Choisissez-la pour comparer sa lecture et la garder comme preuve.', 'The assistant did not send the image. Choose it to compare its reading and keep it as proof.')
                              : tr('Elle reste affichée ici pendant la saisie. Vous pouvez aussi vous en passer.', 'It stays here while you type. You can also do without.'),
                          style: small,
                          textAlign: TextAlign.center),
                      if (_web != null) ...[
                        const SizedBox(height: 14),
                        Btn(icon: Icons.open_in_new, label: tr('Ouvrir la page de l’acte', 'Open the record’s web page'), tip: '$_web', onTap: () => launchUrl(_web!)),
                      ],
                    ]))))
            : Stack(children: [
                Positioned.fill(
                    child: shown
                        ? InteractiveViewer(
                            maxScale: 12,
                            child: Center(
                                child: RotatedBox(
                                    quarterTurns: _turn,
                                    child: Image.file(File(f), semanticLabel: tr('Image de l’acte', 'Image of the record'), errorBuilder: (_, __, ___) => Text(tr('Image illisible', 'Unreadable image'))))))
                        : Center(child: Btn(icon: Icons.description_outlined, label: tr('Ouvrir ${p.basename(f)}', 'Open ${p.basename(f)}'), onTap: () => launchUrl(Uri.file(f))))),
                Positioned(
                    left: 12,
                    bottom: 12,
                    child: DecoratedBox(
                        decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(8)),
                        child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [
                              if (shown) Btn(icon: Icons.rotate_left, tip: tr('Tourner l’image', 'Rotate the image'), onTap: () => setState(() => _turn = (_turn + 3) % 4)),
                              Btn(icon: Icons.photo_library_outlined, tip: tr('Changer d’image', 'Change image'), onTap: _browse),
                              Btn(
                                  icon: Icons.close,
                                  tip: tr('Retirer l’image', 'Remove the image'),
                                  onTap: () => setState(() {
                                        _withdraw();
                                        image = _stored = null;
                                        _check();
                                      })),
                            ])))),
              ]));
  }

  Widget _form() {
    final titles = [for (final s in st.tree.sources.values) s.title]..sort((a, b) => fold(a).compareTo(fold(b)));
    final known = st.tree.sources.values.where((s) => fold(s.title) == fold(d.title.trim())).firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(from == null ? tr('Saisir un acte', 'Enter a record') : tr('Relire un acte', 'Review a record'), style: h2),
      if (from != null)
        Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(tr('Lu par ${from!.client.nonEmpty ?? 'l’assistant'}. Comparez avec l’image : les écritures anciennes trompent facilement.', 'Read by ${from!.client.nonEmpty ?? 'the assistant'}. Compare with the image: old handwriting is easily misread.'), style: small)),
      if (from == null && image != null && st.assistant.running && Media('', -1, null, image!, null).isImage) _reading(),
      const SizedBox(height: 12),
      Wrap(spacing: 7, runSpacing: 7, children: [
        for (final k in DeedKind.values)
          Semantics(
              selected: d.kind == k,
              child: Btn(
                  label: k.label,
                  on: d.kind == k,
                  onTap: () => setState(() {
                        d.kind = k;
                        _check();
                      })))
      ]),
      const SizedBox(height: 16),
      DateField(_c('date', d.date, (s) => d.date = s), tr('Date de l’acte', 'Date of the record')),
      const SizedBox(height: 6),
      PlaceField(st, _c('place', d.place, (s) => d.place = s), tr('Commune ou paroisse', 'Town or parish')),
      for (final w in d.kind.people) _party(w),
      Section(d.kind == DeedKind.baptism ? tr('Parrain, marraine et témoins', 'Godparents and witnesses') : tr('Témoins et déclarants', 'Witnesses and informants')),
      const SizedBox(height: 8),
      WitnessEditor(st, _present, key: ValueKey('presents${d.kind}'), suggested: d.kind.roles, onChanged: _changed),
      Section(tr('Source', 'Source'), note: tr('Elle sera citée pour chaque fait tiré de l’acte.', 'It will be cited for every fact taken from the record.')),
      const SizedBox(height: 8),
      SuggestField(_c('title', d.title, (s) => d.title = s), tr('Registre ou site', 'Register or website'), titles),
      if (known?.where != null) Padding(padding: const EdgeInsets.fromLTRB(12, 5, 0, 0), child: Text(known!.where!, style: small)),
      if (known == null && d.title.trim().isNotEmpty) ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(flex: 3, child: SuggestField(_c('repository', d.repository, (s) => d.repository = s), tr('Dépôt (archives, mairie…)', 'Repository (archive, town hall…)'), st.tree.repositories.toList()..sort())),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: field(_c('call', d.callNumber, (s) => d.callNumber = s), tr('Cote', 'Call number'))),
        ])
      ],
      const SizedBox(height: 10),
      field(_c('page', d.page, (s) => d.page = s), tr('Page, vue, acte ou adresse web', 'Page, image, entry or web address')),
      if (_transcribing) ...[const SizedBox(height: 10), field(_c('text', d.transcript, (s) => d.transcript = s), tr('Transcription de l’acte', 'Transcript of the record'), lines: 5)],
      const SizedBox(height: 10),
      Wrap(spacing: 7, runSpacing: 7, children: [
        if (!_transcribing) Btn(icon: Icons.notes, label: tr('Transcrire l’acte', 'Transcribe the record'), onTap: () => setState(() => _transcribing = true)),
        MenuBtn(
            icon: Icons.verified_outlined,
            label: d.quality == null ? tr('Fiabilité', 'Reliability') : qualityLabel(d.quality!),
            tip: tr('Fiabilité de cette source', 'How reliable this source is'),
            items: [
              for (final q in [3, 2, 1, 0]) (qualityLabel(q), () => setState(() => d.quality = q)),
              (tr('Non précisée', 'Not given'), () => setState(() => d.quality = null)),
            ]),
      ]),
      if (_log.isNotEmpty) ...[
        Section(tr('Ce qui sera enregistré', 'What will be saved')),
        const SizedBox(height: 6),
        for (final (k, text) in _log)
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(switch (k) { Effect.create => Icons.person_add_alt, Effect.source => Icons.menu_book_outlined, Effect.complete => Icons.edit_outlined, Effect.link => Icons.link, Effect.warn => Icons.warning_amber }, size: 18, color: k == Effect.warn ? C.redSoft : C.dim),
                const SizedBox(width: 9),
                Expanded(child: Text('${k == Effect.create ? tr('Nouveau : ', 'New: ') : ''}$text')),
              ])),
      ],
    ]);
  }

  Widget _reading() {
    final x = _read;
    return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (x != null) ...[
            Text(tr('${x.client.nonEmpty ?? 'L’assistant'} a lu l’acte.', '${x.client.nonEmpty ?? 'The assistant'} has read the record.'), style: strong),
            const SizedBox(height: 7),
            Btn(icon: Icons.download_done, label: tr('Remplir avec sa lecture', 'Fill in what it read'), on: true, onTap: () => _take(x)),
          ] else if (_shared != null) ...[
            Text(tr('Demandez maintenant à votre assistant : « Lis l’acte ouvert dans Filiation. »', 'Now ask your assistant: “Read the record open in Filiation.”'), style: strong),
            const SizedBox(height: 7),
            Btn(icon: Icons.close, label: tr('Ne plus lui montrer', 'Stop showing it'), onTap: () => setState(_withdraw)),
          ] else
            Btn(
                icon: Icons.auto_awesome_outlined,
                label: _preparing ? tr('Préparation…', 'Preparing…') : tr('Faire lire par un assistant', 'Have an assistant read it'),
                tip: tr('Un assistant en ligne envoie l’image à son fournisseur.', 'An online assistant sends the image to its provider.'),
                onTap: _preparing ? null : _offer),
        ]));
  }

  Widget _party(Who w) {
    final x = d[w], role = d.roleOf(w), key = '${w.name}-', lead = w == Who.main || (w == Who.spouse && d.kind == DeedKind.marriage);
    final baby = w == Who.main && d.kind.early, born = !(baby && d.kind == DeedKind.birth);
    final more = baby ? born : _open.contains(w) || [x.born, x.birthPlace, x.job, x.home].any((s) => s.isNotEmpty) || (lead && d.kind == DeedKind.marriage);
    void name(String v, bool given) {
      given ? x.given = v : x.surname = v;
      // La fiche choisie ne vaut plus pour un autre nom.
      x.forget();
    }

    final shared = d.surnameOf(w);
    return Container(
        key: ValueKey('party-${w.name}'),
        margin: EdgeInsets.only(top: 14, left: w == Who.father || w == Who.mother || w == Who.spouseFather || w == Who.spouseMother ? 22 : 0),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(role, style: h3)),
            if (w == Who.main || w == Who.spouse)
              for (final (s, l) in [('F', tr('Femme', 'Female')), ('M', tr('Homme', 'Male'))])
                Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Semantics(
                        selected: d.sexOf(w) == s,
                        child: Btn(
                            label: l,
                            on: d.sexOf(w) == s,
                            onTap: () => setState(() {
                                  x.sex = s;
                                  _dirty = true;
                                  _check();
                                })))),
          ]),
          const SizedBox(height: 9),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: field(_c('${key}given', x.given, (s) => name(s, true)), tr('Prénoms', 'Given names'))),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: _c('${key}surname', x.surname, (s) => name(s, false)),
                    decoration: InputDecoration(
                        labelText: tr('Nom de naissance', 'Birth surname'),
                        hintText: x.surname.isEmpty && shared.isNotEmpty ? shared : null,
                        floatingLabelBehavior: x.surname.isEmpty && shared.isNotEmpty ? FloatingLabelBehavior.always : null))),
          ]),
          if (!x.isEmpty) _status(w),
          if (more) ...[
            if (born) ...[
              const SizedBox(height: 10),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: _Born(_c('${key}born', x.born, (s) => x.born = s))),
                const SizedBox(width: 10),
                Expanded(child: PlaceField(st, _c('${key}birthplace', x.birthPlace, (s) => x.birthPlace = s), tr('Lieu de naissance', 'Birthplace'))),
              ]),
            ],
            if (!baby) const SizedBox(height: 10),
            if (!baby) Row(children: [
              Expanded(child: field(_c('${key}job', x.job, (s) => x.job = s), tr('Profession', 'Occupation'))),
              const SizedBox(width: 10),
              Expanded(child: PlaceField(st, _c('${key}home', x.home, (s) => x.home = s), tr('Domicile', 'Home'))),
            ]),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 7, runSpacing: 7, children: [
            if (!more && !baby) Btn(icon: Icons.add, label: tr('Âge, profession, domicile', 'Age, occupation, home'), onTap: () => setState(() => _open.add(w))),
            if (!lead && !(d.kind == DeedKind.birth && w == Who.mother))
              Semantics(
                  selected: x.dead,
                  child: Btn(
                      icon: x.dead ? Icons.check : null,
                      label: tr('Déjà décédé${d.sexOf(w) == 'F' ? 'e' : ''}', 'Already deceased'),
                      on: x.dead,
                      onTap: () => setState(() {
                            x.dead = !x.dead;
                            _dirty = true;
                            _check();
                          }))),
          ]),
        ]));
  }

  void _decide(Who w, Person? q) => setState(() {
        final x = d[w]..forget();
        _searching.remove(w);
        _dirty = true;
        if (q == null) {
          x.fresh = true;
        } else {
          if (x.given.trim().isEmpty) _fields['${w.name}-given']?.text = q.given;
          if (x.surname.trim().isEmpty) _fields['${w.name}-surname']?.text = q.surname;
          x.personId = q.id;
        }
        _check();
      });

  /// Quelle fiche de l'arbre est cette personne.
  Widget _status(Who w) {
    final f = _found[w] ?? const Found(null), q = f.person;
    String who(Person q) => '${q.name}  ${q.vitals}'.trim();
    final search = Btn(icon: Icons.search, label: q == null ? tr('Chercher sa fiche', 'Find their record') : tr('Une autre fiche', 'Another record'), onTap: () => setState(() => _searching.add(w)));
    return Padding(
        padding: const EdgeInsets.only(top: 9),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_searching.contains(w))
            PersonPicker(st, label: tr('Chercher sa fiche', 'Find their record'), autofocus: true, onPick: (q) => _decide(w, q))
          else if (q != null) ...[
            Row(children: [
              Icon(Icons.how_to_reg_outlined, size: 18, color: C.dim),
              const SizedBox(width: 7),
              Expanded(child: Text(tr('Déjà dans l’arbre : ${who(q)}', 'Already in the tree: ${who(q)}'), style: strong)),
            ]),
            const SizedBox(height: 7),
            Wrap(spacing: 7, runSpacing: 7, children: [
              Btn(icon: Icons.person_add_alt, label: tr('Ce n’est pas cette personne', 'This is someone else'), onTap: () => _decide(w, null)),
              search,
            ]),
          ] else if (f.maybe.isNotEmpty) ...[
            Text(tr('Est-ce une de ces personnes ?', 'Is it one of these people?'), style: TextStyle(color: C.redSoft, fontWeight: FontWeight.w600)),
            const SizedBox(height: 7),
            Wrap(spacing: 7, runSpacing: 7, children: [
              for (final q in f.maybe.take(5)) Btn(label: who(q), tip: q.parents.isEmpty ? null : tr('Enfant de ${q.parents.map((x) => x.name).join(' et de ')}', 'Child of ${q.parents.map((x) => x.name).join(' and ')}'), onTap: () => _decide(w, q)),
              Btn(icon: Icons.person_add_alt, label: tr('Non, nouvelle fiche', 'No, new record'), onTap: () => _decide(w, null)),
              if (f.maybe.length > 5) search,
            ]),
          ] else
            Row(children: [
              Icon(Icons.person_add_alt, size: 18, color: C.dim),
              const SizedBox(width: 7),
              Expanded(child: Text(tr('Nouvelle fiche', 'New record'), style: small)),
              search,
            ]),
        ]));
  }

  Widget _footer() {
    final made = _log.where((l) => l.$1 == Effect.create).length, ready = _stops.isEmpty && !_saving;
    return Container(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: C.lift, width: 2))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
              liveRegion: true,
              child: Text(
                  _stops.firstOrNull ?? tr('${count(made, 'nouvelle fiche', 'nouvelles fiches')}, ${count(_log.length - made, 'autre ajout', 'autres ajouts')}', '${count(made, 'new record', 'new records')}, ${count(_log.length - made, 'other addition', 'other additions')}'),
                  style: small.copyWith(color: _stops.isEmpty || !_dirty ? null : C.redSoft))),
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
            TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(tr('Fermer', 'Close'))),
            if (from == null) Btn(label: tr('Enregistrer et saisir le suivant', 'Save and enter the next'), onTap: ready ? () => _save(next: true) : null),
            FilledButton(onPressed: ready ? _save : null, child: Text(tr('Enregistrer l’acte', 'Save the record'))),
          ]),
        ]));
  }
}

/// Un âge au jour de l'acte, ou une date.
class _Born extends StatelessWidget {
  final TextEditingController c;
  const _Born(this.c);
  @override
  Widget build(BuildContext context) => readAge(c.text) == null
      ? DateField(c, tr('Âge ou date de naissance', 'Age or birth date'))
      : TextField(controller: c, decoration: InputDecoration(labelText: tr('Âge ou date de naissance', 'Age or birth date'), helperText: tr('Âge au jour de l’acte', 'Age on that day')));
}

/// Une page de registre assez nette pour être lue, assez légère pour être envoyée.
Uint8List? shrink(String file) {
  final full = img.decodeImage(File(file).readAsBytesSync());
  if (full == null) return null;
  var side = 2200, page = img.bakeOrientation(full);
  while (true) {
    if (page.width > side || page.height > side) page = page.width > page.height ? img.copyResize(page, width: side, interpolation: img.Interpolation.average) : img.copyResize(page, height: side, interpolation: img.Interpolation.average);
    final out = img.encodeJpg(page, quality: 78);
    // Au-delà, plusieurs assistants refusent la réponse.
    if (out.length < 700000 || side < 900) return out;
    side = side * 4 ~/ 5;
  }
}
