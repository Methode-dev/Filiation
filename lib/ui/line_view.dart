/// La fiche d'une lignée : son image, ce que l'on en sait, ce que dit l'arbre.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/line.dart';
import '../model/tree.dart';
import 'guide.dart';
import 'forms.dart';
import 'person_card.dart';
import 'state.dart';
import 'theme.dart';

/// L'image d'une lignée, ou un trait de sa couleur.
class LineFace extends StatelessWidget {
  final AppState st;
  final Person head;
  final double size;
  final Widget plain;
  const LineFace(this.st, this.head, {super.key, this.size = 34, required this.plain});
  @override
  Widget build(BuildContext context) {
    final m = sheetOf(st.tree, head)?.image, f = m == null ? null : st.mediaPath(m);
    if (f == null) return plain;
    return ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Image.file(File(f), width: size, height: size, fit: BoxFit.cover, alignment: const Alignment(0, -.6), cacheWidth: (size * 3).round(), semanticLabel: m!.label, errorBuilder: (_, __, ___) => plain));
  }
}

/// La personne en tête de la lignée de [p], sinon [p] lui-même.
Person headOf(AppState st, Person p) => st.lines.where((l) => l.index == st.lineOf[p]).firstOrNull?.head ?? p;

Future<void> showLine(BuildContext context, AppState st, Person head) => _show(context, st, head.id, null);
Future<void> showLooseLine(BuildContext context, AppState st, LineSheet s) => _show(context, st, null, s.id);

Future<void> _show(BuildContext context, AppState st, String? headId, String? sheetId) => showDialog<void>(
    context: context,
    builder: (ctx) => HelpTopic('lignee', child: Dialog(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListenableBuilder(
                listenable: st,
                builder: (ctx, _) {
                  final head = st.tree.persons[headId];
                  final sheet = head != null ? sheetOf(st.tree, head) : st.tree.lineSheets.where((s) => s.id == sheetId).firstOrNull;
                  if (head == null && sheet == null) return const SizedBox.shrink();
                  return _LineSheetView(st, sheet?.head ?? head, sheet, head);
                })))));

class _LineSheetView extends StatelessWidget {
  final AppState st;
  final Person? owner;
  final LineSheet? sheet;

  /// La tête de lignée par laquelle on est venu.
  final Person? from;
  const _LineSheetView(this.st, this.owner, this.sheet, this.from);

