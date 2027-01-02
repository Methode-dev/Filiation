import 'package:flutter/material.dart';

import '../i18n.dart';
import '../install.dart';
import '../update.dart';
import 'guide.dart';
import 'state.dart';
import 'theme.dart';
import 'workspace.dart';

String _line(Updater u) {
  final v = u.release?.version;
  return switch (u.step) {
    UpdateStep.downloading => tr('Téléchargement de Filiation $v : ${(u.progress * 100).round()} %', 'Downloading Filiation $v: ${(u.progress * 100).round()}%'),
    UpdateStep.preparing => tr('Préparation de Filiation $v…', 'Preparing Filiation $v…'),
    UpdateStep.ready => tr('Filiation $v est prête. Votre arbre sera enregistré, puis rouvert.', 'Filiation $v is ready. Your tree will be saved, then reopened.'),
    UpdateStep.done => tr('Filiation $v est dans vos téléchargements. Quittez l’application avant de la remplacer.', 'Filiation $v is in your downloads. Quit the app before replacing it.'),
    UpdateStep.failed => tr('La mise à jour n’a pas abouti. Votre version actuelle est intacte.', 'The update did not complete. Your current version is untouched.'),
    _ => tr('Vous avez la version $appVersion.', 'You have version $appVersion.'),
  };
}

String? _reason(Updater u) => u.step == UpdateStep.failed && u.problem != null ? tr('Raison : ${u.problem}.', 'Reason: ${u.problem}.') : null;
bool _running(Updater u) => u.step == UpdateStep.downloading || u.step == UpdateStep.preparing;
String _isolated() => tr('Pour les mises à jour automatiques, glissez Filiation dans le dossier Applications.', 'For automatic updates, drag Filiation into the Applications folder.');

/// Annonce une nouvelle version au centre de la fenêtre, et suit l'installation.
/// Un clic à côté ne la ferme pas : il faut choisir.
Future<void> showUpdate(BuildContext context, AppState st) => showDialog<void>(context: context, barrierDismissible: false, builder: (_) => HelpTopic('mise-a-jour', child: _Update(st)));

class _Update extends StatelessWidget {
  final AppState st;
  const _Update(this.st);
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: st.updater,
      builder: (context, _) {
        final u = st.updater, v = u.release?.version, summary = isFrench ? u.release?.summary : null, reason = _reason(u);
        void close() => Navigator.pop(context);
        return AlertDialog(
            icon: Icon(u.step == UpdateStep.failed ? Icons.error_outline : Icons.system_update_alt, size: 40, color: C.red),
            title: Text(
                switch (u.step) {
                  UpdateStep.downloading || UpdateStep.preparing => tr('Mise à jour en cours', 'Updating'),
                  UpdateStep.ready => tr('Filiation $v est prête', 'Filiation $v is ready'),
                  UpdateStep.done => tr('Filiation $v est téléchargée', 'Filiation $v is downloaded'),
                  UpdateStep.failed => tr('La mise à jour a échoué', 'The update failed'),
                  _ => tr('Filiation $v est disponible', 'Filiation $v is available'),
                },
                textAlign: TextAlign.center),
            content: SizedBox(
                width: 430,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (u.step == UpdateStep.available && summary != null) ...[Text(summary, style: strong), const SizedBox(height: 10)],
                  Text(switch (u.step) {
                    UpdateStep.ready => tr('Votre arbre sera enregistré, puis rouvert dans la nouvelle version.', 'Your tree will be saved, then reopened in the new version.'),
                    UpdateStep.failed => tr('Votre version actuelle est intacte, et votre arbre aussi.', 'Your current version is untouched, and so is your tree.'),
                    _ => _line(u),
                  }),
                  if (_running(u)) ...[const SizedBox(height: 14), LinearProgressIndicator(minHeight: 6, borderRadius: BorderRadius.circular(3), color: C.red, backgroundColor: C.line, value: u.step == UpdateStep.downloading ? u.progress : null)],
                  if (reason != null) ...[const SizedBox(height: 10), Text(reason, style: small)],
                  if (Installation.isolated && !_running(u)) ...[const SizedBox(height: 10), Text(_isolated(), style: small)],
                ])),
            actions: switch (u.step) {
              UpdateStep.downloading || UpdateStep.preparing => [TextButton(onPressed: close, child: Text(tr('Continuer en arrière-plan', 'Continue in the background')))],
              UpdateStep.ready => [
                  TextButton(onPressed: close, child: Text(tr('Plus tard', 'Later'))),
                  FilledButton(onPressed: () => _restart(context, st), child: Text(tr('Redémarrer maintenant', 'Restart now'))),
                ],
              UpdateStep.done => [
                  TextButton(onPressed: () => _leave(context, u), child: Text(tr('Fermer', 'Close'))),
                  FilledButton(onPressed: u.reveal, child: Text(tr('Montrer le fichier', 'Show file'))),
                ],
              _ => [
                  TextButton(onPressed: u.openPage, child: Text(tr('Nouveautés', 'What’s new'))),
                  TextButton(onPressed: () => _leave(context, u), child: Text(tr('Plus tard', 'Later'))),
                  if (u.step == UpdateStep.failed && u.canInstall) TextButton(onPressed: () => u.download(), child: Text(tr('Télécharger l’archive', 'Download the archive'))),
                  FilledButton(onPressed: u.install, child: Text(u.step == UpdateStep.failed ? tr('Réessayer', 'Try again') : u.canInstall ? tr('Mettre à jour', 'Update') : tr('Télécharger', 'Download'))),
                ],
            });
      });
}

