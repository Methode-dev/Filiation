import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../gedcom/date.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import '../model/bond.dart';
import '../model/bulk.dart';
import '../model/research.dart';
import '../model/line.dart';
import '../model/tree.dart';
import '../model/witness.dart';
import 'person_card.dart' show MediaThumb, MenuBtn, showMedia;
import 'batch.dart' show sayDone;
import 'guide.dart';
import 'state.dart';
import 'theme.dart';

Future<bool?> showForm(BuildContext context, {required String title, required List<Widget> children, required VoidCallback? Function() onSave, Listenable? watch, List<Widget> extra = const [], double width = 520, String? saveLabel, String topic = 'fiche'}) =>
    showDialog<bool>(
        context: context,
        builder: (ctx) => FormKeys(
            topic: topic,
            onSave: () {
              final save = onSave();
              if (save == null) return;
              Navigator.pop(ctx, true);
              save();
            },
            child: AlertDialog(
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
            )));

/// Ctrl + Entrée enregistre, où que soit le curseur.
class FormKeys extends StatelessWidget {
  final VoidCallback onSave;
  final String topic;
  final Widget child;
  const FormKeys({super.key, required this.onSave, this.topic = 'fiche', required this.child});
  @override
  Widget build(BuildContext context) => HelpTopic(topic,
      child: CallbackShortcuts(bindings: {
        for (final k in const [LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter])
          SingleActivator(k, meta: Platform.isMacOS, control: !Platform.isMacOS): onSave,
      }, child: child));
}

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
        textInputAction: TextInputAction.next,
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
                controller: c, focusNode: focus, textInputAction: TextInputAction.next, onChanged: (s) => controller.text = s, onSubmitted: (_) => submit(), //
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

/// Un seul arrêt de tabulation : F, H ou les flèches changent le choix.
class SexField extends StatefulWidget {
  final ValueNotifier<String> sex;
  const SexField(this.sex, {super.key});
  @override
  State<SexField> createState() => _SexFieldState();
}

class _SexFieldState extends State<SexField> {
  static const _codes = ['F', 'M', 'U'];
  final nodes = [for (final c in _codes) FocusNode(debugLabel: 'sexe $c')];

  @override
  void dispose() {
    for (final n in nodes) {
      n.dispose();
    }
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final h = HardwareKeyboard.instance, k = e.logicalKey;
    if (e is KeyUpEvent || h.isControlPressed || h.isMetaPressed || h.isAltPressed) return KeyEventResult.ignored;
    final at = _codes.indexOf(widget.sex.value);
    final to = k == LogicalKeyboardKey.keyF
        ? 0
        : k == LogicalKeyboardKey.keyH || k == LogicalKeyboardKey.keyM
            ? 1
            : k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowDown
                ? (at + 1) % 3
                : k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowUp
                    ? (at + 2) % 3
                    : null;
    if (to == null) return KeyEventResult.ignored;
    widget.sex.value = _codes[to];
    nodes[to].requestFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _key,
      child: ValueListenableBuilder(
          valueListenable: widget.sex,
          builder: (_, v, __) {
            for (final (i, c) in _codes.indexed) {
              nodes[i].skipTraversal = c != (_codes.contains(v) ? v : 'U');
            }
            return Wrap(spacing: 7, runSpacing: 7, children: [
              for (final (i, l) in [tr('Femme', 'Female'), tr('Homme', 'Male'), tr('Non précisé', 'Not given')].indexed)
                Semantics(selected: v == _codes[i], child: Btn(label: l, focus: nodes[i], on: v == _codes[i], onTap: () => widget.sex.value = _codes[i]))
            ]);
          }));
}

Widget field(TextEditingController c, String label, {int lines = 1, bool focus = false}) => TextField(
    controller: c, autofocus: focus, textInputAction: lines == 1 ? TextInputAction.next : null, minLines: lines, maxLines: lines == 1 ? 1 : lines + 4, decoration: InputDecoration(labelText: label, alignLabelWithHint: true));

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
  if (refuses(st)) return Future.value();
  final f = _PersonFields()..fill(p);
  return showForm(context, title: tr('Modifier la fiche', 'Edit person'), watch: f.names, children: f.build(st, withNote: true), onSave: () => !f.named
      ? null
      : () => st.edit(tr('Fiche de ${p.name}', 'Edited ${p.name}'), (e) {
            if (f.given.text.trim() != p.given || f.surname.text.trim() != p.surname) e.rename(p.id, f.given.text, f.surname.text);
            f.apply(e, p.id);
          }));
}

