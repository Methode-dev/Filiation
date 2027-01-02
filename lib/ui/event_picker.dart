import 'package:flutter/material.dart';

import '../i18n.dart';
import '../model/research.dart';
import '../model/tree.dart';
import 'guide.dart';
import 'forms.dart';
import 'state.dart';
import 'theme.dart';

/// Étapes de vie par famille de sens, les plus saisies d'abord.
List<(String, List<String>)> _groups(bool family) => family
    ? [
        (tr('Union', 'Union'), ['MARR', 'ENGA', 'MARB', 'MARC', 'MARL']),
        (tr('Séparation', 'Separation'), ['DIV', 'DIVF', 'ANUL']),
        (tr('Vie du couple', 'Life together'), ['RESI', 'CENS', 'EVEN']),
      ]
    : [
        (tr('Naissance et mort', 'Birth and death'), ['BIRT', 'BAPM', 'DEAT', 'BURI', 'CREM', 'ADOP']),
        (tr('Travail et études', 'Work and education'), ['OCCU', 'EDUC', 'GRAD', 'RETI']),
        (tr('Lieux de vie', 'Places'), ['RESI', 'CENS', 'EMIG', 'IMMI', 'NATU', 'NATI']),
        (tr('Religion', 'Religion'), ['FCOM', 'CONF', 'RELI']),
        (tr('Biens et titres', 'Property and titles'), ['PROP', 'WILL', 'PROB', 'TITL']),
        (tr('Autre', 'Other'), ['DSCR', 'EVEN']),
      ];

/// D'autres mots pour la même chose : on tape ce que l'on a en tête.
const _words = {
  'BIRT': 'ne nee acte born', 'BAPM': 'parrain marraine christening', 'DEAT': 'mort deces decede died', //
  'BURI': 'enterrement obseques sepulture tombe cimetiere funeral grave', 'CREM': 'incineration cendres',
  'OCCU': 'profession travail emploi job work', 'EDUC': 'ecole universite school', 'GRAD': 'brevet bac certificat degree',
  'RESI': 'domicile adresse habite maison home address', 'CENS': 'denombrement menage', 'EMIG': 'depart exil', 'IMMI': 'arrivee',
  'NATU': 'citoyennete citizenship', 'WILL': 'notaire', 'PROB': 'heritage notaire inheritance', 'PROP': 'terre maison bien land',
  'TITL': 'noblesse nobility', 'ADOP': 'adopte filiation', 'DSCR': 'physique taille yeux', 'EVEN': 'militaire guerre service armee medaille autre military war',
  'MARR': 'noces epoux epouse wedding', 'DIV': 'separation', 'MARC': 'notaire', 'MARB': 'publication',
};

const _once = {'BIRT', 'BAPM', 'DEAT', 'BURI', 'CREM', 'MARR'};

class _Choice {
  final String label, words;
  final String? symbol, known;
  final VoidCallback go;
  _Choice(this.label, this.words, this.go, {this.symbol, this.known});
}

/// Choix de l'étape de vie, puis formulaire. Le mariage, porté par le couple
/// dans le fichier, est proposé aussi depuis la fiche d'une personne.
/// [found] : la recherche dont ce fait sera tiré.
Future<void> addEvent(BuildContext context, AppState st, Rec owner, {Research? found}) => refuses(st) ? Future.value() : showDialog<void>(context: context, builder: (_) => HelpTopic('fiche', child: _Picker(context, st, owner, found)));

/// Le nouveau conjoint, puis la date et le lieu du mariage.
Future<void> _marry(BuildContext page, AppState st, Person p) async {
  final before = {for (final f in p.families) if (f.partners.length == 2) f.id};
  await addRelative(page, st, p, Relative.partner);
  final f = st.tree.persons[p.id]?.families.where((f) => f.partners.length == 2 && !before.contains(f.id)).firstOrNull;
  if (f != null && page.mounted) await editEvent(page, st, f, f.marriage, tag: 'MARR');
}

class _Picker extends StatefulWidget {
  final BuildContext page;
  final AppState st;
  final Rec owner;
  final Research? found;
  const _Picker(this.page, this.st, this.owner, this.found);
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  String query = '';

  void _then(VoidCallback f) {
    Navigator.pop(context);
    f();
  }

