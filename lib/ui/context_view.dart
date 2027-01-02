/// Le contexte historique : l'année en cours, une vie, et la liste à modifier.
library;

import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../gedcom/store.dart';
import '../i18n.dart';
import '../model/context.dart';
import '../model/travels.dart';
import '../model/tree.dart';
import 'guide.dart';
import 'context_book.dart';
import 'forms.dart';
import 'person_card.dart';
import 'theme.dart';
import 'trip.dart';

class EraCard extends StatelessWidget {
  final Era era;

  /// Ce que l'on ajoute sous le titre : qui était là, à quel âge.
  final String? line;
  final List<Widget> actions;
  const EraCard(this.era, {super.key, this.line, this.actions = const []});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(TextSpan(children: [TextSpan(text: era.title, style: strong), TextSpan(text: '  ${era.dates}', style: small)])),
          if (line != null) Padding(padding: const EdgeInsets.only(top: 1), child: Text(line!, style: small)),
          if (era.text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(era.text, style: const TextStyle(height: 1.35))),
          if (webSource(era.source))
            InkWell(
                onTap: () => launchUrl(Uri.parse(era.source)),
                child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(tr('Source : ${Uri.parse(era.source).host}', 'Source: ${Uri.parse(era.source).host}'), style: small.copyWith(color: C.redSoft, decoration: TextDecoration.underline, decorationColor: C.redSoft)))),
        ])),
        ...actions,
      ]));
}

/// Les événements de l'année, avec le nombre de personnes sur place.
class YearContext extends StatelessWidget {
  final Trip trip;
  const YearContext(this.trip, {super.key});
  @override
  Widget build(BuildContext context) {
    final all = trip.events, here = all.where((x) => x.$2 > 0).toList(), away = all.where((x) => x.$2 == 0).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Section(tr('Dans l’histoire', 'In history'), action: Btn(icon: Icons.edit_outlined, tip: tr('Modifier le contexte historique', 'Edit the historical context'), onTap: () => showContextBook(context, trip))),
      if (all.isEmpty) Text(tr('Aucun événement noté pour ${trip.year}.', 'No event recorded for ${trip.year}.'), style: small),
      for (final (e, n) in here) EraCard(e, line: tr('${count(n, 'personne', 'personnes')} dans les lieux concernés', '${count(n, 'person', 'people')} in the places concerned')),
      if (away.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr('Ailleurs : ${away.map((x) => x.$1.title).join(', ')}', 'Elsewhere: ${away.map((x) => x.$1.title).join(', ')}'), style: small)),
    ]);
  }
}

/// « L'histoire de son vivant », sur une fiche.
class LivedContext extends StatelessWidget {
  final Trip trip;
  final Person p;
  const LivedContext(this.trip, this.p, {super.key});
  @override
  Widget build(BuildContext context) {
    final l = trip.history.lived(trip.travels, p, trip.span);
    if (l.isEmpty) return const SizedBox.shrink();
    return Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Fold(trip.st, 'histoire', tr('L’histoire de son vivant', 'History in their lifetime'), count: '${l.length}', open: l.length <= 6, children: [
          Text(tr('Ces événements ont touché les lieux où ${p.firstName} se trouvait. Rien n’indique une participation.', 'These events affected the places where ${p.firstName} was. Nothing shows they took part.'), style: small),
          for (final x in l)
            EraCard(x.era,
                line: [
                  if (x.year != x.era.from || x.era.from != x.era.to) tr('en ${x.year}', 'in ${x.year}'),
                  switch (x.at.sure) { Sure.proven => tr('à ${x.at.spot.name}', 'in ${x.at.spot.name}'), Sure.probable => tr('probablement à ${x.at.spot.name}', 'probably in ${x.at.spot.name}'), Sure.unknown => tr('dernier lieu connu : ${x.at.spot.name}', 'last known place: ${x.at.spot.name}') },
                  if (ageAt(p, x.year).isNotEmpty) ageAt(p, x.year),
                ].join(', ')),
        ]));
  }
}

// ---------------------------------------------------------- la liste complète

final _json = XTypeGroup(label: 'JSON', extensions: const ['json']);

Future<void> showContextBook(BuildContext context, Trip trip) => showDialog<void>(context: context, builder: (_) => HelpTopic('contexte', child: Dialog(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760, maxHeight: 820), child: ContextEditor(trip.st.book)))));

class ContextEditor extends StatefulWidget {
  final ContextBook book;
  const ContextEditor(this.book, {super.key});
  @override
  State<ContextEditor> createState() => ContextEditorState();
}

class ContextEditorState extends State<ContextEditor> {
  ContextBook get book => widget.book;
  final _query = TextEditingController();
  bool _country = false;
  List<String> _errors = const [];
  List<Era>? _incoming;
  String? _said;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _say(String s) => setState(() {
        _said = s;
        _errors = const [];
        _incoming = null;
      });

