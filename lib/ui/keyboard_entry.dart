/// Saisir une famille sans la souris : une lettre choisit qui ajouter, et la
/// fiche créée devient le point de départ de la suivante.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n.dart';
import '../model/tree.dart';
import 'event_picker.dart' show addEvent;
import 'forms.dart';
import 'guide.dart';
import 'state.dart';
import 'theme.dart';

enum _Do { father, mother, partner, child, sibling, event, source, edit, back }

/// La lettre, selon la langue : le début du mot quand il est libre.
String _letter(_Do d) => switch (d) {
      _Do.father => tr('P', 'F'),
      _Do.mother => 'M',
      _Do.partner => tr('C', 'P'),
      _Do.child => tr('E', 'C'),
      _Do.sibling => tr('F', 'S'),
      _Do.event => tr('V', 'L'),
      _Do.source => tr('S', 'O'),
      _Do.edit => tr('I', 'E'),
      _Do.back => tr('R', 'B'),
    };

/// Reste ouvert d'une fiche à l'autre, jusqu'à Échap.
Future<void> enterFamily(BuildContext context, AppState st, Person start) async {
  if (refuses(st)) return;
  var id = start.id;
  String? from;
  while (context.mounted) {
    final p = st.tree.persons[id], back = st.tree.persons[from];
    if (p == null) return;
    st.select(p);
    final d = await showDialog<_Do>(context: context, builder: (_) => HelpTopic('clavier', child: _Around(p, back)));
    if (d == null || !context.mounted) return;
    void go(String to) {
      from = id;
      id = to;
    }

    Future<void> add(Relative r) async {
      final q = await addRelative(context, st, p, r);
      if (q != null) go(q.id);
    }

    switch (d) {
      case _Do.father:
        p.father == null ? await add(Relative.father) : go(p.father!.id);
      case _Do.mother:
        p.mother == null ? await add(Relative.mother) : go(p.mother!.id);
      case _Do.partner:
        await add(Relative.partner);
      case _Do.child:
        await add(Relative.child);
      case _Do.sibling:
        await add(Relative.sibling);
      case _Do.event:
        await addEvent(context, st, p);
      case _Do.source:
        await citeSource(context, st, p);
      case _Do.edit:
        await editPerson(context, st, p);
      case _Do.back:
        if (back != null) go(back.id);
    }
  }
}

class _Around extends StatelessWidget {
  final Person p;
  final Person? back;
  const _Around(this.p, this.back);

  @override
  Widget build(BuildContext context) {
    String known(String what, Person q) => tr('$what : ${q.name}', '$what: ${q.name}');
    final f = p.father, m = p.mother;
    final family = [
      (_Do.father, f == null ? tr('Ajouter le père', 'Add the father') : known(tr('Aller au père', 'Go to the father'), f)),
      (_Do.mother, m == null ? tr('Ajouter la mère', 'Add the mother') : known(tr('Aller à la mère', 'Go to the mother'), m)),
      (_Do.partner, tr('Ajouter un conjoint', 'Add a partner')),
      (_Do.child, tr('Ajouter un enfant', 'Add a child')),
      (_Do.sibling, tr('Ajouter un frère ou une sœur', 'Add a sibling')),
    ];
    final own = [
      (_Do.event, tr('Ajouter une étape de vie', 'Add a life event')),
      (_Do.source, tr('Citer une source', 'Cite a source')),
      (_Do.edit, tr('Modifier la fiche', 'Edit person')),
      if (back != null) (_Do.back, tr('Revenir à ${back!.name}', 'Back to ${back!.name}')),
    ];
    final all = [...family, ...own];
    Widget line((_Do, String) l, {bool first = false}) => InkWell(
        autofocus: first,
        borderRadius: BorderRadius.circular(5),
        focusColor: C.lift,
        onTap: () => Navigator.pop(context, l.$1),
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(children: [
              KeyCap(_letter(l.$1)),
              const SizedBox(width: 13),
              Expanded(child: Text(l.$2)),
            ])));
    return Focus(
        skipTraversal: true,
        canRequestFocus: false,
        onKeyEvent: (_, e) {
          final h = HardwareKeyboard.instance;
          if (e is! KeyDownEvent || h.isControlPressed || h.isMetaPressed || h.isAltPressed) return KeyEventResult.ignored;
          final hit = all.where((l) => e.logicalKey.keyLabel.toUpperCase() == _letter(l.$1)).firstOrNull;
          if (hit == null) return KeyEventResult.ignored;
          Navigator.pop(context, hit.$1);
          return KeyEventResult.handled;
        },
        child: AlertDialog(
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name),
              if (p.vitals.isNotEmpty) Text(p.vitals, style: small),
            ]),
            content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final l in family) line(l, first: l == family.first),
                  const Divider(height: 18),
                  for (final l in own) line(l),
                ]))),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Terminer', 'Done')))]));
  }
}

/// Une touche, dessinée comme sur un clavier.
class KeyCap extends StatelessWidget {
  final String label;
  const KeyCap(this.label, {super.key});
  @override
  Widget build(BuildContext context) => Container(
      constraints: const BoxConstraints(minWidth: 28),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(5), border: Border(bottom: BorderSide(color: C.line, width: 2))),
      child: Text(label, textAlign: TextAlign.center, style: strong));
}
