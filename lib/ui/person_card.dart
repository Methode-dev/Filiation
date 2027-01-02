import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import '../model/kinship.dart';
import '../model/bond.dart';
import '../model/research.dart';
import '../model/line.dart';
import '../model/tree.dart';
import '../model/witness.dart';
import 'guide_spots.dart';
import 'arrangement.dart';
import 'event_picker.dart';
import 'forms.dart';
import 'journal_view.dart';
import 'pair_view.dart';
import 'proof_view.dart';
import 'settings.dart';
import 'deed_view.dart';
import 'line_view.dart';
import 'state.dart';
import 'tabs_view.dart';
import 'theme.dart';

Color lineColor(AppState st, Person p) {
  final l = st.lineOf[p];
  return l != null ? C.lines[l % C.lines.length] : (st.kinship.rootAncestors.containsKey(p) ? C.trunk : C.other);
}

class PersonRow extends StatelessWidget {
  final AppState state;
  final Person person;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Lien qui n'est pas de sang, écrit sous le nom.
  final String tie;
  const PersonRow(this.state, this.person, {super.key, this.trailing, this.onTap, this.tie = ''});
  @override
  Widget build(BuildContext context) => RowTap(
      on: person == state.selected,
      onTap: onTap ?? () => pick(state, person),
      onMiddle: onTap == null && state.arrangement == Arrangement.onglets ? () => state.openPerson(person) : null,
      child: Row(children: [
        SexMark(person.sex, color: lineColor(state, person)),
        const SizedBox(width: 10),
        Expanded(
            child: tie.isEmpty
                ? Text(person.name, style: strong)
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(person.name, style: strong), Text(tie, style: small)])),
        const SizedBox(width: 8),
        Text(person.span, style: small),
        if (trailing != null) trailing!,
      ]));
}

/// Une référence à retenir ou à coller ailleurs : un clic la copie.
class RefTag extends StatelessWidget {
  final String text;
  final String? about;

  /// En petit et sans gras, à côté d'autres choses plus importantes.
  final bool quiet;
  const RefTag(this.text, {super.key, this.about, this.quiet = false});
  @override
  Widget build(BuildContext context) => Tooltip(
      message: [if (about != null) about!, tr('Cliquez pour copier cette référence', 'Click to copy this reference')].join('\n'),
      child: Semantics(
          button: true,
          child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () async {
                final m = ScaffoldMessenger.maybeOf(context);
                await Clipboard.setData(ClipboardData(text: text));
                m?.showSnackBar(SnackBar(duration: const Duration(seconds: 2), content: Text(tr('$text copié.', '$text copied.'))));
              },
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: quiet ? small.copyWith(fontSize: 12) : small.copyWith(fontWeight: FontWeight.w600, letterSpacing: .4))))));
}

/// Texte dont les adresses web s'ouvrent dans le navigateur.
class Linked extends StatelessWidget {
  final String text;
  final TextStyle? _style;
  const Linked(this.text, {super.key, TextStyle? style}) : _style = style;
  TextStyle get style => _style ?? small;
  static final _url = RegExp(r'https?://[^\s,;)]+');
  @override
  Widget build(BuildContext context) {
    final m = _url.firstMatch(text);
    if (m == null) return SelectableText(text, style: style);
    final rest = text.replaceFirst(m[0]!, '').trim();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (rest.isNotEmpty) SelectableText(rest, style: style),
      InkWell(
          onTap: () => launchUrl(Uri.parse(m[0]!)),
          child: Text(Uri.parse(m[0]!).host,
              style: style.copyWith(color: C.redSoft, decoration: TextDecoration.underline, decorationColor: C.redSoft))),
    ]);
  }
}

String citationText(FamilyTree t, Citation c) {
  final s = t.sources[c.sourceId];
  return [s?.title ?? c.inline ?? tr('Source', 'Source'), c.page].nonNulls.join(', ');
}

/// Une citation et sa preuve : fiabilité, images, début de la transcription.
class CitationView extends StatelessWidget {
  final AppState st;
  final Citation c;
  const CitationView(this.st, this.c, {super.key});
  @override
  Widget build(BuildContext context) {
    final images = st.tree.mediaOf(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Linked(citationText(st.tree, c)),
      if (c.quality != null) Text(qualityLabel(c.quality!), style: small),
      if (c.quote != null)
        Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text('« ${c.quote} »', style: small.copyWith(fontStyle: FontStyle.italic), maxLines: 4, overflow: TextOverflow.ellipsis)),
      if (images.isNotEmpty)
        Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 3),
            child: Wrap(spacing: 7, runSpacing: 7, children: [for (final m in images) MediaThumb(st, m, size: 64, onTap: () => showMedia(context, st, m, text: c.quote))])),
    ]);
  }
}

class PersonCard extends StatelessWidget {
  final AppState state;
  final Person person;

  /// Ce que la vue en cours ajoute sous le nom.
  final Widget? extra;

  /// Assez de place pour deux colonnes : la famille, puis la vie.
  final bool wide;

  /// La fiche a déjà toute la place : rien à agrandir.
  final bool page;

  /// Ce que ferme le bouton du haut ; par défaut, la fiche du panneau.
  final VoidCallback? onClose;
  final bool closes;
  const PersonCard(this.state, this.person, {super.key, this.extra, this.wide = false, this.page = false, this.onClose, this.closes = true});

