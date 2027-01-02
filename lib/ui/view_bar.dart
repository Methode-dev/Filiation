/// La barre du haut : les proches et les dessins de l'arbre sous un seul bouton,
/// puis les autres vues.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../i18n.dart';
import 'arrangement.dart';
import 'person_card.dart' show MenuBtn;
import 'state.dart';
import 'theme.dart';

const drawings = [ViewKind.thread, ViewKind.up, ViewKind.down, ViewKind.hourglass, ViewKind.relations, ViewKind.wheel, ViewKind.time];
const _others = [ViewKind.map, ViewKind.list, ViewKind.checks, ViewKind.journal];

/// Nul pour les proches.
String _hint(ViewKind? v) => switch (v) {
      null => tr('Parents, conjoints et enfants, en cases', 'Parents, partners and children, in boxes'),
      ViewKind.thread => tr('Toutes les lignées d’un coup d’œil', 'Every line at a glance'),
      ViewKind.up => tr('Parents, grands-parents et au-delà', 'Parents, grandparents and beyond'),
      ViewKind.down => tr('Enfants, petits-enfants et au-delà', 'Children, grandchildren and beyond'),
      ViewKind.hourglass => tr('Ancêtres et descendants ensemble', 'Ancestors and descendants together'),
      ViewKind.relations => tr('Proches, témoins et parrains', 'Relatives, witnesses and godparents'),
      ViewKind.wheel => tr('Les ancêtres en cercles', 'Ancestors in rings'),
      _ => tr('Les vies le long des années', 'Lives along the years'),
    };

class ViewBar extends StatefulWidget {
  final AppState st;

  /// Largeur disponible pour toute la barre.
  final double width;
  const ViewBar(this.st, {super.key, required this.width});
  @override
  State<ViewBar> createState() => _ViewBarState();
}

class _ViewBarState extends State<ViewBar> {
  /// Le dessin à retrouver en revenant de la carte ou de la liste ; nul, les proches.
  ViewKind? _last = ViewKind.thread;
  bool get _drawing => st.cover == Cover.near || drawings.contains(st.front);
  String _name(ViewKind? v) => v?.label ?? Cover.near.label;
  void _go(ViewKind? v) => v == null ? st.showCover(Cover.near) : st.show(v);
  AppState get st => widget.st;

  Future<void> _choose(BuildContext at) async {
    final box = at.findRenderObject() as RenderBox, over = Overlay.of(at).context.findRenderObject() as RenderBox;
    final place = box.localToGlobal(Offset(0, box.size.height + 7), ancestor: over) & Size(box.size.width, 0);
    final now = _drawing ? (st.front,) : null;
    // Dans un enregistrement : nul y dit les proches, et non un menu refermé.
    final v = await showMenu<(ViewKind?,)>(
        context: context,
        position: RelativeRect.fromRect(place, Offset.zero & over.size),
        constraints: const BoxConstraints.tightFor(width: 350),
        initialValue: now,
        items: [
          for (final v in [null, ...drawings])
            PopupMenuItem(
                value: (v,),
                height: 52,
                child: Semantics(
                    selected: (v,) == now,
                    child: Row(children: [
                      CustomPaint(size: const Size(38, 28), painter: _Glyph(v, (v,) == now ? C.deep : C.inkDim)),
                      const SizedBox(width: 14),
                      Expanded(
                          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_name(v), style: TextStyle(color: C.deep, fontWeight: FontWeight.w700)),
                        Text(_hint(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: small.copyWith(color: C.inkDim)),
                      ])),
                      const SizedBox(width: 10),
                      Text(v == null ? 'P' : '${v.index + 1}', style: small.copyWith(color: C.inkDim)),
                    ])))
        ]);
    if (v != null) _go(v.$1);
  }

  Widget _tab(String label, bool on, VoidCallback open, [int issues = 0]) {
    return Semantics(
        selected: on,
        button: true,
        child: InkWell(
            borderRadius: BorderRadius.circular(5),
            onTap: open,
            child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: on ? C.wool : null, borderRadius: BorderRadius.circular(5)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: on ? C.deep : C.dim)),
                  if (issues > 0)
                    Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(8)),
                        child: Text('$issues', style: TextStyle(color: C.deep, fontSize: 12, fontWeight: FontWeight.w800)))
                ]))));
  }

  /// Dessin ouvert : tout le bouton déroule. Ailleurs, le nom y ramène et la
  /// flèche déroule.
  Widget _tree() {
    final on = _drawing, ink = on ? C.deep : C.dim;
    return Builder(
        builder: (at) => DecoratedBox(
            decoration: BoxDecoration(color: on ? C.wool : null, borderRadius: BorderRadius.circular(5)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Semantics(
                  selected: on,
                  button: true,
                  child: InkWell(
                      borderRadius: BorderRadius.circular(5),
                      onTap: () => on ? _choose(at) : _go(_last),
                      child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 7, 2, 7),
                          child: Text.rich(
                              TextSpan(children: [
                                TextSpan(text: on && widget.width >= 640 ? tr('Arbre : ', 'Tree: ') : on ? '' : tr('Arbre', 'Tree')),
                                if (on) TextSpan(text: _name(_last), style: const TextStyle(fontWeight: FontWeight.w800)),
                              ]),
                              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: ink))))),
              Tooltip(
                  message: tr('Changer de dessin', 'Change the drawing'),
                  child: InkWell(
                      borderRadius: BorderRadius.circular(5),
                      onTap: () => _choose(at),
                      child: Padding(padding: const EdgeInsets.fromLTRB(2, 6, 7, 6), child: Icon(Icons.expand_more, size: 20, color: ink)))),
            ])));
  }

  @override
  Widget build(BuildContext context) {
    if (_drawing) _last = st.front;
    // Trop étroit pour les onglets : une seule liste, qui nomme la vue ouverte.
    if (widget.width < 560) {
      return DecoratedBox(
          decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(6)),
          child: MenuBtn(icon: Icons.expand_more, label: tr('Vue : ${st.front?.label ?? st.cover!.label}', 'View: ${st.front?.label ?? st.cover!.label}'), items: [
            for (final v in [null, ...drawings]) (_name(v), () => _go(v)),
            for (final v in _others) (v == ViewKind.checks && st.openIssues > 0 ? '${v.label} (${st.openIssues})' : v.label, () => st.show(v))
          ]));
    }
    return Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(7)),
        child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(mainAxisSize: MainAxisSize.min, children: [_tree(), for (final v in _others) _tab(v.label, st.front == v, () => st.show(v), v == ViewKind.checks ? st.openIssues : 0)])));
  }
}

