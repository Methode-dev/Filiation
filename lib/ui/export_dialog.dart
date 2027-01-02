import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../gedcom/store.dart';
import '../i18n.dart';
import '../model/layout.dart';
import '../model/tree.dart';
import '../report/report.dart';
import '../report/writers.dart';
import 'guide.dart';
import 'print_dialog.dart';
import 'state.dart';
import 'theme.dart';

/// Rend la vue en cours : grand côté en pixels.
typedef ViewRenderer = Future<ui.Image> Function(int longSide, {bool framed});

Future<void> openExport(BuildContext context, AppState st, ViewRenderer? view) =>
    showDialog<void>(context: context, builder: (_) => HelpTopic('exporter', child: Dialog(insetPadding: const EdgeInsets.all(28), child: _Export(st, view))));

class _Export extends StatefulWidget {
  final AppState st;
  final ViewRenderer? view;
  const _Export(this.st, this.view);
  @override
  State<_Export> createState() => _ExportState();
}

const _papers = [('A4', 297.0, 3508), ('A3', 420.0, 4961), ('A2', 594.0, 7016)];

class _ExportState extends State<_Export> {
  // ReportKind, 'view' ou 'gedcom'. Le cadre s'exporte avant tout en image.
  late Object kind = st.view == ViewKind.frame && widget.view != null ? 'view' : ReportKind.ahnentafel;
  final o = ReportOptions();
  int paper = 1;
  late bool framed = st.view == ViewKind.frame;
  bool busy = false;
  String gedcom = 'all';
  String? message;
  AppState get st => widget.st;

  late Person who = st.selected ?? st.root;
  Report? _report;
  Report get report => _report ??= ReportBuilder(who, o, portrait: st.portrait).build(kind as ReportKind);
  void _change(VoidCallback f) => setState(() {
        f();
        _report = null;
        message = null;
      });