  _Choice _choice(Rec owner, String tag, [String? label]) {
    // Une naissance déjà saisie s'ouvre : en ajouter une seconde n'a pas de sens.
    final old = !_once.contains(tag) ? null : owner.event(tag) ?? (tag == 'BAPM' ? owner.event('CHR') : null);
    final name = tag == 'EVEN' ? tr('Autre événement', 'Other event') : eventLabel(tag);
    return _Choice(label ?? name, '$name ${_words[tag] ?? ''}', () => _then(() => editEvent(widget.page, widget.st, owner, old, tag: tag, found: widget.found)),
        symbol: eventSymbols[tag], known: old == null ? null : old.date?.short ?? tr('sans date', 'undated'));
  }

  List<(String, List<_Choice>)> _all() {
    final o = widget.owner;
    return [
      for (final (i, (title, tags)) in _groups(o is Family).indexed) ...[
        (title, [for (final t in tags) _choice(o, t)]),
        if (i == 0 && o is Person)
          (tr('Mariage', 'Marriage'), [
            for (final f in o.families) _choice(f, 'MARR', f.other(o) == null ? tr('Mariage', 'Marriage') : tr('Mariage avec ${f.other(o)!.firstName}', 'Marriage to ${f.other(o)!.firstName}')),
            _Choice(o.families.isEmpty ? tr('Mariage, avec un nouveau conjoint', 'Marriage, to a new partner') : tr('Avec un autre conjoint', 'To another partner'), 'mariage marriage ${_words['MARR']}',
                () => _then(() => _marry(widget.page, widget.st, o)), symbol: 'x'),
          ]),
        if (i == 0 && o is Person)
          (tr('Filiation', 'Parentage'), [
            for (final (fr, en) in const [('Reconnaissance', 'Recognition'), ('Légitimation', 'Legitimation')])
              _Choice(tr(fr, en), 'filiation naturel $fr $en', () => _then(() => editEvent(widget.page, widget.st, o, null, tag: 'EVEN', title: tr(fr, en), found: widget.found))),
            _Choice(tr('Lien avec les parents, enfant naturel…', 'Link to the parents, birth status…'), 'filiation adopte naturel pere inconnu trouve parentage foundling',
                () => _then(() => editBonds(widget.page, widget.st, o))),
          ]),
      ]
    ];
  }

  @override
  Widget build(BuildContext context) {
    final words = fold(query).split(' ').where((w) => w.isNotEmpty);
    bool fits(_Choice c) {
      final all = fold('${c.label} ${c.words}').split(RegExp(r"[\s,'’]+"));
      return words.every((w) => all.any((x) => x.startsWith(w)));
    }

    final groups = [
      for (final (t, l) in _all())
        if (l.any(fits)) (t, l.where(fits).toList())
    ];
    final owner = widget.owner;
    return AlertDialog(
        title: Text(owner is Person ? tr('Ajouter à la vie de ${owner.firstName}', 'Add to ${owner.firstName}’s life') : tr('Ajouter à la vie du couple', 'Add to the couple’s life')),
        content: SizedBox(
            width: 600,
            height: owner is Person ? 600 : 330,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: TextField(
                      autofocus: true,
                      onChanged: (v) => setState(() => query = v),
                      onSubmitted: (_) => query.trim().isEmpty || groups.isEmpty ? null : groups.first.$2.first.go(),
                      decoration: InputDecoration(prefixIcon: const Icon(Icons.search, size: 20), labelText: tr('Chercher : métier, enterrement, service militaire', 'Search: job, funeral, military service')))),
              Expanded(
                  child: groups.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.only(top: 22),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(tr('Rien ne porte ce nom.', 'Nothing by that name.')),
                            const SizedBox(height: 10),
                            Btn(label: tr('Créer l’événement « ${query.trim()} »', 'Create the event “${query.trim()}”'), onTap: () {
                              final title = query.trim();
                              _then(() => editEvent(widget.page, widget.st, owner, null, tag: 'EVEN', title: title, found: widget.found));
                            }),
                          ]))
                      : ListView(children: [
                          for (final (title, list) in groups) ...[
                            Padding(padding: const EdgeInsets.only(top: 16, bottom: 7), child: Text(title, style: small)),
                            Wrap(spacing: 7, runSpacing: 7, children: [
                              for (final c in list)
                                Btn(
                                    label: '${c.symbol == null ? '' : '${c.symbol}  '}${c.label}${c.known == null ? '' : '  (${c.known})'}',
                                    icon: c.known == null ? null : Icons.edit_outlined,
                                    tip: c.known == null ? null : tr('Déjà saisi : ouvre pour modifier', 'Already recorded: opens for editing'),
                                    onTap: c.go)
                            ]),
                          ]
                        ])),
            ])),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Annuler', 'Cancel')))]);
  }
}
