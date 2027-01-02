/// Les preuves d'un lien, le chemin entre deux personnes et la liste à consolider.
library;


import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../gedcom/store.dart';
import '../gedcom/date.dart';
import '../i18n.dart';
import '../model/proof.dart';
import '../model/register.dart';
import '../report/chain.dart';
import '../report/report.dart' show Report;
import '../report/writers.dart';
import '../model/tree.dart';
import 'guide.dart';
import 'batch.dart' show sayDone;
import 'deed_view.dart';
import 'forms.dart';
import 'person_card.dart' show CitationView, Linked, MediaThumb, MenuBtn, PersonRow, citationText, showMedia;
import 'register_view.dart';
import 'state.dart';
import 'theme.dart';

IconData stateIcon(LinkState s) => switch (s) {
      LinkState.contested => Icons.error_outline,
      LinkState.none => Icons.help_outline,
      LinkState.review => Icons.find_in_page_outlined,
      LinkState.supported => Icons.check,
      LinkState.proven => Icons.verified_outlined,
    };

Color stateInk(LinkState s) => switch (s) { LinkState.contested => C.redSoft, LinkState.proven || LinkState.supported => C.wool, _ => C.dim };

String linkText(Link l) => tr('${l.$1.name}, enfant de ${l.$2.name}', '${l.$1.name}, child of ${l.$2.name}');

/// L'état d'un lien : un signe et son nom, jamais une couleur seule.
class StateMark extends StatelessWidget {
  final LinkState s;
  final bool known;
  const StateMark(this.s, {super.key, this.known = false});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(stateIcon(s), size: 17, color: stateInk(s)),
        const SizedBox(width: 5),
        Flexible(child: Text(known ? tr('Connu de la famille', 'Known in the family') : s.label, style: small.copyWith(color: stateInk(s), fontWeight: FontWeight.w600))),
      ]);
}

/// Le signe seul, à côté du nom d'un parent.
class LinkBtn extends StatelessWidget {
  final AppState st;
  final Link l;
  const LinkBtn(this.st, this.l, {super.key});
  @override
  Widget build(BuildContext context) {
    final all = Proofs.of(st.tree), s = all.state(l);
    final text = tr('${all.known(l) ? 'Connu de la famille' : s.label} : voir ce qui prouve ce lien', '${all.known(l) ? 'Known in the family' : s.label}: see what proves this link');
    return Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Tooltip(
            message: text,
            excludeFromSemantics: true,
            child: InkWell(
                borderRadius: BorderRadius.circular(5),
                onTap: () => showProofs(context, st, [l]),
                child: Padding(padding: const EdgeInsets.all(5), child: Icon(stateIcon(s), size: 19, color: stateInk(s), semanticLabel: text)))));
  }
}

class _Frame extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Frame(this.title, this.children);
  @override
  Widget build(BuildContext context) => AlertDialog(
      title: Text(title),
      content: SizedBox(width: 640, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close')))]);
}

// --------------------------------------------------------------- un ou des liens

/// Ce qui prouve chacun de ces liens, et les actes encore à relire.
Future<void> showProofs(BuildContext context, AppState st, List<Link> links) => showDialog<void>(
    context: context,
    builder: (_) => HelpTopic('preuve', child: ListenableBuilder(
        listenable: st,
        builder: (ctx, _) {
          // L'arbre a pu changer entre-temps.
          final now = [for (final (a, b) in links) (st.tree.persons[a.id], st.tree.persons[b.id])];
          final live = <Link>[for (final (a, b) in now) if (a != null && b != null && a.parents.contains(b)) (a, b)];
          return _Frame(links.length == 1 ? tr('Preuves du lien', 'Evidence for this link') : tr('Preuves des liens', 'Evidence for these links'), [
            for (final (i, l) in live.indexed) ...[if (i > 0) const SizedBox(height: 22), _LinkProofs(st, l)],
          ]);
        })));

class _LinkProofs extends StatelessWidget {
  final AppState st;
  final Link l;
  const _LinkProofs(this.st, this.l);

  @override
  Widget build(BuildContext context) {
    final all = Proofs.of(st.tree), proofs = all.proofs(l), unread = all.unread(l), hint = all.hint(l);
    final acts = [if (hint != null) hint.$1, for (final a in unread) if (a.cite.node != hint?.$1.cite.node) a];
    final known = proofs.any((p) => p.knownByFamily);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(linkText(l), style: h3),
      const SizedBox(height: 5),
      StateMark(all.state(l), known: all.known(l)),
      for (final p in proofs) _ProofCard(st, l, p),
      if (acts.isNotEmpty) ...[
        Section(tr('Actes cités, à relire', 'Cited records to review'), note: tr('Une source sur la fiche ne prouve pas les parents : dites ce que l’acte apporte à ce lien.', 'A source on the record does not prove the parents: say what it brings to this link.')),
        for (final a in acts) _ActCard(st, [l], a),
      ],
      const SizedBox(height: 12),
      Wrap(spacing: 7, runSpacing: 7, children: [
        Btn(icon: Icons.add, label: tr('Ajouter une preuve', 'Add evidence'), onTap: () => editProof(context, st, l)),
        Btn(icon: Icons.history_edu, label: tr('Saisir l’acte', 'Enter the record'), onTap: () => showDeed(context, st, about: l.$1)),
        if (!known && all.state(l) != LinkState.proven)
          Btn(
              icon: Icons.people_outline,
              label: tr('Connu de la famille', 'Known in the family'),
              tip: tr('Un souvenir direct appuie le lien sans le prouver. Il ne sera plus signalé comme à consolider.', 'First-hand memory supports the link without proving it. It will no longer be listed as needing evidence.'),
              onTap: () => st.edit(tr('Lien connu de la famille', 'Link known in the family'), (e) => writeProof(e, l, role: ProofRole.supports, known: true, by: st.share.name, date: today()))),
      ]),
    ]);
  }
}