enum Relative { father, mother, adopter, partner, child, sibling }

/// Rend la personne ajoutée ou reliée, nulle si l'on a renoncé.
Future<Person?> addRelative(BuildContext context, AppState st, Person p, Relative kind) async {
  if (refuses(st)) return null;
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
    Relative.adopter => tr('Parent adoptif de ${p.firstName}', 'Adoptive parent of ${p.firstName}'),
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
                  case Relative.adopter:
                    adoptBy(e, p.id, id);
                  case Relative.partner:
                    e.addPartner(p.id, id);
                  case Relative.child:
                    e.addChild(p.id, id, family.value);
                  case Relative.sibling:
                    e.addSibling(p.id, id);
                }
              }));
  if (ok != true || added == null) return null;
  final q = st.tree.persons[added];
  st.select(q);
  return q;
}

/// Première personne d'un nouvel arbre.
Future<void Function(TreeEdit)?> firstPerson(BuildContext context, AppState st) async {
  final f = _PersonFields();
  final ok = await showForm(context, topic: 'premiers-pas', title: tr('Commencez par vous', 'Start with yourself'), saveLabel: tr('Créer l’arbre', 'Create tree'), watch: f.names, children: [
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

/// Le lien avec chaque parent, puis ce que l'acte de naissance dit de l'enfant.
Future<void> editBonds(BuildContext context, AppState st, Person p) {
  if (refuses(st)) return Future.value();
  final bonds = {for (final f in p.parentFamilies) for (final q in f.partners) (f, q): f.bond(p, q)};
  final before = {...bonds};
  final status = {for (final s in BirthStatus.values) if (p.status(s)) s}, was = {...status};
  return showForm(context, topic: 'fiche', title: tr('Filiation de ${p.firstName}', 'Parentage of ${p.firstName}'), width: 560, children: [
    StatefulBuilder(
        builder: (_, set) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (bonds.isEmpty) Text(tr('Aucun parent saisi. Vous pouvez tout de même noter la situation à la naissance.', 'No parents yet. You can still record the birth status.'), style: small),
              for (final k in bonds.keys) ...[
                Row(children: [SexMark(k.$2.sex), const SizedBox(width: 10), Expanded(child: Text('${k.$2.name}  ${k.$2.span}', style: strong))]),
                const SizedBox(height: 8),
                Wrap(spacing: 7, runSpacing: 7, children: [
                  for (final b in Bond.values) Semantics(selected: bonds[k] == b, child: Btn(label: b.label, on: bonds[k] == b, onTap: () => set(() => bonds[k] = b)))
                ]),
                const SizedBox(height: 20),
              ],
              Text(tr('À la naissance', 'At birth'), style: strong),
              const SizedBox(height: 8),
              Wrap(spacing: 7, runSpacing: 7, children: [
                for (final s in BirthStatus.values)
                  Semantics(selected: status.contains(s), child: Btn(icon: status.contains(s) ? Icons.check : null, label: s.label, on: status.contains(s), onTap: () => set(() => status.contains(s) ? status.remove(s) : status.add(s))))
              ]),
              const SizedBox(height: 12),
              Text(tr('Une reconnaissance, une légitimation ou un jugement d’adoption s’ajoutent dans « Vie », avec leur date.', 'A recognition, a legitimation or an adoption order goes under “Life”, with its date.'), style: small),
            ])),
  ], onSave: () => () => st.edit(tr('Filiation de ${p.name}', 'Parentage of ${p.name}'), (e) {
        for (final f in p.parentFamilies) {
          final news = {for (final q in f.partners) if (bonds[(f, q)] != before[(f, q)]) q.id: bonds[(f, q)]};
          if (news.isNotEmpty) writeBonds(e, f.id, p.id, news);
        }
        for (final s in BirthStatus.values) {
          if (status.contains(s) != was.contains(s)) writeStatus(e.rec(p.id), s, status.contains(s));
        }
      }));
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

class _Image {
  final GedNode? before;
  final Media media;
  final String? file; // à copier à l'enregistrement
  _Image(this.media, {this.before, this.file});
}

class _Cite {
  final GedNode? node; // ligne d'origine, pour garder ce qu'elle porte de plus
  String? sourceId;
  final title = TextEditingController(), page = TextEditingController(), quote = TextEditingController();
  final repository = TextEditingController(), callNumber = TextEditingController();
  int? quality;
  List<_Image> images = [];
  bool transcribing = false;
  _Cite(this.node);

  bool get isEmpty => [title, page, quote].every((c) => c.text.trim().isEmpty) && images.isEmpty;
}

/// Un champ libre qui propose ce qui existe déjà.
class SuggestField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final List<String> options;
  final VoidCallback? onChanged;
  const SuggestField(this.controller, this.label, this.options, {super.key, this.onChanged});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (_, box) => Autocomplete<String>(
            initialValue: controller.value,
            optionsBuilder: (v) => options.where((t) => fold(t).contains(fold(v.text)) && t != v.text).take(8),
            onSelected: (s) {
              controller.text = s;
              onChanged?.call();
            },
            fieldViewBuilder: (_, t, f, submit) => TextField(
                controller: t,
                focusNode: f,
                onChanged: (s) {
                  controller.text = s;
                  onChanged?.call();
                },
                onSubmitted: (_) => submit(),
                decoration: InputDecoration(labelText: label)),
            optionsViewBuilder: (_, pick, o) => OptionList(width: box.maxWidth, options: o.toList(), onPick: pick),
          ));
}

