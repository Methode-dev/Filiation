import 'package:flutter/material.dart';

import '../gedcom/date.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import '../model/tree.dart';
import '../model/witness.dart';
import 'person_card.dart' show MenuBtn;
import 'state.dart';
import 'theme.dart';

Future<bool?> showForm(BuildContext context, {required String title, required List<Widget> children, required VoidCallback? Function() onSave, Listenable? watch, List<Widget> extra = const [], double width = 520, String? saveLabel}) =>
    showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(title),
              content: SizedBox(
                  width: width,
                  child: SingleChildScrollView(
                      child: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children)))),
              actions: [
                ...extra,
                TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Annuler', 'Cancel'))),
                ListenableBuilder(
                    listenable: watch ?? ValueNotifier(0),
                    builder: (_, __) {
                      final save = onSave();
                      return FilledButton(
                          onPressed: save == null
                              ? null
                              : () {
                                  Navigator.pop(ctx, true);
                                  save();
                                },
                          child: Text(saveLabel ?? tr('Enregistrer', 'Save')));
                    }),
              ],
            ));

const gapH = SizedBox(height: 14);

class DateField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  const DateField(this.controller, this.label, {super.key});
  @override
  State<DateField> createState() => _DateFieldState();
}

class _DateFieldState extends State<DateField> {
  @override
  Widget build(BuildContext context) {
    final t = widget.controller.text.trim();
    final d = GedDate.fromInput(t);
    return TextField(
        controller: widget.controller,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
            labelText: widget.label,
            hintText: tr('12 mars 1874, vers 1850, 3 brumaire an XII', '12 March 1874, about 1850, before 1900'),
            helperText: t.isEmpty ? ' ' : (d == null ? tr('Date non comprise, elle sera gardée telle quelle', 'Not a date we understand, it will be kept as typed') : d.label)));
  }
}

/// Ce qui sera écrit dans le fichier pour une saisie donnée.
String dateValue(String input) {
  final t = input.trim();
  if (t.isEmpty) return '';
  return GedDate.fromInput(t)?.gedcom ?? '(${t.replaceAll(RegExp(r'^\(|\)$'), '')})';
}

String editableDate(GedDate? d) {
  if (d == null) return '';
  // La conversion grégorienne affichée ne doit pas revenir dans le champ.
  final s = d.label.replaceAll(RegExp(r' \(\d.*?\)'), '');
  return GedDate.fromInput(s)?.gedcom == d.gedcom ? s : d.raw;
}

class PlaceField extends StatelessWidget {
  final AppState st;
  final TextEditingController controller;
  final String label;
  const PlaceField(this.st, this.controller, this.label, {super.key});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (_, box) => Autocomplete<String>(
            initialValue: controller.value,
            optionsBuilder: (v) {
              final q = fold(v.text.trim());
              if (q.length < 2) return const [];
              final mine = st.tree.placeCounts.entries.where((e) => fold(e.key).contains(q)).toList()
                ..sort((a, b) => b.value.compareTo(a.value));
              final towns = st.gazetteer?.suggest(v.text) ?? const [];
              return {
                for (final e in mine.take(5)) e.key,
                for (final t in towns) t.area.isEmpty ? '${t.name}, ${t.country}' : '${t.name}, ${t.area}',
              }.where((o) => o != v.text).take(8);
            },
            onSelected: (s) => controller.text = s,
            fieldViewBuilder: (_, c, focus, submit) => TextField(
                controller: c, focusNode: focus, onChanged: (s) => controller.text = s, onSubmitted: (_) => submit(), //
                decoration: InputDecoration(labelText: label)),
            optionsViewBuilder: (_, pick, options) => OptionList(width: box.maxWidth, options: options.toList(), onPick: pick),
          ));
}