String today() {
  const months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
  final d = DateTime.now();
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String signed(String by, GedDate? date) => by.isEmpty ? date?.label ?? '' : [by, date?.label].nonNulls.join(', ');

class _ProofCard extends StatelessWidget {
  final AppState st;
  final Link l;
  final Proof p;
  const _ProofCard(this.st, this.l, this.p);

  Future<void> _aside(BuildContext context) {
    final why = TextEditingController(text: p.aside ?? '');
    return showForm(context,
        title: tr('Écarter cette contradiction', 'Set this contradiction aside'),
        watch: why,
        saveLabel: tr('Écarter', 'Set aside'),
        children: [
          Text(tr('Dites pourquoi elle ne compte plus. Elle restera visible ici avec votre explication.', 'Say why it no longer counts. It stays visible here with your explanation.')),
          gapH,
          field(why, tr('Explication', 'Explanation'), lines: 3, focus: true),
        ],
        onSave: () => why.text.trim().isEmpty ? null : () => st.edit(tr('Contradiction écartée', 'Contradiction set aside'), (e) => setAside(e, p, why.text)));
  }

  @override
  Widget build(BuildContext context) {
    final out = p.aside != null, contra = p.role == ProofRole.contradicts;
    final sign = signed(p.by ?? '', p.date);
    return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.knownByFamily ? p.title : '${p.role.label}${tr(' : ', ': ')}${p.title}', style: strong.copyWith(color: contra && !out ? C.redSoft : null)),
              if (p.page != null) Linked(p.page!),
              if (p.quality != null) Text(p.quality == 2 ? tr('${qualityLabel(2)} (copie)', '${qualityLabel(2)} (copy)') : qualityLabel(p.quality!), style: small),
            ])),
            Btn(icon: Icons.edit_outlined, tip: tr('Modifier cette preuve', 'Edit this evidence'), onTap: p.knownByFamily ? null : () => editProof(context, st, l, old: p)),
            const SizedBox(width: 5),
            Btn(icon: Icons.close, tip: tr('Retirer cette preuve', 'Remove this evidence'), onTap: () => st.edit(tr('Preuve retirée', 'Evidence removed'), (e) => dropProof(e, p))),
          ]),
          if (p.passage != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('« ${p.passage} »', style: const TextStyle(fontStyle: FontStyle.italic))),
          if (p.remark != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(p.remark!)),
          if (p.images.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 7, runSpacing: 7, children: [for (final m in p.images) MediaThumb(st, m, size: 64, onTap: () => showMedia(context, st, m, text: p.transcript))])),
          if (out) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${tr('Écartée : ', 'Set aside: ')}${p.aside}', style: strong)),
          if (sign.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(sign, style: small)),
          if (contra)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: out
                    ? Btn(label: tr('La reprendre en compte', 'Count it again'), onTap: () => st.edit(tr('Contradiction rétablie', 'Contradiction restored'), (e) => setAside(e, p, '')))
                    : Btn(label: tr('Écarter avec une explication', 'Set aside with an explanation'), onTap: () => _aside(context))),
        ]));
  }
}

