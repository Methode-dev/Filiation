/// Assistants IA : le réglage de la connexion et la relecture des propositions.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../assistant/assistant.dart';
import '../assistant/proposal.dart';
import '../i18n.dart';
import '../model/tree.dart';
import '../update.dart' show revealFile;
import 'deed_view.dart';
import 'person_card.dart' show Linked;
import 'state.dart';
import 'theme.dart';

Future<void> showAssistant(BuildContext context, AppState st) => showDialog<void>(context: context, builder: (_) => _Settings(st));
Future<void> showProposals(BuildContext context, AppState st) => showDialog<void>(context: context, builder: (_) => _Review(st));

class _Settings extends StatefulWidget {
  final AppState st;
  const _Settings(this.st);
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  String? message;
  Assistant get a => widget.st.assistant;

  Future<void> _extension() async {
    try {
      final dir = await getDownloadsDirectory() ?? await getApplicationSupportDirectory();
      final f = File(p.join(dir.path, 'Filiation.mcpb'));
      await f.writeAsBytes(a.extension());
      revealFile(f.path);
      message = tr('L’extension est dans vos téléchargements : ${p.basename(f.path)}. Double-cliquez dessus, puis choisissez « Installer » dans Claude.', 'The extension is in your downloads: ${p.basename(f.path)}. Double-click it, then choose “Install” in Claude.');
    } on FileSystemException catch (e) {
      message = tr('Écriture impossible : ${e.message}', 'Could not write: ${e.message}');
    }
    if (mounted) setState(() {});
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) setState(() => message = tr('Copié. Ce texte contient la clé d’accès : ne le partagez pas.', 'Copied. This text contains the access key: do not share it.'));
  }

  Widget _switch(String title, String note, bool on, ValueChanged<bool>? f) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: MergeSemantics(
          child: InkWell(
              onTap: f == null ? null : () => f(!on),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: strong), const SizedBox(height: 2), Text(note, style: small)])),
                const SizedBox(width: 16),
                Switch(value: on, onChanged: f, activeColor: C.deep, activeTrackColor: C.red, inactiveThumbColor: C.wool, inactiveTrackColor: C.lift),
              ]))));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: a,
      builder: (_, __) => AlertDialog(
              title: Text(tr('Assistants IA', 'AI assistants')),
              content: SizedBox(
                  width: 600,
                  child: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Un assistant comme Claude peut consulter l’arbre ouvert dans Filiation et vous proposer d’ajouter, de corriger, de réunir ou de retirer. Il ne modifie rien lui-même : vous relisez chaque proposition.',
                        'An assistant such as Claude can read the tree open in Filiation and propose to add, correct, merge or remove. It changes nothing itself: you review every proposal.')),
                    const SizedBox(height: 10),
                    _switch(
                        tr('Autoriser la connexion', 'Allow the connection'),
                        tr('Seulement pour les programmes de cet ordinateur, avec une clé. Un assistant en ligne envoie à son fournisseur ce qu’il lit dans l’arbre, images d’actes comprises.',
                            'Only for programs on this computer, with a key. An online assistant sends what it reads in the tree to its provider, images of records included.'),
                        a.enabled, (v) => a.setEnabled(v)),
                    if (a.error != null) Text(tr('La connexion n’a pas pu s’ouvrir : ${a.error}', 'The connection could not be opened: ${a.error}'), style: small.copyWith(color: C.redSoft)),
                    _switch(
                        tr('Montrer les personnes peut-être en vie', 'Show people who may be living'),
                        tr('Sinon, leurs prénoms, leurs dates et leurs notes sont masqués. Les notes et transcriptions des autres personnes sont lues telles quelles, même si elles nomment un vivant.',
                            'Otherwise their first names, dates and notes are hidden. Notes and transcripts of other people are read as they are, even if they name someone living.'),
                        a.showLiving, a.enabled ? a.setLiving : null),
                    if (a.running) ...[
                      Section(tr('Relier un assistant', 'Connect an assistant'),
                          note: tr('Filiation doit rester ouvert pendant que l’assistant travaille.', 'Filiation must stay open while the assistant works.')),
                      const SizedBox(height: 6),
                      Wrap(spacing: 7, runSpacing: 7, children: [
                        Btn(icon: Icons.extension_outlined, label: tr('Extension pour Claude', 'Extension for Claude'), on: true, tip: tr('Pour l’application Claude sur ordinateur', 'For the Claude desktop app'), onTap: _extension),
                        Btn(icon: Icons.terminal, label: 'Claude Code', tip: tr('Copier la commande à lancer dans un terminal', 'Copy the command to run in a terminal'), onTap: () => _copy(a.claudeCodeCommand)),
                        Btn(icon: Icons.copy, label: tr('Autre assistant', 'Another assistant'), tip: tr('Copier la configuration MCP, avec l’adresse et la clé', 'Copy the MCP configuration, with address and key'), onTap: () => _copy(a.httpConfig)),
                        Btn(
                            icon: Icons.key,
                            label: tr('Changer la clé', 'Change the key'),
                            tip: tr('Coupe les assistants réglés avec l’ancienne clé', 'Cuts off assistants set up with the old key'),
                            onTap: () async {
                              await a.renewKey();
                              if (mounted) setState(() => message = tr('Nouvelle clé en place. L’extension pour Claude la suit seule ; les autres assistants sont à régler de nouveau.', 'New key in place. The Claude extension follows on its own; other assistants must be set up again.'));
                            }),
                      ]),
                    ],
                    if (message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Semantics(liveRegion: true, child: SelectableText(message!))),
                    if (a.enabled) ...[
                      Section(tr('Dernières demandes', 'Latest requests')),
                      if (a.visits.isEmpty) Text(tr('Aucune depuis l’ouverture de Filiation.', 'None since Filiation was opened.'), style: small),
                      for (final v in a.visits.take(12))
                        Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Text(
                                [
                                  '${v.at.hour.toString().padLeft(2, '0')}:${v.at.minute.toString().padLeft(2, '0')}', if (v.client.isNotEmpty) v.client, v.tool, if (v.about.isNotEmpty) v.about, //
                                  if (v.refused) tr('refusé', 'refused')
                                ].join(', '),
                                style: small)),
                    ],
                  ]))),
              actions: [
                if (a.waiting.isNotEmpty)
                  TextButton(
                      onPressed: () {
                        Navigator.pop(context);
                        showProposals(context, widget.st);
                      },
                      child: Text(tr('Relire les propositions (${a.waiting.length})', 'Review proposals (${a.waiting.length})'))),
                TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close'))),
              ]));
}