class OptionList extends StatelessWidget {
  final double width;
  final List<String> options;
  final void Function(String) onPick;
  const OptionList({super.key, required this.width, required this.options, required this.onPick});
  @override
  Widget build(BuildContext context) => Align(
      alignment: Alignment.topLeft,
      child: Material(
          color: C.wool,
          elevation: 10,
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
              width: width,
              child: ListView(padding: const EdgeInsets.all(5), shrinkWrap: true, children: [
                for (var i = 0; i < options.length; i++)
                  Builder(
                      builder: (ctx) => InkWell(
                          onTap: () => onPick(options[i]),
                          child: Container(
                              color: AutocompleteHighlightedOption.of(ctx) == i ? C.deep.withValues(alpha: .13) : null,
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                              child: Text(options[i], style: TextStyle(color: C.deep, fontWeight: FontWeight.w600)))))
              ]))));
}

class SexField extends StatelessWidget {
  final ValueNotifier<String> sex;
  const SexField(this.sex, {super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: sex,
      builder: (_, v, __) => Wrap(spacing: 7, runSpacing: 7, children: [
            for (final (k, l) in [('F', tr('Femme', 'Female')), ('M', tr('Homme', 'Male')), ('U', tr('Non précisé', 'Not given'))])
              Semantics(selected: v == k, child: Btn(label: l, on: v == k, onTap: () => sex.value = k))
          ]));
}

Widget field(TextEditingController c, String label, {int lines = 1, bool focus = false}) => TextField(
    controller: c, autofocus: focus, minLines: lines, maxLines: lines == 1 ? 1 : lines + 4, decoration: InputDecoration(labelText: label, alignLabelWithHint: true));

void _setNote(GedNode r, String text) {
  final own = r.all('NOTE').where((n) => n.pointer == null).toList();
  final v = text.trim();
  if (own.map((n) => n.value).join('\n').trim() == v) return;
  for (final n in own.skip(1)) {
    r.children.remove(n);
  }
  if (own.isEmpty) {
    if (v.isNotEmpty) r.add('NOTE', v);
  } else if (v.isEmpty) {
    r.children.remove(own.first);
  } else {
    own.first.value = v;
  }
}

void _setPlace(GedNode e, String place) {
  final old = e.child('PLAC');
  if (old?.value.trim() == place.trim()) return;
  // De vieilles coordonnées ne valent plus pour un autre lieu.
  old?.children.removeWhere((c) => c.tag == 'MAP');
  e.setText('PLAC', place);
}

void _setFact(GedNode owner, String tag, String date, String place) {
  var n = owner.child(tag);
  if (n == null) {
    if (date.trim().isEmpty && place.trim().isEmpty) return;
    n = owner.add(tag);
  }
  if (date.trim() != editableDate(GedDate.parse(n.text('DATE')))) n.setText('DATE', dateValue(date));
  _setPlace(n, place);
  if (n.children.isEmpty) {
    n.value = tag == 'DEAT' ? 'Y' : n.value;
    if (n.value.isEmpty) owner.children.remove(n);
  } else if (n.value == 'Y') {
    n.value = '';
  }
}

class _PersonFields {
  final given = TextEditingController(), surname = TextEditingController(), note = TextEditingController();
  final bd = TextEditingController(), bp = TextEditingController(), dd = TextEditingController(), dp = TextEditingController();
  final sex = ValueNotifier('U');

  void fill(Person p) {
    given.text = p.given;
    surname.text = p.surname;
    sex.value = p.sex == 'F' || p.sex == 'M' ? p.sex : 'U';
    bd.text = editableDate(p.birth?.date);
    bp.text = p.birth?.place ?? '';
    dd.text = editableDate(p.death?.date);
    dp.text = p.death?.place ?? '';
    note.text = p.node.all('NOTE').where((n) => n.pointer == null).map((n) => n.value).join('\n');
  }

  Listenable get names => Listenable.merge([given, surname]);
  bool get named => given.text.trim().isNotEmpty || surname.text.trim().isNotEmpty;