class CiteEditor extends StatefulWidget {
  final AppState st;
  final List<_Cite> list;

  /// Images déjà rangées sur les fiches concernées, à choisir sans les recopier.
  final List<Media> near;

  /// Une source et une seule : ni ajout ni retrait.
  final bool single;
  const CiteEditor(this.st, this.list, {super.key, this.near = const [], this.single = false});
  @override
  State<CiteEditor> createState() => _CiteEditorState();
}

class _CiteEditorState extends State<CiteEditor> {
  AppState get st => widget.st;

  Future<void> _browse(_Cite c) async {
    final files = await openFiles();
    if (!mounted) return;
    setState(() => c.images.addAll([for (final f in files) _Image(Media('', -1, null, f.path, f.name), file: f.path)]));
  }

  @override
  Widget build(BuildContext context) {
    final sources = st.tree.sources.values.toList()..sort((a, b) => fold(a.title).compareTo(fold(b.title)));
    final titles = [for (final s in sources) s.title], places = st.tree.repositories.toList()..sort();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final c in widget.list)
        Container(
            key: ObjectKey(c),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: SuggestField(c.title, tr('Source (registre, livre, site…)', 'Source (register, book, website…)'), titles, onChanged: () => setState(() {}))),
                if (!widget.single) ...[const SizedBox(width: 8), Btn(icon: Icons.close, tip: tr('Retirer cette source', 'Remove this source'), onTap: () => setState(() => widget.list.remove(c)))]
              ]),
              ..._where(c, sources, places),
              const SizedBox(height: 10),
              field(c.page, tr('Page, vue, acte ou adresse web', 'Page, image, entry or web address')),
              for (final i in c.images) _image(c, i),
              if (c.transcribing) ...[const SizedBox(height: 10), field(c.quote, tr('Transcription de l’acte', 'Transcript of the record'), lines: 4, focus: c.quote.text.isEmpty)],
              const SizedBox(height: 10),
              Wrap(spacing: 7, runSpacing: 7, children: [
                _addImage(c),
                if (!c.transcribing) Btn(icon: Icons.notes, label: tr('Transcrire l’acte', 'Transcribe the record'), onTap: () => setState(() => c.transcribing = true)),
                MenuBtn(
                    icon: Icons.verified_outlined,
                    label: c.quality == null ? tr('Fiabilité', 'Reliability') : qualityLabel(c.quality!),
                    tip: tr('Fiabilité de la source pour ce fait', 'How reliable the source is for this fact'),
                    items: [
                      for (final q in [3, 2, 1, 0]) (qualityLabel(q), () => setState(() => c.quality = q)),
                      (tr('Non précisée', 'Not given'), () => setState(() => c.quality = null)),
                    ]),
              ]),
            ])),
      if (!widget.single)
      Align(
          alignment: Alignment.centerLeft,
          child: Btn(icon: Icons.add, label: tr('Citer une source', 'Cite a source'), onTap: () => setState(() => widget.list.add(_Cite(null))))),
    ]);
  }

  /// Le dépôt et la cote valent pour toute la source : ils se saisissent avec
  /// une source nouvelle, et se rappellent seulement pour une source connue.
  List<Widget> _where(_Cite c, List<Source> sources, List<String> places) {
    final title = c.title.text.trim();
    if (title.isEmpty || (c.node != null && c.sourceId == null && c.node!.value.trim() == title)) return const [];
    final known = sources.where((s) => s.title == title).firstOrNull;
    if (known != null) return [if (known.where != null) Padding(padding: const EdgeInsets.fromLTRB(12, 5, 0, 0), child: Text(known.where!, style: small))];
    return [
      const SizedBox(height: 10),
      Row(children: [
        Expanded(flex: 3, child: SuggestField(c.repository, tr('Dépôt (archives, mairie…)', 'Repository (archive, town hall…)'), places)),
        const SizedBox(width: 10),
        Expanded(flex: 2, child: field(c.callNumber, tr('Cote', 'Call number'))),
      ])
    ];
  }

  Widget _addImage(_Cite c) {
    final used = {for (final i in c.images) i.media.file};
    final near = [for (final m in widget.near) if (used.add(m.file)) m];
    final label = tr('Image de l’acte', 'Image of the record');
    if (st.path == null && near.isEmpty) {
      return Btn(icon: Icons.add_photo_alternate_outlined, label: label, tip: tr('Enregistrez d’abord l’arbre : les médias se rangent à côté de lui.', 'Save the tree first: media are stored next to it.'));
    }
    if (near.isEmpty) return Btn(icon: Icons.add_photo_alternate_outlined, label: label, onTap: () => _browse(c));
    return MenuBtn(icon: Icons.add_photo_alternate_outlined, label: label, items: [
      if (st.path != null) (tr('Choisir un fichier…', 'Choose a file…'), () => _browse(c)),
      for (final m in near.take(12)) (m.label, () => setState(() => c.images.add(_Image(m)))),
    ]);
  }

  Widget _image(_Cite c, _Image i) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        MediaThumb(st, i.media, size: 52, onTap: () => showMedia(context, st, Media('', -1, i.media.recordId, i.media.file, i.media.title), text: c.quote.text)),
        const SizedBox(width: 10),
        Expanded(child: Text(i.media.label, style: strong, maxLines: 2, overflow: TextOverflow.ellipsis)),
        Btn(icon: Icons.close, tip: tr('Retirer cette image', 'Remove this image'), onTap: () => setState(() => c.images.remove(i))),
      ]));
}