  @override
  Widget build(BuildContext context) {
    final p = person, st = state;
    final portrait = st.portrait(p);
    final gap = gaps(p);
    final sosa = st.sosa[p];
    final life = _life(p);
    // Une fiche courte se lit d'un coup d'œil : rien n'y est replié.
    final short = life.length <= 6;
    final jobs = [for (final e in [...p.events.where((e) => e.tag == 'OCCU')]..sort((a, b) => _rank(a, p).compareTo(_rank(b, p)))) e.detail ?? e.type].nonNulls.toSet();
    final years = p.birthDate?.ordinal == null || p.deathDate?.ordinal == null ? null : (p.deathDate!.ordinal! - p.birthDate!.ordinal!).floor();
    final head = [
      Row(children: [
        if (closes) ...[
          Btn(icon: Icons.close, label: textGrowth(context) > 1.3 ? tr('Fermer', 'Close') : tr('Fermer la fiche', 'Close record'), onTap: onClose ?? () => st.select(null)),
          const SizedBox(width: 8),
        ],
        Expanded(child: Align(alignment: Alignment.centerRight, child: RefTag(p.ref, about: tr('Référence de la fiche', 'Reference of this record'), quiet: true))),
        const SizedBox(width: 8),
        Semantics(
            toggled: st.isFavorite(p),
            child: Btn(
                icon: st.isFavorite(p) ? Icons.star : Icons.star_border,
                tip: st.isFavorite(p) ? tr('Retirer des favoris', 'Remove from favourites') : tr('Ajouter aux favoris', 'Add to favourites'),
                onTap: () => st.toggleFavorite(p))),
        const SizedBox(width: 6),
        _MoreMenu(st, p),
      ]),
      const SizedBox(height: 16),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(st.kinship.relation(p), style: TextStyle(color: C.redSoft, fontWeight: FontWeight.w600, height: 1.3)),
          const SizedBox(height: 5),
          SelectableText(p.name, style: h2),
          for (final n in p.otherNames) Text(tr('ou $n', 'or $n'), style: small),
          Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text([if (p.vitals.isNotEmpty) p.vitals, if (years != null && years > 0 && years < 116) tr('$years ans', 'age $years'), if (sosa != null) 'Sosa $sosa'].join('   '), style: TextStyle(color: C.dim))),
          if (jobs.isNotEmpty) Text(jobs.length > 3 ? '${jobs.take(3).join(', ')}…' : jobs.join(', '), style: TextStyle(color: C.dim)),
        ])),
        if (portrait != null)
          Padding(
              padding: const EdgeInsets.only(left: 12),
              child: InkWell(
                  onTap: () => showMedia(context, st, p.media.firstWhere((m) => st.mediaPath(m) == portrait)),
                  child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.file(File(portrait),
                          width: 92, height: 112, fit: BoxFit.cover, cacheWidth: 280,
                          semanticLabel: tr('Portrait de ${p.name}', 'Portrait of ${p.name}'),
                          errorBuilder: (_, __, ___) => const SizedBox.shrink())))),
      ]),
      const SizedBox(height: 14),
      Wrap(spacing: 7, runSpacing: 7, children: [
        if (p != st.root)
          Btn(icon: Icons.my_location, label: tr('Mettre au centre', 'Make central'), onTap: () => st.center(p), on: true),
        Btn(icon: Icons.edit_outlined, label: tr('Modifier', 'Edit'), onTap: () => editPerson(context, st, p)),
        GuideSpot('ajouter', child: AddMenu(st, p)),
        if (st.arrangement == Arrangement.onglets) ...[
          if (st.cover != Cover.data) Btn(icon: Icons.tab, label: tr('Ouvrir dans un onglet', 'Open in a tab'), onTap: () => st.openPerson(p)),
          if (p != st.root) Btn(icon: Icons.account_tree_outlined, label: tr('Ouvrir son arbre', 'Open their tree'), tip: tr('Un autre onglet, avec ${p.name} au centre', 'Another tab, with ${p.name} in the centre'), onTap: () => st.openTree(p)),
        ] else if (!page)
          Btn(icon: Icons.open_in_new, label: tr('Voir en grand', 'See full size'), tip: tr('La fiche entière, par-dessus', 'The full record, on top'), onTap: () => openRecord(context, st)),
      ]),
      if (_sheet(p) case final s?) _LineRow(st, s, headOf(st, p)),
      if (extra != null) extra!,
    ];
    final facts = [
      Section(tr('Vie', 'Life'),
          action: Btn(icon: Icons.add, tip: tr('Ajouter une étape de vie', 'Add a life event'), onTap: () => addEvent(context, st, p))),
      if (life.isEmpty) Text(tr('Aucun fait saisi.', 'No facts yet.'), style: small),
      for (final row in life) row(short),
    ];
    final rest = [
      const SizedBox(height: 14),
      if (p.note != null)
        Fold(st, 'notes', tr('Notes', 'Notes'), open: short || p.note!.length < 240, children: [Linked(p.note!, style: const TextStyle(height: 1.45))]),
      ..._research(context, p, short),
      if (p.surname.isNotEmpty)
        Fold(st, 'enligne', tr('Chercher en ligne', 'Search online'), count: p.maybeLiving ? null : tr('${ResearchLinks.links(p).length} sites', '${ResearchLinks.links(p).length} sites'), open: short, children: [
          if (p.maybeLiving)
            Text(tr('Cette personne est peut-être en vie : son nom n’est pas envoyé aux sites de recherche. Si elle est décédée, notez-le pour voir les liens.',
                'This person may be living, so their name is not sent to search sites. If they have died, record it to see the links.'), style: small)
          else
            ResearchLinks(p),
        ]),
      ..._records(context, p, short),
      if (p.media.isNotEmpty)
        Fold(st, 'medias', tr('Médias', 'Media'), count: '${p.media.length}', open: short,
            action: Btn(icon: Icons.add_photo_alternate_outlined, tip: tr('Ajouter des fichiers', 'Add files'), onTap: () => pickMedia(context, st, p)), children: [MediaGrid(st, p)]),
      if (p.citations.isNotEmpty)
        Fold(st, 'sources', tr('Sources de la fiche', 'Sources of this record'), count: '${p.citations.length}', open: short, children: [
          for (final c in p.citations) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: CitationView(st, c)),
        ]),
      if (gap.isNotEmpty) Fold(st, 'trouver', tr('À trouver', 'Still to find'), count: '${gap.length}', open: short, children: [Text(_sentence(gap), style: small)]),
      const SizedBox(height: 40),
    ];
    Widget column(List<Widget> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: l);
    final family = _family(p, short);
    if (!wide) return KeyedSubtree(key: ValueKey(p.id), child: column([...head, ...family, ...facts, ...rest]));
    return KeyedSubtree(
        key: ValueKey(p.id),
        child: column([
          ...head,
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: column([...family, ...rest])), const SizedBox(width: 36), Expanded(child: column(facts))]),
        ]));
  }

  LineSheet? _sheet(Person p) => state.tree.lineSheets.isEmpty ? null : sheetOf(state.tree, headOf(state, p));

  /// Les proches, juste sous le nom : parents, unions et enfants, fratrie.
  List<Widget> _family(Person p, bool short) {
    final st = state;
    if (p.parents.isEmpty && p.families.isEmpty && p.siblings.isEmpty) return const [];
    Widget caption(String t) => Padding(padding: const EdgeInsets.only(left: 8, top: 8, bottom: 1), child: Text(t, style: small));
    return [
      Section(tr('Famille', 'Family')),
      for (final f in p.parentFamilies) ...[
        if (f.partners.isNotEmpty) caption(f.partners.length == 1 ? tr('Parent', 'Parent') : tr('Parents', 'Parents')),
        for (final q in f.partners) PersonRow(st, q, tie: _tie(p, f, q), trailing: LinkBtn(st, (p, q))),
        if (p.lineFamilies.isNotEmpty && !p.lineFamilies.contains(f) && f.partners.any((q) => f.bond(p, q).lineal))
          Padding(
              padding: const EdgeInsets.only(left: 28, top: 3),
              child: Btn(
                  icon: Icons.alt_route,
                  label: tr('Suivre cette lignée', 'Follow this line'),
                  tip: tr('L’ascendance et les numéros Sosa passeront par ces parents', 'Ancestors and Sosa numbers will go through these parents'),
                  onTap: () => st.edit(tr('Lignée suivie', 'Line followed'), (e) => followLine(e, p.id, f.id)))),
      ],
      if (p.siblings.isNotEmpty)
        _More(
            key: const ValueKey('fratrie'),
            title: count(p.siblings.length, tr('frère ou sœur', 'sibling'), tr('frères et sœurs', 'siblings')),
            inset: 0,
            open: short && p.siblings.length <= 3,
            children: [for (final q in p.siblings) PersonRow(st, q)]),
      for (final (i, f) in p.families.indexed) ...[
        if (f.other(p) != null) ...[
          caption([p.families.length > 1 ? tr('Union ${i + 1}', 'Union ${i + 1}') : tr('Union', 'Union'), f.marriage?.date?.short].nonNulls.where((x) => x.isNotEmpty).join(', ')),
          PersonRow(st, f.other(p)!),
        ],
        if (f.children.isNotEmpty)
          _More(
              key: ValueKey('enfants-${f.id}'),
              title: count(f.children.length, tr('enfant', 'child'), tr('enfants', 'children')),
              open: p.families.fold(0, (n, x) => n + x.children.length) <= 4,
              children: [for (final c in [...f.children]..sort(byBirth)) PersonRow(st, c, tie: f.bond(c, p).child(c))]),
      ],
    ];
  }

  List<Widget> _research(BuildContext context, Person p, bool short) {
    final all = [for (final Rec r in [p, ...p.families]) ...r.research]..sort(byUrgency);
    final open = all.where((r) => r.state.open).length;
    if (all.isEmpty) return const [];
    return [
      Fold(state, 'recherches', tr('Recherches', 'Research'),
          count: open > 0 ? tr('$open en cours', '$open open') : '${all.length}',
          open: short,
          action: Btn(icon: Icons.add, tip: tr('Noter une recherche', 'Note a search'), onTap: () => noteResearch(context, state, p)),
          children: [for (final r in all) ResearchRow(state, r)]),
    ];
  }

  /// Les actes des autres où la personne est nommée, puis les liens sans acte.
  List<Widget> _records(BuildContext context, Person p, bool short) {
    final seen = [...p.appearances]..sort((a, b) => (a.$2?.date?.ordinal ?? 9999).compareTo(b.$2?.date?.ordinal ?? 9999));
    final loose = [for (final Rec r in [p, ...p.families]) for (final w in r.witnesses()) (r, w)];
    return [
      if (seen.isNotEmpty)
        Fold(state, 'actes', tr('Présent${p.isFemale ? 'e' : ''} dans les actes', 'Named in records'), count: '${seen.length}', open: short, children: [
          for (final (r, e, w) in seen)
            _Derived(
                symbol: e?.symbol,
                label: w.label,
                text: recordTitle(r, e),
                detail: [e?.date?.label, if (e?.place != null) shortPlace(e!.place!)].nonNulls.join(', '),
                age: null,
                onTap: () => state.select(r is Person ? r : r is Family ? r.partners.firstOrNull ?? r.children.firstOrNull : null)),
        ]),
      if (loose.isNotEmpty)
        Fold(state, 'liees', tr('Personnes liées', 'Associated people'), count: '${loose.length}', open: short, children: [
          for (final (r, w) in loose)
            _Derived(symbol: null, label: w.label, text: w.name, detail: w.person?.span ?? '', age: null, onTap: () => editAssociates(context, state, r)),
        ]),
    ];
  }

  /// « parent de naissance » n'est utile qu'à côté d'autres parents.
  static String _tie(Person p, Family f, Person q) {
    final b = f.bond(p, q);
    return b == Bond.birth && !p.parentFamilies.any((x) => x.explained(p)) ? '' : b.parent(q);
  }

  static String _sentence(List<String> g) {
    final s = g.length == 1 ? g.first : '${g.take(g.length - 1).join(', ')} ${tr('et', 'and')} ${g.last}';
    return '${s[0].toUpperCase()}${s.substring(1)}.';
  }

  /// La vie dans l'ordre : ses faits, ses unions, ses enfants, avec l'âge.
  /// Un même fait répété au moins trois fois tient sur une entrée.
  List<Widget Function(bool open)> _life(Person p) {
    final born = p.birthDate?.ordinal, end = p.deathDate?.ordinal ?? double.infinity;
    String? age(double? at) {
      if (born == null || at == null || at <= born || at > end + .1) return null;
      final n = (at - born).floor();
      return n < 1 || n > 115 ? null : tr('$n ans', 'age $n');
    }

    final facts = <(double, _Fact)>[
      for (final e in p.events) (_rank(e, p), _Fact(p, e, age: e.tag == 'BURI' || e.tag == 'CREM' ? null : age(e.date?.ordinal)))
    ];
    final out = <(double, Widget Function(bool))>[];
    for (var i = 0; i < p.families.length; i++) {
      final f = p.families[i], q = f.other(p);
      for (final e in f.events) {
        facts.add((_rank(e), _Fact(f, e, age: age(e.date?.ordinal), partner: q, order: p.families.length > 1 ? i + 1 : 1)));
      }
      for (final c in f.children) {
        final d = c.birthDate;
        out.add((
          d?.ordinal ?? 5000,
          (_) => _Derived(symbol: '°', label: tr('Enfant', 'Child'), text: c.firstName, detail: '', age: [d?.short, age(d?.ordinal)].nonNulls.where((x) => x.isNotEmpty).join('   '), onTap: () => pick(state, c))
        ));
      }
      final w = q?.deathDate;
      if (w?.ordinal != null && w!.ordinal! <= end) {
        out.add((
          w.ordinal!,
          (_) => _Derived(symbol: '+', label: tr('Conjoint', 'Partner'), text: q!.firstName, detail: '', age: [w.short, age(w.ordinal)].nonNulls.join('   '), onTap: () => pick(state, q))
        ));
      }
    }
    facts.sort((a, b) => a.$1.compareTo(b.$1));
    final same = <String, List<(double, _Fact)>>{};
    for (final x in facts) {
      (same['${x.$2.event.tag} ${x.$2.title}'] ??= []).add(x);
    }
    for (final l in same.values) {
      final many = l.length >= 3 && !const {'BIRT', 'DEAT', 'MARR'}.contains(l.first.$2.event.tag);
      if (many) {
        out.add((l.first.$1, (_) => _Repeated(state, [for (final x in l) x.$2], key: ValueKey('${l.first.$2.event.tag} ${l.first.$2.title}'))));
      } else {
        out.addAll([for (final (at, x) in l) (at, (open) => _FactRow(state, x, open: open, key: x.key))]);
      }
    }
    return [for (final x in out..sort((a, b) => a.$1.compareTo(b.$1))) x.$2];
  }

  static double _rank(Event e, [Person? p]) =>
      lifeOrder(e, p?.birth?.date) +
      (e.tag == 'BIRT' ? -.01 : e.tag == 'BURI' ? .01 : 0);
}