  void apply(TreeEdit e, String id) {
    final r = e.rec(id);
    if (sex.value != 'U' || r.child('SEX') != null) r.setText('SEX', sex.value);
    _setFact(r, 'BIRT', bd.text, bp.text);
    _setFact(r, 'DEAT', dd.text, dp.text);
    _setNote(r, note.text);
  }

  List<Widget> build(AppState st, {bool withNote = false, bool focus = true}) => [
        Row(children: [
          Expanded(child: field(given, tr('Prénoms', 'Given names'), focus: focus)),
          const SizedBox(width: 12),
          Expanded(child: field(surname, tr('Nom de naissance', 'Birth surname'))),
        ]),
        gapH,
        SexField(sex),
        gapH,
        DateField(bd, tr('Date de naissance', 'Birth date')),
        const SizedBox(height: 6),
        PlaceField(st, bp, tr('Lieu de naissance', 'Birthplace')),
        gapH,
        DateField(dd, tr('Date de décès', 'Death date')),
        const SizedBox(height: 6),
        PlaceField(st, dp, tr('Lieu de décès', 'Place of death')),
        if (withNote) ...[gapH, field(note, tr('Notes', 'Notes'), lines: 3)],
      ];
}

Future<void> editPerson(BuildContext context, AppState st, Person p) {
  final f = _PersonFields()..fill(p);
  return showForm(context, title: tr('Modifier la fiche', 'Edit person'), watch: f.names, children: f.build(st, withNote: true), onSave: () => !f.named
      ? null
      : () => st.edit(tr('Fiche de ${p.name}', 'Edited ${p.name}'), (e) {
            if (f.given.text.trim() != p.given || f.surname.text.trim() != p.surname) e.rename(p.id, f.given.text, f.surname.text);
            f.apply(e, p.id);
          }));
}

enum Relative { father, mother, partner, child, sibling }

Future<void> addRelative(BuildContext context, AppState st, Person p, Relative kind) async {
  final f = _PersonFields();
  final existing = ValueNotifier<Person?>(null);
  final family = ValueNotifier<String?>(p.families.firstOrNull?.id);
  f.surname.text = switch (kind) {
    Relative.father || Relative.sibling => p.surname,
    Relative.child => (p.isFemale ? p.families.firstOrNull?.husband?.surname : p.surname) ?? p.surname,
    _ => ''
  };
  f.sex.value = switch (kind) {
    Relative.father => 'M',
    Relative.mother => 'F',
    Relative.partner => p.isMale ? 'F' : p.isFemale ? 'M' : 'U',
    _ => 'U'
  };
  final title = switch (kind) {
    Relative.father => tr('Père de ${p.firstName}', 'Father of ${p.firstName}'),
    Relative.mother => tr('Mère de ${p.firstName}', 'Mother of ${p.firstName}'),
    Relative.partner => tr('Conjoint de ${p.firstName}', 'Partner of ${p.firstName}'),
    Relative.child => tr('Enfant de ${p.firstName}', 'Child of ${p.firstName}'),
    Relative.sibling => tr('Frère ou sœur de ${p.firstName}', 'Sibling of ${p.firstName}'),
  };
  String? added;
  final ok = await showForm(context,
      title: title,
      watch: Listenable.merge([f.names, existing]),
      children: [
        ValueListenableBuilder(
            valueListenable: existing,
            builder: (_, who, __) => who != null
                ? RowTap(
                    on: true,
                    onTap: () => existing.value = null,
                    child: Row(children: [
                      SexMark(who.sex),
                      const SizedBox(width: 10),
                      Expanded(child: Text('${who.name}  ${who.span}', style: strong)),
                      Text(tr('Changer', 'Change'), style: small)
                    ]))
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    ...f.build(st),
                    const Divider(height: 34),
                    PersonPicker(st, label: tr('Ou choisir quelqu’un déjà dans l’arbre', 'Or pick someone already in the tree'), onPick: (q) => existing.value = q, exclude: {p}),
                  ])),
        if (kind == Relative.child && p.families.length > 1) ...[
          gapH,
          ValueListenableBuilder(
              valueListenable: family,
              builder: (_, v, __) => Wrap(spacing: 7, runSpacing: 7, children: [
                    for (final x in p.families)
                      Btn(label: tr('Avec ${x.other(p)?.name ?? 'personne connue'}', 'With ${x.other(p)?.name ?? 'nobody known'}'), on: v == x.id, onTap: () => family.value = x.id)
                  ]))
        ],
      ],
      onSave: () => existing.value == null && !f.named
          ? null
          : () => st.edit(title, (e) {
                var id = existing.value?.id;
                if (id == null) {
                  id = e.person(given: f.given.text, surname: f.surname.text, sex: f.sex.value);
                  f.apply(e, id);
                }
                added = id;
                switch (kind) {
                  case Relative.father || Relative.mother:
                    e.addParent(p.id, id);
                  case Relative.partner:
                    e.addPartner(p.id, id);
                  case Relative.child:
                    e.addChild(p.id, id, family.value);
                  case Relative.sibling:
                    e.addSibling(p.id, id);
                }
              }));
  if (ok == true && added != null) st.select(st.tree.persons[added]);
}