void _leave(BuildContext context, Updater u) {
  Navigator.pop(context);
  u.later();
}

/// En bas de fenêtre, la suite d'une mise à jour laissée en arrière-plan.
class UpdateBar extends StatelessWidget {
  final AppState st;
  const UpdateBar(this.st, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: st.updater,
      builder: (_, __) {
        final u = st.updater, reason = _reason(u);
        if (u.step == UpdateStep.none || u.step == UpdateStep.available || u.asking || u.release == null) return const SizedBox.shrink();
        return Material(
            color: C.deep,
            child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line))),
                child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(_line(u), style: strong),
                  if (reason != null) Text(reason, style: small),
                  if (Installation.isolated && !_running(u)) Text(_isolated(), style: small),
                  if (u.step == UpdateStep.failed) ...[
                    Btn(icon: Icons.download, label: tr('Réessayer', 'Try again'), onTap: u.install),
                    if (u.canInstall) Btn(label: tr('Télécharger l’archive', 'Download the archive'), onTap: () => u.download()),
                    Btn(label: tr('Nouveautés', 'What’s new'), onTap: u.openPage),
                  ],
                  if (u.step == UpdateStep.ready) Btn(icon: Icons.restart_alt, label: tr('Redémarrer maintenant', 'Restart now'), on: true, onTap: () => _restart(context, st)),
                  if (u.step == UpdateStep.done) Btn(label: tr('Montrer le fichier', 'Show file'), onTap: u.reveal),
                  if (!_running(u)) Btn(label: u.step == UpdateStep.done ? tr('Fermer', 'Close') : tr('Plus tard', 'Later'), onTap: u.later),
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
Future<void> showUpdates(BuildContext context, AppState st) => showDialog<void>(context: context, builder: (_) => HelpTopic('mise-a-jour', child: _Updates(st)));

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
    if (r == true) return Navigator.pop(context); // le message de mise à jour prend le relais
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
                MergeSemantics(child: Row(children: [
                  Expanded(child: Text(tr('Vérifier les mises à jour au démarrage', 'Check for updates at startup'), style: strong)),
                  Switch(value: widget.st.checksUpdates, onChanged: (v) => setState(() => widget.st.setChecksUpdates(v))),
                ])),
                Text(tr('Filiation demande à GitHub le numéro de la dernière version. Rien de votre arbre n’est envoyé.', 'Filiation asks GitHub for the latest version number. Nothing from your tree is sent.'), style: small),
                const SizedBox(height: 14),
                Text(busy ? tr('Vérification…', 'Checking…') : answer ?? ''),
              ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close'))),
            FilledButton(onPressed: busy ? null : _check, child: Text(tr('Vérifier maintenant', 'Check now'))),
          ]);
}
