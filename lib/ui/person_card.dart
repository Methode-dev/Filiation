import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import '../model/kinship.dart';
import '../model/bond.dart';
import '../model/research.dart';
import '../model/tree.dart';
import '../model/witness.dart';
import 'event_picker.dart';
import 'forms.dart';
import 'journal_view.dart';
import 'pair_view.dart';
import 'settings.dart';
import 'deed_view.dart';
import 'state.dart';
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
      onTap: onTap ?? () => state.select(person),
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
  const RefTag(this.text, {super.key, this.about});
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
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(text, style: small.copyWith(fontWeight: FontWeight.w600, letterSpacing: .4))))));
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
  const PersonCard(this.state, this.person, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = person, st = state;
    final portrait = st.portrait(p);
    final gap = gaps(p);
    final sosa = st.sosa[p];
    final life = _life(p);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Btn(icon: Icons.close, label: tr('Fermer la fiche', 'Close record'), onTap: () => st.select(null)),
        const Spacer(),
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
          Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text([if (p.vitals.isNotEmpty) p.vitals, if (sosa != null) 'Sosa $sosa'].join('   '), style: TextStyle(color: C.dim))),
          for (final n in p.otherNames) Text(tr('ou $n', 'or $n'), style: small),
          RefTag(p.ref),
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
        _AddMenu(st, p),
      ]),
      Section(tr('Vie', 'Life'),
          action: Btn(icon: Icons.add, tip: tr('Ajouter une étape de vie', 'Add a life event'), onTap: () => addEvent(context, st, p))),
      if (life.isEmpty) Text(tr('Aucun fait saisi.', 'No facts yet.'), style: small),
      for (final (_, row) in life) row,
      if (p.note != null)
        Padding(padding: const EdgeInsets.only(top: 12, left: 8), child: Linked(p.note!, style: const TextStyle(height: 1.45))),
      ..._research(context, p),
      if (p.surname.isNotEmpty) ...[
        Section(tr('Chercher en ligne', 'Search online')),
        if (p.maybeLiving)
          Text(tr('Cette personne est peut-être en vie : son nom n’est pas envoyé aux sites de recherche. Si elle est décédée, notez-le pour voir les liens.',
              'This person may be living, so their name is not sent to search sites. If they have died, record it to see the links.'), style: small)
        else
          ResearchLinks(p),
      ],
      if (p.parents.isNotEmpty) ...[
        Section(tr('Parents', 'Parents'),
            action: Btn(icon: Icons.family_restroom, tip: tr('Nature de la filiation', 'Parentage'), onTap: () => editBonds(context, st, p))),
        for (final (i, f) in p.parentFamilies.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          for (final q in f.partners) PersonRow(st, q, tie: _tie(p, f, q)),
          if (p.lineFamilies.isNotEmpty && !p.lineFamilies.contains(f) && f.partners.any((q) => f.bond(p, q).lineal))
            Padding(
                padding: const EdgeInsets.only(left: 28, top: 3),
                child: Btn(
                    icon: Icons.alt_route,
                    label: tr('Suivre cette lignée', 'Follow this line'),
                    tip: tr('L’ascendance et les numéros Sosa passeront par ces parents', 'Ancestors and Sosa numbers will go through these parents'),
                    onTap: () => st.edit(tr('Lignée suivie', 'Line followed'), (e) => followLine(e, p.id, f.id)))),
        ],
      ],
      for (final f in p.families) ...[
        Section(f.other(p) == null ? tr('Enfants', 'Children') : tr('Avec ${f.other(p)!.firstName}', 'With ${f.other(p)!.firstName}'),
            action: Btn(
                icon: Icons.add,
                tip: tr('Ajouter à la vie du couple', 'Add to the couple’s life'),
                onTap: () => addEvent(context, st, f))),
        if (f.other(p) != null) PersonRow(st, f.other(p)!),
        for (final c in [...f.children]..sort(byBirth))
          Padding(padding: const EdgeInsets.only(left: 18), child: PersonRow(st, c, tie: f.bond(c, p).child(c))),
      ],
      if (p.siblings.isNotEmpty) ...[
        Section(tr('Frères et sœurs', 'Siblings')),
        for (final q in p.siblings) PersonRow(st, q),
      ],
      ..._records(context, p),
      Section(tr('Médias', 'Media'),
          action: Btn(icon: Icons.add_photo_alternate_outlined, tip: tr('Ajouter des fichiers', 'Add files'), onTap: () => pickMedia(context, st, p))),
      if (p.media.isEmpty)
        Text(tr('Photos, actes numérisés, documents : ils sont copiés à côté de votre arbre.', 'Photos, scanned records, documents: they are copied next to your tree.'), style: small)
      else
        MediaGrid(st, p),
      if (p.citations.isNotEmpty) ...[
        Section(tr('Sources', 'Sources')),
        for (final c in p.citations)
          Padding(padding: const EdgeInsets.fromLTRB(8, 3, 8, 3), child: CitationView(st, c)),
      ],
      if (gap.isNotEmpty) ...[
        Section(tr('À trouver', 'Still to find'), note: _sentence(gap)),
      ],
      const SizedBox(height: 40),
    ]);
  }

  List<Widget> _research(BuildContext context, Person p) {
    final all = [for (final Rec r in [p, ...p.families]) ...r.research]..sort(byUrgency);
    return [
      Section(tr('Recherches', 'Research'),
          action: Btn(icon: Icons.add, tip: tr('Noter une recherche', 'Note a search'), onTap: () => noteResearch(context, state, p))),
      if (all.isEmpty) Text(tr('Notez ce que vous cherchez, et ce qui n’a rien donné.', 'Note what you are looking for, and what gave nothing.'), style: small),
      for (final r in all) ResearchRow(state, r),
    ];
  }

  /// Les actes des autres où la personne est nommée, puis les liens sans acte.
  List<Widget> _records(BuildContext context, Person p) {
    final seen = [...p.appearances]..sort((a, b) => (a.$2?.date?.ordinal ?? 9999).compareTo(b.$2?.date?.ordinal ?? 9999));
    final loose = [for (final Rec r in [p, ...p.families]) for (final w in r.witnesses()) (r, w)];
    return [
      if (seen.isNotEmpty) ...[
        Section(tr('Présent${p.isFemale ? 'e' : ''} dans les actes', 'Named in records')),
        for (final (r, e, w) in seen)
          _Derived(
              symbol: e?.symbol,
              label: w.label,
              text: recordTitle(r, e),
              detail: [e?.date?.label, if (e?.place != null) shortPlace(e!.place!)].nonNulls.join(', '),
              age: null,
              onTap: () => state.select(r is Person ? r : r is Family ? r.partners.firstOrNull ?? r.children.firstOrNull : null)),
      ],
      if (loose.isNotEmpty) ...[
        Section(tr('Personnes liées', 'Associated people')),
        for (final (r, w) in loose)
          _Derived(symbol: null, label: w.label, text: w.name, detail: w.person?.span ?? '', age: null, onTap: () => editAssociates(context, state, r)),
      ],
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
  List<(double, Widget)> _life(Person p) {
    final born = p.birthDate?.ordinal, end = p.deathDate?.ordinal ?? double.infinity;
    String? age(double? at) {
      if (born == null || at == null || at <= born || at > end + .1) return null;
      final n = (at - born).floor();
      return n < 1 || n > 115 ? null : tr('$n ans', 'age $n');
    }

    final out = <(double, Widget)>[
      for (final e in p.events) (_rank(e, p), EventRow(state, p, e, age: e.tag == 'BURI' || e.tag == 'CREM' ? null : age(e.date?.ordinal)))
    ];
    for (var i = 0; i < p.families.length; i++) {
      final f = p.families[i], q = f.other(p);
      for (final e in f.events) {
        out.add((_rank(e), EventRow(state, f, e, age: age(e.date?.ordinal), partner: q, order: p.families.length > 1 ? i + 1 : 1)));
      }
      for (final c in f.children) {
        final d = c.birthDate;
        out.add((
          d?.ordinal ?? 5000,
          _Derived(
              symbol: '°',
              label: tr('Enfant', 'Child'),
              text: c.name,
              detail: [d?.label, if (c.birthPlace != null) shortPlace(c.birthPlace!)].nonNulls.join(', '),
              age: age(d?.ordinal),
              onTap: () => state.select(c))
        ));
      }
      final w = q?.deathDate;
      if (w?.ordinal != null && w!.ordinal! <= end) {
        out.add((
          w.ordinal!,
          _Derived(symbol: '+', label: tr('Conjoint', 'Partner'), text: q!.name, detail: w.label, age: age(w.ordinal), onTap: () => state.select(q))
        ));
      }
    }
    return out..sort((a, b) => a.$1.compareTo(b.$1));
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
      onTap: onTap,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Mark(symbol, label, soft: true),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$label${isFrench ? ' ' : ''}: $text', style: TextStyle(color: C.dim, fontWeight: FontWeight.w600)),
          if (detail.isNotEmpty) Text(detail, style: small)
        ])),
        if (age != null) Text(age!, style: small),
      ]));
}

