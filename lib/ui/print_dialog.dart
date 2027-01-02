import 'dart:math';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../gedcom/store.dart';
import '../i18n.dart';
import '../model/tree.dart';
import '../report/print_tree.dart';
import 'guide.dart';
import 'forms.dart';
import 'state.dart';
import 'theme.dart';

Future<void> openPrint(BuildContext context, AppState st) async {
  final fonts = await PrintFonts.load();
  if (!context.mounted) return;
  await showDialog<void>(context: context, builder: (_) => HelpTopic('imprimer', child: Dialog(insetPadding: const EdgeInsets.all(20), child: PrintView(st, fonts))));
}

class PrintView extends StatefulWidget {
  final AppState st;
  final PrintFonts fonts;
  const PrintView(this.st, this.fonts, {super.key});
  @override
  State<PrintView> createState() => PrintViewState();
}

class PrintViewState extends State<PrintView> {
  late final PrintRequest r = PrintRequest()
    ..kind = switch (widget.st.view) {
      ViewKind.down => PrintKind.down,
      ViewKind.hourglass => PrintKind.hourglass,
      ViewKind.wheel => PrintKind.wheel,
      _ => PrintKind.up,
    };
  late Person who = widget.st.root;
  late PrintPlan plan = PrintPlan(who, r, widget.fonts);
  late ui.Picture _picture = drawMarks(plan.marks);
  final _zoom = TransformationController();
  bool choosing = false, busy = false;
  String? message;

  void change(VoidCallback f) => setState(() {
        f();
        message = null;
        plan = PrintPlan(who, r, widget.fonts);
        _picture.dispose();
        _picture = drawMarks(plan.marks);
      });