  Future<void> _addImages(BuildContext context) async {
    final bar = ScaffoldMessenger.of(context);
    if (st.path == null) {
      bar.showSnackBar(SnackBar(content: Text(tr('Enregistrez d’abord l’arbre : les images se rangent à côté de lui.', 'Save the tree first: images are stored next to it.'))));
      return;
    }
    final files = await openFiles(acceptedTypeGroups: [XTypeGroup(label: tr('Images', 'Images'), extensions: const ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'])]);
    if (files.isEmpty) return;
    try {
      await addLineImages(st, owner, sheet?.id, [for (final f in files) f.path]);
    } on FileSystemException catch (e) {
      bar.showSnackBar(SnackBar(content: Text(tr('Copie impossible : ${e.message}', 'Could not copy: ${e.message}'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = sheet, main = s?.image, f = main == null ? null : st.mediaPath(main);
    final facts = owner == null ? const <(String, String)>[] : lineFacts(st, from ?? owner!);
    final more = [for (final m in s?.media ?? const <Media>[]) if (m != main || f == null) m];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Flexible(
          child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 26, 28, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (f != null)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: InkWell(
                          onTap: () => showMedia(context, st, main),
                          child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(File(f), height: 280, fit: BoxFit.contain, semanticLabel: main!.label, errorBuilder: (_, __, ___) => const SizedBox.shrink())))),
                Text(s?.name ?? lineName(owner!), style: h2),
                if (owner != null) ...[
                  const SizedBox(height: 4),
                  Text(tr('Fiche attachée à ${owner!.name}${owner!.vitals.isEmpty ? '' : ' (${owner!.vitals})'}', 'Attached to ${owner!.name}${owner!.vitals.isEmpty ? '' : ' (${owner!.vitals})'}'), style: small),
                ] else
                  Text(tr('L’ancêtre de cette fiche n’est plus dans l’arbre.', 'This sheet’s ancestor is no longer in the tree.'), style: small),
                if (s == null) ...[
                  const SizedBox(height: 14),
                  Text(tr('Rien n’est encore noté sur cette lignée. Ajoutez une image, une maison, un blason ou quelques mots : ils vaudront pour toute la branche.',
                      'Nothing is recorded for this line yet. Add a picture, a house, a coat of arms or a few words: they will stand for the whole branch.')),
                ] else ...[
                  for (final x in LineField.values)
                    if (s[x] != null) ...[
                      const SizedBox(height: 14),
                      Text(x.label, style: small),
                      Linked(s[x]!, style: const TextStyle(height: 1.4)),
                    ],
                  if (s.note != null) Padding(padding: const EdgeInsets.only(top: 16), child: Linked(s.note!, style: const TextStyle(height: 1.5))),
                ],
                if (more.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Wrap(spacing: 8, runSpacing: 8, children: [for (final m in more) MediaThumb(st, m, onTap: () => showMedia(context, st, m))]),
                ],
                if (s != null && s.citations.isNotEmpty) ...[
                  Section(tr('Sources', 'Sources')),
                  for (final c in s.citations) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: CitationView(st, c)),
                ],
                if (facts.isNotEmpty) ...[
                  Section(tr('D’après l’arbre', 'From the tree')),
                  for (final (k, v) in facts)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 130, child: Text(k, style: small)), Expanded(child: Text(v))])),
                ],
                const SizedBox(height: 14),
              ]))),
      Padding(
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 22),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            Btn(icon: Icons.edit_outlined, label: s == null ? tr('Remplir la fiche', 'Fill in the sheet') : tr('Modifier', 'Edit'), on: true, onTap: () => editLine(context, st, owner, s)),
            Btn(icon: Icons.add_photo_alternate_outlined, label: tr('Ajouter des images', 'Add images'), onTap: () => _addImages(context)),
            if (s != null)
              Btn(
                  label: tr('Supprimer la fiche', 'Delete sheet'),
                  danger: true,
                  onTap: () {
                    final bar = ScaffoldMessenger.of(context);
                    Navigator.pop(context);
                    st.edit(tr('Fiche de lignée supprimée', 'Line sheet deleted'), (e) => e.delete(s.id));
                    bar
                      ..clearSnackBars()
                      ..showSnackBar(SnackBar(content: Text(tr('La fiche est supprimée. Ses images restent sur le disque.', 'The sheet is deleted. Its images stay on disk.')), action: SnackBarAction(label: tr('Annuler', 'Undo'), onPressed: st.undo)));
                  }),
            Btn(label: tr('Fermer', 'Close'), onTap: () => Navigator.pop(context)),
          ])),
    ]);
  }
}

Future<void> addLineImages(AppState st, Person? owner, String? id, List<String> files) async {
  final links = await st.copyMedia(files);
  st.edit(tr('Images de la lignée', 'Line images'), (e) {
    final r = openSheet(e, id, owner);
    for (final link in links.values) {
      r.add('OBJE', '@${st.newMedia(e, link)}@');
    }
  });
}

/// Ce que les fiches de la lignée permettent de dire sans rien saisir.
List<(String, String)> lineFacts(AppState st, Person head) {
  final who = st.lines.where((l) => l.head == head).firstOrNull?.members ?? [head, ...nameLine(head).skip(1)];
  final years = [for (final p in who) ...[p.birthYear, p.deathYear]].nonNulls.toList()..sort();
  List<String> top(Iterable<String> v) {
    final n = <String, int>{};
    for (final x in v) {
      n[x] = (n[x] ?? 0) + 1;
    }
    return ((n.entries.toList()..sort((a, b) => b.value != a.value ? b.value - a.value : a.key.compareTo(b.key))).take(4)).map((e) => e.key).toList();
  }

  final places = top([for (final p in who) for (final e in p.events) if (e.place != null) shortPlace(e.place!)]), trades = top([for (final p in who) ...p.occupations.toSet()]);
  return [
    (tr('Personnes', 'People'), '${who.length}'),
    if (years.isNotEmpty) (tr('Période', 'Period'), years.first == years.last ? '${years.first}' : tr('de ${years.first} à ${years.last}', '${years.first} to ${years.last}')),
    if (places.isNotEmpty) (tr('Lieux fréquents', 'Frequent places'), places.join(', ')),
    if (trades.isNotEmpty) (tr('Professions fréquentes', 'Frequent occupations'), trades.join(', ')),
  ];
}