  Future<void> _export() async {
    final loc = await getSaveLocation(suggestedName: tr('contexte-historique.json', 'historical-context.json'), acceptedTypeGroups: [_json]);
    if (loc == null) return;
    final path = loc.path.toLowerCase().endsWith('.json') ? loc.path : '${loc.path}.json';
    try {
      await writeTextSafely(path, writeEras(book.eras));
      _say(tr('Liste exportée : $path', 'List exported: $path'));
    } on FileSystemException catch (e) {
      _say(tr('Écriture impossible : ${e.message}', 'Could not write: ${e.message}'));
    }
  }

  Future<void> _import() async {
    final f = await openFile(acceptedTypeGroups: [_json]);
    if (f != null) await read(File(f.path));
  }

  /// Vérifie tout le fichier avant de proposer quoi que ce soit.
  Future<void> read(File f) async {
    String text;
    try {
      text = utf8.decode(await f.readAsBytes());
    } catch (_) {
      return _say(tr('Ce fichier n’a pas pu être lu.', 'This file could not be read.'));
    }
    final (l, errors) = readEras(text, book.zones);
    if (!mounted) return;
    setState(() {
      _said = null;
      _errors = errors;
      _incoming = errors.isEmpty ? l : null;
    });
  }

  Widget _box(List<Widget> children) => Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final q = fold(_query.text.trim());
        final l = [
          for (final e in book.eras)
            if (e.country == _country && (q.isEmpty || fold('${e.title} ${e.text} ${e.dates} ${e.places.join(' ')}').contains(q))) e
        ]..sort((a, b) => a.from != b.from ? a.from - b.from : a.to - b.to);
        final more = _incoming;
        return Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Contexte historique', 'Historical context'), style: h2),
              const SizedBox(height: 6),
              Text(tr('Cette liste sert à tous vos arbres. Elle reste sur cet ordinateur.', 'This list serves all your trees. It stays on this computer.'), style: small),
              const SizedBox(height: 14),
              if (book.problem != null) _box([Text(book.problem!)]),
              if (_said != null) _box([Text(_said!)]),
              if (_errors.isNotEmpty)
                _box([
                  Text(tr('Le fichier n’a pas été importé, et votre liste n’a pas changé.', 'The file was not imported, and your list has not changed.'), style: strong),
                  const SizedBox(height: 6),
                  ConstrainedBox(constraints: const BoxConstraints(maxHeight: 130), child: SingleChildScrollView(child: SelectableText(_errors.join('\n'), style: small))),
                ]),
              if (more != null)
                _box([
                  Text(tr('Le fichier contient ${count(more.length, 'entrée', 'entrées')}. Remplacer efface votre liste ; fusionner y ajoute le fichier et met à jour les entrées de même identifiant.',
                      'The file holds ${count(more.length, 'entry', 'entries')}. Replace discards your list; merge adds the file and updates entries with the same id.')),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    Btn(label: tr('Fusionner', 'Merge'), on: true, onTap: () {
                      book.set(mergeEras(book.eras, more), tr('Fusion', 'Merge'));
                      _say(tr('Le fichier est fusionné.', 'The file is merged.'));
                    }),
                    Btn(label: tr('Remplacer', 'Replace'), onTap: () {
                      book.set(more, tr('Remplacement', 'Replacement'));
                      _say(tr('Votre liste est remplacée.', 'Your list is replaced.'));
                    }),
                    Btn(label: tr('Abandonner', 'Cancel'), onTap: () => setState(() => _incoming = null)),
                  ]),
                ]),
              Row(children: [
                Btn(label: tr('Événements', 'Events'), on: !_country, onTap: () => setState(() => _country = false)),
                const SizedBox(width: 7),
                Btn(label: tr('Pays d’appartenance', 'Ruling countries'), on: _country, onTap: () => setState(() => _country = true)),
                const SizedBox(width: 14),
                Expanded(child: TextField(controller: _query, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: tr('Chercher un titre, une année, un lieu', 'Search a title, a year, a place'), isDense: true))),
              ]),
              const SizedBox(height: 10),
              Expanded(
                  child: l.isEmpty
                      ? Text(tr('Aucune entrée ne correspond.', 'No matching entry.'), style: small)
                      : ListView.separated(
                          itemCount: l.length,
                          separatorBuilder: (_, __) => Divider(height: 1, color: C.line),
                          itemBuilder: (_, i) => EraCard(l[i], line: placesText(l[i].places), actions: [
                                const SizedBox(width: 8),
                                Btn(icon: Icons.edit_outlined, tip: tr('Modifier', 'Edit'), onTap: () => editEra(context, book, l[i], country: _country)),
                                const SizedBox(width: 6),
                                Btn(
                                    icon: Icons.delete_outline,
                                    tip: tr('Supprimer', 'Delete'),
                                    onTap: () {
                                      book.set([for (final e in book.eras) if (e.id != l[i].id) e], l[i].title);
                                      _say(tr('« ${l[i].title} » est supprimé.', '“${l[i].title}” is deleted.'));
                                    }),
                              ]))),
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 8, children: [
                Btn(icon: Icons.add, label: tr('Ajouter', 'Add'), on: true, onTap: () => editEra(context, book, null, country: _country)),
                if (book.undoLabel != null) Btn(icon: Icons.undo, label: tr('Annuler', 'Undo'), tip: book.undoLabel, onTap: () {
                  book.undo();
                  _say(tr('La dernière modification est annulée.', 'The last change is undone.'));
                }),
                Btn(icon: Icons.file_open_outlined, label: tr('Importer', 'Import'), onTap: _import),
                Btn(icon: Icons.ios_share, label: tr('Exporter', 'Export'), onTap: _export),
                if (!book.isOriginal)
                  Btn(label: tr('Liste d’origine', 'Original list'), tip: tr('Revenir à la liste fournie avec Filiation', 'Go back to the list supplied with Filiation'), onTap: () {
                    book.set(book.original, tr('Liste d’origine', 'Original list'));
                    _say(tr('La liste d’origine est rétablie. « Annuler » ramène la vôtre.', 'The original list is back. “Undo” brings yours back.'));
                  }),
                Btn(label: tr('Fermer', 'Close'), onTap: () => Navigator.pop(context)),
              ]),
            ]));
      });
}