/// Première personne d'un nouvel arbre.
Future<void Function(TreeEdit)?> firstPerson(BuildContext context, AppState st) async {
  final f = _PersonFields();
  final ok = await showForm(context, title: tr('Commencez par vous', 'Start with yourself'), saveLabel: tr('Créer l’arbre', 'Create tree'), watch: f.names, children: [
    Text(tr('Ou par la personne dont vous cherchez les ancêtres.', 'Or with the person whose ancestors you are looking for.'), style: small),
    gapH,
    Row(children: [
      Expanded(child: field(f.given, tr('Prénoms', 'Given names'), focus: true)),
      const SizedBox(width: 12),
      Expanded(child: field(f.surname, tr('Nom de naissance', 'Birth surname'))),
    ]),
    gapH,
    SexField(f.sex),
    gapH,
    DateField(f.bd, tr('Date de naissance', 'Birth date')),
  ], onSave: () => f.named ? () {} : null);
  if (ok != true) return null;
  return (e) => f.apply(e, e.person(given: f.given.text, surname: f.surname.text, sex: f.sex.value));
}

class PersonPicker extends StatelessWidget {
  final AppState st;
  final String label;
  final void Function(Person) onPick;
  final Set<Person> exclude;
  final bool autofocus;
  const PersonPicker(this.st, {super.key, required this.label, required this.onPick, this.exclude = const {}, this.autofocus = false});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (_, box) => Autocomplete<Person>(
            displayStringForOption: (p) => p.name,
            optionsBuilder: (v) => v.text.trim().isEmpty ? const [] : st.index.find(v.text).where((p) => !exclude.contains(p)).take(8),
            onSelected: onPick,
            fieldViewBuilder: (_, c, focus, submit) => TextField(
                controller: c, focusNode: focus, autofocus: autofocus, onSubmitted: (_) => submit(), decoration: InputDecoration(labelText: label)),
            optionsViewBuilder: (_, pick, options) {
              final l = options.toList();
              final names = [for (final p in l) '${p.name}  ${p.span}'];
              return OptionList(width: box.maxWidth, options: names, onPick: (s) => pick(l[names.indexOf(s)]));
            },
          ));
}

// --------------------------------------------------------------------- faits

class _Cite {
  final GedNode? node; // ligne d'origine, pour garder ce qu'elle porte de plus
  String? sourceId;
  final title = TextEditingController();
  final page = TextEditingController();
  _Cite(this.node);
}

class CiteEditor extends StatefulWidget {
  final AppState st;
  final List<_Cite> list;
  const CiteEditor(this.st, this.list, {super.key});
  @override
  State<CiteEditor> createState() => _CiteEditorState();
}