/// Un acte déjà cité, et la question posée pour chaque lien.
class _ActCard extends StatelessWidget {
  final AppState st;
  final List<Link> links;
  final Act a;
  const _ActCard(this.st, this.links, this.a);
  @override
  Widget build(BuildContext context) => Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: C.line), borderRadius: BorderRadius.circular(6)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text([a.event.label, a.event.date?.label].nonNulls.join(', '), style: strong),
        CitationView(st, a.cite),
        for (final l in links) _Ask(st, l, a),
      ]));
}

/// « Cet acte prouve-t-il ce lien ? » : une réponse par parent.
class _Ask extends StatelessWidget {
  final AppState st;
  final Link l;
  final Act a;
  const _Ask(this.st, this.l, this.a);

  void _say(BuildContext context, ProofRole r, String? passage) {
    // Sans fiabilité, « prouve » resterait un simple appui : on la demande.
    if (r == ProofRole.contradicts || (r == ProofRole.proves && a.cite.quality == null)) {
      editProof(context, st, l, act: a, role: r);
      return;
    }
    st.edit(tr('Preuve : ${r.label.toLowerCase()}', 'Evidence: ${r.label.toLowerCase()}'), (e) => writeProof(e, l, role: r, source: a.cite.sourceId ?? a.cite.inline ?? '', page: a.cite.page ?? '', quality: a.cite.quality, passage: passage ?? '', by: st.share.name, date: today()));
  }

  @override
  Widget build(BuildContext context) {
    final said = Proofs.of(st.tree).proofs(l).where((p) => p.act?.cite.node == a.cite.node).firstOrNull;
    final passage = Proofs.passage(a.cite.quote, l.$2);
    return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Nomme-t-il ${l.$2.name} comme ${l.$2.isFemale ? 'mère' : l.$2.isMale ? 'père' : 'parent'} de ${l.$1.firstName} ?', 'Does it name ${l.$2.name} as ${l.$2.isFemale ? 'mother' : l.$2.isMale ? 'father' : 'parent'} of ${l.$1.firstName}?'), style: strong),
          if (passage != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text('« $passage »', style: small.copyWith(fontStyle: FontStyle.italic))),
          const SizedBox(height: 7),
          Wrap(spacing: 7, runSpacing: 7, children: [
            for (final r in ProofRole.values)
              Semantics(
                  selected: said?.role == r,
                  child: Btn(
                      label: switch (r) { ProofRole.proves => tr('Il le prouve', 'It proves it'), ProofRole.supports => tr('Il l’appuie', 'It supports it'), ProofRole.contradicts => tr('Il le contredit', 'It contradicts it'), ProofRole.silent => tr('Il n’en dit rien', 'It says nothing') },
                      on: said?.role == r,
                      onTap: said != null ? null : () => _say(context, r, passage))),
          ]),
        ]));
  }
}

/// Un acte qui vient d'être saisi ou relu : prouve-t-il chacun de ces liens ?
Future<void> askLinks(BuildContext context, AppState st, List<Link> links, Citation cite) => showDialog<void>(
    context: context,
    builder: (_) => HelpTopic('preuve', child: ListenableBuilder(
        listenable: st,
        builder: (ctx, _) {
          final all = Proofs.of(st.tree), page = fold(cite.page ?? '');
          final cards = <Widget>[];
          for (final (a, b) in links) {
            final child = st.tree.persons[a.id], parent = st.tree.persons[b.id];
            if (child == null || parent == null || !child.parents.contains(parent)) continue;
            final act = all.acts(child).where((x) => x.cite.sourceId == cite.sourceId && fold(x.cite.page ?? '') == page).firstOrNull;
            if (act != null) cards.add(_Ask(st, (child, parent), act));
          }
          final names = {for (final l in links) l.$1}.map((p) => p.firstName).join(tr(' et ', ' and '));
          return _Frame(tr('Que prouve cet acte ?', 'What does this record prove?'), [
            Text(tr('Il nomme des parents de $names. Répondez pour chacun ; vous pourrez changer d’avis depuis leurs fiches.', 'It names parents of $names. Answer for each; you can change your mind later from their records.')),
            Padding(padding: const EdgeInsets.only(top: 10), child: CitationView(st, cite)),
            ...cards,
          ]);
        })));

