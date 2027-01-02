/// Travailler sur plusieurs appareils : la mise en route pas à pas, puis l'état.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../gedcom/format.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import '../model/tree.dart';
import '../share/ledger.dart';
import '../share/sync.dart';
import 'guide.dart';
import 'state.dart';
import 'theme.dart';

Future<void> showShare(BuildContext context, AppState st, {List<(Cloud, Directory)>? clouds, SharedPlace? join}) => showDialog<void>(context: context, builder: (_) => HelpTopic('partage', child: ShareView(st, clouds: clouds, join: join)));

/// Ce qu'il faut faire une fois, service par service.
({List<String> here, List<String> there, String? url, String? note}) cloudGuide(Cloud c, {String? system}) {
  final os = system ?? Platform.operatingSystem, mac = os == 'macos', win = os == 'windows';
  final same = tr('Installez-y le même service et connectez-vous avec le même compte.', 'Install the same service there and sign in with the same account.');
  final open = tr('Installez Filiation, ouvrez-le, puis cliquez sur « Rejoindre un arbre partagé » à l’accueil.', 'Install Filiation, open it, then click “Join a shared tree” on the start screen.');
  final pick = tr('L’arbre apparaît dans la liste : cliquez sur « Rejoindre ». S’il manque, attendez quelques minutes que le service ait fini de le copier.', 'The tree appears in the list: click “Join”. If it is missing, give the service a few minutes to finish copying it.');
  final back = tr('Revenez ici : le service sera reconnu.', 'Come back here: the service will be recognised.');
  return switch (c) {
    Cloud.onedrive => (
        here: [
          win ? tr('OneDrive est déjà dans Windows. Cherchez « OneDrive » dans le menu Démarrer et connectez-vous avec votre compte Microsoft.', 'OneDrive comes with Windows. Search for “OneDrive” in the Start menu and sign in with your Microsoft account.')
              : tr('Installez OneDrive et connectez-vous avec votre compte Microsoft.', 'Install OneDrive and sign in with your Microsoft account.'),
          back
        ],
        there: [same, open, pick],
        url: win ? null : 'https://www.microsoft.com/microsoft-365/onedrive/download',
        note: tr('Le plus simple entre un PC et un Mac, car il est déjà installé sur la plupart des PC.', 'The simplest between a PC and a Mac, since most PCs already have it.')
      ),
    Cloud.icloud => (
        here: [
          mac ? tr('Ouvrez Réglages Système, cliquez sur votre nom, puis iCloud, et activez iCloud Drive.', 'Open System Settings, click your name, then iCloud, and turn on iCloud Drive.')
              : tr('Installez « iCloud pour Windows » depuis le Microsoft Store, connectez-vous avec votre compte Apple et cochez iCloud Drive.', 'Install “iCloud for Windows” from the Microsoft Store, sign in with your Apple account and tick iCloud Drive.'),
          back
        ],
        there: [same, open, pick],
        url: mac ? null : 'https://support.apple.com/icloud',
        note: tr('Le plus simple entre deux Mac.', 'The simplest between two Macs.')
      ),
    Cloud.google => (
        here: [tr('Installez « Google Drive pour ordinateur » et connectez-vous avec votre compte Google. Le site seul ne suffit pas.', 'Install “Google Drive for desktop” and sign in with your Google account. The website alone is not enough.'), back],
        there: [same, open, pick],
        url: 'https://www.google.com/drive/download/',
        note: null
      ),
    Cloud.dropbox => (
        here: [tr('Installez l’application Dropbox pour ordinateur et connectez-vous.', 'Install the Dropbox desktop app and sign in.'), back],
        there: [same, open, pick],
        url: 'https://www.dropbox.com/install',
        note: null
      ),
    Cloud.other => (
        here: [
          tr('Prenez un service qui copie un dossier sur chacun de vos ordinateurs, comme Nextcloud, kDrive ou Syncthing, et installez son application.', 'Use a service that copies a folder to each of your computers, such as Nextcloud, kDrive or Syncthing, and install its app.'),
          tr('Cliquez sur « Choisir un dossier » et indiquez un dossier qu’il copie.', 'Click “Choose a folder” and pick a folder it copies.')
        ],
        there: [
          tr('Installez le même service et attendez que le dossier arrive.', 'Install the same service and wait for the folder to arrive.'),
          open,
          tr('Cliquez sur « Choisir un dossier » et indiquez le dossier qui porte le nom de l’arbre.', 'Click “Choose a folder” and pick the folder named after the tree.')
        ],
        url: null,
        note: tr('Un disque réseau visible des deux ordinateurs convient aussi.', 'A network drive both computers can see works too.')
      ),
  };
}

