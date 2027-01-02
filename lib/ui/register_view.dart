/// Les registres de l'arbre et l'atelier où on les lit, image après image.
library;

import 'dart:io';
import 'dart:math';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../gedcom/date.dart';
import '../i18n.dart';
import '../model/deed.dart';
import '../model/register.dart';
import '../model/tree.dart';
import 'guide.dart';
import 'deed_view.dart';
import 'forms.dart';
import 'proof_view.dart' show signed, today;
import 'state.dart';
import 'theme.dart';

String _when(double at) => DayDate(at.floor(), ((at - at.floor()) * 12).floor() + 1).label;
String registerAbout(Register r) => [
      r.places.map(shortPlace).join(', '),
      if (r.from != null) r.from == r.to ? '${r.from}' : '${r.from}–${r.to}',
      [for (final a in ActType.values) if (r.acts.contains(a)) a.label.toLowerCase()].join(', '),
    ].where((s) => s.isNotEmpty).join('   ');

// ---------------------------------------------------------------------- liste

class RegistersView extends StatelessWidget {
  final AppState st;
  const RegistersView(this.st, {super.key});
  @override
  Widget build(BuildContext context) {
    final regs = Registers.of(st.tree);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          regs.all.isEmpty
              ? tr('Décrivez un registre : Filiation dira qui y chercher, et retiendra les images déjà lues.', 'Describe a register: Filiation will tell you whom to look for and remember which images were read.')
              : tr('Ouvrez un registre pour voir qui y chercher et les images qui restent à lire.', 'Open a register to see whom to look for and which images are left.'),
          style: const TextStyle(fontSize: 17)),
      const SizedBox(height: 12),
      Btn(icon: Icons.add, label: tr('Ajouter un registre', 'Add a register'), onTap: () => editRegister(context, st)),
      const SizedBox(height: 14),
      const Divider(height: 1),
      Expanded(
          child: ListView(padding: const EdgeInsets.only(top: 6, bottom: 76), children: [
        for (final r in regs.all) _Row(st, r, regs.expected(r)),
      ])),
    ]);
  }
}

class _Row extends StatelessWidget {
  final AppState st;
  final Register r;
  final List<Expected> who;
  const _Row(this.st, this.r, this.who);
  @override
  Widget build(BuildContext context) {
    final n = who.where((e) => !e.done).length, read = [for (var i = 1; i <= r.last; i++) if (!r.flaws.containsKey(i) && r.readings.any((x) => x.complete && x.has(i))) i].length;
    return Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
        child: RowTap(
            onTap: () => showRegister(context, st, r.source.id),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.title, style: strong),
                Text(registerAbout(r), style: small),
                if (r.last > 0) Padding(padding: const EdgeInsets.only(top: 9, bottom: 4), child: SizedBox(height: 14, child: CustomPaint(painter: _Strip(r), size: Size.infinite))),
                Text([
                  if (r.images != null) tr('$read images lues en entier sur ${r.images}', '$read of ${r.images} images fully read'),
                  n == 0 ? tr('personne à y chercher', 'nobody left to look for') : tr(count(n, 'acte à y chercher', 'actes à y chercher'), count(n, 'record to look for', 'records to look for')),
                ].join(', '), style: small),
              ])),
              const SizedBox(width: 12),
              Btn(icon: Icons.edit_outlined, tip: tr('Modifier le registre', 'Edit the register'), onTap: () => editRegister(context, st, r: r)),
            ])));
  }
}