class _Review extends StatelessWidget {
  final AppState st;
  const _Review(this.st);

  Widget _line(String label, String? before, String after) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 134, child: Text(label, style: small)),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (before != null) Text(tr('Actuellement : $before', 'Currently: $before'), style: small),
          SelectableText(after, style: strong),
        ])),
      ]));

  Widget _card(BuildContext context, Proposal x) {
    final t = st.tree, s = x.source, stop = x.problem(t), who = x.person(t), before = x.waitsFor, like = x.lookalikes(t);
    String? v(String k) => (s?[k] as String?)?.nonEmpty;
    final q = s?['reliability'] as int?;
    return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text([x.subject(t), if (who != null && !x.creates && x.rec(t) is Person) who.span].where((l) => l.isNotEmpty).join('  '), style: h3),
          Row(children: [
            if (x.change?.removes ?? false) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.delete_outline, size: 18, color: C.redSoft)),
            Expanded(child: Text(x.title(t), style: TextStyle(color: C.redSoft, fontWeight: FontWeight.w600, height: 1.5))),
          ]),
          for (final (l, b, n) in x.lines(t)) _line(l, b, n),
          if (s != null) ...[
            _line(tr('Source', 'Source'), null, [v('title'), v('page'), v('repository'), v('call_number'), if (q != null) qualityLabel(q)].nonNulls.join(', ')),
            // L'adresse entière est montrée avant d'être ouverte.
            if (v('url') != null) Padding(padding: const EdgeInsets.only(left: 134, top: 3), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SelectableText(v('url')!, style: small), Linked(v('url')!)])),
            if (v('transcription') != null)
              Padding(padding: const EdgeInsets.only(left: 134, top: 5), child: SelectableText('« ${v('transcription')} »', minLines: 1, maxLines: 8, style: small.copyWith(fontStyle: FontStyle.italic))),
          ],
          if (x.change?.op == Op.image && stop == null)
            Padding(
                padding: const EdgeInsets.only(left: 134, top: 8),
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: Image.file(File(x.image!), cacheWidth: 900, semanticLabel: tr('Image proposée', 'Proposed image'), errorBuilder: (_, __, ___) => Text(tr('Image illisible', 'Unreadable image'))))),
          if (like.isNotEmpty)
            _line(tr('À vérifier', 'To check'), null,
                tr('Déjà dans l’arbre sous un nom proche : ${[for (final p in like.take(5)) '${p.name} ${p.span}'.trim()].join(' ; ')}', 'Already in the tree under a similar name: ${[for (final p in like.take(5)) '${p.name} ${p.span}'.trim()].join('; ')}')),
          const SizedBox(height: 10),
          Text('${x.client.isEmpty ? tr('L’assistant', 'The assistant') : x.client}${tr(' : ', ': ')}${x.reason}', style: small),
          if ((stop ?? x.failed) != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text((stop ?? x.failed)!, style: small.copyWith(color: C.redSoft))),
          const SizedBox(height: 10),
          Wrap(spacing: 7, runSpacing: 7, children: [
            if (x.kind == 'record')
              Btn(icon: Icons.history_edu, label: tr('Relire et enregistrer', 'Review and save'), onTap: stop != null ? null : () => showDeed(context, st, from: x))
            else
              Btn(icon: x.change?.removes ?? false ? Icons.delete_outline : Icons.check, label: x.change?.removes ?? false ? tr('Retirer de l’arbre', 'Remove from the tree') : tr('Accepter', 'Accept'), onTap: stop != null ? null : () => st.assistant.accept(x)),
            if (before.isNotEmpty)
              Btn(
                  icon: Icons.done_all,
                  label: tr('Accepter les ${before.length + 1} ensemble', 'Accept all ${before.length + 1} together'),
                  tip: [for (final y in before) y.newName, x.subject(t)].join(', '),
                  onTap: () => st.assistant.acceptWith(x)),
            Btn(icon: Icons.close, label: x.change?.removes ?? false ? tr('Garder', 'Keep') : tr('Refuser', 'Refuse'), onTap: () => st.assistant.refuse([x])),
            if (who != null)
              Btn(
                  label: x.creates ? tr('Voir ${who.firstName}', 'See ${who.firstName}') : tr('Voir la fiche', 'See the card'),
                  onTap: () {
                    Navigator.pop(context);
                    st.select(who);
                  }),
          ]),
        ]));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([st, st.assistant]),
      builder: (_, __) {
        final l = st.isOpen ? st.assistant.waiting : const <Proposal>[];
        return AlertDialog(
            title: Text(tr('Propositions à relire', 'Proposals to review')),
            content: SizedBox(
                width: 640,
                height: l.isEmpty ? 60 : 560,
                child: l.isEmpty
                    ? Text(tr('Tout est relu. Ctrl+Z annule une proposition acceptée.', 'All reviewed. Ctrl+Z undoes an accepted proposal.').replaceAll('Ctrl+', Platform.isMacOS ? '⌘' : 'Ctrl+'))
                    : ListView(children: [
                        Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(tr('Un assistant peut se tromper. Ouvrez la source avant d’accepter.', 'An assistant can be wrong. Open the source before accepting.'), style: small)),
                        for (final x in l) _card(context, x),
                      ])),
            actions: [
              if (l.length > 1) TextButton(onPressed: () => st.assistant.refuse(l), child: Text(tr('Tout refuser', 'Refuse all'))),
              TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close'))),
            ]);
      });
}
