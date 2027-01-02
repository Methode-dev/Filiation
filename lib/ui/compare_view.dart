import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../i18n.dart';
import '../model/compare.dart';
import '../model/tree.dart';
import 'guide.dart';
import 'state.dart';
import 'theme.dart';

Future<void> showCompare(BuildContext context, AppState st, FamilyTree other, String file) =>
    showDialog<void>(context: context, builder: (_) => HelpTopic('comparer', child: Dialog(insetPadding: const EdgeInsets.all(24), child: CompareView(st, other, file))));

enum _Tab { doubts, conflicts, additions, people }

class CompareView extends StatefulWidget {
  final AppState st;
  final FamilyTree other;
  final String file;
  const CompareView(this.st, this.other, this.file, {super.key});
  @override
  State<CompareView> createState() => CompareViewState();
}

class CompareViewState extends State<CompareView> {
  final Map<String, String?> forced = {};
  late Comparison c;
  late _Tab tab;
  bool busy = false;

  bool get _sameFile => widget.st.path != null && p.equals(widget.file, widget.st.path!);

  @override
  void initState() {
    super.initState();
    c = Comparison(widget.st.tree, widget.other, base: _sameFile ? widget.st.base : null);
    tab = _Tab.values.firstWhere((t) => _count(t) > 0, orElse: () => _Tab.people);
  }

  int _count(_Tab t) => switch (t) {
        _Tab.doubts => c.doubts.length,
        _Tab.conflicts => c.conflicts.length,
        _Tab.additions => c.additions.length,
        _Tab.people => c.added.length,
      };

  void _decide(Map<String, String?> choices) => setState(() {
        forced.addAll(choices);
        c = Comparison(c.mine, c.theirs, base: c.base, forced: forced, previous: c);
        if (_count(tab) == 0) tab = _Tab.values.firstWhere((t) => _count(t) > 0, orElse: () => tab);
      });