/// Le signe d'usage dans la marge, le nom du fait en dessous de l'âge.
class _Mark extends StatelessWidget {
  final String? symbol;
  final String label;
  final bool soft;
  const _Mark(this.symbol, this.label, {this.soft = false});
  @override
  Widget build(BuildContext context) => SizedBox(
      width: 34,
      child: symbol == null
          ? Padding(padding: EdgeInsets.only(top: 7, left: 4), child: SizedBox(width: 5, height: 5, child: DecoratedBox(decoration: BoxDecoration(color: C.dim, shape: BoxShape.circle))))
          : Text(symbol!,
              semanticsLabel: label,
              style: TextStyle(fontSize: 17, height: 1.25, fontWeight: FontWeight.w800, color: soft ? C.dim : C.redSoft)));
}

/// Un fait lu sur la fiche d'un proche.
class _Derived extends StatelessWidget {
  final String? symbol;
  final String label, text, detail;
  final String? age;
  final VoidCallback onTap;
  const _Derived({required this.symbol, required this.label, required this.text, required this.detail, required this.age, required this.onTap});
  @override
  Widget build(BuildContext context) => RowTap(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: detail.isEmpty ? 4 : 7),
      onTap: onTap,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Mark(symbol, label, soft: true),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$label${isFrench ? ' ' : ''}: $text', style: TextStyle(color: C.dim, fontWeight: detail.isEmpty ? FontWeight.w400 : FontWeight.w600)),
          if (detail.isNotEmpty) Text(detail, style: small)
        ])),
        if (age != null) Text(age!, style: small),
      ]));
}

