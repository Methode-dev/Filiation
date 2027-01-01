/// Le menu principal, rangé par groupes titrés.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../i18n.dart';
import 'theme.dart';

/// Une ligne du menu. Sans [onTap], elle reste visible mais grisée.
class MenuLine {
  final IconData icon;
  final String label;
  final String? keys;
  final VoidCallback? onTap;
  const MenuLine(this.icon, this.label, this.onTap, {this.keys});
}

class MainMenu extends StatelessWidget {
  /// Titre du groupe (vide pour aucun) et ses lignes, relus à chaque ouverture.
  final List<(String, List<MenuLine>)> Function() groups;
  const MainMenu(this.groups, {super.key});

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox, over = Overlay.of(context).context.findRenderObject() as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height + 6), ancestor: over) & Size(box.size.width, 0);
    final all = groups();
    // Sur deux colonnes, tout tient sur un écran 1080p agrandi à 150 %.
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14, wide = 640 * scale <= over.size.width - 40;
    final picked = await showMenu<MenuLine>(
        context: context,
        position: RelativeRect.fromRect(at, Offset.zero & over.size),
        constraints: BoxConstraints.tightFor(width: wide ? 640 * scale : math.min(340 * scale, over.size.width - 16)),
        items: [_Board(wide ? _columns(all) : _column(all))]);
    picked?.onTap?.call();
  }

  Widget _item(MenuLine l) => PopupMenuItem(value: l, height: 34, enabled: l.onTap != null, child: _line(l));

  Widget _column(List<(String, List<MenuLine>)> all) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, (title, lines)) in all.indexed) ...[
          if (i > 0) const PopupMenuDivider(height: 13),
          if (title.isNotEmpty) _Heading(title),
          for (final l in lines) _item(l),
        ]
      ]);

  /// Le premier groupe sur toute la largeur, les deux suivants à gauche, le reste à droite.
  Widget _columns(List<(String, List<MenuLine>)> all) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [for (final (i, l) in all.first.$2.indexed) Expanded(flex: i == 0 ? 11 : 9, child: _item(l))]),
        const PopupMenuDivider(height: 13),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 11, child: FocusTraversalGroup(child: _column(all.sublist(1, 3)))),
          Expanded(flex: 9, child: FocusTraversalGroup(child: _column(all.sublist(3)))),
        ]),
      ]);

  Widget _line(MenuLine l) {
    final on = l.onTap != null;
    return Opacity(
        opacity: on ? 1 : .5,
        child: Row(children: [
          Icon(l.icon, size: 19, color: C.inkDim),
          const SizedBox(width: 13),
          Expanded(child: Text(l.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: C.deep, fontWeight: FontWeight.w600))),
          if (l.keys != null) Padding(padding: const EdgeInsets.only(left: 12), child: Text(l.keys!, style: small.copyWith(color: C.inkDim))),
        ]));
  }

  @override
  Widget build(BuildContext context) => Builder(builder: (ctx) => Btn(icon: Icons.menu, tip: tr('Menu', 'Menu'), onTap: () => _open(ctx)));
}

/// Le menu entier : `showMenu` ne sait empiler que des lignes.
class _Board extends PopupMenuEntry<MenuLine> {
  final Widget child;
  const _Board(this.child);
  @override
  double get height => 34;
  @override
  bool represents(MenuLine? value) => false;
  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> {
  @override
  Widget build(BuildContext context) => widget.child;
}

class _Heading extends PopupMenuEntry<MenuLine> {
  final String title;
  const _Heading(this.title);
  @override
  double get height => 28;
  @override
  bool represents(MenuLine? value) => false;
  @override
  State<_Heading> createState() => _HeadingState();
}

class _HeadingState extends State<_Heading> {
  @override
  Widget build(BuildContext context) => Semantics(
      header: true,
      child: Container(
          height: widget.height,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(widget.title, style: small.copyWith(color: C.redInk, fontWeight: FontWeight.w800))));
}