/// Relire un acte cité pour tous les liens qu'il peut prouver.
Future<void> reviewActs(BuildContext context, AppState st, List<Link> links, List<Act> acts) => showDialog<void>(
    context: context,
    builder: (_) => HelpTopic('preuve', child: ListenableBuilder(
        listenable: st,
        builder: (ctx, _) => _Frame(tr('Relire l’acte', 'Review the record'), [
              for (final old in acts)
                if (_fresh(st, old) case final a?)
                  _ActCard(st, [
                    for (final (c, p) in links)
                      if (st.tree.persons[c.id] case final child?)
                        if (st.tree.persons[p.id] case final parent? when child.parents.contains(parent) && Proofs.of(st.tree).acts(child).any((x) => x.cite.node == a.cite.node)) (child, parent)
                  ], a),
            ]))));

/// Le même acte dans la version présente de l'arbre.
Act? _fresh(AppState st, Act a) {
  final Rec? r = st.tree.persons[a.owner.id] ?? st.tree.families[a.owner.id];
  final e = r?.events.where((e) => e.index == a.event.index && e.tag == a.event.tag).firstOrNull;
  final c = e?.citations.where((c) => c.sourceId == a.cite.sourceId && c.page == a.cite.page).firstOrNull;
  return c == null ? null : (owner: r!, event: e!, cite: c);
}

/// Ajoute ou modifie une preuve. [act] : l'acte déjà cité dont elle vient.
Future<void> editProof(BuildContext context, AppState st, Link l, {Proof? old, Act? act, ProofRole? role}) {
  if (refuses(st)) return Future.value();
  final from = act ?? old?.act;
  final title = TextEditingController(text: old?.title ?? (act == null ? '' : st.tree.sources[act.cite.sourceId]?.title ?? act.cite.inline ?? ''));
  final page = TextEditingController(text: old?.page ?? act?.cite.page ?? ''), remark = TextEditingController(text: old?.remark ?? '');
  final passage = TextEditingController(text: old?.passage ?? Proofs.passage(act?.cite.quote, l.$2) ?? '');
  final what = ValueNotifier(role ?? old?.role ?? ProofRole.proves), quality = ValueNotifier(old?.quality ?? act?.cite.quality);
  final titles = [for (final s in st.tree.sources.values) s.title]..sort((a, b) => fold(a).compareTo(fold(b)));
  return showForm(context, topic: 'preuve',
      title: old == null ? tr('Ajouter une preuve', 'Add evidence') : tr('Modifier la preuve', 'Edit evidence'),
      watch: Listenable.merge([title, remark, what, quality]),
      children: [
        Text(linkText(l), style: strong),
        gapH,
        ListenableBuilder(
            listenable: Listenable.merge([what, quality]),
            builder: (_, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 7, runSpacing: 7, children: [for (final r in ProofRole.values) Semantics(selected: what.value == r, child: Btn(label: r.label, on: what.value == r, onTap: () => what.value = r))]),
                  const SizedBox(height: 7),
                  MenuBtn(icon: Icons.verified_outlined, label: quality.value == null ? tr('Fiabilité', 'Reliability') : qualityLabel(quality.value!), items: [for (final q in [3, 2, 1, 0]) (qualityLabel(q), () => quality.value = q)]),
                  if (what.value == ProofRole.proves && (quality.value ?? 0) < 2)
                    Padding(
                        padding: const EdgeInsets.only(top: 7),
                        child: Text(quality.value == null ? tr('Indiquez la fiabilité : un lien n’est prouvé que par un acte original, une copie ou un relevé.', 'Set the reliability: only an original record, a copy or an index proves a link.') : tr('Un témoignage ou une déduction appuie le lien ; il ne sera pas marqué comme prouvé.', 'Testimony or deduction supports the link; it will not be marked as proven.'), style: small)),
                ])),
        gapH,
        if (from == null) ...[SuggestField(title, tr('Source (registre, livre, site…)', 'Source (register, book, website…)'), titles), gapH, field(page, tr('Page, vue, acte ou adresse web', 'Page, image, entry or web address')), gapH] else ...[Text(citationText(st.tree, from.cite), style: small), gapH],
        field(passage, tr('Passage qui nomme le parent', 'Passage naming the parent'), lines: 2),
        gapH,
        field(remark, tr('Remarque ou raisonnement', 'Remark or reasoning'), lines: 3),
      ],
      onSave: () {
        // Une déduction peut se passer de source, pas de raisonnement.
        if (title.text.trim().isEmpty && remark.text.trim().isEmpty) return null;
        return () => st.edit(tr('Preuve d’un lien', 'Evidence for a link'), (e) {
              var source = old?.node.pointer ?? act?.cite.sourceId ?? act?.cite.inline ?? '';
              final name = title.text.trim();
              if (from == null && name != (old?.title ?? '')) {
                source = st.tree.sources.values.where((s) => fold(s.title) == fold(name)).firstOrNull?.id ?? '';
                if (source.isEmpty && name.isNotEmpty) {
                  source = e.create('SOUR');
                  e.rec(source).add('TITL', name);
                }
              } else if (from == null && old != null && old.node.pointer == null) {
                source = old.node.value;
              }
              // La fiabilité vaut pour la citation : on la complète là où elle manque.
              if (from != null && quality.value != null && quality.value != from.cite.quality) {
                final c = e.rec(from.owner.id).children[from.event.index].all('SOUR').elementAtOrNull(from.event.citations.indexWhere((c) => c.node == from.cite.node));
                c?.setText('QUAY', '${quality.value}');
              }
              writeProof(e, l, old: old, source: source, page: from == null ? page.text : from.cite.page ?? '', quality: quality.value, role: what.value, passage: passage.text, remark: remark.text, aside: what.value == ProofRole.contradicts ? old?.aside ?? '' : '', by: st.share.name.isEmpty ? old?.by ?? '' : st.share.name, date: today());
            });
      });
}