class _CiteEditorState extends State<CiteEditor> {
  @override
  Widget build(BuildContext context) {
    final sources = widget.st.tree.sources.values.toList()..sort((a, b) => fold(a.title).compareTo(fold(b.title)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final c in widget.list)
        Container(
            key: ObjectKey(c),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
            child: Column(children: [
              Row(children: [
                Expanded(
                    child: LayoutBuilder(
                        builder: (_, box) => Autocomplete<String>(
                              initialValue: c.title.value,
                              optionsBuilder: (v) => sources.map((s) => s.title).where((t) => fold(t).contains(fold(v.text)) && t != v.text).take(8),
                              onSelected: (s) => c.title.text = s,
                              fieldViewBuilder: (_, t, f, submit) => TextField(
                                  controller: t, focusNode: f, onChanged: (s) => c.title.text = s, onSubmitted: (_) => submit(),
                                  decoration: InputDecoration(labelText: tr('Source (registre, livre, site…)', 'Source (register, book, website…)'))),
                              optionsViewBuilder: (_, pick, o) => OptionList(width: box.maxWidth, options: o.toList(), onPick: pick),
                            ))),
                const SizedBox(width: 8),
                Btn(icon: Icons.close, tip: tr('Retirer cette source', 'Remove this source'), onTap: () => setState(() => widget.list.remove(c)))
              ]),
              const SizedBox(height: 10),
              field(c.page, tr('Page, vue, cote ou adresse web', 'Page, image, reference or web address')),
            ])),
      Align(
          alignment: Alignment.centerLeft,
          child: Btn(icon: Icons.add, label: tr('Citer une source', 'Cite a source'), onTap: () => setState(() => widget.list.add(_Cite(null))))),
    ]);
  }
}

List<_Cite> _cites(AppState st, Iterable<GedNode> nodes) => [
      for (final n in nodes)
        _Cite(n)
          ..sourceId = n.pointer
          ..title.text = st.tree.sources[n.pointer]?.title ?? (n.pointer == null ? n.value : '')
          ..page.text = n.text('PAGE') ?? ''
    ];

void _writeCites(AppState st, TreeEdit e, GedNode target, List<_Cite> list, Iterable<GedNode> before) {
  final keep = <GedNode>[];
  final originals = before.toList();
  final current = target.all('SOUR').toList();
  for (final c in list) {
    final title = c.title.text.trim();
    if (title.isEmpty && c.page.text.trim().isEmpty) continue;
    final at = c.node == null ? -1 : originals.indexOf(c.node!);
    final node = at < 0 ? GedNode('SOUR') : current[at];
    final same = c.sourceId != null && (st.tree.sources[c.sourceId]?.title ?? '') == title;
    if (!same) {
      final known = st.tree.sources.values.where((s) => s.title == title).firstOrNull?.id;
      if (known != null) {
        node.value = '@$known@';
      } else {
        final id = e.create('SOUR');
        e.rec(id).add('TITL', title.isEmpty ? tr('Source sans titre', 'Untitled source') : title);
        node.value = '@$id@';
      }
    }
    node.setText('PAGE', c.page.text);
    keep.add(node);
  }
  target.children.removeWhere((n) => n.tag == 'SOUR');
  target.children.addAll(keep);
}

// ------------------------------------------------------------------- témoins

class _Present {
  final Witness? before; // ligne d'origine, gardée si rien ne change
  final name = TextEditingController(), other = TextEditingController();
  Person? person;
  Role role;
  _Present(this.role, [this.before]) {
    name.text = before?.name ?? '';
    other.text = before?.roleText ?? '';
    person = before?.person;
  }
}

class WitnessEditor extends StatefulWidget {
  final AppState st;
  final List<_Present> list;
  final List<Role> suggested;
  final Set<Person> exclude;
  const WitnessEditor(this.st, this.list, {super.key, this.suggested = const [Role.witness], this.exclude = const {}});
  @override
  State<WitnessEditor> createState() => _WitnessEditorState();
}