List<_Cite> _cites(AppState st, Iterable<GedNode> nodes) => [
      for (final n in nodes)
        _Cite(n)
          ..sourceId = n.pointer
          ..title.text = st.tree.sources[n.pointer]?.title ?? (n.pointer == null ? n.value : '')
          ..page.text = n.text('PAGE') ?? ''
          ..quote.text = Citation(n).quote ?? ''
          ..transcribing = Citation(n).quote != null
          ..quality = Citation(n).quality
          ..images = _images(st, n)
    ];

List<_Image> _images(AppState st, GedNode n) => [
      for (final o in n.all('OBJE'))
        for (final m in st.tree.mediaOf(Citation(GedNode('SOUR', children: [o])))) _Image(m, before: o)
    ];

/// Médias des personnes concernées par la fiche, sans doublon.
List<Media> _near(Rec owner) {
  final seen = <String>{};
  return [
    for (final Rec r in [owner, if (owner is Family) ...owner.partners, if (owner is Person) ...owner.families])
      for (final m in r.media) if (seen.add(m.file)) m
  ];
}

/// Copie d'abord les nouvelles images, puis applique la modification.
void _withFiles(BuildContext context, AppState st, List<_Cite> list, void Function(Map<String, String> links) apply) {
  final files = {for (final c in list) for (final i in c.images) i.file}.nonNulls.toList();
  if (files.isEmpty) return apply(const {});
  final bar = ScaffoldMessenger.of(context);
  st.copyMedia(files).then(apply, onError: (Object e) {
    // Le reste de la saisie n'est pas perdu pour une image illisible.
    apply(const {});
    bar.showSnackBar(SnackBar(content: Text(tr('Le fait est enregistré, mais l’image n’a pas pu être copiée.', 'The fact is saved, but the image could not be copied.'))));
  });
}