// ------------------------------------------------------------ chemin de preuve

/// La suite des liens entre deux personnes, avec ce qui prouve chacun.
Future<void> showChain(BuildContext context, AppState st, Person a, [Person? b]) => showDialog<void>(context: context, builder: (_) => HelpTopic('chemin', child: _Chain(st, a.id, (b ?? st.root).id)));

class _Chain extends StatefulWidget {
  final AppState st;
  final String a, b;
  const _Chain(this.st, this.a, this.b);
  @override
  State<_Chain> createState() => _ChainState();
}

class _ChainState extends State<_Chain> {
  late String b = widget.b;
  int shown = 0;
  bool hide = true, busy = false;
  String? message;
  AppState get st => widget.st;

  Future<void> _pdf(Report r, Person about) async {
    final name = '${r.title} ${hide && about.maybeLiving ? '' : about.name}'.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();
    final loc = await getSaveLocation(suggestedName: '$name.pdf', acceptedTypeGroups: [const XTypeGroup(label: 'PDF', extensions: ['pdf'])]);
    if (loc == null || !mounted) return;
    final path = loc.path.toLowerCase().endsWith('.pdf') ? loc.path : '${loc.path}.pdf';
    setState(() => busy = true);
    String said;
    try {
      await writeSafely(path, await writeReport(r, ReportFormat.pdf));
      said = tr('Enregistré : $path', 'Saved: $path');
      await launchUrl(Uri.file(path));
    } catch (e) {
      said = tr('Export impossible : $e', 'Could not export: $e');
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      message = said;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final from = st.tree.persons[widget.a], to = st.tree.persons[b];
        if (from == null || to == null) return const SizedBox();
        final all = Proofs.of(st.tree), ways = all.paths(to, from);
        if (shown >= ways.length) shown = 0;
        final way = ways.elementAtOrNull(shown);
        return _Frame(tr('Chemin de preuve', 'Proof chain'), [
          Text(tr('De ${to.name} à ${from.name}', 'From ${to.name} to ${from.name}'), style: strong),
          const SizedBox(height: 10),
          if (way == null)
            Text(from == to ? tr('Choisissez une autre personne.', 'Choose another person.') : tr('Aucun lien de filiation ne relie ces deux personnes dans l’arbre.', 'No parent–child links connect these two people in the tree.'))
          else ...[
            if (ways.length > 1) ...[
              Text(tr('${ways.length} chemins les relient. Chacun a son propre état.', '${ways.length} chains connect them. Each has its own state.'), style: small),
              const SizedBox(height: 7),
              Wrap(spacing: 7, runSpacing: 7, children: [
                for (final (i, w) in ways.indexed)
                  Semantics(selected: i == shown, child: Btn(icon: stateIcon(all.weakest(w)), label: tr('Chemin ${i + 1}', 'Chain ${i + 1}'), tip: all.weakest(w).label, on: i == shown, onTap: () => setState(() => shown = i)))
              ]),
              const SizedBox(height: 10),
            ],
            _Verdict(all.weakest(way), way.where((l) => all.state(l) == all.weakest(way)).length, way.length),
            const SizedBox(height: 10),
            ..._steps(all, way, to),
            const SizedBox(height: 12),
            if (way.any((l) => l.$1.maybeLiving || l.$2.maybeLiving))
              SwitchLine(tr('Masquer les personnes peut-être en vie', 'Hide people who may be living'), tr('Dans le PDF seulement.', 'In the PDF only.'), hide, (v) => setState(() => hide = v)),
            Btn(icon: Icons.picture_as_pdf_outlined, label: tr('Enregistrer en PDF', 'Save as PDF'), tip: tr('Chaque lien avec ses passages et les images des actes', 'Each link with its passages and record images'), onTap: busy ? null : () => _pdf(chainReport(all, way, to, st.mediaPath, hideLiving: hide), from)),
            if (message != null) Padding(padding: const EdgeInsets.only(top: 8), child: SelectableText(message!, style: small)),
          ],
          const SizedBox(height: 14),
          PersonPicker(st, exclude: {from}, label: tr('Partir d’une autre personne', 'Start from another person'), onPick: (p) => setState(() {
                b = p.id;
                shown = 0;
              })),
        ]);
      });