class _WitnessEditorState extends State<WitnessEditor> {
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final w in widget.list)
          Container(
              key: ObjectKey(w),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  MenuBtn(icon: Icons.expand_more, label: w.role.label, tip: tr('Changer le rôle', 'Change the role'), items: [
                    for (final r in Role.values) (r.label, () => setState(() => w.role = r))
                  ]),
                  const Spacer(),
                  Btn(icon: Icons.close, tip: tr('Retirer de l’acte', 'Remove from this record'), onTap: () => setState(() => widget.list.remove(w)))
                ]),
                if (w.role == Role.other) ...[const SizedBox(height: 10), field(w.other, tr('Son rôle dans l’acte', 'Their role in the record'))],
                const SizedBox(height: 10),
                LayoutBuilder(
                    builder: (_, box) => Autocomplete<Person>(
                          initialValue: w.name.value,
                          displayStringForOption: (p) => p.name,
                          optionsBuilder: (v) => v.text.trim().isEmpty || w.person != null ? const [] : widget.st.index.find(v.text).where((p) => !widget.exclude.contains(p)).take(6),
                          onSelected: (p) => setState(() {
                            w.person = p;
                            w.name.text = p.name;
                          }),
                          fieldViewBuilder: (_, t, f, submit) => TextField(
                              controller: t,
                              focusNode: f,
                              autofocus: w.before == null,
                              onChanged: (s) => setState(() {
                                    w.name.text = s;
                                    w.person = null;
                                  }),
                              decoration: InputDecoration(
                                  labelText: tr('Nom', 'Name'),
                                  helperText: w.person != null
                                      ? tr('Relié à sa fiche ${w.person!.span}', 'Linked to their card ${w.person!.span}').trim()
                                      : tr('Choisissez une fiche proposée, ou gardez le nom seul', 'Pick a suggested card, or keep just the name'))),
                          optionsViewBuilder: (_, pick, options) {
                            final l = options.toList();
                            final names = [for (final p in l) '${p.name}  ${p.span}'];
                            return OptionList(width: box.maxWidth, options: names, onPick: (s) => pick(l[names.indexOf(s)]));
                          },
                        )),
              ])),
        Wrap(spacing: 7, runSpacing: 7, children: [
          for (final r in widget.suggested)
            Btn(
                icon: Icons.add,
                label: switch (r) {
                  Role.godfather => tr('Ajouter un parrain', 'Add a godfather'),
                  Role.godmother => tr('Ajouter une marraine', 'Add a godmother'),
                  Role.informant => tr('Ajouter un déclarant', 'Add an informant'),
                  _ => tr('Ajouter un témoin', 'Add a witness'),
                },
                onTap: () => setState(() => widget.list.add(_Present(r))))
        ]),
      ]);
}

List<_Present> _presents(List<Witness> l) => [for (final w in l) _Present(w.role, w)];

/// [origin] : la ligne d'avant la modification, dont [target] est la copie.
void _writePresents(AppState st, GedNode target, List<_Present> list, GedNode? origin) {
  final v7 = isVersion7(st.tree.roots);
  final copies = <GedNode, GedNode>{
    if (origin != null) for (var i = 0; i < origin.children.length; i++) if (isWitness(origin.children[i])) origin.children[i]: target.children[i]
  };
  final kept = {for (final w in list) if (w.name.text.trim().isNotEmpty) w.before?.node};
  // Les liens illisibles ne sont pas montrés, donc jamais retirés ici.
  for (final w in origin == null ? const <Witness>[] : witnessesIn(st.tree, origin)) {
    if (!kept.contains(w.node)) target.children.remove(copies[w.node]);
  }
  for (final w in list) {
    final name = w.name.text.trim(), old = w.before;
    if (name.isEmpty) continue;
    final n = old == null ? target.add('ASSO') : copies[old.node]!;
    if (old == null || old.person != w.person || old.name != name) writeWho(n, id: w.person?.id, name: name, v7: v7);
    if (old == null || old.role != w.role || old.roleText != w.other.text.trim()) writeRole(n, w.role, w.other.text, v7: v7);
  }
}

