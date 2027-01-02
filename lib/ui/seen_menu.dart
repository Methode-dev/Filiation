/// Favoris et fiches vues récemment, derrière l'horloge du champ de recherche.
library;

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/tree.dart';
import 'arrangement.dart';
import 'state.dart';
import 'theme.dart';

/// S'ouvre sous [anchor]. Choisir quelqu'un ouvre sa fiche, sans rien recentrer.
Future<void> showSeen(BuildContext context, AppState st, BuildContext anchor) async {
  final box = anchor.findRenderObject() as RenderBox, o = box.localToGlobal(Offset(0, box.size.height + 4));
  final stars = st.favorites, seen = st.seen.where((p) => p != st.selected && !stars.contains(p)).take(12).toList();
  final ink = TextStyle(color: C.deep, fontWeight: FontWeight.w600);
  PopupMenuItem<Person> title(String s) => PopupMenuItem(enabled: false, height: 32, child: Text(s, style: small.copyWith(color: C.inkDim, fontWeight: FontWeight.w700)));
  PopupMenuItem<Person> row(Person p) => PopupMenuItem(
      value: p,
      height: 38,
      child: Row(children: [
        SexMark(p.sex, color: C.cloth),
        const SizedBox(width: 9),
        Expanded(child: Text(p.name, style: ink, maxLines: 1, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: 10),
        Text(p.span, style: small.copyWith(color: C.inkDim)),
      ]));
  final p = await showMenu<Person>(
      context: context,
      constraints: const BoxConstraints(minWidth: 330, maxWidth: 330, maxHeight: 560),
      position: RelativeRect.fromLTRB(o.dx, o.dy, MediaQuery.sizeOf(context).width - o.dx, 0),
      items: [
        if (stars.isNotEmpty) ...[title(tr('Favoris', 'Favourites')), for (final p in stars) row(p)],
        if (seen.isNotEmpty) ...[title(tr('Fiches vues récemment', 'Recently viewed')), for (final p in seen) row(p)],
        if (stars.isEmpty && seen.isEmpty)
          PopupMenuItem(enabled: false, child: Text(tr('Les fiches que vous ouvrez s’ajoutent ici. L’étoile d’une fiche la garde en tête de liste.', 'Records you open are added here. The star on a record keeps it at the top.'), style: small.copyWith(color: C.inkDim))),
      ]);
  if (p != null) st.cover == Cover.data && st.arrangement == Arrangement.onglets ? st.openPerson(p) : pick(st, p);
}