  List<Widget> _steps(Proofs all, List<Link> way, Person start) {
    final weakest = all.weakest(way), out = <Widget>[PersonRow(st, start, onTap: () => _open(start))];
    var at = start;
    for (final l in way) {
      final next = l.$1 == at ? l.$2 : l.$1, s = all.state(l);
      out
        ..add(_Step(st, l, weakest: s == weakest && s != LinkState.proven, up: l.$1 == at))
        ..add(PersonRow(st, next, onTap: () => _open(next)));
      at = next;
    }
    return out;
  }

  void _open(Person p) {
    Navigator.pop(context);
    st.select(p);
  }
}

class _Verdict extends StatelessWidget {
  final LinkState s;
  final int n, total;
  const _Verdict(this.s, this.n, this.total);
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
      child: Row(children: [
        Icon(stateIcon(s), color: stateInk(s)),
        const SizedBox(width: 10),
        Expanded(
            child: Text(
                s == LinkState.proven
                    ? tr('Chaque lien est prouvé.', 'Every link is proven.')
                    : tr('Ce chemin vaut son maillon le plus faible : ${s.label.toLowerCase()}, pour ${count(n, 'lien', 'liens')} sur $total.', 'This chain is worth its weakest link: ${s.label.toLowerCase()}, for $n of ${count(total, 'link', 'links')}.'),
                style: strong)),
      ]));
}

class _Step extends StatelessWidget {
  final AppState st;
  final Link l;
  final bool weakest, up;
  const _Step(this.st, this.l, {required this.weakest, required this.up});
  @override
  Widget build(BuildContext context) {
    final all = Proofs.of(st.tree), s = all.state(l);
    final best = [for (final p in all.proofs(l)) if (p.role != ProofRole.silent && p.aside == null) p]..sort((a, b) => (b.firm ? 1 : 0) - (a.firm ? 1 : 0));
    final p = s == LinkState.contested ? best.where((p) => p.role == ProofRole.contradicts).firstOrNull : best.firstOrNull;
    return RowTap(
        onTap: () => showProofs(context, st, [l]),
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
        child: IntrinsicHeight(
            child: Row(children: [
          SizedBox(width: 12, child: CustomPaint(painter: _Strand(s), size: Size.infinite)),
          const SizedBox(width: 16),
          Expanded(
              child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 10, children: [
                      StateMark(s, known: all.known(l)),
                      if (weakest) Text(tr('maillon le plus faible', 'weakest link'), style: small.copyWith(color: C.redSoft)),
                    ]),
                    if (p != null && !p.knownByFamily) Text([p.title, p.page].nonNulls.join(', '), style: small, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (p?.passage != null) Text('« ${p!.passage} »', style: small.copyWith(fontStyle: FontStyle.italic), maxLines: 3, overflow: TextOverflow.ellipsis),
                  ]))),
        ])));
  }
}