  Future<void> _save(String name, String ext, Future<Uint8List> Function() make) async {
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final loc = await getSaveLocation(suggestedName: '$safe.$ext', acceptedTypeGroups: [XTypeGroup(label: ext.toUpperCase(), extensions: [ext])]);
    if (loc == null) return;
    final path = loc.path.toLowerCase().endsWith('.$ext') ? loc.path : '${loc.path}.$ext';
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (widget.st.owns(path)) throw FileSystemException(tr('Choisissez un autre nom que celui de l’arbre ouvert', 'Choose another name than the open tree'));
      await writeSafely(path, await make());
      message = tr('Enregistré : $path', 'Saved: $path');
      // Le fichier est écrit : ne pas savoir l'ouvrir n'est pas un échec.
      if (ext != 'ged') unawaited(launchUrl(Uri.file(path)).then((_) {}, onError: (_) {}));
    } catch (e) {
      final why = e is FileSystemException ? e.message : '$e';
      message = tr('Export impossible : $why', 'Could not export: $why');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<Uint8List> _image(bool pdf) async {
    final (_, mm, px) = _papers[paper];
    final img = await widget.view!(px, framed: framed);
    try {
      final d = await img.toByteData(format: pdf ? ui.ImageByteFormat.rawStraightRgba : ui.ImageByteFormat.png);
      final bytes = d!.buffer.asUint8List();
      return pdf ? await posterPdf(bytes, img.width, img.height, mm) : bytes;
    } finally {
      img.dispose();
    }
  }

  Widget _item(Object k, String label) => RowTap(
      on: kind == k,
      onTap: () => _change(() => kind = k),
      child: Text(label, style: strong.copyWith(color: kind == k ? C.wool : C.dim)));

  Widget _check(String l, bool v, void Function(bool) set) => Semantics(selected: v, child: Btn(icon: v ? Icons.check : null, label: l, on: v, onTap: () => _change(() => set(!v))));

  @override
  Widget build(BuildContext context) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1060, maxHeight: 760),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
            width: 264,
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 20, 10, 20), children: [
              Padding(padding: const EdgeInsets.only(left: 8), child: Text(tr('Exporter', 'Export'), style: h2)),
              const SizedBox(height: 14),
              if (widget.view != null) _item('view', tr('La vue ${st.view.label}', '${st.view.label} view')),
              RowTap(
                  onTap: () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    openPrint(nav.context, st);
                  },
                  child: Text(tr('Un arbre à imprimer', 'A tree to print'), style: strong.copyWith(color: C.dim))),
              _item('gedcom', tr('L’arbre en GEDCOM', 'Tree as GEDCOM')),
              Padding(padding: const EdgeInsets.fromLTRB(8, 14, 0, 6), child: Text(tr('Rapports', 'Reports'), style: h3)),
              for (final k in ReportKind.values) _item(k, k.label),
            ])),
        const VerticalDivider(width: 1),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
              child: switch (kind) {
            'view' => _view(),
            'gedcom' => _gedcom(),
            _ => _reportBody(),
          }),
          const Divider(height: 1),
          Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 18, 14),
              child: Row(children: [
                Expanded(
                    child: busy
                        ? Text(tr('Écriture en cours…', 'Writing…'), style: small)
                        : Text(message ?? '', style: small, maxLines: 2, overflow: TextOverflow.ellipsis)),
                TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close'))),
              ])),
        ]))
      ]));

  Widget _pad(List<Widget> c) => ListView(padding: const EdgeInsets.fromLTRB(26, 24, 26, 20), children: [for (final w in c) Align(alignment: Alignment.centerLeft, child: w)]);

  Widget _view() => _pad([
        Text(tr('La vue ${st.view.label}, en grand', 'The ${st.view.label} view, full size'), style: h2.copyWith(fontSize: 22)),
        const SizedBox(height: 8),
        Text(tr('L’image contient tout le dessin, à 300 points par pouce.', 'The image holds the whole drawing at 300 dots per inch.')),
        const SizedBox(height: 8),
        Text(tr('Elle montre aussi les personnes en vie. Pour les masquer, choisissez un rapport ou « Imprimer un arbre ».', 'It also shows living people. To hide them, choose a report or “Print a tree”.')),
        if (st.view == ViewKind.frame) Text(tr('Sans le cadre dessiné, la feuille est prête à imprimer et à encadrer pour de vrai.', 'Without the drawn frame, the sheet is ready to print and put in a real frame.'), style: small),
        const SizedBox(height: 18),
        Wrap(spacing: 7, runSpacing: 7, children: [
          for (var i = 0; i < _papers.length; i++) Btn(label: _papers[i].$1, on: paper == i, onTap: () => _change(() => paper = i)),
          if (st.view == ViewKind.frame) _check(tr('Avec le cadre dessiné', 'With the drawn frame'), framed, (v) => framed = v),
        ]),
        const SizedBox(height: 22),
        Wrap(spacing: 9, children: [
          for (final pdf in [true, false])
            FilledButton(
                onPressed: busy ? null : () => _save('${st.view.label} ${st.root.name}', pdf ? 'pdf' : 'png', () => _image(pdf)),
                child: Text(pdf ? 'PDF' : 'PNG'))
        ])
      ]);

  /// Le nom proposé pour le fichier ne dit pas plus que son contenu.
  String get of => o.hideLiving && who.maybeLiving ? who.surname : who.name;

  Widget _gedcom() => _pad([
        Text(tr('L’arbre en GEDCOM', 'The tree as GEDCOM'), style: h2.copyWith(fontSize: 22)),
        const SizedBox(height: 8),
        Text(tr('Lisible par Heredis, Gramps, Geneanet et les autres. Les médias ne sont pas joints, seuls leurs chemins le sont.',
            'Readable by Heredis, Gramps, Geneanet and others. Media files are not attached, only their paths.')),
        const SizedBox(height: 18),
        Wrap(spacing: 7, runSpacing: 7, children: [
          for (final (k, l) in [
            ('all', tr('Tout l’arbre', 'Whole tree')),
            ('up', tr('Ascendance de ${who.firstName}', 'Ancestors of ${who.firstName}')),
            ('down', tr('Descendance de ${who.firstName}', 'Descendants of ${who.firstName}')),
          ])
            Btn(label: l, on: gedcom == k, onTap: () => _change(() => gedcom = k)),
          _check(tr('Masquer les personnes en vie', 'Hide living people'), o.hideLiving, (v) => o.hideLiving = v),
        ]),
        if (o.hideLiving)
          Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(tr('Sans décès saisi, et sans rien qui montre une naissance il y a 110 ans ou plus, une personne ne garde que son nom de famille, son sexe et ses liens. L’auteur du fichier est retiré aussi. Un prénom seul dans une note n’est pas reconnu : relisez-les avant d’envoyer.',
                  'With no recorded death, and nothing showing a birth 110 or more years ago, a person keeps only their surname, sex and links. The file’s author is removed too. A first name alone in a note is not recognised: read your notes before sending.'), style: small)),
        const SizedBox(height: 22),
        FilledButton(
            onPressed: busy
                ? null
                : () => _save(gedcom == 'all' ? tr('Arbre ${st.root.surname}', '${st.root.surname} tree') : tr('Branche $of', '$of branch'), 'ged', () async {
                      final all = st.tree.persons.values.toSet();
                      final keep = switch (gedcom) { 'up' => ancestorsWithin(who, 999), 'down' => descendantsOf(who, 999), _ => all };
                      final t = partialTree(st.tree, keep, hideLiving: o.hideLiving);
                      final tmp = await Directory.systemTemp.createTemp('filiation');
                      final f = File('${tmp.path}/arbre.ged');
                      try {
                        await AppState.writeTree(t, f.path);
                        return await f.readAsBytes();
                      } finally {
                        await tmp.delete(recursive: true);
                      }
                    }),
            child: const Text('GEDCOM'))
      ]);

  Widget _reportBody() {
    final k = kind as ReportKind, r = report;
    final gens = o.generations;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(26, 22, 26, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k.hint),
            const SizedBox(height: 12),
            Wrap(spacing: 7, runSpacing: 7, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (st.selected != null && st.selected != st.root) ...[
                for (final p in [st.selected!, st.root]) Btn(label: p.name, on: who == p, onTap: () => _change(() => who = p)),
              ],
              if (k.usesScope)
                for (final (s, l) in [
                  (Scope.ancestors, tr('Ancêtres', 'Ancestors')), (Scope.descendants, tr('Descendants', 'Descendants')), //
                  (Scope.both, tr('Les deux', 'Both')), (Scope.everyone, tr('Tout l’arbre', 'Everyone'))
                ])
                  Btn(label: l, on: o.scope == s, onTap: () => _change(() => o.scope = s)),
            ]),
            if (k.usesGenerations && !(k.usesScope && o.scope == Scope.everyone)) ...[
              const SizedBox(height: 10),
              Row(children: [
                SizedBox(width: 150, child: Text(gens == 0 ? tr('Toutes les générations', 'All generations') : count(gens, tr('génération', 'generation'), tr('générations', 'generations')), style: strong)),
                Expanded(
                    child: Slider(
                        min: 1, max: 31, divisions: 30, value: gens == 0 ? 31 : gens.toDouble(), activeColor: C.red, inactiveColor: C.lift,
                        semanticFormatterCallback: (v) => v > 30 ? tr('Toutes', 'All') : '${v.round()}',
                        onChanged: (v) => _change(() => o.generations = v > 30 ? 0 : v.round()))),
              ]),
            ],
            const SizedBox(height: 10),
            Wrap(spacing: 7, runSpacing: 7, children: [
              _check(tr('Signes ° x +', 'Signs ° x +'), o.symbols, (v) => o.symbols = v),
              _check(tr('Notes', 'Notes'), o.notes, (v) => o.notes = v),
              _check(tr('Témoins', 'Witnesses'), o.witnesses, (v) => o.witnesses = v),
              _check(tr('Sources', 'Sources'), o.sources, (v) => o.sources = v),
              _check(tr('Photos', 'Photos'), o.photos, (v) => o.photos = v),
              _check(tr('Masquer les vivants', 'Hide the living'), o.hideLiving, (v) => o.hideLiving = v),
            ]),
          ])),
      Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 26), decoration: const BoxDecoration(color: Color(0xFFF6F4EC)), child: ReportPreview(r))),
      Padding(
          padding: const EdgeInsets.fromLTRB(26, 14, 26, 14),
          child: Wrap(spacing: 9, runSpacing: 9, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final f in ReportFormat.values)
              if (f != ReportFormat.csv || r.hasGrid)
                f == ReportFormat.pdf
                    ? FilledButton(onPressed: busy ? null : () => _save(r.title, f.name, () => writeReport(r, f)), child: Text(f.label))
                    : Btn(label: f.label, onTap: busy ? null : () => _save(r.title, f.name, () => writeReport(r, f)))
          ])),
    ]);
  }
}