/// Personnes liées à une fiche sans acte précis, comme certains logiciels les notent.
Future<void> editAssociates(BuildContext context, AppState st, Rec owner) {
  final list = _presents(owner.witnesses());
  return showForm(context, title: tr('Personnes liées', 'Associated people'), children: [WitnessEditor(st, list, exclude: {if (owner is Person) owner})],
      onSave: () => () => st.edit(tr('Personnes liées', 'Associated people'), (e) => _writePresents(st, e.rec(owner.id), list, owner.node)));
}

Future<void> citeSource(BuildContext context, AppState st, Rec owner) {
  final before = owner.node.all('SOUR').toList();
  final list = _cites(st, before);
  if (list.isEmpty) list.add(_Cite(null));
  return showForm(context, title: tr('Sources de la fiche', 'Sources for this person'), children: [CiteEditor(st, list)],
      onSave: () => () => st.edit(tr('Sources', 'Sources'), (e) => _writeCites(st, e, e.rec(owner.id), list, before)));
}

/// [tag] : la nature d'un nouveau fait, choisie avec [addEvent].
Future<void> editEvent(BuildContext context, AppState st, Rec owner, Event? event, {String? tag, String title = ''}) {
  final kind = event?.tag ?? tag ?? 'EVEN';
  final date = TextEditingController(text: editableDate(event?.date)), place = TextEditingController(text: event?.place ?? '');
  final detail = TextEditingController(text: event?.detail ?? ''), type = TextEditingController(text: event?.type ?? title);
  final note = TextEditingController(text: event?.note ?? '');
  final before = event?.node.all('SOUR').toList() ?? <GedNode>[];
  final cites = _cites(st, before);
  final present = _presents(event == null ? const [] : owner.witnesses(event));
  const attended = {
    'BIRT', 'CHR', 'BAPM', 'ADOP', 'CONF', 'FCOM', 'NATU', 'WILL', 'PROB', 'DEAT', 'BURI', 'CREM', 'ENGA', 'MARB', 'MARC', 'MARL', 'MARR', 'ANUL', 'DIV', 'EVEN' //
  };
  const worded = {'OCCU', 'EDUC', 'TITL', 'RELI', 'PROP', 'DSCR', 'NATI', 'FACT', 'EVEN'};
  return showForm(context,
      title: event?.label ?? (kind == 'EVEN' ? tr('Autre événement', 'Other event') : eventLabel(kind)),
      watch: Listenable.merge([detail, type, date, place, note]),
      extra: [
        if (event != null)
          Builder(
              builder: (ctx) => TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    st.edit(tr('Fait supprimé', 'Fact deleted'), (e) => e.rec(owner.id).children.removeAt(event.index));
                  },
                  child: Text(tr('Supprimer', 'Delete'), style: TextStyle(color: C.redSoft)))),
      ],
      children: [
        if (kind == 'EVEN' || kind == 'FACT') ...[field(type, tr('Intitulé', 'Title')), gapH],
        if (worded.contains(kind) || detail.text.isNotEmpty) ...[field(detail, kind == 'OCCU' ? tr('Métier', 'Occupation') : tr('Précision', 'Detail'), focus: event == null && kind != 'EVEN'), gapH],
        DateField(date, tr('Date', 'Date')),
        if (kind == 'DEAT') Text(tr('Sans date ni lieu, la personne est notée décédée.', 'With no date or place, the person is recorded as deceased.'), style: small),
        const SizedBox(height: 6),
        PlaceField(st, place, tr('Lieu', 'Place')),
        gapH,
        field(note, tr('Notes', 'Notes'), lines: 2),
        gapH,
        if (attended.contains(kind) || present.isNotEmpty) ...[
          WitnessEditor(st, present, exclude: {if (owner is Person) owner, if (owner is Family) ...owner.partners}, suggested: switch (kind) {
            'CHR' || 'BAPM' => const [Role.godfather, Role.godmother, Role.witness],
            'BIRT' || 'DEAT' => const [Role.informant, Role.witness],
            _ => const [Role.witness]
          }),
          gapH,
        ],
        CiteEditor(st, cites),
      ],
      // « Métier » sans dire lequel n'apprend rien.
      onSave: () => event == null && worded.contains(kind) && [detail, type, date, place, note].every((c) => c.text.trim().isEmpty)
          ? null
          : () => st.edit(event == null ? tr('Fait ajouté', 'Fact added') : event.label, (e) {
            final r = e.rec(owner.id);
            final n = event == null ? r.add(kind) : r.children[event.index];
            _writePresents(st, n, present, event?.node);
            if (event == null || date.text.trim() != editableDate(event.date)) n.setText('DATE', dateValue(date.text));
            _setPlace(n, place.text);
            n.setText('TYPE', type.text);
            if (detail.text.trim() != (event?.detail ?? '')) n.value = detail.text.trim();
            _setNote(n, note.text);
            _writeCites(st, e, n, cites, before);
            if (n.children.isEmpty && n.value.isEmpty) n.value = 'Y';
            if (n.children.isNotEmpty && n.value == 'Y') n.value = '';
          }));
}