/// Plein, en tirets ou en points : le même code que dans l'arbre.
class _Strand extends CustomPainter {
  final LinkState s;
  const _Strand(this.s);
  @override
  void paint(Canvas c, Size z) {
    final x = z.width / 2, ink = Paint()..color = stateInk(s)..strokeWidth = 2.4..strokeCap = StrokeCap.round;
    final (on, off) = switch (s) { LinkState.proven || LinkState.contested => (z.height, 0.0), LinkState.none => (.1, 6.0), _ => (7.0, 6.0) };
    for (var y = 0.0; y < z.height; y += on + off) {
      c.drawLine(Offset(x, y), Offset(x, (y + on).clamp(0, z.height)), ink);
    }
  }

  @override
  bool shouldRepaint(_Strand o) => o.s != s;
}

/// Ce que veulent dire les traits de l'arbre.
class ProofLegend extends StatelessWidget {
  const ProofLegend({super.key});
  @override
  Widget build(BuildContext context) => DecoratedBox(
      decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(6)),
      child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (s, text) in [(LinkState.proven, LinkState.proven.label), (LinkState.review, tr('Appuyé ou à relire', 'Supported or to review')), (LinkState.none, LinkState.none.label), (LinkState.contested, LinkState.contested.label)])
              Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 34, height: 20, child: RotatedBox(quarterTurns: 1, child: CustomPaint(painter: _Strand(s)))),
                const SizedBox(width: 9),
                if (s == LinkState.contested) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.error_outline, size: 15, color: C.redSoft)),
                Text(text, style: small),
              ])
          ])));
}

// --------------------------------------------------------------- à consolider

enum _Kind { all, review, missing, contested }

/// Les actes qui consolideraient l'ascendance de la personne centrale.
class ConsolidateView extends StatefulWidget {
  final AppState st;
  const ConsolidateView(this.st, {super.key});
  @override
  State<ConsolidateView> createState() => _ConsolidateViewState();
}

class _ConsolidateViewState extends State<ConsolidateView> {
  AppState get st => widget.st;
  _Kind only = _Kind.all;
  (FamilyTree, Person)? _for;
  List<ActWanted> _list = const [];

  bool _is(ActWanted w, _Kind k) => switch (k) {
        _Kind.all => true,
        _Kind.review => w.review,
        _Kind.missing => !w.review,
        _Kind.contested => w.links.any((l) => Proofs.of(st.tree).state(l) == LinkState.contested),
      };

  @override
  Widget build(BuildContext context) {
    if (_for != (st.tree, st.root)) {
      _for = (st.tree, st.root);
      final regs = Registers.of(st.tree);
      // À impact égal, d'abord ce qui demande le moins de lecture.
      int left(ActWanted w) => regs.whereToLook(w).firstOrNull?.left ?? 99999;
      _list = wanted(Proofs.of(st.tree), st.root)
        ..sort((a, b) => a.impact != b.impact ? b.impact - a.impact : a.named != b.named ? (a.named ? -1 : 1) : left(a) != left(b) ? left(a) - left(b) : a.title.compareTo(b.title));
    }
    final near = st.matching;
    final all = near == null ? _list : [for (final w in _list) if (w.links.any((l) => near.contains(l.$1))) w];
    final counts = {for (final k in _Kind.values) k: all.where((w) => _is(w, k)).length};
    if (counts[only] == 0) only = _Kind.all;
    final rows = [for (final w in all) if (_is(w, only)) w];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          all.isEmpty
              ? st.root.lineParents.isEmpty
                  ? tr('${st.root.firstName} n’a pas encore de parents dans l’arbre.', '${st.root.firstName} has no parents in the tree yet.')
                  : tr('Rien à consolider ici : chaque lien est prouvé ou connu de la famille.', 'Nothing to strengthen here: every link is proven or known in the family.')
              : tr('Les actes qui prouveraient l’ascendance de ${st.root.firstName}. En tête, ceux dont dépendent le plus d’ancêtres.', 'The records that would prove ${st.root.firstName}’s ancestry. Those the most ancestors depend on come first.'),
          style: const TextStyle(fontSize: 17)),
      const SizedBox(height: 12),
      if (all.isNotEmpty)
        Wrap(spacing: 7, runSpacing: 7, children: [
          for (final (k, label) in [(_Kind.all, tr('Tout', 'All')), (_Kind.review, tr('À relire', 'To review')), (_Kind.missing, tr('À trouver', 'To find')), (_Kind.contested, tr('Contestés', 'Contested'))])
            if (counts[k]! > 0) Semantics(selected: only == k, child: Btn(label: '$label  ${counts[k]}', on: only == k, onTap: () => setState(() => only = k))),
        ]),
      const SizedBox(height: 14),
      const Divider(height: 1),
      Expanded(child: ListView.builder(padding: const EdgeInsets.only(top: 6, bottom: 76), itemCount: rows.length, itemBuilder: (_, i) => _Row(st, rows[i]))),
    ]);
  }
}