/// Décrit un registre. Il s'ajoute à une source, connue ou nouvelle.
/// [lack] : l'acte pour lequel on cherche ce registre.
Future<void> editRegister(BuildContext context, AppState st, {Register? r, Source? source, Missing? lack}) {
  if (refuses(st)) return Future.value();
  final title = TextEditingController(text: r?.title ?? source?.title ?? '');
  final places = [for (final x in r?.places ?? [if (lack != null) lack.places.first.$1 else '']) TextEditingController(text: x)];
  if (places.isEmpty) places.add(TextEditingController());
  final from = TextEditingController(text: '${r?.from ?? ''}'), to = TextEditingController(text: '${r?.to ?? ''}');
  final images = TextEditingController(text: '${r?.images ?? ''}'), address = TextEditingController(text: r?.address ?? '');
  final acts = ValueNotifier({...?r?.acts, if (lack != null) ...lack.sought.acts}), rows = ValueNotifier(0);
  final repository = TextEditingController(text: (r?.source ?? source)?.repository ?? ''), call = TextEditingController(text: (r?.source ?? source)?.callNumber ?? '');
  final titles = [for (final s in st.tree.sources.values) s.title]..sort();
  Widget number(TextEditingController c, String l) => TextField(controller: c, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)], decoration: InputDecoration(labelText: l));
  return showForm(context, topic: 'registres',
      title: r == null ? tr('Ajouter un registre', 'Add a register') : tr('Modifier le registre', 'Edit the register'),
      watch: Listenable.merge([title, from, to, ...places]),
      extra: [
        if (r != null)
          Builder(
              builder: (ctx) => TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    st.edit(tr('Registre retiré', 'Register removed'), (e) => dropRegister(e, r.source.id));
                  },
                  child: Text(tr('Retirer', 'Remove'), style: TextStyle(color: C.redSoft)))),
      ],
      children: [
        if (lack != null) ...[
          Text(tr('Pour trouver : ${lack.sought.label.toLowerCase()} de ${lack.name}, ${lack.period} (${lack.why}).', 'To find: ${lack.sought.label.toLowerCase()} of ${lack.name}, ${lack.period} (${lack.why}).'), style: small),
          gapH,
        ],
        SuggestField(title, tr('Titre du registre', 'Register title'), titles),
        gapH,
        ValueListenableBuilder(
            valueListenable: rows,
            builder: (_, __, ___) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final c in places) Padding(padding: const EdgeInsets.only(bottom: 8), child: PlaceField(st, c, tr('Commune ou paroisse', 'Town or parish'))),
                  Btn(
                      icon: Icons.add,
                      label: tr('Autre commune', 'Another town'),
                      onTap: () {
                        places.add(TextEditingController());
                        rows.value++;
                      }),
                ])),
        gapH,
        ValueListenableBuilder(
            valueListenable: acts,
            builder: (_, on, __) => Wrap(spacing: 7, runSpacing: 7, children: [
                  for (final a in ActType.values) Semantics(selected: on.contains(a), child: Btn(label: a.label, on: on.contains(a), onTap: () => acts.value = on.contains(a) ? ({...on}..remove(a)) : {...on, a}))
                ])),
        gapH,
        Row(children: [
          Expanded(child: number(from, tr('De l’année', 'From year'))), const SizedBox(width: 10), Expanded(child: number(to, tr('À l’année', 'To year'))), const SizedBox(width: 10), //
          Expanded(child: number(images, tr('Nombre d’images', 'Number of images'))),
        ]),
        gapH,
        field(address, tr('Adresse de la visionneuse en ligne', 'Online viewer address')),
        gapH,
        Row(children: [
          Expanded(flex: 3, child: SuggestField(repository, tr('Dépôt (archives, mairie…)', 'Repository (archive, town hall…)'), st.tree.repositories.toList()..sort())),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: field(call, tr('Cote', 'Call number'))),
        ]),
      ],
      onSave: () {
        final a = int.tryParse(from.text), b = int.tryParse(to.text);
        if (title.text.trim().isEmpty || places.every((c) => c.text.trim().isEmpty) || (a != null && b != null && b < a)) return null;
        return () => st.edit(tr('Registre', 'Register'), (e) {
              final name = title.text.trim();
              var id = r?.source.id ?? st.tree.sources.values.where((s) => s.title == name).firstOrNull?.id;
              if (id == null) {
                id = e.create('SOUR');
                e.rec(id).add('TITL', name);
              } else if (r != null && name != r.title) {
                e.rec(id).setText('TITL', name);
              }
              final known = st.tree.sources[id];
              // Une source reconnue à son titre garde son dépôt s'il n'est pas repris ici.
              if (r != null || repository.text.trim().isNotEmpty || call.text.trim().isNotEmpty) e.keptAt(id, repository.text.trim().isEmpty && r == null ? known?.repository ?? '' : repository.text, call.text.trim().isEmpty && r == null ? known?.callNumber ?? '' : call.text);
              writeRegister(e, id, places: [for (final c in places) c.text], acts: acts.value, from: a, to: b, images: int.tryParse(images.text) ?? 0, address: address.text);
            });
      });
}