class EventRow extends StatelessWidget {
  final AppState state;
  final Rec owner;
  final Event event;
  final String? age;
  final Person? partner;
  final int order;
  const EventRow(this.state, this.owner, this.event, {super.key, this.age, this.partner, this.order = 1});
  @override
  Widget build(BuildContext context) {
    final e = event;
    final what = [
      if (partner != null) tr('avec ${partner!.name}', 'with ${partner!.name}'),
      e.detail,
      if (e.type != null && e.type != e.label) e.type
    ].nonNulls.join(', ');
    return RowTap(
        onTap: () => editEvent(context, state, owner, e),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Mark(e.tag == 'MARR' ? 'x' * order.clamp(1, 4) : e.symbol, e.label),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(what.isEmpty ? e.label : e.tag == 'OCCU' || (e.tag == 'FACT' && e.detail != null && e.type == 'Filiation') ? e.detail ?? what : '${e.label} $what', style: strong),
            if (e.date != null) Text(e.date!.label),
            if (e.place != null) Text(e.place!, style: TextStyle(color: C.dim)),
            if (e.note != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(e.note!, style: small)),
            for (final (role, who) in byRole(owner.witnesses(e))) _present(role, who),
            for (final c in e.citations)
              Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: EdgeInsets.only(top: 2, right: 5), child: Icon(Icons.menu_book, size: 13, color: C.dim)),
                    Expanded(child: CitationView(state, c))
                  ])),
          ])),
          if (age != null) Text(age!, style: small),
        ]));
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

class _AddMenu extends StatelessWidget {
  final AppState st;
  final Person p;
  const _AddMenu(this.st, this.p);
  @override
  Widget build(BuildContext context) => MenuBtn(
        icon: Icons.person_add_alt,
        label: tr('Ajouter un proche', 'Add a relative'),
        items: [
          if (p.father == null) (tr('Père', 'Father'), () => addRelative(context, st, p, Relative.father)),
          if (p.mother == null) (tr('Mère', 'Mother'), () => addRelative(context, st, p, Relative.mother)),
          (tr('Parent adoptif', 'Adoptive parent'), () => addRelative(context, st, p, Relative.adopter)),
          (tr('Conjoint', 'Partner'), () => addRelative(context, st, p, Relative.partner)),
          (tr('Enfant', 'Child'), () => addRelative(context, st, p, Relative.child)),
          (tr('Frère ou sœur', 'Sibling'), () => addRelative(context, st, p, Relative.sibling)),
        ],
      );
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
        (tr('Citer une source', 'Cite a source'), () => citeSource(context, st, p)),
        (tr('Nature de la filiation', 'Parentage'), () => editBonds(context, st, p)),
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
                        kids.insert(first, kids.removeAt(m.index));
                      });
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