void _writeCites(AppState st, TreeEdit e, GedNode target, List<_Cite> list, Iterable<GedNode> before, Map<String, String> links) {
  final keep = <GedNode>[], created = <String, String>{};
  final originals = before.toList();
  final current = target.all('SOUR').toList();
  for (final c in list) {
    if (c.isEmpty) continue;
    final title = c.title.text.trim(), was = c.node;
    final at = was == null ? -1 : originals.indexOf(was);
    final node = at < 0 ? GedNode('SOUR') : current[at];
    final copies = {if (at >= 0) for (var i = 0; i < was!.children.length; i++) was.children[i]: node.children[i]};
    final same = c.sourceId != null ? (st.tree.sources[c.sourceId]?.title ?? '') == title : was != null && was.value.trim() == title;
    if (!same) {
      final known = st.tree.sources.values.where((s) => s.title == title).firstOrNull?.id;
      if (known != null) {
        node.value = '@$known@';
      } else {
        final id = e.create('SOUR');
        e.rec(id).add('TITL', title.isEmpty ? tr('Source sans titre', 'Untitled source') : title);
        e.keptAt(id, c.repository.text, c.callNumber.text);
        node.value = '@$id@';
      }
    }
    if (c.page.text.trim() != (was?.text('PAGE') ?? '')) node.setText('PAGE', c.page.text);
    final old = was == null ? null : Citation(was);
    if (c.quote.text.trim() != (old?.quote ?? '')) writeQuote(node, c.quote.text);
    if (c.quality != old?.quality) node.setText('QUAY', c.quality?.toString());
    final kept = {for (final i in c.images) i.before};
    for (final i in was == null ? const <_Image>[] : _images(st, was)) {
      if (!kept.contains(i.before)) node.children.remove(copies[i.before]);
    }
    for (final i in c.images.where((i) => i.before == null)) {
      final m = i.media;
      if (i.file != null) {
        final link = links[i.file];
        if (link != null) node.add('OBJE', '@${created[link] ??= st.newMedia(e, link)}@');
      } else if (m.recordId != null) {
        node.add('OBJE', '@${m.recordId}@');
      } else {
        final Rec? owner = st.tree.persons[m.ownerId] ?? st.tree.families[m.ownerId];
        if (owner != null) node.children.add(owner.node.children[m.index].clone());
      }
    }
    keep.add(node);
  }
  target.children.removeWhere((n) => n.tag == 'SOUR');
  target.children.addAll(keep);
}

// ------------------------------------------------------------------- témoins

class WitnessEntry {
  final Witness? before; // ligne d'origine, gardée si rien ne change
  final name = TextEditingController(), other = TextEditingController();
  Person? person;
  Role role;
  WitnessEntry(this.role, [this.before]) {
    name.text = before?.name ?? '';
    other.text = before?.roleText ?? '';
    person = before?.person;
  }
}

class WitnessEditor extends StatefulWidget {
  final AppState st;
  final List<WitnessEntry> list;
  final List<Role> suggested;
  final Set<Person> exclude;
  final VoidCallback? onChanged;
  const WitnessEditor(this.st, this.list, {super.key, this.suggested = const [Role.witness], this.exclude = const {}, this.onChanged});
  @override
  State<WitnessEditor> createState() => _WitnessEditorState();
}

class _WitnessEditorState extends State<WitnessEditor> {
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    widget.onChanged?.call();
  }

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
                              autofocus: w.before == null && w.name.text.isEmpty,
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
                onTap: () => setState(() => widget.list.add(WitnessEntry(r))))
        ]),
      ]);
}

List<WitnessEntry> _presents(List<Witness> l) => [for (final w in l) WitnessEntry(w.role, w)];

/// [origin] : la ligne d'avant la modification, dont [target] est la copie.
void _writePresents(AppState st, GedNode target, List<WitnessEntry> list, GedNode? origin) {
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
  if (refuses(st)) return Future.value();
  final list = _presents(owner.witnesses());
  return showForm(context, title: tr('Personnes liées', 'Associated people'), children: [WitnessEditor(st, list, exclude: {if (owner is Person) owner})],
      onSave: () => () => st.edit(tr('Personnes liées', 'Associated people'), (e) => _writePresents(st, e.rec(owner.id), list, owner.node)));
}

Future<void> citeSource(BuildContext context, AppState st, Rec owner) {
  if (refuses(st)) return Future.value();
  final before = owner.node.all('SOUR').toList();
  final list = _cites(st, before);
  if (list.isEmpty) list.add(_Cite(null));
  return showForm(context, title: tr('Sources de la fiche', 'Sources of this record'), children: [CiteEditor(st, list, near: _near(owner))],
      onSave: () => () => _withFiles(context, st, list, (links) => st.edit(tr('Sources', 'Sources'), (e) => _writeCites(st, e, e.rec(owner.id), list, before, links))));
}

/// [tag] : la nature d'un nouveau fait, choisie avec [addEvent].
/// Applique un ajout en masse et dit combien de fiches l'avaient déjà.
void _forAll(ScaffoldMessengerState bar, AppState st, String what, int n, int already, void Function(TreeEdit e) change) {
  final had = already == 0 ? '' : tr(' ${count(already, 'l’avait déjà', 'l’avaient déjà')}.', ' $already already had it.');
  if (n == 0) {
    bar
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(tr('Rien à ajouter.', 'Nothing to add.') + had)));
    return;
  }
  st.edit(tr('$what sur ${count(n, 'fiche', 'fiches')}', '$what on ${count(n, 'record', 'records')}'), change);
  sayDone(bar, st, tr('$what : ajout sur ${count(n, 'fiche', 'fiches')}.', '$what: added to ${count(n, 'record', 'records')}.') + had);
}