// ------------------------------------------------------------------- atelier

/// Ouvre un registre pour le lire. [focus] : l'acte cherché, [at] : par où commencer.
Future<void> showRegister(BuildContext context, AppState st, String sourceId, {Missing? focus}) =>
    showDialog<void>(context: context, builder: (_) => HelpTopic('lecture', child: Dialog(insetPadding: const EdgeInsets.all(20), clipBehavior: Clip.antiAlias, child: ListenableBuilder(listenable: st, builder: (_, __) => _Workshop(st, sourceId, focus)))));

/// Les images ouvertes pendant la séance, par registre.
final Map<(AppState, String), Map<int, String>> _opened = {};

class _Workshop extends StatefulWidget {
  final AppState st;
  final String id;
  final Missing? focus;
  const _Workshop(this.st, this.id, this.focus);
  @override
  State<_Workshop> createState() => _WorkshopState();
}

class _WorkshopState extends State<_Workshop> {
  AppState get st => widget.st;
  Map<int, String> get files => _opened[(st, widget.id)] ??= {};
  Register? get r => Registers.of(st.tree)[widget.id];
  late int at;
  final _from = TextEditingController(), _to = TextEditingController(), _go = TextEditingController();
  final Set<(String, Sought)> ticked = {};
  bool all = false, wide = false, searched = false;
  int _turn = 0;

  (String, Sought) _key(Missing m) => (m.owner.id, m.sought);

  @override
  void initState() {
    super.initState();
    final f = widget.focus, g = r;
    at = 1;
    if (g != null && f != null) {
      ticked.add(_key(f));
      final e = Registers.of(st.tree).expected(g).where((e) => _key(e.missing) == _key(f)).firstOrNull;
      if (e?.useful case (final a, final b)) {
        final ids = Registers.of(st.tree).asked(f);
        at = [for (var i = a; i <= b; i++) if (!g.flaws.containsKey(i) && !g.readFor(i, ids)) i].firstOrNull ?? a;
      }
    } else if (g != null && g.last > 0) {
      at = [for (var i = 1; i <= g.last; i++) if (!g.flaws.containsKey(i) && !g.readings.any((x) => x.has(i))) i].firstOrNull ?? 1;
    }
    _from.text = _to.text = _go.text = '$at';
  }

  @override
  void dispose() {
    for (final c in [_from, _to, _go]) {
      c.dispose();
    }
    super.dispose();
  }

  void _show(int n) {
    final top = r?.images ?? 99999;
    setState(() {
      at = n.clamp(1, top);
      _turn = 0;
      _go.text = '$at';
      // La lecture commencée s'étend jusqu'à l'image montrée.
      if (at < (int.tryParse(_from.text) ?? at)) _from.text = '$at';
      _to.text = '$at';
    });
  }