class _Row extends StatelessWidget {
  final AppState st;
  final ActWanted w;
  const _Row(this.st, this.w);
  @override
  Widget build(BuildContext context) {
    final all = Proofs.of(st.tree), child = w.links.first.$1;
    final regs = Registers.of(st.tree), look = w.review ? null : regs.whereToLook(w).firstOrNull;
    final lack = w.review || look != null ? null : regs.missing.where((m) => m.owner == w.owner && m.sought.tag == w.tag).firstOrNull;
    final recent = child.maybeLiving || w.links.any((l) => l.$2.maybeLiving);
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(w.title, style: strong),
      const SizedBox(height: 2),
      Text(
          [
            if (w.impact > 0) tr('${count(w.impact, 'ancêtre en dépend', 'ancêtres en dépendent')}', w.impact == 1 ? '1 ancestor depends on it' : '${w.impact} ancestors depend on it') else tr('Ces ancêtres sont aussi reliés par un autre chemin', 'These ancestors are also connected another way'),
            if (w.named) tr('la transcription semble nommer les parents', 'the transcript seems to name the parents'),
          ].join(', '),
          style: small),
      if (look != null) Text('${look.register.title}${look.left != null ? tr(', ${count(look.left!, 'image à lire', 'images à lire')}', ', ${count(look.left!, 'image to read', 'images to read')}') : ''}', style: small.copyWith(color: C.wool)),
      const SizedBox(height: 4),
      Wrap(spacing: 14, runSpacing: 3, children: [
        for (final l in w.links)
          InkWell(
              onTap: () => showProofs(context, st, [l]),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(stateIcon(all.state(l)), size: 16, color: stateInk(all.state(l)), semanticLabel: all.state(l).label),
                const SizedBox(width: 5),
                Flexible(child: Text(w.links.length > 2 ? '${l.$2.name} (${l.$1.firstName})' : l.$2.name, style: small)),
              ])),
      ]),
    ]);
    final does = Wrap(spacing: 7, runSpacing: 7, children: [
      if (w.review)
        Btn(icon: Icons.find_in_page_outlined, label: tr('Relire l’acte', 'Review the record'), onTap: () => reviewActs(context, st, w.links, w.cited))
      else ...[
        if (look != null) Btn(icon: Icons.menu_book, label: tr('Ouvrir le registre', 'Open the register'), onTap: () => showRegister(context, st, look.register.source.id, focus: look.missing)),
        if (lack != null) Btn(icon: Icons.search, label: tr('Trouver le registre', 'Find the register'), onTap: () => editRegister(context, st, lack: lack)),
        Btn(icon: Icons.history_edu, label: tr('Saisir l’acte', 'Enter the record'), onTap: () => showDeed(context, st, about: child)),
      ],
      if (recent && w.tag == 'BIRT')
        Btn(
            icon: Icons.people_outline,
            label: tr('Connu de la famille', 'Known in the family'),
            onTap: () {
              final bar = ScaffoldMessenger.of(context);
              st.edit(tr('Liens connus de la famille', 'Links known in the family'), (e) {
                for (final l in w.links) {
                  if (all.state(l) != LinkState.contested) writeProof(e, l, role: ProofRole.supports, known: true, by: st.share.name, date: today());
                }
              });
              sayDone(bar, st, tr('Les parents de ${child.firstName} sont connus de la famille.', '${child.firstName}’s parents are known in the family.'));
            }),
    ]);
    return Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
        child: RowTap(
            on: child == st.selected,
            onTap: () => st.select(child),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
            child: LayoutBuilder(
                builder: (_, box) => box.maxWidth < 680
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [text, const SizedBox(height: 9), does])
                    : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: text), const SizedBox(width: 16), does]))));
  }
}
