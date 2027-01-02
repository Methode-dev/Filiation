/// Conditions avancées et filtres enregistrés. Rien n'en paraît dans l'onglet
/// Filtrer tant qu'on ne s'en sert pas, hormis une ligne sous les critères.
library;

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/conditions.dart';
import 'guide.dart';
import 'forms.dart';
import 'person_card.dart' show MenuBtn;
import 'state.dart';
import 'theme.dart';

Future<void> showConditions(BuildContext context, AppState st) => showDialog<void>(context: context, builder: (_) => HelpTopic('filtrer', child: _Editor(st)));

/// Rappel des conditions en place, commun à l'onglet Filtrer et aux chiffres.
class ConditionsLine extends StatelessWidget {
  final AppState st;
  const ConditionsLine(this.st, {super.key});
  @override
  Widget build(BuildContext context) => st.filter.more.isEmpty
      ? const SizedBox()
      : Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
          decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
          child: Row(children: [
            Expanded(child: Text(st.filter.more.text, style: strong)),
            Btn(icon: Icons.edit_outlined, tip: tr('Modifier les conditions', 'Edit the conditions'), onTap: () => showConditions(context, st)),
            Btn(icon: Icons.close, tip: tr('Retirer ces conditions', 'Remove these conditions'), onTap: () => st.setConditions(Conditions())),
          ]));
}

/// Sous les critères : conditions avancées, puis les filtres gardés s'il y en a.
class SavedFilters extends StatelessWidget {
  final AppState st;
  const SavedFilters(this.st, {super.key});

  Future<void> _save(BuildContext context) {
    final name = TextEditingController(text: st.filterText);
    return showForm(context, topic: 'filtrer', title: tr('Enregistrer ce filtre', 'Save this filter'), watch: name, children: [
      field(name, tr('Nom du filtre', 'Filter name'), focus: true),
      const SizedBox(height: 8),
      ListenableBuilder(
          listenable: name,
          builder: (_, __) => Text(
              st.savedFilters.any((f) => f.$1 == name.text.trim()) ? tr('Un filtre porte déjà ce nom : il sera remplacé.', 'A filter already has this name: it will be replaced.') : tr('Il sera proposé chaque fois que vous ouvrirez cet arbre.', 'It will be offered whenever you open this tree.'),
              style: small)),
    ], onSave: () => name.text.trim().isEmpty ? null : () => st.saveFilter(name.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final saved = st.savedFilters;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (st.filter.more.isEmpty)
        TextButton.icon(
            style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: C.dim),
            onPressed: () => showConditions(context, st),
            icon: const Icon(Icons.rule, size: 18),
            label: Text(tr('Conditions avancées (ou, sauf…)', 'Advanced conditions (or, except…)'))),
      if (!st.filter.isEmpty) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 7, runSpacing: 7, children: [
          Btn(icon: Icons.close, label: tr('Effacer les critères', 'Clear criteria'), onTap: st.clearFilter),
          Btn(icon: Icons.bookmark_add_outlined, label: tr('Enregistrer', 'Save'), tip: tr('Garder ce filtre sous un nom', 'Keep this filter under a name'), onTap: () => _save(context)),
        ]),
      ],
      if (saved.isNotEmpty) ...[
        Section(tr('Filtres enregistrés', 'Saved filters')),
        for (final (name, json) in saved)
          RowTap(
              onTap: () {
                if (!st.applySaved(json)) {
                  ScaffoldMessenger.of(context)
                    ..clearSnackBars()
                    ..showSnackBar(SnackBar(content: Text(tr('La lignée de ce filtre n’existe pas autour de la personne centrale actuelle.', 'The line in this filter does not exist around the current central person.'))));
                }
              },
              child: Row(children: [
                Icon(Icons.bookmark_outline, size: 18, color: C.dim),
                const SizedBox(width: 9),
                Expanded(child: Text(name, style: strong, maxLines: 2, overflow: TextOverflow.ellipsis)),
                Btn(
                    icon: Icons.close,
                    tip: tr('Supprimer ce filtre enregistré', 'Delete this saved filter'),
                    onTap: () {
                      final before = st.savedFilters;
                      st.keepFilters([for (final f in before) if (f.$1 != name) f]);
                      ScaffoldMessenger.of(context)
                        ..clearSnackBars()
                        ..showSnackBar(SnackBar(content: Text(tr('Filtre « $name » supprimé.', 'Filter “$name” deleted.')), action: SnackBarAction(label: tr('Annuler', 'Undo'), onPressed: () => st.keepFilters(before))));
                    }),
              ])),
      ],
    ]);
  }
}