class ReportPreview extends StatelessWidget {
  final Report r;
  const ReportPreview(this.r, {super.key});
  static const _ink = Color(0xFF1A1C1C), _dim = Color(0xFF5A605D);
  @override
  Widget build(BuildContext context) {
    // Les longs tableaux sont coupés dans l'aperçu, pas dans le fichier.
    final rows = <Widget>[
      Text(r.title, style: const TextStyle(fontFamily: 'AlfaSlabOne', fontSize: 24, color: _ink, height: 1.1)),
      if (r.subtitle.isNotEmpty) Text(r.subtitle, style: const TextStyle(fontFamily: 'AlegreyaSans', color: _dim)),
      const SizedBox(height: 12),
    ];
    const text = TextStyle(fontFamily: 'AlegreyaSans', fontSize: 15.5, color: _ink, height: 1.35);
    for (final b in r.blocks.take(400)) {
      rows.add(switch (b) {
        Heading() => Padding(
            padding: EdgeInsets.only(top: b.level == 1 ? 16 : 10, bottom: 3),
            child: Text(b.text, style: b.level == 1 ? const TextStyle(fontFamily: 'AlfaSlabOne', fontSize: 17, color: _ink) : text.copyWith(fontWeight: FontWeight.w700, fontSize: 17))),
        Para() => Padding(
            padding: EdgeInsets.only(left: 18.0 * b.indent, bottom: 2),
            child: Text.rich(TextSpan(children: [
              for (final s in b.spans)
                TextSpan(text: s.text, style: text.copyWith(fontSize: b.small ? 13.5 : null, color: b.small || s.italic ? _dim : null, fontWeight: s.bold ? FontWeight.w700 : null))
            ]))),
        Grid() => Table(
            columnWidths: {for (var i = 0; i < b.widths.length; i++) i: FlexColumnWidth(b.widths[i].toDouble())},
            border: const TableBorder(horizontalInside: BorderSide(color: Color(0xFFCFCBBE))),
            children: [
              for (final (i, row) in [b.head, ...b.rows.take(150)].indexed)
                TableRow(children: [
                  for (final c in row)
                    Padding(padding: const EdgeInsets.fromLTRB(0, 4, 8, 4), child: Text(c, style: text.copyWith(fontSize: 13.5, fontWeight: i == 0 ? FontWeight.w700 : null)))
                ])
            ]),
        Picture() => Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Align(alignment: Alignment.centerLeft, child: Image.file(File(b.path), height: 150, cacheHeight: 300, semanticLabel: b.caption, errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
      });
    }
    return ListView.builder(padding: const EdgeInsets.fromLTRB(26, 22, 26, 26), itemCount: rows.length, itemBuilder: (_, i) => rows[i]);
  }
}
