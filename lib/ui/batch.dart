/// Ce que l'on peut faire de plusieurs personnes cochées dans la Liste.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../gedcom/store.dart';
import '../i18n.dart';
import '../model/tree.dart';
import '../report/writers.dart';
import 'forms.dart';
import 'pair_view.dart';
import 'person_card.dart' show MenuBtn, markDead;
import 'state.dart';
import 'theme.dart';

/// Confirme une modification en masse, avec de quoi la défaire aussitôt.
void sayDone(ScaffoldMessengerState bar, AppState st, String text) => bar
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text), action: SnackBarAction(label: tr('Annuler', 'Undo'), onPressed: st.undo)));

class BatchBar extends StatelessWidget {
  final AppState st;

  /// Personnes affichées, et celles cochées, affichées ou non.
  final List<Person> rows, chosen;
  final VoidCallback onAll, onNone;
  const BatchBar(this.st, {super.key, required this.rows, required this.chosen, required this.onAll, required this.onNone});

  @override
  Widget build(BuildContext context) {
    final seen = rows.toSet(), away = chosen.where((p) => !seen.contains(p)).length, alive = chosen.where((p) => !p.isDead).toList();
    final full = rows.isNotEmpty && chosen.length - away == rows.length;
    return Wrap(spacing: 7, runSpacing: 7, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Btn(
          icon: full ? Icons.check_box : chosen.isEmpty ? Icons.check_box_outline_blank : Icons.indeterminate_check_box,
          label: chosen.isEmpty ? tr('Tout sélectionner', 'Select all') : count(chosen.length, tr('sélectionnée', 'selected'), tr('sélectionnées', 'selected')),
          tip: tr('Maj + clic coche toutes les lignes jusqu’à la précédente', 'Shift + click ticks every row since the last one'),
          onTap: rows.isEmpty && chosen.isEmpty ? null : full ? onNone : onAll),
      if (chosen.isNotEmpty) ...[
        MenuBtn(icon: Icons.add, label: tr('Ajouter', 'Add'), items: [
          (tr('Une source', 'A source'), () => citeMany(context, st, chosen)),
          (tr('Une recherche à mener', 'A search to do'), () => editResearch(context, st, chosen.first, null, chosen)),
          (tr('Une profession', 'An occupation'), () => addJob(context, st, chosen)),
        ]),
        if (alive.isNotEmpty) Btn(label: tr('+  Décédés sans date (${alive.length})', '+  Deceased, undated (${alive.length})'), onTap: () => _dead(context, alive)),
        if (chosen.length == 2) Btn(icon: Icons.compare_arrows, label: tr('Comparer', 'Compare'), tip: tr('Les deux fiches côte à côte, avec leur parenté', 'Both records side by side, with their relationship'), onTap: () => showPair(context, st, chosen[0], chosen[1])),
        Btn(icon: Icons.ios_share, label: tr('Exporter', 'Export'), onTap: () => showDialog<void>(context: context, builder: (_) => _Export(st, chosen))),
        Btn(icon: Icons.close, tip: tr('Tout désélectionner', 'Clear selection'), onTap: onNone),
        if (away > 0) Text(tr('dont $away hors de la liste affichée', 'including $away not shown in the list'), style: small.copyWith(color: C.redSoft)),
      ],
    ]);
  }

  /// Marquer décédé quelqu'un de vivant le rendrait public : on prévient.
  Future<void> _dead(BuildContext context, List<Person> who) async {
    final maybe = who.where((p) => p.maybeLiving).length;
    if (maybe > 0) {
      final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text(tr('Noter ${count(who.length, 'décès', 'décès')} sans date ?', 'Record ${count(who.length, 'death', 'deaths')} without a date?')),
                  content: SizedBox(
                      width: 440,
                      child: Text(tr('${count(maybe, 'personne est peut-être encore en vie', 'personnes sont peut-être encore en vie')}. Une fois notées décédées, elles ne seront plus masquées dans les exports.',
                          '${count(maybe, 'person may still be living', 'people may still be living')}. Once recorded as deceased, they will no longer be hidden in exports.'))),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Annuler', 'Cancel'))),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Noter les décès', 'Record the deaths'))),
                  ]));
      if (ok != true || !context.mounted) return;
    }
    markDead(context, st, who);
  }
}

class _Export extends StatefulWidget {
  final AppState st;
  final List<Person> who;
  const _Export(this.st, this.who);
  @override
  State<_Export> createState() => _ExportState();
}

class _ExportState extends State<_Export> {
  late final int living = widget.who.where((p) => p.maybeLiving).length;
  bool hide = true;
  String? message;

  Future<void> _save(bool table) async {
    final ext = table ? 'csv' : 'ged', st = widget.st;
    final loc = await getSaveLocation(suggestedName: '${tr('Sélection', 'Selection')}.$ext', acceptedTypeGroups: [XTypeGroup(label: ext.toUpperCase(), extensions: [ext])]);
    if (loc == null) return;
    final path = loc.path.toLowerCase().endsWith('.$ext') ? loc.path : '${loc.path}.$ext';
    try {
      if (st.owns(path)) throw FileSystemException(tr('Choisissez un autre nom que celui de l’arbre ouvert', 'Choose another name than the open tree'));
      if (table) {
        await writeSafely(path, await writeReport(peopleTable(widget.who, st.sosa, hideLiving: hide), ReportFormat.csv));
      } else {
        await AppState.writeTree(partialTree(st.tree, widget.who.toSet(), hide ? {for (final p in widget.who) if (p.maybeLiving) p} : {}), path);
      }
      message = tr('Enregistré : $path', 'Saved: $path');
    } on FileSystemException catch (e) {
      message = tr('Export impossible : ${e.message}', 'Could not export: ${e.message}');
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(tr('Exporter ${count(widget.who.length, 'personne', 'personnes')}', 'Export ${count(widget.who.length, 'person', 'people')}')),
          content: SizedBox(
              width: 480,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Le tableur contient une ligne par personne. Le GEDCOM garde les fiches entières et les liens entre les personnes choisies.',
                    'The spreadsheet has one row per person. The GEDCOM keeps full records and the links between the chosen people.')),
                if (living > 0) ...[
                  const SizedBox(height: 14),
                  Btn(icon: hide ? Icons.check : null, label: tr('Masquer les personnes en vie ($living)', 'Hide living people ($living)'), on: hide, onTap: () => setState(() => hide = !hide)),
                ],
                const SizedBox(height: 18),
                Wrap(spacing: 9, children: [
                  FilledButton(onPressed: () => _save(true), child: Text(tr('Tableur (CSV)', 'Spreadsheet (CSV)'))),
                  FilledButton(onPressed: () => _save(false), child: const Text('GEDCOM')),
                ]),
                if (message != null) Padding(padding: const EdgeInsets.only(top: 14), child: Semantics(liveRegion: true, child: Text(message!, style: small))),
              ])),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close')))]);
}