Future<void> editSource(BuildContext context, AppState st, Source? s) {
  final f = {
    'TITL': (tr('Titre', 'Title'), 1), 'AUTH': (tr('Auteur ou origine', 'Author or originator'), 1), //
    'PUBL': (tr('Publication, dépôt, cote', 'Publication, archive, reference'), 1), 'TEXT': (tr('Transcription ou remarques', 'Transcript or remarks'), 4),
  };
  final c = {for (final k in f.keys) k: TextEditingController(text: s?.node.text(k) ?? '')};
  return showForm(context,
      title: s == null ? tr('Nouvelle source', 'New source') : tr('Modifier la source', 'Edit source'),
      watch: c['TITL'],
      children: [for (final e in f.entries) ...[field(c[e.key]!, e.value.$1, lines: e.value.$2, focus: e.key == 'TITL'), gapH]],
      onSave: () => c['TITL']!.text.trim().isEmpty
          ? null
          : () => st.edit(tr('Source', 'Source'), (e) {
                final id = s?.id ?? e.create('SOUR');
                for (final k in f.keys) {
                  e.rec(id).setText(k, c[k]!.text);
                }
              }));
}

/// Donne une position à un lieu que l'atlas ne connaît pas.
Future<void> locatePlace(BuildContext context, AppState st, String place) {
  final town = TextEditingController();
  return showForm(context,
      title: place,
      watch: town,
      children: [
        Text(tr('Quelle commune actuelle faut-il montrer sur la carte ? Le nom saisi dans vos fiches ne changera pas.',
            'Which present-day town should the map show? The name in your records stays the same.')),
        gapH,
        PlaceField(st, town, tr('Commune actuelle', 'Present-day town')),
      ],
      onSave: () {
        final t = st.gazetteer?.locate(town.text);
        if (t == null || town.text.trim().length < 2) return null;
        return () => st.edit(tr('Lieu situé : $place', 'Placed: $place'), (e) {
              for (final Rec r in [...st.tree.persons.values, ...st.tree.families.values]) {
                for (final ev in r.events.where((x) => x.place == place)) {
                  final p = e.rec(r.id).children[ev.index].child('PLAC')!;
                  p.children.removeWhere((c) => c.tag == 'MAP');
                  p.add('MAP')
                    ..add('LATI', '${t.lat < 0 ? 'S' : 'N'}${t.lat.abs()}')
                    ..add('LONG', '${t.lon < 0 ? 'W' : 'E'}${t.lon.abs()}');
                }
              }
            });
      });
}