/// Un fait de la fiche ou d'une union, avec ce qu'il faut pour l'écrire.
class _Fact {
  final Rec owner;
  final Event event;
  final String? age;
  final Person? partner;
  final int order;
  const _Fact(this.owner, this.event, {this.age, this.partner, this.order = 1});

  Key get key => ValueKey('${owner.id}-${event.tag}-${event.index}');

  String get title {
    final e = event;
    final what = [
      if (partner != null) tr('avec ${partner!.name}', 'with ${partner!.name}'),
      e.detail,
      if (e.type != null && e.type != e.label) e.type
    ].nonNulls.join(', ');
    return what.isEmpty ? e.label : e.tag == 'OCCU' || (e.tag == 'FACT' && e.detail != null && e.type == 'Filiation') ? e.detail ?? what : '${e.label} $what';
  }
}

/// L'âge, puis un livre si le fait a une source (et leur nombre au-delà d'une).
class _Aside extends StatelessWidget {
  final String? age;
  final int sources;
  const _Aside(this.age, this.sources);
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(left: 8, top: 1),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (age != null) Text(age!, style: small),
        if (sources > 0) ...[
          const SizedBox(width: 7),
          Icon(Icons.menu_book, size: 14, color: C.dim, semanticLabel: count(sources, tr('source', 'source'), tr('sources', 'sources'))),
          if (sources > 1) Padding(padding: const EdgeInsets.only(left: 3), child: ExcludeSemantics(child: Text('$sources', style: small))),
        ],
      ]));
}