String placesText(List<String> l) => l.length == 1 && l.single == '*'
    ? tr('partout', 'everywhere')
    : [for (final c in l) c == 'FR' ? 'France' : c == 'BE' ? tr('Belgique', 'Belgium') : c.contains(':') ? '${c.split(':').last} (${c.split(':').first})' : c].join(', ');

Future<void> editEra(BuildContext context, ContextBook book, Era? e, {required bool country}) {
  final title = TextEditingController(text: e?.title ?? ''), text = TextEditingController(text: e?.text ?? ''), source = TextEditingController(text: e?.source ?? '');
  final from = TextEditingController(text: e == null ? '' : '${e.from}'), to = TextEditingController(text: e == null || e.from == e.to ? '' : '${e.to}');
  final places = TextEditingController(text: e?.places.join(', ') ?? '');
  List<String> raw() => [for (final x in places.text.split(RegExp(r'[,;\n]'))) if (x.trim().isNotEmpty) x.trim()];
  String? wrong() {
    if (title.text.trim().isEmpty) return tr('Il manque un titre.', 'A title is missing.');
    final a = int.tryParse(from.text.trim()), b = to.text.trim().isEmpty ? a : int.tryParse(to.text.trim());
    if (a == null || b == null) return tr('Indiquez les années en chiffres.', 'Give the years as numbers.');
    if (b < a) return tr('La fin précède le début.', 'The end comes before the start.');
    if (raw().isEmpty) return tr('Indiquez au moins un lieu.', 'Give at least one place.');
    final bad = raw().where((c) => placeCode(c, book.zones) == null);
    if (bad.isNotEmpty) return tr('Lieu inconnu : ${bad.join(', ')}', 'Unknown place: ${bad.join(', ')}');
    if (source.text.trim().isNotEmpty && !webSource(source.text)) return tr('La source doit commencer par http:// ou https://.', 'The source must start with http:// or https://.');
    return null;
  }

  final watch = Listenable.merge([title, from, to, places, source]);
  return showForm(context, topic: 'contexte',
      title: e == null ? (country ? tr('Nouveau pays d’appartenance', 'New ruling country') : tr('Nouvel événement', 'New event')) : tr('Modifier', 'Edit'),
      watch: watch,
      children: [
        field(title, country ? tr('Pays ou État', 'Country or state') : tr('Titre', 'Title'), focus: true),
        gapH,
        Row(children: [
          Expanded(child: field(from, tr('Première année', 'First year'))),
          const SizedBox(width: 10),
          Expanded(child: field(to, tr('Dernière année (facultatif)', 'Last year (optional)'))),
        ]),
        gapH,
        field(places, tr('Lieux, séparés par des virgules', 'Places, separated by commas')),
        Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(tr('Écrivez * pour partout, FR pour la France, 59 pour un département, 59:Solesmes pour une commune ou BE pour la Belgique.', 'Write * for everywhere, FR for France, 59 for a French département, 59:Solesmes for a town or BE for Belgium.'), style: small)),
        gapH,
        field(text, tr('Texte (facultatif)', 'Text (optional)'), lines: 3),
        gapH,
        field(source, tr('Adresse de la source (facultatif)', 'Source address (optional)')),
        ListenableBuilder(
            listenable: watch,
            builder: (_, __) => title.text.isEmpty && from.text.isEmpty || wrong() == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: 10), child: Text(wrong()!, style: TextStyle(color: C.redSoft)))),
      ],
      onSave: () => wrong() != null
          ? null
          : () {
              final a = int.parse(from.text.trim()), b = to.text.trim().isEmpty ? a : int.parse(to.text.trim()), codes = [for (final c in raw()) placeCode(c, book.zones)!];
              final t = title.text.trim(), x = text.text.trim(), s = source.text.trim();
              final next = e == null
                  ? Era(id: newId(book.eras.map((e) => e.id)), country: country, from: a, to: b, places: codes, source: s, title: t, text: x)
                  : e.rewrite(country: country, from: a, to: b, places: codes, source: s, title: t, text: x);
              book.set(e == null ? [...book.eras, next] : [for (final o in book.eras) o.id == e.id ? next : o], t);
            });
}
