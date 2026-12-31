import 'package:flutter/material.dart';

import '../i18n.dart';
import '../install.dart';
import '../update.dart';
import 'state.dart';
import 'theme.dart';
import 'workspace.dart';

/// Bandeau discret en bas de fenêtre quand une version plus récente existe.
class UpdateBar extends StatelessWidget {
  final AppState st;
  const UpdateBar(this.st, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: st.updater,
      builder: (_, __) {
        final u = st.updater, v = u.release?.version;
        if (u.step == UpdateStep.none || v == null) return const SizedBox.shrink();
        return Material(
            color: C.deep,
            child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line))),
                child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(
                      switch (u.step) {
                        UpdateStep.downloading => tr('Téléchargement de Filiation $v : ${(u.progress * 100).round()} %', 'Downloading Filiation $v: ${(u.progress * 100).round()}%'),
                        UpdateStep.preparing => tr('Préparation de Filiation $v…', 'Preparing Filiation $v…'),
                        UpdateStep.ready => tr('Filiation $v est prête. Votre arbre sera enregistré, puis rouvert.', 'Filiation $v is ready. Your tree will be saved, then reopened.'),
                        UpdateStep.done => tr('Filiation $v est dans vos téléchargements. Quittez l’application avant de la remplacer.', 'Filiation $v is in your downloads. Quit the app before replacing it.'),
                        UpdateStep.failed => tr('La mise à jour n’a pas abouti. Votre version actuelle est intacte.', 'The update did not complete. Your current version is untouched.'),
                        _ => tr('Filiation $v est disponible. Vous avez la version $appVersion.', 'Filiation $v is available. You have version $appVersion.'),
                      },
                      style: strong),
                  if (u.step == UpdateStep.failed && u.problem != null) Text(tr('Raison : ${u.problem}.', 'Reason: ${u.problem}.'), style: small),
                  if (Installation.isolated && u.step != UpdateStep.downloading)
                    Text(tr('Pour les mises à jour automatiques, glissez Filiation dans le dossier Applications.', 'For automatic updates, drag Filiation into the Applications folder.'), style: small),
                  if (u.step == UpdateStep.available || u.step == UpdateStep.failed) ...[
                    Btn(icon: Icons.download, label: u.step == UpdateStep.failed ? tr('Réessayer', 'Try again') : u.canInstall ? tr('Mettre à jour', 'Update') : tr('Télécharger', 'Download'), onTap: u.install),
                    if (u.step == UpdateStep.failed && u.canInstall) Btn(label: tr('Télécharger l’archive', 'Download the archive'), onTap: () => u.download()),
                    Btn(label: tr('Nouveautés', 'What’s new'), onTap: u.openPage),
                  ],
                  if (u.step == UpdateStep.ready) Btn(icon: Icons.restart_alt, label: tr('Redémarrer maintenant', 'Restart now'), on: true, onTap: () => _restart(context, st)),
                  if (u.step == UpdateStep.done) Btn(label: tr('Montrer le fichier', 'Show file'), onTap: u.reveal),
                  if (u.step != UpdateStep.downloading && u.step != UpdateStep.preparing) Btn(label: u.step == UpdateStep.done ? tr('Fermer', 'Close') : tr('Plus tard', 'Later'), onTap: u.later),
                ])));
      });
}

/// Enregistre, note l'arbre ouvert pour le retrouver, puis change de version.
Future<void> _restart(BuildContext context, AppState st) async {
  if (!await canLeave(context, st)) return;
  st.prefs.set('reprendre', st.isOpen && !st.isExample ? st.path : null);
  await st.updater.restart();
  st.prefs.set('reprendre', null);
}

/// Version installée, contrôle à la demande et réglage du démarrage.
Future<void> showUpdates(BuildContext context, AppState st) => showDialog<void>(context: context, builder: (_) => _Updates(st));

class _Updates extends StatefulWidget {
  final AppState st;
  const _Updates(this.st);
  @override
  State<_Updates> createState() => _UpdatesState();
}

class _UpdatesState extends State<_Updates> {
  String? answer;
  bool busy = false;

  Future<void> _check() async {
    setState(() => busy = true);
    final r = await widget.st.updater.check();
    if (!mounted) return;
    if (r == true) return Navigator.pop(context); // le bandeau prend le relais
    setState(() {
      busy = false;
      answer = r == null ? tr('GitHub n’a pas répondu. Vérifiez votre connexion.', 'GitHub did not respond. Check your connection.') : tr('Vous avez la dernière version.', 'You have the latest version.');
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text('Filiation $appVersion'),
          content: SizedBox(
              width: 430,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(tr('Vérifier les mises à jour au démarrage', 'Check for updates at startup'), style: strong)),
                  Switch(value: widget.st.checksUpdates, onChanged: (v) => setState(() => widget.st.setChecksUpdates(v))),
                ]),
                Text(tr('Filiation demande à GitHub le numéro de la dernière version. Rien de votre arbre n’est envoyé.', 'Filiation asks GitHub for the latest version number. Nothing from your tree is sent.'), style: small),
                const SizedBox(height: 14),
                Text(busy ? tr('Vérification…', 'Checking…') : answer ?? ''),
              ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close'))),
            FilledButton(onPressed: busy ? null : _check, child: Text(tr('Vérifier maintenant', 'Check now'))),
          ]);
}