class ShareView extends StatefulWidget {
  final AppState st;
  final List<(Cloud, Directory)>? clouds;

  /// Arbre que l'on a voulu ouvrir depuis son dossier commun.
  final SharedPlace? join;
  const ShareView(this.st, {super.key, this.clouds, this.join});
  @override
  State<ShareView> createState() => _ShareViewState();
}

class _ShareViewState extends State<ShareView> {
  AppState get st => widget.st;
  Share get s => st.share;
  late List<(Cloud, Directory)> clouds = widget.clouds ?? cloudFolders();
  late Cloud pick = clouds.firstOrNull?.$1 ?? (Platform.isMacOS ? Cloud.icloud : Cloud.onedrive);
  List<(Cloud, SharedPlace)> found = [];
  late final name = TextEditingController(text: s.on ? s.name : Platform.localHostname.replaceAll(RegExp(r'\.(local|lan|home)$'), ''));
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    if (widget.clouds == null) clouds = cloudFolders();
    final l = await sharedTrees(clouds);
    final j = widget.join;
    if (j != null && !l.any((x) => x.$2.id == j.id)) l.insert(0, (Cloud.other, j));
    if (mounted) setState(() => found = l);
  }

  Future<void> _do(Future<void> Function() f) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await f();
    } on ShareError catch (e) {
      error = e.message;
    } on FileSystemException catch (e) {
      error = tr('Ce dossier n’a pas pu être utilisé : ${e.osError?.message ?? e.message}', 'This folder could not be used: ${e.osError?.message ?? e.message}');
    } on GedcomFormatException catch (e) {
      error = e.message;
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _share(Directory cloud, {bool inside = true}) => _do(() async {
        final box = inside ? Directory(p.join(cloud.path, 'Filiation')) : cloud;
        await box.create(recursive: true);
        await s.create(box, name.text);
      });

  Future<void> _join(SharedPlace x) async {
    final bar = ScaffoldMessenger.of(context), nav = Navigator.of(context);
    await _do(() async {
      final docs = await getApplicationDocumentsDirectory();
      await s.join(x, Directory(p.join(docs.path, 'Filiation')), name.text);
      nav.pop();
      bar.showSnackBar(SnackBar(content: Text(tr('« ${x.title} » est ouvert. Votre copie est dans Documents, dossier Filiation.', '“${x.title}” is open. Your copy is in Documents, Filiation folder.'))));
    });
  }

  /// Un dossier choisi à la main : un arbre à rejoindre, ou l'endroit où partager.
  Future<void> _browse() async {
    final path = await getDirectoryPath();
    if (path == null || !mounted) return;
    final d = Directory(path), x = await SharedPlace.read(d);
    if (x != null) return _join(x);
    if (st.path == null) return setState(() => error = tr('Ce dossier ne contient pas d’arbre partagé.', 'This folder holds no shared tree.'));
    await _share(d, inside: false);
  }

  Widget _steps(String title, List<String> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Section(title),
        for (final (i, t) in l.indexed)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 26, child: Text('${i + 1}.', style: strong.copyWith(color: C.redSoft))),
                Expanded(child: Text(t, style: const TextStyle(height: 1.4))),
              ])),
      ]);

  Widget _nameField() => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: TextField(controller: name, onSubmitted: s.rename, decoration: InputDecoration(labelText: tr('Nom de cet appareil', 'Name of this device'), helperText: tr('Vos autres appareils le verront, par exemple « PC du salon ».', 'Your other devices will see it, for example “Living room PC”.'))));

  Widget _setup() {
    final g = cloudGuide(pick), mine = [for (final (c, d) in clouds) if (c == pick) d], open = st.isOpen;
    final shared = [for (final (c, x) in found) (c, x)];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('Retrouvez le même arbre sur chaque ordinateur, et modifiez-le même en même temps. Filiation passe par un service de stockage que vous avez peut-être déjà ; il ne vous demande ni compte ni mot de passe.',
          'Find the same tree on every computer, and edit it even at the same time. Filiation goes through a storage service you may already have; it never asks for an account or password.')),
      if (shared.isNotEmpty) ...[
        Section(tr('Rejoindre un arbre partagé', 'Join a shared tree')),
        for (final (c, x) in shared)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Expanded(child: Text.rich(TextSpan(children: [TextSpan(text: x.title, style: strong), TextSpan(text: '  ${c.label}', style: small)]))),
                Btn(icon: Icons.login, label: tr('Rejoindre', 'Join'), on: true, onTap: busy ? null : () => _join(x)),
              ])),
      ],
      _nameField(),
      Section(open ? tr('Partager l’arbre ouvert', 'Share the open tree') : tr('Aucun arbre partagé dans la liste ?', 'No shared tree in the list?'), note: tr('Choisissez votre service pour voir les étapes.', 'Choose your service to see the steps.')),
      const SizedBox(height: 8),
      Wrap(spacing: 7, runSpacing: 7, children: [
        for (final c in Cloud.values)
          Semantics(
              selected: pick == c,
              child: Btn(icon: clouds.any((x) => x.$1 == c) ? Icons.check : null, tip: clouds.any((x) => x.$1 == c) ? tr('Installé sur cet ordinateur', 'Installed on this computer') : null, label: c.label, on: pick == c, onTap: () => setState(() => pick = c)))
      ]),
      if (g.note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(g.note!, style: small)),
      if (mine.isEmpty || pick == Cloud.other) ...[
        _steps(tr('Sur cet ordinateur', 'On this computer'), g.here),
        const SizedBox(height: 10),
        Wrap(spacing: 7, runSpacing: 7, children: [
          if (g.url != null) Btn(icon: Icons.open_in_new, label: tr('Ouvrir la page du service', 'Open the service’s page'), onTap: () => launchUrl(Uri.parse(g.url!))),
          if (pick != Cloud.other) Btn(icon: Icons.refresh, label: tr('C’est fait, vérifier', 'Done, check again'), onTap: _look),
        ]),
      ] else if (open) ...[
        const SizedBox(height: 12),
        for (final d in mine)
          Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: FilledButton(
                  onPressed: busy || st.path == null ? null : () => _share(d),
                  child: Text(mine.length == 1 ? tr('Partager « ${_title()} » avec ${pick.label}', 'Share “${_title()}” with ${pick.label}') : tr('Partager dans ${p.basename(d.path)}', 'Share in ${p.basename(d.path)}')))),
        if (st.path == null) Text(tr('Enregistrez d’abord l’arbre : menu, « Enregistrer une copie ».', 'Save the tree first: menu, “Save a copy”.'), style: small),
      ],
      _steps(open ? tr('Ensuite, sur l’autre ordinateur', 'Then, on the other computer') : tr('L’arbre se partage d’abord sur l’ordinateur où il se trouve', 'The tree is first shared from the computer it is on'),
          open ? g.there : [tr('Là-bas, ouvrez l’arbre, puis le menu et « Plusieurs appareils ».', 'There, open the tree, then the menu and “Several devices”.'), tr('Attendez quelques minutes, puis revenez ici et cliquez sur « Vérifier ».', 'Wait a few minutes, then come back here and click “Check”.')]),
      const SizedBox(height: 10),
      Wrap(spacing: 7, runSpacing: 7, children: [
        if (!open) Btn(icon: Icons.refresh, label: tr('Vérifier', 'Check'), onTap: _look),
        Btn(icon: Icons.folder_open, label: tr('Choisir un dossier', 'Choose a folder'), onTap: busy ? null : _browse),
      ]),
      Section(tr('Bon à savoir', 'Good to know')),
      const SizedBox(height: 6),
      Text(tr('Les modifications arrivent en quelques secondes à quelques minutes, selon le service. Sans connexion, continuez à travailler : tout se rejoint au retour. Le service héberge l’arbre et ses images, personnes en vie comprises.',
          'Changes arrive within seconds to a few minutes, depending on the service. Offline, keep working: everything joins up later. The service stores the tree and its images, including living people.'), style: small.copyWith(height: 1.45)),
    ]);
  }

  String _title() => st.path == null ? tr('cet arbre', 'this tree') : p.basenameWithoutExtension(st.path!);

  static String _when(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 2) return tr('à l’instant', 'just now');
    if (d.inHours < 1) return tr('il y a ${d.inMinutes} minutes', '${d.inMinutes} minutes ago');
    if (d.inHours < 24) return tr('il y a ${count(d.inHours, 'heure', 'heures')}', '${count(d.inHours, 'hour', 'hours')} ago');
    return tr('il y a ${count(d.inDays, 'jour', 'jours')}', '${count(d.inDays, 'day', 'days')} ago');
  }

  Widget _status() {
    final (icon, text) = switch (s.state) {
      ShareState.away when s.problem == newerText => (Icons.error_outline, tr('Un autre appareil utilise une version plus récente de Filiation. Mettez celle-ci à jour pour continuer à échanger. Vos modifications sont gardées ici.', 'Another device uses a newer version of Filiation. Update this one to keep exchanging. Your changes are kept here.')),
      ShareState.away => (Icons.cloud_off_outlined, tr('Le dossier partagé n’est pas accessible. Vos modifications partiront dès son retour.', 'The shared folder is not available. Your changes will go out as soon as it is back.')),
      ShareState.broken => (Icons.error_outline, s.problem ?? ''),
      ShareState.waiting => (Icons.hourglass_bottom, tr('Des modifications sont arrivées. Elles s’afficheront à la fermeture de cette fenêtre.', 'Changes have arrived. They will appear when you close this window.')),
      _ => (Icons.cloud_done_outlined, tr('Cet arbre est partagé et à jour.', 'This tree is shared and up to date.')),
    };
    final others = [for (final x in s.peers) if (x.device != s.device) x], sent = s.peers.where((x) => x.device == s.device).firstOrNull?.count ?? 0;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, color: C.redSoft), const SizedBox(width: 10), Expanded(child: Text(text, style: strong))]),
      if (s.disputes.isNotEmpty) ...[
        Section(tr('Deux versions à départager', 'Two versions to choose from'), note: tr('La même ligne a été changée sur deux appareils. Les deux sont gardées tant que vous n’avez pas choisi.', 'The same line was changed on two devices. Both are kept until you choose.')),
        for (final d in s.disputes) _dispute(d),
      ],
      Section(tr('Autres appareils', 'Other devices')),
      if (others.isEmpty)
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr('Aucune modification reçue pour l’instant. Un appareil apparaît ici après sa première modification.', 'No changes received yet. A device appears here after its first change.'), style: small)),
      for (final x in others) Padding(padding: const EdgeInsets.only(top: 7), child: Text.rich(TextSpan(children: [TextSpan(text: x.name, style: strong), TextSpan(text: '  ${tr(count(x.count, 'modification reçue', 'modifications reçues'), count(x.count, 'change received', 'changes received'))}, ${tr('la dernière', 'the latest')} ${_when(x.at)}', style: small)]))),
      if (others.where((x) => x.old).map((x) => x.name).join(', ') case final names when names.isNotEmpty)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('Dernière modification faite avec une version de Filiation antérieure à la 1.0 : $names. Mettez cet appareil à jour si ce n’est pas fait, car il ne signale pas toutes les contradictions.',
                'Last change made with a version of Filiation older than 1.0: $names. Update that device if you have not done so, because it does not report every conflict.'), style: small)),
      const SizedBox(height: 10),
      Text(
          [
            tr('Envoyé d’ici : ${count(sent, 'modification', 'modifications')}.', 'Sent from here: ${count(sent, 'change', 'changes')}.'),
            if (s.checked != null) tr('Dossier vérifié ${_when(s.checked!)}.', 'Folder checked ${_when(s.checked!)}.'),
            if (s.arriving.isNotEmpty) tr('Des modifications sont annoncées, mais le service n’a pas fini de les apporter.', 'Changes are on their way, but the service has not finished delivering them.'),
          ].join(' '),
          style: small),
      const SizedBox(height: 8),
      Btn(icon: Icons.refresh, label: tr('Vérifier maintenant', 'Check now'), onTap: busy ? null : () => _do(s.sync)),
      if (others.isEmpty || s.arriving.isNotEmpty)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('Si rien n’arrive, regardez sur chaque ordinateur que le service est lancé, connecté au même compte et qu’il a fini de synchroniser.', 'If nothing arrives, check on each computer that the service is running, signed in to the same account and done syncing.'), style: small)),
      Builder(builder: (_) {
        final cloud = clouds.where((c) => p.isWithin(c.$2.path, s.folder ?? '')).firstOrNull?.$1 ?? Cloud.other;
        return _steps(tr('Ajouter un autre ordinateur', 'Add another computer'), cloudGuide(cloud).there);
      }),
      _nameField(),
      const SizedBox(height: 14),
      Wrap(spacing: 7, runSpacing: 7, children: [
        Btn(icon: Icons.check, label: tr('Changer le nom', 'Change the name'), onTap: () => s.rename(name.text)),
        Btn(icon: Icons.folder_open, label: tr('Voir le dossier', 'Show the folder'), onTap: () => launchUrl(Uri.directory(s.folder!))),
        if (s.state == ShareState.away)
          Btn(
              icon: Icons.drive_file_move_outline,
              label: tr('Il a changé de place', 'It has moved'),
              onTap: () async {
                final d = await getDirectoryPath();
                if (d != null && mounted) await _do(() => s.relocate(Directory(d)));
              }),
        Btn(
            icon: Icons.link_off,
            danger: true,
            label: tr('Arrêter sur cet appareil', 'Stop on this device'),
            tip: tr('L’arbre reste ici et sur les autres appareils, mais ne suit plus leurs modifications.', 'The tree stays here and on the other devices, but no longer follows their changes.'),
            onTap: busy ? null : () => _do(s.leave)),
      ]),
    ]);
  }

  Widget _dispute(Dispute d) {
    final r = st.tree.persons[d.id] ?? st.tree.families[d.id];
    final who = switch (r) { Person x => x.name, Family f => f.partners.map((x) => x.name).join(tr(' et ', ' and ')), _ => st.tree.sources[d.id]?.title ?? '' };
    String text(GedNode n) => describeLine(n);
    void keep(GedNode drop) => st.edit(tr('Version choisie : $who', 'Version chosen: $who'), (e) => e.rec(d.id).children.removeWhere((c) => flat(c) == flat(drop)));
    return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$who, ${(d.first.tag == 'NAME' ? tr('nom', 'name') : eventLabel(d.first.tag)).toLowerCase()}', style: h3),
          for (final (mine, other, by) in [(d.first, d.second, d.byFirst), (d.second, d.first, d.bySecond)])
            Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Row(children: [
                  Expanded(child: Text.rich(TextSpan(children: [TextSpan(text: text(mine), style: strong), TextSpan(text: '\n$by', style: small)]))),
                  Btn(
                      label: tr('Garder celle-ci', 'Keep this one'),
                      onTap: () {
                        keep(other);
                        s.sync();
                        setState(() {});
                      }),
                ])),
        ]));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([s, st]),
      builder: (_, __) => AlertDialog(
              title: Text(tr('Plusieurs appareils', 'Several devices')),
              content: SizedBox(
                  width: 620,
                  child: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (widget.join != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(tr('Ce fichier est la version de départ d’un arbre partagé : il ne reçoit pas les modifications. Cliquez sur « Rejoindre » pour avoir votre propre copie, qui se met à jour.', 'This file is the starting version of a shared tree: it does not receive changes. Click “Join” to get your own copy, which stays up to date.'), style: strong)),
                    s.on && widget.join == null ? _status() : _setup(),
                    if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Semantics(liveRegion: true, child: Text(error!, style: strong.copyWith(color: C.redSoft)))),
                  ]))),
              actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close')))]));
}

/// Une ligne du fichier, en clair.
String describeLine(GedNode n) {
  if (n.tag == 'NAME') return n.value.replaceAll('/', '').trim();
  final e = Event(n, '', 0);
  return [e.detail, e.date?.label, e.place].nonNulls.join(', ').nonEmpty ?? tr('sans date', 'undated');
}

/// Bandeau : une question à trancher entre deux appareils.
class ShareGuard extends StatelessWidget {
  final AppState st;
  const ShareGuard(this.st, {super.key});
  @override
  Widget build(BuildContext context) => Material(
      color: C.deep,
      child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.red, width: 2))),
          child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(st.share.state == ShareState.broken ? tr('Le partage entre vos appareils est arrêté.', 'Sharing between your devices has stopped.') : tr('Deux appareils ont changé la même information.', 'Two devices changed the same information.'), style: strong),
            Btn(label: st.share.state == ShareState.broken ? tr('Voir pourquoi', 'See why') : tr('Choisir', 'Choose'), onTap: () => showShare(context, st)),
          ])));
}