  @override
  void dispose() {
    _picture.dispose();
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final safe = plan.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();
    final loc = await getSaveLocation(suggestedName: '$safe.pdf', acceptedTypeGroups: [const XTypeGroup(label: 'PDF', extensions: ['pdf'])]);
    if (loc == null || !mounted) return;
    final path = loc.path.toLowerCase().endsWith('.pdf') ? loc.path : '${loc.path}.pdf';
    setState(() => busy = true);
    try {
      await writeSafely(path, await printPdf(plan, widget.fonts));
      message = tr('Enregistré : $path', 'Saved: $path');
      await launchUrl(Uri.file(path));
    } catch (e) {
      message = tr('Export impossible : $e', 'Could not export: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  static String paperName(int i) => i >= customSize ? tr('Sur mesure', 'Custom size') : papers[i].$1;
  Person? _person(String id) => widget.st.tree.persons[id];

  Widget _chip(String l, bool on, VoidCallback f, {IconData? icon}) => Semantics(selected: on, child: Btn(label: l, icon: icon, on: on, onTap: () => change(f)));
  Widget _check(String l, bool v, void Function(bool) set) => _chip(l, v, () => set(!v), icon: v ? Icons.check : null);
  Widget _wrap(List<Widget> c) => Wrap(spacing: 6, runSpacing: 6, children: c);

  Widget _slider(String label, int v, void Function(int) set) => Row(children: [
        SizedBox(width: 128, child: Text(v == 0 ? tr('$label : toutes', '$label: all') : '$label${tr(' :', ':')} $v', style: strong)),
        Expanded(
            child: Slider(
                min: 1, max: 13, divisions: 12, value: v == 0 ? 13 : v.toDouble(), activeColor: C.red, inactiveColor: C.lift,
                semanticFormatterCallback: (x) => x > 12 ? tr('Toutes', 'All') : '${x.round()}',
                onChanged: (x) => change(() => set(x > 12 ? 0 : x.round())))),
      ]);

  List<Widget> _controls() {
    final sizes = [for (var i = r.sheet ?? 0; i <= customSize; i++) i];
    return [
      Text(tr('Imprimer un arbre', 'Print a tree'), style: h2),
      const SizedBox(height: 14),
      _wrap([for (final k in PrintKind.values) _chip(k.label, r.kind == k, () => r.kind = k)]),
      if (!r.kind.round) ...[
        const SizedBox(height: 8),
        _wrap([
          for (final (v, l) in [(null, tr('Sens automatique', 'Auto direction')), (false, tr('Debout', 'Upright')), (true, tr('Couché', 'Sideways'))]) _chip(l, r.sideways == v, () => r.sideways = v),
        ]),
      ],
      Section(tr('Personne de départ', 'Starting person')),
      Row(children: [
        Expanded(child: Text('${who.name}  ${who.span}', style: strong)),
        Btn(label: choosing ? tr('Annuler', 'Cancel') : tr('Changer', 'Change'), onTap: () => setState(() => choosing = !choosing)),
      ]),
      if (choosing)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: PersonPicker(widget.st, autofocus: true, label: tr('Nom, lieu ou année', 'Name, place or year'), onPick: (p) => change(() {
                  who = p;
                  r.cut.clear();
                  choosing = false;
                }))),
      const SizedBox(height: 8),
      if (r.kind.goesUp) _slider(tr('Ancêtres', 'Ancestors'), r.up, (v) => r.up = v),
      if (r.kind.goesDown) _slider(tr('Descendants', 'Descendants'), r.down, (v) => r.down = v),
      Section(tr('Branches exclues', 'Excluded branches'), note: tr('Cliquez sur une personne dans l’aperçu pour la retirer avec sa branche.', 'Click a person in the preview to remove them and their branch.')),
      _wrap([
        for (final id in r.cut.toList())
          if (_person(id) != null) Btn(label: _person(id)!.name, icon: Icons.close, tip: tr('Remettre cette branche', 'Put this branch back'), onTap: () => change(() => r.cut.remove(id))),
      ]),
      if (r.cut.isNotEmpty) const SizedBox(height: 10),
      PersonPicker(widget.st, key: ValueKey(r.cut.length), exclude: {who}, label: tr('Exclure quelqu’un par son nom', 'Exclude someone by name'), onPick: (p) => change(() => r.cut.add(p.id))),
      Section(tr('Contenu', 'Content')),
      _wrap([
        _check(tr('Sans les vivants', 'Without the living'), r.hideLiving, (v) => r.hideLiving = v),
        _check(tr('Titre', 'Title'), r.title, (v) => r.title = v),
        _check(tr('Couleurs', 'Colours'), r.colors, (v) => r.colors = v),
        if (r.kind.goesUp) _check(tr('Numéros Sosa', 'Sosa numbers'), r.sosa, (v) => r.sosa = v),
      ]),
      Section(tr('Papier de l’imprimante', 'Printer paper')),
      _wrap([
        for (var i = 0; i < 3; i++)
          _chip(papers[i].$1, r.sheet == i, () {
            r.sheet = i;
            if (r.size != null && r.size! < i) r.size = null;
          }),
        _chip(tr('Chez un imprimeur', 'At a print shop'), r.sheet == null, () {
          r.sheet = null;
          r.single = false;
        }),
      ]),
      Section(tr('Taille de l’arbre', 'Tree size')),
      _wrap([
        if (r.sheet != null) _chip(tr('Une seule feuille', 'Single sheet'), r.single, () => r.single = true),
        _chip(tr('Conseillée : ${paperName(max(plan.suggested, r.sheet ?? 0))}', 'Suggested: ${paperName(max(plan.suggested, r.sheet ?? 0))}'), !r.single && r.size == null, () {
          r.single = false;
          r.size = null;
        }),
        for (final i in sizes)
          _chip(paperName(i), !r.single && r.size == i, () {
            r.single = false;
            r.size = i;
          }),
      ]),
      Section(tr('Marges', 'Margins')),
      _wrap([for (final m in [5.0, 10.0, 15.0]) _chip('${m.round()} mm', r.margin == m, () => r.margin = m)]),
    ];
  }

  String _summary() {
    final p = plan, n = p.printed;
    final paper = p.size >= customSize && r.sheet == null
        ? '${(p.pageW / mm / 10).round()} × ${(p.pageH / mm / 10).round()} cm'
        : r.sheet == null || r.single ? paperName(p.size) : papers[r.sheet!].$1;
    final sheets = n == 1 ? tr('1 feuille $paper', '1 $paper sheet') : tr('$n feuilles $paper à assembler', '$n $paper sheets to join');
    final people = p.shown < p.known ? tr('${p.shown} personnes sur ${p.known}', '${p.shown} of ${p.known} people') : count(p.shown, tr('personne', 'person'), tr('personnes', 'people'));
    final size = p.nameSize.toStringAsFixed(1);
    return '$sheets, $people. ${tr('Noms en ${size.replaceAll('.', ',')} points.', 'Names at $size points.')}';
  }

  Widget _preview() => LayoutBuilder(builder: (context, box) {
        final p = plan, margin = (p.pageW - p.usableW) / 2;
        final w = p.gridW + 2 * margin, h = p.gridH + 2 * margin;
        final k = min((box.maxWidth - 32) / w, (box.maxHeight - 32) / h);
        return InteractiveViewer(
            transformationController: _zoom,
            maxScale: 12,
            child: Center(
                child: GestureDetector(
                    onTapUp: (d) {
                      final x = (d.localPosition.dx / k - margin - p.left) / p.scale, y = (d.localPosition.dy / k - margin - p.top) / p.scale;
                      final n = p.hit(x, y);
                      if (n != null && n.from != null && n.person != who) change(() => r.cut.add(n.person.id));
                    },
                    child: Semantics(label: _summary(), child: CustomPaint(key: const Key('feuilles'), size: Size(w * k, h * k), painter: _Pages(p, _picture, k))))));
      });

  @override
  Widget build(BuildContext context) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1240, maxHeight: 860),
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth > 760;
        final controls = ListView(padding: const EdgeInsets.fromLTRB(22, 20, 18, 20), children: _controls());
        final right = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: ClipRect(child: ColoredBox(color: C.cloth, child: _preview()))),
          const Divider(height: 1),
          Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 14),
              child: Row(children: [
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_summary(), style: strong),
                  Text(
                      message ??
                          (!plan.legible
                              ? tr('Le texte sera difficile à lire. Prenez une taille plus grande ou « Une seule feuille », qui choisit les personnes.', 'Text will be hard to read. Pick a larger size or “Single sheet”, which selects people.')
                              : tr('Imprimez à 100 %, sans ajuster à la page.', 'Print at 100%, without fitting to the page.')),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: small.copyWith(color: plan.legible ? null : C.redSoft)),
                ])),
                TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close'))),
                const SizedBox(width: 6),
                FilledButton(onPressed: busy ? null : _save, child: const Text('PDF')),
              ])),
        ]);
        return wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SizedBox(width: 372, child: controls), const VerticalDivider(width: 1), Expanded(child: right)])
            : Column(children: [Expanded(child: controls), const Divider(height: 1), Expanded(child: right)]);
      }));
}