/// Cite la même source pour plusieurs personnes.
Future<void> citeMany(BuildContext context, AppState st, List<Person> who) {
  if (refuses(st)) return Future.value();
  final c = _Cite(null), list = [c], on = ValueNotifier(CiteOn.person), bar = ScaffoldMessenger.of(context);
  return showForm(context,
      title: tr('Citer une source pour ${count(who.length, 'personne', 'personnes')}', 'Cite a source for ${count(who.length, 'person', 'people')}'),
      watch: Listenable.merge([c.title, on]),
      children: [
        Text(tr('Ce que la source prouve', 'What the source proves'), style: strong),
        const SizedBox(height: 7),
        ValueListenableBuilder(
            valueListenable: on,
            builder: (_, v, __) => Wrap(spacing: 7, runSpacing: 7, children: [
                  for (final o in CiteOn.values)
                    if (o.targets(who).length case final n when n > 0) Semantics(selected: v == o, child: Btn(label: '${o.label}  $n', on: v == o, onTap: () => on.value = o))
                ])),
        gapH,
        CiteEditor(st, list, single: true),
      ],
      onSave: () => c.title.text.trim().isEmpty
          ? null
          : () => _withFiles(context, st, list, (links) {
                final id = c.sourceId ?? st.tree.sources.values.where((s) => s.title == c.title.text.trim()).firstOrNull?.id;
                final all = on.value.targets(who);
                bool has((Rec, int) at) {
                  final n = at.$2 < 0 ? at.$1.node : at.$1.node.children[at.$2];
                  return id != null && c.images.isEmpty && c.quote.text.trim().isEmpty && n.all('SOUR').any((x) => x.pointer == id && (x.text('PAGE') ?? '') == c.page.text.trim());
                }

                final to = [for (final at in all) if (!has(at)) at];
                _forAll(bar, st, tr('Source', 'Source'), to.length, all.length - to.length, (e) {
                  // La source et ses images ne sont créées qu'une fois.
                  final model = GedNode('X');
                  _writeCites(st, e, model, list, const [], links);
                  for (final at in to) {
                    final n = nodeAt(e, at);
                    n.children.addAll([for (final x in model.children) x.clone()]);
                    if (n.value == 'Y') n.value = '';
                  }
                });
              }));
}

/// Ajoute la même profession à plusieurs personnes.
Future<void> addJob(BuildContext context, AppState st, List<Person> who) {
  if (refuses(st)) return Future.value();
  final job = TextEditingController(), date = TextEditingController(), place = TextEditingController(), bar = ScaffoldMessenger.of(context);
  return showForm(context,
      title: tr('Profession de ${count(who.length, 'personne', 'personnes')}', 'Occupation of ${count(who.length, 'person', 'people')}'),
      watch: job,
      children: [
        SuggestField(job, tr('Profession', 'Occupation'), [for (final v in valuesOf(st.tree, ValueKind.job)) v.text]),
        gapH,
        DateField(date, tr('Date', 'Date')),
        const SizedBox(height: 6),
        PlaceField(st, place, tr('Lieu', 'Place')),
      ],
      onSave: () => job.text.trim().isEmpty
          ? null
          : () {
              final to = [for (final p in who) if (!p.occupations.any((o) => fold(o) == fold(job.text.trim()))) p];
              _forAll(bar, st, tr('Profession', 'Occupation'), to.length, who.length - to.length, (e) {
                for (final p in to) {
                  final n = e.rec(p.id).add('OCCU', plainText(job.text));
                  if (date.text.trim().isNotEmpty) n.setText('DATE', dateValue(date.text));
                  if (place.text.trim().isNotEmpty) _setPlace(n, place.text);
                }
              });
            });
}