  Future<void> _open() async {
    final l = await openFiles(acceptedTypeGroups: [XTypeGroup(label: tr('Images', 'Images'), extensions: const ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'])]);
    if (l.isEmpty || !mounted) return;
    setState(() => files.addAll(numbered([for (final f in l) f.path], at)));
  }

  (int, int)? get _range {
    final a = int.tryParse(_from.text), b = int.tryParse(_to.text), top = r?.images ?? 99999;
    return a == null || b == null || a < 1 || b < a || b > top ? null : (a, b);
  }

  void _readNow({required bool complete}) {
    final g = _range, reg = r;
    if (g == null || reg == null) return;
    final regs = Registers.of(st.tree), who = [for (final e in regs.expected(reg, wide: wide)) if (ticked.contains(_key(e.missing))) e.missing];
    if (!complete && who.isEmpty) return;
    st.edit(tr('Images ${g.$1} à ${g.$2} lues', 'Images ${g.$1} to ${g.$2} read'), (e) => addReading(e, widget.id, g.$1, g.$2, questions: complete ? const [] : [for (final m in who) questionFor(e, m)], date: today(), by: st.share.name));
    _from.text = '${g.$2 + 1}';
    _show(g.$2 + 1);
    if (at <= g.$2) _from.text = '$at';
  }

  Future<void> _mark() {
    final old = r!.marks.where((m) => m.$1 == at).firstOrNull, c = TextEditingController(text: editableDate(old?.$2)), n = at;
    return showForm(context,
        title: tr('Date lue sur l’image $n', 'Date read on image $n'),
        watch: c,
        children: [
          Text(tr('La date du premier acte de l’image. Entre deux repères, Filiation estime où tombent les autres dates.', 'The date of the first record on the image. Between two markers, Filiation estimates where other dates fall.')),
          gapH,
          DateField(c, tr('Mois et année, ou date', 'Month and year, or date')),
        ],
        onSave: () => c.text.trim().isNotEmpty && GedDate.fromInput(c.text)?.first == null || (c.text.trim().isEmpty && old == null) ? null : () => st.edit(tr('Repère de l’image $n', 'Marker on image $n'), (e) => setMark(e, widget.id, n, dateValue(c.text))));
  }

  Future<void> _later() {
    final c = TextEditingController(), n = at;
    return showForm(context,
        title: tr('Acte à saisir plus tard, image $n', 'Record to enter later, image $n'),
        watch: c,
        children: [field(c, tr('De qui ou de quoi s’agit-il ?', 'Who or what is it about?'), lines: 2, focus: true)],
        onSave: () => c.text.trim().isEmpty ? null : () => st.edit(tr('Acte noté pour plus tard', 'Record noted for later'), (e) => addLater(e, widget.id, n, c.text)));
  }

  /// Ouvre la saisie habituelle, avec l'image, la source et la vue déjà remplies.
  Future<void> _enter([Expected? e]) {
    final reg = r!, m = e?.missing;
    final kind = switch (m?.sought) {
      Sought.marriage => DeedKind.marriage,
      Sought.death => reg.acts.contains(ActType.burial) && !reg.acts.contains(ActType.death) ? DeedKind.burial : DeedKind.death,
      Sought.birth => reg.acts.contains(ActType.baptism) && !reg.acts.contains(ActType.birth) ? DeedKind.baptism : DeedKind.birth,
      null => reg.acts.contains(ActType.baptism) ? DeedKind.baptism : reg.acts.contains(ActType.marriage) && !reg.acts.contains(ActType.birth) ? DeedKind.marriage : DeedKind.birth,
    };
    final d = Deed(kind)
      ..title = reg.title
      ..page = tr('vue $at', 'image $at')
      ..place = e?.place ?? (reg.places.length == 1 ? reg.places.single : '');
    if (m != null) {
      final who = m.owner is Family ? ([...m.people]..sort((a, b) => (a.isFemale ? 1 : 0) - (b.isFemale ? 1 : 0))) : m.people;
      fillParty(d, Who.main, who.first);
      if (who.length > 1) fillParty(d, Who.spouse, who[1]);
    }
    return showDeed(context, st, start: d, picture: files[at]);
  }

  @override
  Widget build(BuildContext context) {
    final reg = r;
    if (reg == null) return const SizedBox();
    return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.pageDown): () => _show(at + 1),
          const SingleActivator(LogicalKeyboardKey.pageUp): () => _show(at - 1),
        },
        child: Focus(
            autofocus: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(22, 14, 14, 10),
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(reg.title, style: h2.copyWith(fontSize: 22), maxLines: 1, overflow: TextOverflow.ellipsis), Text(registerAbout(reg), style: small, maxLines: 1, overflow: TextOverflow.ellipsis)])),
                    if (st.undoLabel != null) Btn(icon: Icons.undo, tip: tr('Annuler : ${st.undoLabel}', 'Undo: ${st.undoLabel}'), onTap: st.undo),
                    const SizedBox(width: 6),
                    Btn(icon: Icons.edit_outlined, tip: tr('Modifier le registre', 'Edit the register'), onTap: () => editRegister(context, st, r: reg)),
                    const SizedBox(width: 6),
                    Btn(icon: Icons.close, tip: tr('Fermer', 'Close'), onTap: () => Navigator.of(context).pop()),
                  ])),
              Expanded(
                  child: LayoutBuilder(
                      builder: (_, box) => box.maxWidth > 860
                          ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: _picture(reg)), SizedBox(width: 400, child: _people(reg))])
                          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SizedBox(height: box.maxHeight * .36, child: _picture(reg)), Expanded(child: _people(reg))]))),
              _bottom(reg),
            ])));
  }

  // --------------------------------------------------------------------- image

  Widget _picture(Register reg) {
    final f = files[at];
    return ColoredBox(
        color: C.lift,
        child: f == null
            ? Center(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(tr('Image $at', 'Image $at'), style: h3),
                      const SizedBox(height: 10),
                      Wrap(alignment: WrapAlignment.center, spacing: 7, runSpacing: 7, children: [
                        if (reg.address != null && Uri.tryParse(reg.address!)?.hasScheme == true) Btn(icon: Icons.open_in_new, label: tr('Ouvrir la visionneuse', 'Open the viewer'), tip: reg.address, onTap: () => launchUrl(Uri.parse(reg.address!))),
                        Btn(icon: Icons.add_photo_alternate_outlined, label: tr('Choisir des images', 'Choose images'), onTap: _open),
                      ]),
                      const SizedBox(height: 10),
                      ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Text(
                              tr('Filiation ne télécharge pas les images des archives. Lisez-les dans la visionneuse, ou ouvrez ici celles que vous avez enregistrées : la première prendra le numéro $at, les autres suivront.',
                                  'Filiation does not download archive images. Read them in the viewer, or open the ones you saved here: the first will be number $at and the others will follow.'),
                              style: small,
                              textAlign: TextAlign.center)),
                    ])))
            : Stack(children: [
                Positioned.fill(
                    child: InteractiveViewer(
                        key: ValueKey(f),
                        maxScale: 12,
                        child: Center(child: RotatedBox(quarterTurns: _turn, child: Image.file(File(f), semanticLabel: tr('Image $at du registre', 'Image $at of the register'), errorBuilder: (_, __, ___) => Text(tr('Image illisible', 'Unreadable image'))))))),
                Positioned(
                    left: 12,
                    bottom: 12,
                    child: DecoratedBox(
                        decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(8)),
                        child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Btn(icon: Icons.rotate_left, tip: tr('Tourner l’image', 'Rotate the image'), onTap: () => setState(() => _turn = (_turn + 3) % 4)),
                              const SizedBox(width: 5),
                              Btn(icon: Icons.photo_library_outlined, tip: tr('Choisir d’autres images', 'Choose other images'), onTap: _open),
                            ])))),
              ]));
  }

  // ----------------------------------------------------------------- personnes

  Widget _people(Register reg) {
    final every = Registers.of(st.tree).expected(reg, wide: wide);
    bool near(Expected e) => e.useful == null || (at >= e.useful!.$1 && at <= e.useful!.$2);
    final open = [for (final e in every) if (!e.done && (all || near(e) || ticked.contains(_key(e.missing)))) e], done = [for (final e in every) if (e.done) e];
    open.sort((a, b) => (ticked.contains(_key(b.missing)) ? 1 : 0) - (ticked.contains(_key(a.missing)) ? 1 : 0) != 0 ? (ticked.contains(_key(b.missing)) ? 1 : 0) - (ticked.contains(_key(a.missing)) ? 1 : 0) : every.indexOf(a) - every.indexOf(b));
    final l = <Widget>[
      Text(tr('Qui chercher', 'Whom to look for'), style: h3),
      const SizedBox(height: 8),
      Wrap(spacing: 7, runSpacing: 7, children: [
        Btn(label: tr('À cette image', 'On this image'), on: !all, onTap: () => setState(() => all = false)),
        Btn(label: tr('Tout le registre', 'Whole register'), on: all, onTap: () => setState(() => all = true)),
        if (reg.covers(Sought.marriage)) Btn(icon: wide ? Icons.check : null, label: tr('Mariages tardifs', 'Late marriages'), tip: tr('Chercher aussi les mariages après la naissance du premier enfant', 'Also look for marriages after the first child was born'), on: wide, onTap: () => setState(() => wide = !wide)),
      ]),
      const SizedBox(height: 6),
      if (open.isEmpty)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
                every.isEmpty
                    ? tr('Aucun acte manquant ne correspond à ces communes et à cette période.', 'No missing record matches these towns and this period.')
                    : tr('Personne à chercher sur cette image.', 'Nobody to look for on this image.'),
                style: small)),
      for (final e in open) _expected(e),
      if (reg.later.isNotEmpty) ...[
        Section(tr('À saisir plus tard', 'To enter later')),
        for (final x in reg.later)
          RowTap(
              onTap: () => _show(x.$1),
              child: Row(children: [
                SizedBox(width: 46, child: Text('${x.$1}', style: strong)),
                Expanded(child: Text(x.$2)),
                Btn(icon: Icons.close, tip: tr('Retirer cette note', 'Remove this note'), onTap: () => st.edit(tr('Note retirée', 'Note removed'), (e) => dropLater(e, widget.id, x))),
              ])),
      ],
      if (done.isNotEmpty) ...[
        const SizedBox(height: 10),
        Btn(icon: searched ? Icons.expand_less : Icons.expand_more, label: tr('Déjà cherchés ici (${done.length})', 'Already searched here (${done.length})'), onTap: () => setState(() => searched = !searched)),
        if (searched) for (final e in done) _expected(e),
      ],
      if (reg.readings.isNotEmpty) ...[
        Section(tr('Lectures', 'Readings')),
        for (final x in reg.readings)
          RowTap(
              onTap: () => _show(x.from),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${x.from == x.to ? tr('Image ${x.from}', 'Image ${x.from}') : tr('Images ${x.from} à ${x.to}', 'Images ${x.from} to ${x.to}')}, ${x.complete ? tr('tout lu', 'all read') : tr('lecture ciblée', 'targeted')}', style: strong),
                  if (!x.complete) Text([for (final q in x.questions) _question(q)].join(', '), style: small),
                  if (x.remark != null) Text(x.remark!, style: small),
                  if (signed(x.by ?? '', x.date).isNotEmpty) Text(signed(x.by ?? '', x.date), style: small),
                ])),
                Btn(icon: Icons.close, tip: tr('Retirer cette lecture', 'Remove this reading'), onTap: () => st.edit(tr('Lecture retirée', 'Reading removed'), (e) => dropReading(e, widget.id, x))),
              ])),
      ],
    ];
    return ListView(padding: const EdgeInsets.fromLTRB(18, 14, 14, 20), children: l);
  }

  String _question(String id) {
    final q = st.tree.research.where((r) => r.node.text(researchIdTag) == id).firstOrNull;
    return q == null ? tr('recherche supprimée', 'deleted search') : '${q.subject} (${q.question.toLowerCase()})';
  }

  Widget _expected(Expected e) {
    final m = e.missing, k = _key(m), on = ticked.contains(k), names = spellings(m);
    return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Semantics(
            selected: on,
            child: RowTap(
                on: on,
                onTap: e.done ? null : () => setState(() => on ? ticked.remove(k) : ticked.add(k)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (!e.done) Padding(padding: const EdgeInsets.only(right: 9, top: 1), child: Icon(on ? Icons.check_box : Icons.check_box_outline_blank, size: 19, color: on ? C.wool : C.dim)),
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m.name, style: strong),
                    Text('${m.sought.label}, ${m.period}', style: small),
                    Text(e.why, style: small),
                    if (names.length > 1) Text(tr('Aussi écrit : ${names.skip(1).join(', ')}', 'Also spelled: ${names.skip(1).join(', ')}'), style: small),
                    Text('${e.status}${e.left != null && e.left! > 0 ? tr(', ${e.left} à lire', ', ${e.left} to read') : ''}', style: small.copyWith(color: C.wool, fontWeight: FontWeight.w600)),
                  ])),
                  if (!e.done) Btn(icon: Icons.history_edu, tip: tr('Acte trouvé : le saisir', 'Found it: enter the record'), onTap: () => _enter(e)),
                ]))));
  }

  // --------------------------------------------------------------------- frise

  Widget _bottom(Register reg) {
    final g = _range, on = reg.dateAt(at), mark = reg.marks.where((m) => m.$1 == at).firstOrNull, flaw = reg.flaws[at];
    final focus = Registers.of(st.tree).expected(reg, wide: wide).where((e) => ticked.contains(_key(e.missing))).toList();
    Widget number(TextEditingController c, String label, {ValueChanged<String>? go}) => SizedBox(
        width: 74,
        child: TextField(
            controller: c, onSubmitted: go, onChanged: go == null ? (_) => setState(() {}) : null, textAlign: TextAlign.center, keyboardType: TextInputType.number, //
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)], decoration: InputDecoration(labelText: label)));
    return Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line))),
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (reg.last > 0)
            Semantics(
                label: tr('Frise du registre, image $at sur ${reg.last}', 'Register strip, image $at of ${reg.last}'),
                child: LayoutBuilder(
                    builder: (_, box) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (d) => _show((d.localPosition.dx / box.maxWidth * reg.last).floor() + 1),
                        onHorizontalDragUpdate: (d) => _show((d.localPosition.dx / box.maxWidth * reg.last).floor() + 1),
                        child: SizedBox(height: 54, child: CustomPaint(painter: _Strip(reg, at: at, useful: [for (final e in focus) if (e.useful != null) e.useful!], full: true), size: Size.infinite))))),
          Wrap(spacing: 14, runSpacing: 4, children: [
            for (final (k, t) in [(_Cell.read, tr('lu', 'read')), (_Cell.target, tr('lu pour certains', 'read for some')), (_Cell.open, tr('à lire', 'to read')), (_Cell.flaw, tr('illisible ou manquante', 'unreadable or missing'))])
              Row(mainAxisSize: MainAxisSize.min, children: [SizedBox(width: 18, height: 12, child: CustomPaint(painter: _Swatch(k))), const SizedBox(width: 6), Text(t, style: small)]),
            if (!reg.ordered && reg.marks.length > 1) Text(tr('Les repères ne sont pas dans l’ordre des dates : ils ne servent pas d’estimation.', 'The markers are not in date order, so they are not used for estimates.'), style: small.copyWith(color: C.redSoft)),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Btn(icon: Icons.chevron_left, tip: tr('Image précédente', 'Previous image'), onTap: at > 1 ? () => _show(at - 1) : null),
            number(_go, tr('Image', 'Image'), go: (s) => _show(int.tryParse(s) ?? at)),
            Btn(icon: Icons.chevron_right, tip: tr('Image suivante', 'Next image'), onTap: reg.images == null || at < reg.images! ? () => _show(at + 1) : null),
            Text(
                [
                  if (reg.images != null) tr('sur ${reg.images}', 'of ${reg.images}'),
                  if (mark != null) mark.$2.label else if (on != null) tr('vers ${_when(on)}, estimation', 'about ${_when(on)}, estimate'),
                ].join(', '),
                style: small),
            Btn(icon: Icons.flag_outlined, label: tr('Repère de date', 'Date marker'), onTap: _mark),
            Btn(icon: Icons.blur_on, label: tr('Illisible', 'Unreadable'), on: flaw == false, onTap: () => st.edit(tr('Image $at', 'Image $at'), (e) => setFlaw(e, widget.id, at, flaw == false ? null : false))),
            Btn(icon: Icons.image_not_supported_outlined, label: tr('Manquante', 'Missing'), on: flaw == true, onTap: () => st.edit(tr('Image $at', 'Image $at'), (e) => setFlaw(e, widget.id, at, flaw == true ? null : true))),
            Btn(icon: Icons.bookmark_add_outlined, label: tr('Pour plus tard', 'For later'), tip: tr('Noter un acte à saisir plus tard', 'Note a record to enter later'), onTap: _later),
            Btn(icon: Icons.history_edu, label: tr('Saisir un acte', 'Enter a record'), onTap: () => _enter()),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            number(_from, tr('De', 'From')),
            number(_to, tr('À', 'To')),
            FilledButton(onPressed: g == null ? null : () => _readNow(complete: true), child: Text(tr('Tout lu', 'All read'))),
            Btn(
                label: focus.isEmpty ? tr('Lu pour les personnes cochées', 'Read for the ticked people') : focus.length == 1 ? tr('Lu pour la personne cochée', 'Read for the ticked person') : tr('Lu pour les ${focus.length} personnes cochées', 'Read for the ${focus.length} ticked people'),
                tip: tr('Ces images resteront à lire pour les autres', 'These images will stay unread for everyone else'),
                onTap: g == null || focus.isEmpty ? null : () => _readNow(complete: false)),
          ]),
        ]));
  }
}