/// Un fait sur deux lignes ; un clic ouvre témoins, notes et sources.
class _FactRow extends StatefulWidget {
  final AppState state;
  final _Fact fact;

  /// Ouvert d'emblée, s'il y a quelque chose à montrer.
  final bool open;

  /// Dans un groupe, le nom du fait est déjà écrit au-dessus.
  final bool grouped;
  const _FactRow(this.state, this.fact, {super.key, this.open = false, this.grouped = false});
  @override
  State<_FactRow> createState() => _FactRowState();
}

class _FactRowState extends State<_FactRow> {
  late bool open = widget.open && (e.note != null || e.citations.isNotEmpty || owner.witnesses(e).isNotEmpty);
  AppState get state => widget.state;
  Event get e => widget.fact.event;
  Rec get owner => widget.fact.owner;

  @override
  Widget build(BuildContext context) {
    final f = widget.fact, place = e.place == null ? null : (open ? e.place! : shortPlace(e.place!));
    final when = [if (!widget.grouped || e.date == null) e.date?.label, place].nonNulls.join(', ');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
          button: true,
          expanded: open,
          child: RowTap(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              onTap: () => setState(() => open = !open),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (!widget.grouped) _Mark(e.tag == 'MARR' ? 'x' * f.order.clamp(1, 4) : e.symbol, e.label),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.grouped ? e.date?.label ?? tr('Sans date', 'Undated') : f.title, style: strong),
                  if (when.isNotEmpty) Text(when, style: TextStyle(color: C.dim)),
                ])),
                _Aside(f.age, e.citations.length),
              ]))),
      if (open)
        Padding(
            padding: EdgeInsets.fromLTRB(widget.grouped ? 8 : 42, 0, 8, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (e.note != null) Padding(padding: const EdgeInsets.only(bottom: 3), child: Linked(e.note!)),
              for (final (role, who) in byRole(owner.witnesses(e))) _present(role, who),
              for (final c in e.citations)
                Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(padding: const EdgeInsets.only(top: 2, right: 6), child: Icon(Icons.menu_book, size: 13, color: C.dim)),
                      Expanded(child: CitationView(state, c))
                    ])),
              InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => editEvent(context, state, owner, e),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.edit_outlined, size: 15, color: C.redSoft),
                        const SizedBox(width: 6),
                        Text(tr('Modifier ce fait', 'Edit this event'), style: small.copyWith(color: C.redSoft, fontWeight: FontWeight.w600)),
                      ]))),
            ])),
    ]);
  }

  /// Un nom souligné mène à sa fiche.
  Widget _present(String role, List<Witness> who) => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(children: [
        Text('$role${isFrench ? ' ' : ''}: ', style: small),
        for (var i = 0; i < who.length; i++)
          if (who[i].person == null)
            Text('${who[i].name}${i < who.length - 1 ? ', ' : ''}', style: small)
          else
            InkWell(
                onTap: () => state.select(who[i].person),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: who[i].name, style: const TextStyle(decoration: TextDecoration.underline)),
                  if (i < who.length - 1) const TextSpan(text: ', ')
                ]), style: small)),
      ]));
}

/// « 9 recensements, 1851 à 1891 » : un fait répété, à déplier.
class _Repeated extends StatefulWidget {
  final AppState st;
  final List<_Fact> facts;
  const _Repeated(this.st, this.facts, {super.key});
  @override
  State<_Repeated> createState() => _RepeatedState();
}

class _RepeatedState extends State<_Repeated> {
  bool open = false;
  @override
  Widget build(BuildContext context) {
    final l = widget.facts, n = l.length, first = l.first;
    final title = first.title != first.event.label
        ? tr('${first.title}, $n fois', '${first.title}, $n times')
        : switch (first.event.tag) {
            'CENS' => tr('$n recensements', '$n censuses'),
            'RESI' => tr('$n domiciles', '$n residences'),
            _ => tr('${first.title}, $n fois', '${first.title}, $n times'),
          };
    final years = [for (final f in l) f.event.date?.year].nonNulls.toList()..sort();
    final places = {for (final f in l) if (f.event.place != null) shortPlace(f.event.place!)}.toList();
    final line = [
      if (years.isNotEmpty) years.first == years.last ? '${years.first}' : tr('${years.first} à ${years.last}', '${years.first} to ${years.last}'),
      if (places.length == 2) places.join(tr(' puis ', ' then ')) else if (places.length > 2) tr('${places.length} lieux', '${places.length} places') else ...places,
    ].join(', ');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
          button: true,
          expanded: open,
          child: RowTap(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              onTap: () => setState(() => open = !open),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _Mark(first.event.symbol, first.event.label),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: strong),
                  if (line.isNotEmpty) Text(line, style: TextStyle(color: C.dim)),
                ])),
                _Aside(null, [for (final f in l) f.event.citations.length].fold(0, (a, b) => a + b)),
                _Chevron(open),
              ]))),
      if (open)
        Container(
            margin: const EdgeInsets.only(left: 42, bottom: 8),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: C.line, width: 2))),
            child: Column(children: [for (final f in l) _FactRow(widget.st, f, grouped: true, key: f.key)])),
    ]);
  }
}