Future<void> editEvent(BuildContext context, AppState st, Rec owner, Event? event, {String? tag, String title = '', Research? found}) {
  if (refuses(st)) return Future.value();
  final kind = event?.tag ?? tag ?? 'EVEN';
  final date = TextEditingController(text: editableDate(event?.date)), place = TextEditingController(text: event?.place ?? '');
  final detail = TextEditingController(text: event?.detail ?? ''), type = TextEditingController(text: event?.type ?? title);
  final note = TextEditingController(text: event?.note ?? '');
  final before = event?.node.all('SOUR').toList() ?? <GedNode>[];
  final cites = _cites(st, before);
  // La recherche aboutie devient une source à compléter.
  if (found != null) {
    cites.add(_Cite(null)
      ..title.text = found.document ?? found.question
      ..repository.text = found.repository ?? ''
      ..callNumber.text = found.callNumber ?? '');
  }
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
        if (worded.contains(kind) || detail.text.isNotEmpty) ...[field(detail, kind == 'OCCU' ? tr('Profession', 'Occupation') : tr('Précision', 'Detail'), focus: event == null && kind != 'EVEN'), gapH],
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
        CiteEditor(st, cites, near: _near(owner)),
      ],
      // « Profession » sans dire lequel n'apprend rien.
      onSave: () => event == null && worded.contains(kind) && [detail, type, date, place, note].every((c) => c.text.trim().isEmpty)
          ? null
          : () => _withFiles(context, st, cites, (links) => st.edit(event == null ? tr('Fait ajouté', 'Fact added') : event.label, (e) {
            final r = e.rec(owner.id);
            final n = event == null ? r.add(kind) : r.children[event.index];
            _writePresents(st, n, present, event?.node);
            if (event == null || date.text.trim() != editableDate(event.date)) n.setText('DATE', dateValue(date.text));
            _setPlace(n, place.text);
            n.setText('TYPE', type.text);
            if (detail.text.trim() != (event?.detail ?? '')) n.value = detail.text.trim();
            _setNote(n, note.text);
            _writeCites(st, e, n, cites, before, links);
            if (n.children.isEmpty && n.value.isEmpty) n.value = 'Y';
            if (n.children.isNotEmpty && n.value == 'Y') n.value = '';
          })));
}

Future<void> editSource(BuildContext context, AppState st, Source? s) {
  if (refuses(st)) return Future.value();
  final f = {
    'TITL': (tr('Titre', 'Title'), 1), 'AUTH': (tr('Auteur ou origine', 'Author or originator'), 1), //
    'PUBL': (tr('Publication', 'Publication'), 1), 'TEXT': (tr('Transcription ou remarques', 'Transcript or remarks'), 4),
  };
  final repository = TextEditingController(text: s?.repository ?? ''), callNumber = TextEditingController(text: s?.callNumber ?? '');
  final c = {for (final k in f.keys) k: TextEditingController(text: s?.node.text(k) ?? '')};
  return showForm(context,
      title: s == null ? tr('Nouvelle source', 'New source') : tr('Modifier la source', 'Edit source'),
      watch: c['TITL'],
      children: [
        for (final e in f.entries) ...[
          if (e.key == 'TEXT') ...[
            Row(children: [
              Expanded(flex: 3, child: SuggestField(repository, tr('Dépôt (archives, mairie…)', 'Repository (archive, town hall…)'), st.tree.repositories.toList()..sort())),
              const SizedBox(width: 10),
              Expanded(flex: 2, child: field(callNumber, tr('Cote', 'Call number'))),
            ]),
            gapH
          ],
          field(c[e.key]!, e.value.$1, lines: e.value.$2, focus: e.key == 'TITL'),
          gapH
        ]
      ],
      onSave: () => c['TITL']!.text.trim().isEmpty
          ? null
          : () => st.edit(tr('Source', 'Source'), (e) {
                final id = s?.id ?? e.create('SOUR');
                for (final k in f.keys) {
                  e.rec(id).setText(k, c[k]!.text);
                }
                e.keptAt(id, repository.text, callNumber.text);
              }));
}