/// Donne un numéro à chaque fichier, dans l'ordre des nombres de leurs noms.
Map<int, String> numbered(List<String> paths, int first) {
  int compare(String a, String b) {
    final x = RegExp(r'\d+|\D+').allMatches(p.basename(a)).map((m) => m[0]!).toList(), y = RegExp(r'\d+|\D+').allMatches(p.basename(b)).map((m) => m[0]!).toList();
    for (var i = 0; i < min(x.length, y.length); i++) {
      final m = BigInt.tryParse(x[i]), n = BigInt.tryParse(y[i]);
      final c = m != null && n != null ? m.compareTo(n) : x[i].toLowerCase().compareTo(y[i].toLowerCase());
      if (c != 0) return c;
    }
    return x.length - y.length;
  }

  final l = [...paths]..sort(compare);
  return {for (final (i, f) in l.indexed) first + i: f};
}

enum _Cell { read, target, open, flaw }

void _cell(Canvas c, _Cell k, Rect r) {
  final ink = Paint()..color = C.wool;
  switch (k) {
    case _Cell.read:
      c.drawRect(r, ink);
    case _Cell.target:
      c.drawRect(Rect.fromLTRB(r.left, r.center.dy, r.right, r.bottom), ink);
    case _Cell.open:
      c.drawRect(Rect.fromLTRB(r.left, r.bottom - 1.6, r.right, r.bottom), Paint()..color = C.dim);
    case _Cell.flaw:
      c.drawRect(r, Paint()..color = C.veil(.15));
      for (var x = r.left + 1; x < r.right; x += 4) {
        c.drawLine(Offset(x, r.top), Offset(x, r.bottom), Paint()..color = C.redSoft..strokeWidth = 1.4);
      }
  }
}