  Future<void> _merge() async {
    setState(() => busy = true);
    final n = c.taken;
    await widget.st.mergeFrom(c, widget.file);
    if (!mounted) return;
    final bar = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    bar
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
          content: Text(tr('Fusion faite, ${count(n, 'changement repris', 'changements repris')}.', 'Merged, ${count(n, 'change', 'changes')} applied.')),
          action: SnackBarAction(label: tr('Annuler', 'Undo'), onPressed: widget.st.undo)));
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 980, maxHeight: 780),
      child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 22, 26, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_sameFile ? tr('Ce qui a changé dans le fichier', 'What changed in the file') : tr('Fusionner ${p.basename(widget.file)}', 'Merge ${p.basename(widget.file)}'), style: h2),
            const SizedBox(height: 6),
            Text(_summary(), style: const TextStyle(height: 1.4)),
            const SizedBox(height: 14),
            if (c.isEmpty)
              const Spacer()
            else ...[
              Wrap(spacing: 7, runSpacing: 7, children: [
                for (final t in _Tab.values)
                  if (_count(t) > 0) Btn(label: '${_name(t)}  ${_count(t)}', on: tab == t, onTap: () => setState(() => tab = t)),
              ]),
              const SizedBox(height: 12),
              _bulk(),
              const Divider(height: 14),
              Expanded(child: _list()),
            ],
            const Divider(height: 1),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: Text(
                      c.doubts.isNotEmpty
                          ? tr('Tranchez d’abord les fiches à rapprocher.', 'Settle the records to match first.')
                          : tr('La fusion s’annule d’un coup. L’original est copié dans le dossier « sauvegardes ».', 'The merge can be undone in one step. The original is copied to the backup folder.'),
                      style: small)),
              TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close'))),
              const SizedBox(width: 8),
              if (!c.isEmpty)
                FilledButton(
                    onPressed: busy || c.doubts.isNotEmpty || (c.taken == 0 && !_sameFile) ? null : _merge,
                    child: Text(c.taken == 0 ? tr('Garder mon arbre', 'Keep my tree') : tr('Fusionner (${c.taken})', 'Merge (${c.taken})')))
              else if (_sameFile)
                FilledButton(onPressed: busy ? null : _merge, child: Text(tr('Continuer', 'Continue'))),
            ])
          ])));

  static String _name(_Tab t) => switch (t) {
        _Tab.doubts => tr('À rapprocher', 'To match'),
        _Tab.conflicts => tr('À départager', 'Conflicts'),
        _Tab.additions => tr('Compléments', 'Additions'),
        _Tab.people => tr('Nouvelles personnes', 'New people'),
      };

  String _summary() {
    final same = count(c.identical, tr('personne est identique', 'person is identical'), tr('personnes sont identiques', 'people are identical'));
    final mine = c.onlyMine == 0
        ? ''
        : tr(' ${count(c.onlyMine, 'personne n’existe que dans votre arbre et y reste', 'personnes n’existent que dans votre arbre et y restent')}.',
            ' ${count(c.onlyMine, 'person exists', 'people exist')} only in your tree and will stay.');
    return '${c.isEmpty ? tr('Rien à reprendre. ', 'Nothing to bring in. ') : ''}$same.$mine';
  }

  Widget _bulk() {
    void all(bool v) => setState(() {
          switch (tab) {
            case _Tab.people:
              for (final n in c.added) {
                n.take = v;
              }
            case _Tab.conflicts:
              for (final x in c.conflicts) {
                x.take = v;
              }
            case _:
              for (final x in c.additions) {
                x.take = v;
              }
          }
        });
    final (hint, a, b) = switch (tab) {
      _Tab.doubts => (tr('Ces fiches se ressemblent. Est-ce la même personne ?', 'These records look alike. Are they the same person?'), tr('Toutes les mêmes', 'All the same'), tr('Toutes différentes', 'All different')),
      _Tab.conflicts => (tr('Les deux fichiers se contredisent. Votre version est gardée sauf choix contraire.', 'The two files disagree. Yours is kept unless you choose otherwise.'), tr('Tout du fichier', 'All from file'), tr('Tout de mon arbre', 'All from my tree')),
      _Tab.additions => (tr('Des informations qui manquent dans votre arbre, ou plus précises.', 'Details your tree lacks, or more precise ones.'), tr('Tout prendre', 'Take all'), tr('Ne rien prendre', 'Take none')),
      _Tab.people => (tr('Des personnes absentes de votre arbre, avec leurs liens.', 'People missing from your tree, with their links.'), tr('Tout prendre', 'Take all'), tr('Ne rien prendre', 'Take none')),
    };
    final doubt = tab == _Tab.doubts;
    return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(hint, style: small.copyWith(fontSize: 14)),
      Btn(label: a, onTap: () => doubt ? _decide({for (final d in c.doubts) d.theirs.id: d.mine.id}) : all(true)),
      Btn(label: b, onTap: () => doubt ? _decide({for (final d in c.doubts) d.theirs.id: null}) : all(false)),
    ]);
  }

  Widget _list() {
    final rows = switch (tab) {
      _Tab.doubts => [for (final d in c.doubts) () => _doubt(d)],
      _Tab.conflicts => [for (final x in c.conflicts) () => _conflict(x)],
      _Tab.additions => [for (final x in c.additions) () => _addition(x)],
      _Tab.people => [for (final n in c.added) () => _newcomer(n)],
    };
    return ListView.builder(
        key: ValueKey(tab),
        itemCount: rows.length,
        itemBuilder: (_, i) => Container(decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.line))), padding: const EdgeInsets.symmetric(vertical: 9), child: rows[i]()));
  }

  Widget _tick(bool v, ValueChanged<bool> set, List<Widget> body) => Semantics(
      checked: v,
      child: InkWell(
          onTap: () => setState(() => set(!v)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(v ? Icons.check_box : Icons.check_box_outline_blank, color: v ? C.red : C.dim, size: 21),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: body)),
          ])));

  static String _kin(Person p) => [
        if (p.parents.isNotEmpty) tr('enfant de ${p.parents.map((q) => q.name).join(tr(' et ', ' and '))}', 'child of ${p.parents.map((q) => q.name).join(' and ')}'),
        if (p.partners.isNotEmpty) 'x ${p.partners.map((q) => q.name).join(', ')}',
      ].join(', ');

  Widget _newcomer(Newcomer n) => _tick(n.take, (v) => n.take = v, [
        Text.rich(TextSpan(children: [TextSpan(text: n.person.name, style: strong), TextSpan(text: '   ${n.person.span}', style: small)])),
        if (_kin(n.person).isNotEmpty) Text(_kin(n.person), style: small),
      ]);

  Widget _addition(Change x) => _tick(x.take, (v) => x.take = v, [
        Text(x.person.name, style: strong),
        Text('${x.label} : ${x.theirs}', maxLines: 4, overflow: TextOverflow.ellipsis),
        if (x.mine != null) Text(tr('dans votre arbre : ${x.mine}', 'in your tree: ${x.mine}'), style: small),
      ]);

  Widget _side(String title, String text, bool on, VoidCallback f) => Expanded(
      child: Semantics(
          selected: on,
          button: true,
          child: InkWell(
              onTap: f,
              child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(border: Border.all(color: on ? C.red : C.line, width: 2), borderRadius: BorderRadius.circular(6)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: small), const SizedBox(height: 2), Text(text, style: on ? strong : null)])))));

  Widget _conflict(Change x) {
    final other = c.match.entries.where((e) => e.value == x.person).firstOrNull?.key;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text.rich(TextSpan(children: [TextSpan(text: x.person.name, style: strong), TextSpan(text: '   ${x.label}', style: small)]))),
        if (other != null) Btn(label: tr('Ce sont deux personnes', 'Two different people'), onTap: () => _decide({other: null})),
      ]),
      const SizedBox(height: 7),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _side(tr('Votre arbre', 'Your tree'), x.mine ?? '', !x.take, () => setState(() => x.take = false)),
        const SizedBox(width: 10),
        _side(tr('Le fichier', 'The file'), x.theirs, x.take, () => setState(() => x.take = true)),
      ])
    ]);
  }

  Widget _doubt(Doubt d) {
    Widget who(String title, Person q) => Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: small),
          Text(q.name, style: strong),
          Text([q.vitals, q.birthPlace].nonNulls.where((s) => s.isNotEmpty).join(', '), style: small),
          if (_kin(q).isNotEmpty) Text(_kin(q), style: small),
        ]));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [who(tr('Votre arbre', 'Your tree'), d.mine), const SizedBox(width: 20), who(tr('Le fichier', 'The file'), d.theirs)]),
      const SizedBox(height: 9),
      Wrap(spacing: 7, children: [
        Btn(label: tr('Même personne', 'Same person'), onTap: () => _decide({d.theirs.id: d.mine.id})),
        Btn(label: tr('Deux personnes', 'Two people'), onTap: () => _decide({d.theirs.id: null})),
      ])
    ]);
  }
}
