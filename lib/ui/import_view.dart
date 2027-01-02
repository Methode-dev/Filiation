/// Reprendre l'arbre d'un autre logiciel : choisir, contrôler, enregistrer.
library;

import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../i18n.dart';
import '../import/foreign.dart';
import '../import/heredis.dart';
import 'guide.dart';
import 'state.dart';
import 'theme.dart';
import 'workspace.dart';

Future<void> showImport(BuildContext context, AppState st, {String? from}) => showDialog<void>(context: context, builder: (_) => HelpTopic('import', child: ImportView(st, from: from)));

Imported _read((String, bool) a) {
  isFrench = a.$2; // l'isolat repart des réglages par défaut
  return readHeredis(a.$1);
}

class ImportView extends StatefulWidget {
  final AppState st;
  final String? from;
  const ImportView(this.st, {super.key, this.from});
  @override
  State<ImportView> createState() => _ImportViewState();
}

class _ImportViewState extends State<ImportView> {
  String? path, error;
  Imported? result;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.from != null) unawaited(_take(widget.from!));
  }

  Future<void> _take(String chosen) async {
    final folder = treeFolder(chosen), origin = originOf(folder);
    if (origin != Origin.heredis) {
      return setState(() => error = origin == Origin.geneatique
          ? '$geneatiqueMessage ${tr('Exportez votre généalogie en GEDCOM depuis Généatique.', 'Export your tree as GEDCOM from Généatique.')}'
          : tr('Ce n’est pas un arbre Heredis. Son nom finit par « .hmw » ou « .heredis ».', 'This is not a Heredis tree. Its name ends in “.hmw” or “.heredis”.'));
    }
    setState(() {
      path = folder;
      error = null;
      busy = true;
    });
    Imported? got;
    String? why;
    try {
      // Le fichier choisi à l'intérieur du dossier prime sur la recherche.
      got = await compute(_read, (originOf(chosen) != null ? chosen : folder, isFrench));
    } on ImportException catch (e) {
      why = e.message;
    } on FileSystemException {
      why = tr('Filiation ne peut pas lire ce fichier. Copiez l’arbre dans un autre dossier, puis recommencez.', 'Filiation cannot read this file. Copy the tree to another folder, then try again.');
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      result = got;
      error = why;
    });
  }

  Future<void> _folder() async {
    final d = await getDirectoryPath();
    if (d != null && mounted) await _take(d);
  }

  Future<void> _file() async {
    final f = await openFile(acceptedTypeGroups: const [XTypeGroup(label: 'Heredis', extensions: ['heredis'], uniformTypeIdentifiers: ['public.data'])]);
    if (f != null && mounted) await _take(f.path);
  }

  Future<void> _gedcom() async {
    final f = await openFile(acceptedTypeGroups: [gedcomType]);
    if (f == null || !mounted) return;
    final nav = Navigator.of(context), root = nav.context;
    nav.pop();
    if (root.mounted) await openTree(root, widget.st, f.path);
  }

  Future<void> _save() async {
    final st = widget.st;
    if (!await canLeave(context, st) || !mounted) return;
    final loc = await getSaveLocation(suggestedName: '${p.basenameWithoutExtension(path!)}.ged', acceptedTypeGroups: [gedcomType]);
    if (loc == null || !mounted) return;
    setState(() => busy = true);
    try {
      await st.adopt(loc.path.toLowerCase().endsWith('.ged') ? loc.path : '${loc.path}.ged', result!);
      if (mounted) Navigator.pop(context);
    } on FileSystemException {
      if (mounted) {
        setState(() {
          busy = false;
          error = tr('L’arbre n’a pas pu être enregistré ici. Choisissez un autre dossier.', 'The tree could not be saved here. Choose another folder.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = result;
    return AlertDialog(
        title: Text(r == null ? tr('Venir d’un autre logiciel', 'Come from another program') : tr('Votre arbre Heredis est lu', 'Your Heredis tree has been read')),
        content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              if (busy) ...[Text(r == null ? tr('Lecture de l’arbre…', 'Reading the tree…') : tr('Enregistrement…', 'Saving…')), const SizedBox(height: 12), LinearProgressIndicator(minHeight: 6, borderRadius: BorderRadius.circular(3), color: C.red, backgroundColor: C.line)]
              else if (r != null) ..._summary(r)
              else ..._choices(),
              if (error != null) ...[
                const SizedBox(height: 16),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(Icons.error_outline, color: C.red), const SizedBox(width: 10), Expanded(child: Text(error!, style: strong))]),
              ],
            ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(r == null ? tr('Fermer', 'Close') : tr('Annuler', 'Cancel'))),
          if (r != null) FilledButton(onPressed: busy ? null : _save, child: Text(tr('Enregistrer et ouvrir', 'Save and open'))),
        ]);
  }

  List<Widget> _choices() => [
        const Text('Heredis', style: h3),
        const SizedBox(height: 4),
        Text(tr('Choisissez le dossier de votre arbre, dont le nom finit par « .hmw », ou le fichier « .heredis » qu’il contient. Fermez Heredis avant. Votre arbre Heredis n’est pas modifié.',
            'Choose your tree’s folder, whose name ends in “.hmw”, or the “.heredis” file inside it. Close Heredis first. Your Heredis tree is not changed.')),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Btn(icon: Icons.folder_open, label: tr('Choisir le dossier', 'Choose the folder'), on: true, onTap: _folder),
          Btn(icon: Icons.insert_drive_file_outlined, label: tr('Choisir le fichier', 'Choose the file'), onTap: _file),
        ]),
        const SizedBox(height: 24),
        const Text('Généatique', style: h3),
        const SizedBox(height: 4),
        Text('$geneatiqueMessage ${tr('Exportez votre généalogie au format GEDCOM depuis Généatique, puis ouvrez ce fichier ici.', 'Export your tree in GEDCOM format from Généatique, then open that file here.')}'),
        const SizedBox(height: 10),
        Btn(icon: Icons.folder_open, label: tr('Ouvrir le GEDCOM', 'Open the GEDCOM'), onTap: _gedcom),
        const SizedBox(height: 24),
        Text(tr('Geneanet, Gramps et les autres logiciels exportent aussi en GEDCOM.', 'Geneanet, Gramps and other programs also export GEDCOM.'), style: small),
      ];

  List<Widget> _summary(Imported r) => [
        Text(tr('Comparez ces nombres avec ceux d’Heredis avant d’adopter l’arbre.', 'Compare these numbers with those in Heredis before keeping the tree.')),
        const SizedBox(height: 14),
        Wrap(spacing: 28, runSpacing: 12, children: [
          for (final (label, n) in r.counts) Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('$n', style: h2), Text(label, style: small)]),
        ]),
        if (r.remarks.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(tr('À savoir', 'Good to know'), style: h3),
          for (final t in r.remarks) Padding(padding: const EdgeInsets.only(top: 6), child: Text(t)),
        ],
        const SizedBox(height: 18),
        Text(tr('Filiation enregistre une copie au format GEDCOM. Gardez votre arbre Heredis tant que vous n’avez pas tout vérifié.', 'Filiation saves a copy in GEDCOM format. Keep your Heredis tree until you have checked everything.'), style: small),
      ];
}