class _Chevron extends StatelessWidget {
  final bool open;
  const _Chevron(this.open);
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(left: 6), child: Icon(open ? Icons.expand_less : Icons.expand_more, size: 20, color: C.dim));
}

/// Des proches à déplier sous la personne dont ils dépendent.
class _More extends StatefulWidget {
  final String title;
  final bool open;
  final double inset;
  final List<Widget> children;
  const _More({super.key, required this.title, required this.open, this.inset = 20, required this.children});
  @override
  State<_More> createState() => _MoreState();
}

class _MoreState extends State<_More> {
  late bool open = widget.open;
  @override
  Widget build(BuildContext context) => Padding(
      padding: EdgeInsets.only(left: widget.inset),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
            button: true,
            expanded: open,
            child: RowTap(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                onTap: () => setState(() => open = !open),
                child: Row(children: [Expanded(child: Text(widget.title, style: small.copyWith(fontWeight: FontWeight.w600))), _Chevron(open)]))),
        if (open) ...widget.children,
      ]));
}

/// Une rubrique repliable, avec son compteur. Le choix de l'utilisateur vaut
/// pour toutes les fiches, et reste d'une séance à l'autre.
class Fold extends StatefulWidget {
  final AppState st;
  final String id, title;
  final String? count;
  final bool open;
  final Widget? action;
  final List<Widget> children;
  const Fold(this.st, this.id, this.title, {super.key, this.count, required this.open, this.action, required this.children});
  @override
  State<Fold> createState() => _FoldState();
}

class _FoldState extends State<Fold> {
  Map<String, dynamic> get _kept => (widget.st.prefs.data['rubriques'] as Map?)?.cast<String, dynamic>() ?? {};
  bool get open => _kept[widget.id] is bool ? _kept[widget.id] as bool : widget.open;
  @override
  Widget build(BuildContext context) => Container(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: Semantics(
                  button: true,
                  expanded: open,
                  child: RowTap(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 11),
                      onTap: () => setState(() => widget.st.prefs.set('rubriques', {..._kept, widget.id: !open})),
                      child: Row(children: [
                        Expanded(child: Text(widget.title, style: h3.copyWith(fontSize: 15.5))),
                        if (widget.count != null) Text(widget.count!, style: small),
                        _Chevron(open),
                      ])))),
          if (open && widget.action != null) Padding(padding: const EdgeInsets.only(left: 6), child: widget.action!),
        ]),
        if (open) Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: widget.children)),
      ]));
}

class AddMenu extends StatelessWidget {
  final AppState st;
  final Person p;
  const AddMenu(this.st, this.p, {super.key});
  @override
  Widget build(BuildContext context) => MenuBtn(
        icon: Icons.add,
        label: tr('Ajouter', 'Add'),
        items: [
          if (p.father == null) (tr('Père', 'Father'), () => addRelative(context, st, p, Relative.father)),
          if (p.mother == null) (tr('Mère', 'Mother'), () => addRelative(context, st, p, Relative.mother)),
          (tr('Parent adoptif', 'Adoptive parent'), () => addRelative(context, st, p, Relative.adopter)),
          (tr('Conjoint', 'Partner'), () => addRelative(context, st, p, Relative.partner)),
          (tr('Enfant', 'Child'), () => addRelative(context, st, p, Relative.child)),
          (tr('Frère ou sœur', 'Sibling'), () => addRelative(context, st, p, Relative.sibling)),
          (tr('Étape de vie', 'Life event'), () => addEvent(context, st, p)),
          for (final f in p.families)
            if (f.other(p) != null) (tr('Étape de vie avec ${f.other(p)!.firstName}', 'Life event with ${f.other(p)!.firstName}'), () => addEvent(context, st, f)),
          (tr('Recherche à noter', 'Search to note'), () => noteResearch(context, st, p)),
          (tr('Photos et documents', 'Photos and documents'), () => pickMedia(context, st, p)),
        ],
      );
}

/// Mène à la fiche de la lignée, avec son image s'il y en a une.
class _LineRow extends StatelessWidget {
  final AppState st;
  final LineSheet sheet;
  final Person head;
  const _LineRow(this.st, this.sheet, this.head);
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: RowTap(
          onTap: () => showLine(context, st, head),
          child: Row(children: [
            LineFace(st, head, size: 38, plain: Icon(Icons.shield_outlined, color: C.dim)),
            const SizedBox(width: 12),
            Expanded(child: Text(sheet.name, style: strong)),
            Icon(Icons.chevron_right, size: 18, color: C.dim),
          ])));
}