class _Editor extends StatefulWidget {
  final AppState st;
  const _Editor(this.st);
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final Conditions c = widget.st.filter.more.copy();
  AppState get st => widget.st;

  @override
  void initState() {
    super.initState();
    if (c.all.isEmpty && c.any.isEmpty && c.none.isEmpty) c.all.add(Condition(Field.bornAt));
  }

  List<(String, String)> _choices(Condition x) => x.field == Field.line ? [for (final l in st.lines) (l.head.id, l.head.name)] : x.field.choices;

  Widget _value(Condition x) {
    switch (x.field.entry) {
      case Entry.text:
        return TextFormField(key: ValueKey((x, x.field)), initialValue: x.value, onChanged: (v) => setState(() => x.value = v), decoration: InputDecoration(hintText: x.field == Field.ref ? tr('ID_LAV_005, ou LAV', 'ID_LAV_005, or LAV') : tr('Contient…', 'Contains…')));
      case Entry.years:
        final (a, b) = x.years;
        Widget year(String hint, int? now, String Function(String) write) => Expanded(
            child: TextFormField(
                key: ValueKey((x, x.field, hint)),
                initialValue: '${now ?? ''}',
                keyboardType: TextInputType.number,
                onChanged: (v) => setState(() => x.value = write(v.replaceAll(RegExp(r'\D'), ''))),
                decoration: InputDecoration(hintText: hint)));
        return Row(children: [
          year(tr('de', 'from'), a, (v) => '$v-${x.years.$2 ?? ''}'), const SizedBox(width: 8), //
          year(tr('à', 'to'), b, (v) => '${x.years.$1 ?? ''}-$v'),
        ]);
      case Entry.choice:
        final l = _choices(x), now = l.where((o) => o.$1 == x.value).firstOrNull?.$2 ?? x.shown;
        return Align(
            alignment: Alignment.centerLeft,
            child: MenuBtn(icon: Icons.expand_more, label: now ?? tr('Choisir', 'Choose'), items: [
              for (final (k, t) in l)
                (t, () => setState(() {
                      x.value = k;
                      x.shown = x.field == Field.line ? t : null;
                    }))
            ]));
    }
  }

  Widget _group(String title, List<Condition> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 16, bottom: 6), child: Text(title, style: h3)),
        for (final x in l)
          Padding(
              key: ObjectKey(x),
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                SizedBox(
                    width: 218,
                    child: Align(
                        alignment: Alignment.centerLeft,
                        child: MenuBtn(icon: Icons.expand_more, label: x.field.label, items: [
                          for (final f in Field.values)
                            if (f != Field.line || st.lines.length > 1)
                              (f.label, () => setState(() {
                                    if (f.entry != x.field.entry || f.entry == Entry.choice) x.value = '';
                                    x.field = f;
                                    x.shown = null;
                                  }))
                        ]))),
                const SizedBox(width: 10),
                Expanded(child: _value(x)),
                const SizedBox(width: 8),
                Btn(icon: Icons.close, tip: tr('Retirer', 'Remove'), onTap: () => setState(() => l.remove(x))),
              ])),
        Btn(icon: Icons.add, label: tr('Condition', 'Condition'), onTap: () => setState(() => l.add(Condition(Field.bornAt)))),
      ]);

  @override
  Widget build(BuildContext context) {
    final n = st.countWith(c);
    return AlertDialog(
        title: Text(tr('Conditions avancées', 'Advanced conditions')),
        content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Elles s’ajoutent aux critères de l’onglet Filtrer.', 'They add to the criteria in the Filter tab.'), style: small),
              _group(tr('Toutes ces conditions', 'All of these'), c.all),
              _group(tr('Et au moins une de celles-ci', 'And at least one of these'), c.any),
              _group(tr('Mais aucune de celles-ci', 'But none of these'), c.none),
              const SizedBox(height: 16),
              Semantics(liveRegion: true, child: Text(count(n, tr('personne correspond', 'person matches'), tr('personnes correspondent', 'people match')), style: strong)),
            ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Annuler', 'Cancel'))),
          FilledButton(
              onPressed: () {
                Navigator.pop(context);
                st.setConditions(c.tidy());
              },
              child: Text(tr('Appliquer', 'Apply'))),
        ]);
  }
}