class _Swatch extends CustomPainter {
  final _Cell k;
  const _Swatch(this.k);
  @override
  void paint(Canvas c, Size s) => _cell(c, k, Offset.zero & s);
  @override
  bool shouldRepaint(_Swatch o) => true;
}

/// Le registre d'un bout à l'autre : hauteur pleine, moitié ou filet.
class _Strip extends CustomPainter {
  final Register r;
  final int? at;
  final List<(int, int)> useful;
  final bool full;
  const _Strip(this.r, {this.at, this.useful = const [], this.full = false});

  @override
  void paint(Canvas c, Size s) {
    final n = r.last, w = s.width / n, top = full ? 12.0 : 0.0, bottom = full ? 32.0 : s.height;
    _Cell of(int i) => r.flaws.containsKey(i)
        ? _Cell.flaw
        : r.readings.any((x) => x.complete && x.has(i))
            ? _Cell.read
            : r.readings.any((x) => x.has(i))
                ? _Cell.target
                : _Cell.open;
    // Les images de même état se dessinent d'un seul tenant.
    for (var i = 1; i <= n;) {
      final k = of(i);
      var j = i;
      while (j < n && of(j + 1) == k) {
        j++;
      }
      final x = (i - 1) * w, e = j * w;
      _cell(c, k, Rect.fromLTRB(x, top, max(e - (w > 4 ? 1 : 0), x + 1), bottom));
      i = j + 1;
    }
    if (!full) return;
    for (final (a, b) in useful) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB((a - 1) * w, bottom + 3, b * w, bottom + 6), const Radius.circular(2)), Paint()..color = C.red);
    }
    for (final (i, _) in r.later) {
      c.drawCircle(Offset((i - .5) * w, 6), 3, Paint()..color = C.redSoft);
    }
    var free = -99.0;
    for (final (i, d) in r.marks) {
      final x = (i - .5) * w;
      c.drawLine(Offset(x, top), Offset(x, bottom + 9), Paint()..color = C.dim..strokeWidth = 1);
      final t = TextPainter(text: TextSpan(text: '${d.year}', style: small.copyWith(fontSize: 12, fontFamily: 'Bricolage')), textDirection: TextDirection.ltr)..layout();
      final left = (x - t.width / 2).clamp(0.0, s.width - t.width);
      if (left > free) {
        t.paint(c, Offset(left, bottom + 7));
        free = left + t.width + 6;
      }
    }
    if (at case final i?) {
      final x = (i - .5) * w;
      c.drawLine(Offset(x, top - 2), Offset(x, bottom + 2), Paint()..color = C.red..strokeWidth = max(2.5, min(w, 5)));
      c.drawPath(Path()..moveTo(x - 6, 1)..lineTo(x + 6, 1)..lineTo(x, top - 1)..close(), Paint()..color = C.red);
    }
  }

  @override
  bool shouldRepaint(_Strip o) => true;
}