class _MoreMenu extends StatelessWidget {
  final AppState st;
  final Person p;
  const _MoreMenu(this.st, this.p);
  @override
  Widget build(BuildContext context) => MenuBtn(icon: Icons.more_horiz, tip: tr('Autres actions', 'More actions'), items: [
        if (!p.isDead) (tr('Marquer comme décédé${p.isFemale ? 'e' : ''}', 'Mark as deceased'), () => markDead(context, st, [p])),
        (tr('Saisir un acte à son nom', 'Enter a record about them'), () => showDeed(context, st, about: p)),
        (tr('Comparer avec…', 'Compare with…'), () => showPair(context, st, p)),
        if (p != st.root) (tr('Chemin de preuve jusqu’à ${st.root.firstName}', 'Proof chain to ${st.root.firstName}'), () => showChain(context, st, p)),
        (tr('Citer une source', 'Cite a source'), () => citeSource(context, st, p)),
        (tr('Nature de la filiation', 'Parentage'), () => editBonds(context, st, p)),
        (tr('Fiche de la lignée', 'Line sheet'), () => showLine(context, st, headOf(st, p))),
        for (final f in p.parentFamilies)
          (p.parentFamilies.length == 1 ? tr('Détacher de ses parents', 'Detach from parents') : tr('Détacher de ${f.partners.map((q) => q.firstName).join(' et ')}', 'Detach from ${f.partners.map((q) => q.firstName).join(' and ')}'),
              () => st.edit(tr('Lien retiré', 'Link removed'), (e) => e.unlink(f.id, p.id))),
        for (final f in p.families)
          if (f.other(p) != null)
            (tr('Détacher de ${f.other(p)!.firstName}', 'Detach from ${f.other(p)!.firstName}'),
                () => st.edit(tr('Lien retiré', 'Link removed'), (e) => e.unlink(f.id, p.id))),
        if (st.tree.persons.length > 1)
          (tr('Supprimer la fiche', 'Delete this person'), () {
            final name = p.name;
            st.edit(tr('Suppression de $name', 'Deleted $name'), (e) => e.delete(p.id));
            ScaffoldMessenger.of(context)
              ..clearSnackBars()
              ..showSnackBar(SnackBar(
                  content: Text(tr('$name a été retiré de l’arbre.', '$name was removed.')),
                  action: SnackBarAction(label: tr('Annuler', 'Undo'), onPressed: st.undo)));
          }),
      ]);
}

/// Note un décès dont la date est inconnue (« 1 DEAT Y » dans le fichier).
void markDead(BuildContext context, AppState st, List<Person> who) {
  final n = who.length;
  final what = n == 1 ? tr('${who.first.name} : décès sans date', '${who.first.name}: death, undated') : tr('Décès sans date pour $n personnes', 'Undated death for $n people');
  final bar = ScaffoldMessenger.of(context);
  st.edit(what, (e) {
    for (final p in who) {
      e.dead(p.id);
    }
  });
  bar
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text('$what.'), action: SnackBarAction(label: tr('Annuler', 'Undo'), onPressed: st.undo)));
}

/// Bouton qui déroule une liste d'actions.
class MenuBtn extends StatelessWidget {
  final IconData? icon;
  final String? label, tip;
  final List<(String, VoidCallback)> items;
  const MenuBtn({super.key, this.icon, this.label, this.tip, required this.items});
  @override
  Widget build(BuildContext context) => Builder(
      builder: (ctx) => Btn(
          icon: icon,
          label: label,
          tip: tip,
          onTap: () async {
            final box = ctx.findRenderObject() as RenderBox;
            final o = box.localToGlobal(Offset(0, box.size.height + 4));
            final i = await showMenu<int>(
                context: context,
                position: RelativeRect.fromLTRB(o.dx, o.dy, MediaQuery.sizeOf(context).width - o.dx, 0),
                items: [
                  for (var i = 0; i < items.length; i++)
                    PopupMenuItem(value: i, height: 40, child: Text(items[i].$1, style: TextStyle(color: C.deep, fontWeight: FontWeight.w600)))
                ]);
            if (i != null) items[i].$2();
          }));
}

// -------------------------------------------------------------------- médias

Future<void> pickMedia(BuildContext context, AppState st, Rec owner) async {
  if (refuses(st)) return;
  if (st.path == null) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('Enregistrez d’abord l’arbre : les médias se rangent à côté de lui.', 'Save the tree first: media are stored next to it.'))));
    return;
  }
  final files = await openFiles();
  if (files.isEmpty) return;
  try {
    await st.addMedia(owner.id, [for (final f in files) f.path]);
  } on FileSystemException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Copie impossible : ${e.message}', 'Could not copy: ${e.message}'))));
    }
  }
}

class MediaGrid extends StatelessWidget {
  final AppState st;
  final Rec owner;
  const MediaGrid(this.st, this.owner, {super.key});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final m in owner.media)
          MediaThumb(st, m, onTap: () => showMedia(context, st, m))
      ]);
}

class MediaThumb extends StatelessWidget {
  final AppState st;
  final Media media;
  final double size;
  final VoidCallback onTap;
  const MediaThumb(this.st, this.media, {super.key, this.size = 98, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(
      message: media.label,
      child: InkWell(
          onTap: onTap,
          child: Container(
              width: size, height: size, clipBehavior: Clip.antiAlias, //
              decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(5)),
              child: _thumb(media))));

  Widget _thumb(Media m) {
    final f = st.mediaPath(m);
    if (f != null && m.isImage) {
      return Image.file(File(f), fit: BoxFit.cover, cacheWidth: 240, semanticLabel: m.label, errorBuilder: (_, __, ___) => _icon(m, true));
    }
    return _icon(m, f != null);
  }

  Widget _icon(Media m, bool found) => Padding(
      padding: const EdgeInsets.all(8),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(found ? Icons.description_outlined : Icons.link_off, color: C.dim),
        if (size > 80) const SizedBox(height: 4),
        if (size > 80) Text(found ? m.label : tr('introuvable', 'not found'), style: small.copyWith(fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center)
      ]));
}