/// Le dessin de l'aperçu, avec les mêmes tracés que le PDF.
ui.Picture drawMarks(List<Mark> marks) {
  final rec = ui.PictureRecorder(), c = Canvas(rec);
  for (final m in marks) {
    switch (m) {
      case Shape():
        final path = Path()..addPolygon([for (final (x, y) in m.points) Offset(x, y)], m.closed);
        if (m.fill != null) c.drawPath(path, Paint()..color = Color(m.fill!));
        if (m.stroke != null) {
          c.drawPath(path, Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = m.width
            ..color = Color(m.stroke!));
        }
      case Label():
        final t = TextPainter(
            textDirection: TextDirection.ltr,
            text: TextSpan(
                text: m.text,
                style: TextStyle(fontFamily: m.font == 2 ? 'AlfaSlabOne' : 'AlegreyaSans', fontWeight: m.font == 1 ? FontWeight.w700 : FontWeight.w400, fontSize: m.size, color: Color(m.color))))
          ..layout();
        c
          ..save()
          ..translate(m.x, m.y)
          ..rotate(m.angle);
        t.paint(c, Offset(0, -t.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
        c.restore();
        t.dispose();
    }
  }
  return rec.endRecording();
}

class _Pages extends CustomPainter {
  final PrintPlan p;
  final ui.Picture picture;
  final double k;
  _Pages(this.p, this.picture, this.k);

  @override
  void paint(Canvas c, Size size) {
    c.scale(k);
    final m = (p.pageW - p.usableW) / 2, all = Rect.fromLTWH(0, 0, p.gridW + 2 * m, p.gridH + 2 * m);
    c.drawRect(all, Paint()..color = Colors.white);
    c.save();
    c.translate(m + p.left, m + p.top);
    c.scale(p.scale);
    c.drawPicture(picture);
    c.restore();
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 / k
      ..color = const Color(0x55092422);
    if (p.sheets.length == 1) {
      c.drawRect(Rect.fromLTWH(m, m, p.usableW, p.usableH), line);
      return;
    }
    for (final s in p.sheets) {
      final at = Rect.fromLTWH(m + s.column * p.stepX, m + s.row * p.stepY, p.usableW, p.usableH);
      if (s.blank) c.drawRect(at, Paint()..color = const Color(0x33092422));
      c.drawRect(at, line);
      final t = TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(text: s.blank ? tr('${s.name}, vide', '${s.name}, blank') : s.name, style: TextStyle(fontFamily: 'Bricolage', fontWeight: FontWeight.w600, fontSize: 12 / k, color: const Color(0xFFB3200F))))
        ..layout();
      t.paint(c, at.topLeft + Offset(6 / k, 4 / k));
      t.dispose();
    }
    // Les bandes grises se recouvrent au collage.
    final band = Paint()..color = const Color(0x1F092422);
    for (var x = 1; x < p.columns; x++) {
      c.drawRect(Rect.fromLTWH(m + x * p.stepX, m, p.usableW - p.stepX, p.gridH), band);
    }
    for (var y = 1; y < p.rows; y++) {
      c.drawRect(Rect.fromLTWH(m, m + y * p.stepY, p.gridW, p.usableH - p.stepY), band);
    }
  }

  @override
  bool shouldRepaint(_Pages o) => o.p != p || o.k != k;
}
