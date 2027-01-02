/// Les copies gardées par Filiation, et le retour à l'une d'elles.
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../gedcom/node.dart';
import '../model/refs.dart' show isPersonRef;
import '../model/tree.dart';
import 'guide.dart';
import 'state.dart';
import 'theme.dart';

Future<void> showBackups(BuildContext context, AppState st) async {
  await st.flush();
  if (context.mounted) await showDialog<void>(context: context, builder: (_) => HelpTopic('sauvegardes', child: _Backups(st)));
}

/// Fiches absentes de la copie, fiches qu'elle seule contient, fiches changées.
({int lost, int back, int changed}) backupGap(FamilyTree now, FamilyTree old) {
  // La référence ajoutée par Filiation n'est pas un changement de la fiche.
  String text(Rec r) => writeGedcom([GedNode(r.node.tag, xref: r.id, value: r.node.value, children: [for (final c in r.node.children) if (c.tag != 'REFN' || !isPersonRef(c.value)) c])]);
  final a = {...now.persons, ...now.families}, b = {...old.persons, ...old.families};
  return (
    lost: now.persons.keys.where((k) => !old.persons.containsKey(k)).length,
    back: old.persons.keys.where((k) => !now.persons.containsKey(k)).length,
    changed: a.keys.where((k) => b.containsKey(k) && text(a[k]!) != text(b[k]!)).length,
  );
}

class _Backups extends StatefulWidget {
  final AppState st;
  const _Backups(this.st);
  @override
  State<_Backups> createState() => _BackupsState();
}

class _BackupsState extends State<_Backups> {
  late final List<(DateTime, File)> all = widget.st.backups;
  File? chosen;
  FamilyTree? old;
  String? error;

  Future<void> _read(File f) async {
    setState(() {
      chosen = f;
      old = error = null;
    });
    try {
      final t = await widget.st.readBackup(f);
      if (mounted && chosen == f) setState(() => old = t);
    } on GedcomFormatException catch (e) {
      if (mounted && chosen == f) setState(() => error = e.message);
    } on FileSystemException {
      if (mounted && chosen == f) setState(() => error = tr('Cette copie ne peut pas être lue.', 'This copy cannot be read.'));
    }
  }

  static String _when(DateTime d) {
    final day = DateTime(d.year, d.month, d.day), now = DateTime.now(), n = DateTime(now.year, now.month, now.day).difference(day).inHours / 24;
    final time = '${d.hour}${isFrench ? ' h ' : ':'}${'${d.minute}'.padLeft(2, '0')}';
    const fr = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];
    const en = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    final date = n.round() == 0 ? tr('Aujourd’hui', 'Today') : n.round() == 1 ? tr('Hier', 'Yesterday') : tr('${d.day} ${fr[d.month - 1]} ${d.year}', '${d.day} ${en[d.month - 1]} ${d.year}');
    return tr('$date à $time', '$date at $time');
  }

  String _gap(FamilyTree t) {
    final g = backupGap(widget.st.tree, t);
    if (g == (lost: 0, back: 0, changed: 0)) return tr('Cette copie a les mêmes personnes et les mêmes couples que l’arbre actuel.', 'This copy has the same people and couples as the current tree.');
    return [
      if (g.lost > 0) tr(count(g.lost, 'personne ajoutée depuis disparaîtrait', 'personnes ajoutées depuis disparaîtraient'), '${count(g.lost, 'person', 'people')} added since would go'),
      if (g.back > 0) tr(count(g.back, 'personne supprimée depuis reviendrait', 'personnes supprimées depuis reviendraient'), '${count(g.back, 'person', 'people')} deleted since would return'),
      if (g.changed > 0) tr(count(g.changed, 'fiche retrouverait son ancien contenu', 'fiches retrouveraient leur ancien contenu'), '${count(g.changed, 'record', 'records')} would revert'),
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(tr('Revenir à une sauvegarde', 'Go back to a backup')),
          content: SizedBox(
              width: 520,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                    all.isEmpty
                        ? tr('Aucune copie pour le moment. Filiation en fait une avant la première modification de chaque séance.', 'No copies yet. Filiation makes one before the first change of each session.')
                        : tr('Filiation copie votre arbre avant la première modification de chaque séance. Choisissez une copie pour voir ce qui changerait.', 'Filiation copies your tree before the first change of each session. Choose a copy to see what would change.'),
                    style: small),
                const SizedBox(height: 12),
                if (all.isNotEmpty)
                  Flexible(
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 300),
                          child: ListView(shrinkWrap: true, children: [
                            for (final (d, f) in all)
                              RowTap(
                                  on: chosen == f,
                                  onTap: () => _read(f),
                                  child: Row(children: [
                                    Icon(chosen == f ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 19, color: chosen == f ? C.red : C.dim),
                                    const SizedBox(width: 10),
                                    Expanded(child: Text(_when(d), style: strong)),
                                  ])),
                          ]))),
                if (chosen != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Semantics(
                          liveRegion: true,
                          child: Text(error ?? (old == null ? tr('Lecture de la copie…', 'Reading the copy…') : _gap(old!)), style: strong.copyWith(height: 1.45, color: error == null ? null : C.redSoft)))),
                if (old != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('L’arbre actuel sera d’abord copié ici, et Ctrl+Z annule le retour. Les fichiers médias ne changent pas.', 'The current tree is copied here first, and Ctrl+Z undoes this. Media files do not change.').replaceAll('Ctrl+Z', Platform.isMacOS ? '⌘Z' : 'Ctrl+Z'), style: small)),
              ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Annuler', 'Cancel'))),
            FilledButton(
                onPressed: old == null
                    ? null
                    : () {
                        final bar = ScaffoldMessenger.of(context), st = widget.st;
                        Navigator.pop(context);
                        st.restore(old!);
                        bar
                          ..clearSnackBars()
                          ..showSnackBar(SnackBar(content: Text(tr('L’arbre a repris la version choisie.', 'The tree is back to the chosen version.')), action: SnackBarAction(label: tr('Annuler', 'Undo'), onPressed: st.undo)));
                      },
                child: Text(tr('Revenir à cette version', 'Go back to this version'))),
          ]);
}