/// [text] : la transcription, à lire sous l'image de l'acte.
Future<void> showMedia(BuildContext context, AppState st, Media m, {String? text}) async {
  final f = st.mediaPath(m);
  final bar = ScaffoldMessenger.of(context);
  void remove() {
    st.edit(tr('Média retiré', 'Media removed'), (e) => e.rec(m.ownerId).children.removeAt(m.index));
    bar
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
          content: Text(tr('« ${m.label} » est retiré de la fiche. Le fichier reste sur le disque.', '“${m.label}” is removed from the record. The file stays on disk.')),
          action: SnackBarAction(label: tr('Annuler', 'Undo'), onPressed: st.undo)));
  }
  await showDialog<void>(
      context: context,
      barrierColor: f != null && m.isImage ? C.deep.withValues(alpha: .94) : null,
      builder: (ctx) => Dialog(
          backgroundColor: f != null && m.isImage ? Colors.transparent : null,
          insetPadding: const EdgeInsets.all(28),
          child: Padding(
              padding: f != null && m.isImage ? EdgeInsets.zero : const EdgeInsets.all(26),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (f != null && !m.isImage)
              Icon(Icons.description_outlined, size: 72, color: C.dim)
            else if (f != null)
              Flexible(child: InteractiveViewer(maxScale: 8, child: Image.file(File(f), semanticLabel: m.label)))
            else
              Text(tr('Le fichier « ${m.file} » est introuvable. S’il a changé de disque ou de dossier, indiquez le nouvel emplacement.',
                  '“${m.file}” was not found. If it moved to another disk or folder, choose the new location.')),
            const SizedBox(height: 14),
            if (text != null && text.trim().isNotEmpty)
              Container(
                  constraints: const BoxConstraints(maxHeight: 170, maxWidth: 760),
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: C.lift, borderRadius: BorderRadius.circular(6)),
                  child: SingleChildScrollView(child: SelectableText(text, style: const TextStyle(height: 1.45)))),
            if (f == null || !m.isImage) Padding(padding: const EdgeInsets.only(bottom: 18), child: Text(m.label, style: strong, textAlign: TextAlign.center)),
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (f != null && m.isImage) Text(m.label, style: strong),
              if (f != null) Btn(label: tr('Ouvrir le fichier', 'Open file'), onTap: () => launchUrl(Uri.file(f))),
              if (f == null && st.path != null)
                Btn(
                    icon: Icons.drive_file_move_outline,
                    label: tr('Emplacement des médias', 'Media location'),
                    onTap: () {
                      Navigator.pop(ctx);
                      showMediaPlaces(context, st);
                    }),
              if (f != null && m.isImage && st.portrait(st.tree.persons[m.ownerId] ?? st.root) != f && st.tree.persons[m.ownerId] != null)
                Btn(
                    label: tr('Prendre comme portrait', 'Use as portrait'),
                    onTap: () {
                      st.edit(tr('Portrait choisi', 'Portrait chosen'), (e) {
                        final kids = e.rec(m.ownerId).children;
                        final first = kids.indexWhere((n) => n.tag == 'OBJE');
                        for (final k in kids.where((n) => n.tag == 'OBJE' && n.text(portraitTag) == 'Y')) {
                          k.setText(portraitTag, '');
                        }
                        kids.insert(first, kids.removeAt(m.index)..setText(portraitTag, 'Y'));
                      });
                      Navigator.pop(ctx);
                    }),
              if (f != null && m.isImage && st.tree.lineSheets.any((s) => s.id == m.ownerId && s.image?.index != m.index))
                Btn(
                    label: tr('Prendre comme image principale', 'Use as main image'),
                    onTap: () {
                      st.edit(tr('Image principale', 'Main image'), (e) {
                        final kids = e.rec(m.ownerId).children;
                        kids.insert(kids.indexWhere((n) => n.tag == 'OBJE'), kids.removeAt(m.index));
                      });
                      Navigator.pop(ctx);
                    }),
              if (f != null && m.isImage && st.tree.persons[m.ownerId] != null && st.portrait(st.tree.persons[m.ownerId]!) == f)
                Btn(
                    label: tr('Ce n’est pas un portrait', 'This is not a portrait'),
                    onTap: () {
                      st.edit(tr('Image écartée des portraits', 'Image no longer a portrait'), (e) => e.rec(m.ownerId).children[m.index].setText(portraitTag, 'N'));
                      Navigator.pop(ctx);
                    }),
              if (m.ownerId.isNotEmpty) Btn(
                  label: tr('Retirer de la fiche', 'Remove from record'),
                  danger: true,
                  onTap: () {
                    remove();
                    Navigator.pop(ctx);
                  }),
              Btn(label: tr('Fermer', 'Close'), onTap: () => Navigator.pop(ctx)),
            ]),
          ]))));
}

// ------------------------------------------------------------ pistes en ligne

/// Ouvre une recherche préremplie dans le navigateur. Rien ne part sans clic,
/// et jamais pour une personne qui pourrait être en vie.
class ResearchLinks extends StatelessWidget {
  final Person p;
  const ResearchLinks(this.p, {super.key});

  static List<(String, Uri)> links(Person p) {
    final y = p.birthYear ?? p.tree.estimatedYear(p.id);
    final first = p.given.split(' ').first;
    return [
      ('Geneanet', Uri.https('www.geneanet.org', '/fonds/individus/', {'nom': p.surname, 'prenom': first, 'go': '1'})),
      ('FamilySearch', Uri.https('www.familysearch.org', '/search/record/results', {
        'q.givenName': first, 'q.surname': p.surname, //
        if (y != null) 'q.birthLikeDate.from': '${y - 5}', if (y != null) 'q.birthLikeDate.to': '${y + 5}',
      })),
      ('Gallica', Uri.https('gallica.bnf.fr', '/services/engine/search/sru', {
        'operation': 'searchRetrieve', 'query': '(gallica all "${p.name}")',
      })),
      if ((p.deathYear ?? (y ?? 0) + 60) >= 1970)
        (tr('Décès depuis 1970', 'French deaths since 1970'),
            Uri.https('deces.matchid.io', '/search', {'q': '${p.surname} $first ${p.birthYear ?? ''}'.trim()})),
    ];
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 4),
        Wrap(spacing: 7, runSpacing: 7, children: [
          for (final (name, uri) in links(p)) Btn(icon: Icons.open_in_new, label: name, onTap: () => launchUrl(uri))
        ]),
        const SizedBox(height: 7),
        Text(tr('Ces boutons ouvrent votre navigateur avec le nom de cette personne.', 'These buttons open your browser with this person’s name.'), style: small),
      ]);
}