/// Note ou modifie une recherche. [owner] : la personne ou le couple concerné.
///
/// [all] : note la même recherche sur chacune de ces personnes.
Future<void> editResearch(BuildContext context, AppState st, Rec owner, [Research? r, List<Person>? all]) {
  if (refuses(st)) return Future.value();
  final bar = ScaffoldMessenger.of(context);
  final question = TextEditingController(text: r?.question ?? ''), document = TextEditingController(text: r?.document ?? '');
  final repository = TextEditingController(text: r?.repository ?? ''), callNumber = TextEditingController(text: r?.callNumber ?? '');
  final date = TextEditingController(text: editableDate(r?.date)), result = TextEditingController(text: r?.result ?? '');
  final state = ValueNotifier(r?.state ?? ResearchState.todo);
  final known = {...st.tree.repositories, for (final x in st.tree.research) x.repository}.nonNulls.toList()..sort();
  final titles = {for (final s in st.tree.sources.values) s.title, for (final x in st.tree.research) x.document}.nonNulls.toList()..sort();
  return showForm(context, topic: 'recherche',
      title: all != null && all.length > 1 ? tr('Recherche sur ${all.length} personnes', 'Research on ${all.length} people') : switch (owner) { Family f => tr('Recherche sur le couple ${f.partners.map((p) => p.firstName).join(' et ')}', 'Research on ${f.partners.map((p) => p.firstName).join(' and ')}'), Person p => tr('Recherche sur ${p.name}', 'Research on ${p.name}'), _ => '' },
      watch: question,
      extra: [
        if (r != null)
          Builder(
              builder: (ctx) => TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    st.edit(tr('Recherche supprimée', 'Research deleted'), (e) => e.rec(owner.id).children.removeAt(r.index));
                  },
                  child: Text(tr('Supprimer', 'Delete'), style: TextStyle(color: C.redSoft)))),
      ],
      children: [
        field(question, tr('Que cherchez-vous ?', 'What are you looking for?'), focus: r == null),
        gapH,
        ValueListenableBuilder(
            valueListenable: state,
            builder: (_, s, __) => Wrap(spacing: 7, runSpacing: 7, children: [
                  for (final x in ResearchState.values) Semantics(selected: s == x, child: Btn(label: x.label, on: s == x, onTap: () => state.value = x))
                ])),
        gapH,
        SuggestField(document, tr('Registre, livre ou site', 'Register, book or website'), titles),
        gapH,
        Row(children: [
          Expanded(flex: 3, child: SuggestField(repository, tr('Dépôt (archives, mairie…)', 'Repository (archive, town hall…)'), known)),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: field(callNumber, tr('Cote', 'Call number'))),
        ]),
        gapH,
        DateField(date, tr('Date de la demande ou de la consultation', 'Date requested or consulted')),
        const SizedBox(height: 6),
        field(result, tr('Résultat ou remarques', 'Result or remarks'), lines: 3),
      ],
      onSave: () => question.text.trim().isEmpty
          ? null
          : () {
              void write(GedNode n) => writeResearch(n,
                  question: question.text, state: state.value, document: document.text, repository: repository.text, callNumber: callNumber.text, result: result.text, //
                  date: r != null && date.text.trim() == editableDate(r.date) ? null : dateValue(date.text));
              if (all == null) return st.edit(tr('Recherche', 'Research'), (e) => write(r == null ? e.rec(owner.id).add(researchTag) : e.rec(owner.id).children[r.index]));
              final to = [for (final p in all) if (!p.research.any((x) => fold(x.question) == fold(question.text.trim()))) p];
              _forAll(bar, st, tr('Recherche', 'Research'), to.length, all.length - to.length, (e) {
                for (final p in to) {
                  write(e.rec(p.id).add(researchTag));
                }
              });
            });
}

/// Donne une position à un lieu que l'atlas ne connaît pas.
Future<void> locatePlace(BuildContext context, AppState st, String place) {
  if (refuses(st)) return Future.value();
  final town = TextEditingController();
  return showForm(context, topic: 'epoques',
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

/// La fiche d'une lignée : titre, champs libres, texte et sources.
Future<void> editLine(BuildContext context, AppState st, Person? head, LineSheet? s) {
  if (refuses(st)) return Future.value();
  final title = TextEditingController(text: s?.title ?? ''), note = TextEditingController(text: s?.note ?? '');
  final c = {for (final f in LineField.values) f: TextEditingController(text: s?[f] ?? '')};
  final before = s?.node.all('SOUR').toList() ?? const <GedNode>[];
  final cites = _cites(st, before);
  return showForm(context, topic: 'lignee',
      title: s?.name ?? (head == null ? tr('Fiche de lignée', 'Line sheet') : lineName(head)),
      children: [
        field(title, tr('Titre (facultatif)', 'Title (optional)'), focus: true),
        gapH,
        for (final f in LineField.values) ...[field(c[f]!, f.label), gapH],
        field(note, tr('Histoire de la lignée', 'Story of the line'), lines: 6),
        gapH,
        CiteEditor(st, cites, near: s?.media ?? const []),
      ],
      onSave: () => () => _withFiles(
          context,
          st,
          cites,
          (links) => st.edit(tr('Fiche de lignée', 'Line sheet'), (e) {
                final r = openSheet(e, s?.id, head);
                r.setText('TITL', title.text);
                for (final f in LineField.values) {
                  r.setText(f.tag, c[f]!.text);
                }
                _setNote(r, note.text);
                _writeCites(st, e, r, cites, before, links);
              })));
}