/// Un croquis de chaque dessin, plus parlant que son nom.
class _Glyph extends CustomPainter {
  final ViewKind? v;
  final Color ink;
  _Glyph(this.v, this.ink);

  @override
  void paint(Canvas c, Size s) {
    final line = Paint()..color = ink..style = PaintingStyle.stroke..strokeWidth = 1.6..strokeCap = StrokeCap.round;
    final fill = Paint()..color = ink, main = Paint()..color = C.red;
    void dot(double x, double y, [bool root = false]) => c.drawCircle(Offset(x, y), root ? 3.4 : 2.3, root ? main : fill);
    void curve(double x, double y, double a, double b) =>
        c.drawPath(Path()..moveTo(x, y)..cubicTo((x + a) / 2, y, (x + a) / 2, b, a, b), line);
    // Deux générations de part et d'autre de la racine : -1 vers la gauche.
    void fork(double x, double way, double gap) {
      for (final a in [-1, 1]) {
        curve(x, 14, x + way * gap, 14 + a * 6);
        for (final b in [-1, 1]) {
          curve(x + way * gap, 14 + a * 6, x + way * gap * 2, 14 + a * 6 + b * 3.5);
          dot(x + way * gap * 2, 14 + a * 6 + b * 3.5);
        }
      }
    }

    switch (v) {
      case null:
        void box(double x, double y, double w, Paint p) => c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, 6), const Radius.circular(1.5)), p);
        for (final x in [3.0, 21.0]) {
          box(x, 1, 14, fill);
          box(x, 21, 14, fill);
          c.drawLine(Offset(x + 7, 7), Offset(x + 7, 21), line);
        }
        box(7, 11, 24, main);
      case ViewKind.thread:
        for (final y in [4.0, 10.0, 18.0, 24.0]) {
          curve(3, y, 33, 14);
        }
        dot(33, 14, true);
      case ViewKind.up:
        fork(33, -1, 14);
        dot(33, 14, true);
      case ViewKind.down:
        fork(5, 1, 14);
        dot(5, 14, true);
      case ViewKind.hourglass:
        fork(19, -1, 8);
        fork(19, 1, 8);
        dot(19, 14, true);
      case ViewKind.relations:
        for (var i = 0; i < 6; i++) {
          final o = Offset(19 + 13 * cos(i * pi / 3), 14 + 11 * sin(i * pi / 3));
          c.drawLine(const Offset(19, 14), o, line);
          dot(o.dx, o.dy);
        }
        dot(19, 14, true);
      case ViewKind.wheel:
        c.drawCircle(const Offset(19, 14), 7, line);
        c.drawCircle(const Offset(19, 14), 12.5, line);
        for (var i = 0; i < 6; i++) {
          final d = Offset(cos(i * pi / 3), sin(i * pi / 3));
          c.drawLine(const Offset(19, 14) + d * 7, const Offset(19, 14) + d * 12.5, line);
        }
        dot(19, 14, true);
      default:
        for (final (x, w, y) in [(3.0, 14.0, 5.0), (10.0, 17.0, 11.0), (17.0, 13.0, 17.0)]) {
          c.drawLine(Offset(x, y), Offset(x + w, y), line..strokeWidth = 3);
        }
        c.drawLine(const Offset(24, 23), const Offset(35, 23), Paint()..color = C.red..strokeWidth = 3..strokeCap = StrokeCap.round);
    }
  }

  @override
  bool shouldRepaint(_Glyph o) => o.v != v || o.ink != ink;
}
