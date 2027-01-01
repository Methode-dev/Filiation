/// Le modèle : une vue lisible posée sur les lignes du GEDCOM.
library;

import 'dart:math';

import '../gedcom/date.dart';
import '../gedcom/node.dart';
import '../i18n.dart';
import 'bond.dart';
import 'line.dart';
import 'proof.dart' show proofParentTag, proofTag;
import 'refs.dart';
import 'research.dart';
import 'witness.dart';

const eventTags = {
  'BIRT': ('Naissance', 'Birth'), 'CHR': ('Baptême', 'Christening'), 'BAPM': ('Baptême', 'Baptism'), //
  'ADOP': ('Adoption', 'Adoption'), 'CONF': ('Confirmation', 'Confirmation'),
  'FCOM': ('Première communion', 'First communion'), 'EDUC': ('Études', 'Education'),
  'GRAD': ('Diplôme', 'Graduation'), 'OCCU': ('Profession', 'Occupation'), 'RESI': ('Résidence', 'Residence'),
  'CENS': ('Recensement', 'Census'), 'EMIG': ('Émigration', 'Emigration'),
  'IMMI': ('Immigration', 'Immigration'), 'NATU': ('Naturalisation', 'Naturalization'),
  'TITL': ('Titre', 'Title'), 'RELI': ('Religion', 'Religion'), 'RETI': ('Retraite', 'Retirement'),
  'WILL': ('Testament', 'Will'), 'PROB': ('Succession', 'Probate'), 'PROP': ('Biens', 'Property'),
  'DSCR': ('Description', 'Description'), 'NATI': ('Nationalité', 'Nationality'),
  'FACT': ('Fait', 'Fact'), 'EVEN': ('Événement', 'Event'), 'DEAT': ('Décès', 'Death'),
  'BURI': ('Inhumation', 'Burial'), 'CREM': ('Crémation', 'Cremation'),
  'ENGA': ('Fiançailles', 'Engagement'), 'MARB': ('Bans', 'Banns'), 'MARC': ('Contrat de mariage', 'Marriage contract'),
  'MARL': ('Autorisation de mariage', 'Marriage licence'), 'MARR': ('Mariage', 'Marriage'),
  'ANUL': ('Annulation', 'Annulment'), 'DIV': ('Divorce', 'Divorce'), 'DIVF': ('Demande de divorce', 'Divorce filed'),
};

/// Signes en usage chez les généalogistes. Ceux qui n'en ont pas gardent leur nom.
const eventSymbols = {
  'BIRT': '°', 'CHR': '~', 'BAPM': '~', 'ENGA': 'o', 'MARC': 'Cm', 'MARR': 'x', 'DIV': ')(', //
  'DEAT': '+', 'BURI': '[]', 'CREM': '[]',
};

List<(String, String)> get symbolLegend => [
      ('°', tr('naissance', 'birth')), ('~', tr('baptême', 'baptism')), ('o', tr('fiançailles', 'engagement')), //
      ('Cm', tr('contrat de mariage', 'marriage contract')), ('x', tr('mariage', 'marriage')),
      ('xx', tr('deuxième mariage (xxx : troisième)', 'second marriage (xxx: third)')), (')(', tr('divorce', 'divorce')),
      ('+', tr('décès', 'death')), ('[]', tr('inhumation ou crémation', 'burial or cremation')),
      ('ca', tr('environ (circa)', 'about (circa)')), ('<', tr('avant', 'before')), ('>', tr('après', 'after')),
      ('/', tr('entre deux dates', 'between two dates')),
      ('Sosa', tr('numéro d’ancêtre : père = 2n, mère = 2n + 1', 'ancestor number: father = 2n, mother = 2n + 1')),
      ('- -', tr('dans les arbres, lien adoptif, d’accueil ou par remariage', 'in trees, adoptive, foster or step link')),
    ];

const familyEventTags = ['ENGA', 'MARB', 'MARC', 'MARL', 'MARR', 'ANUL', 'DIV', 'DIVF', 'CENS', 'RESI', 'EVEN'];

String eventLabel(String tag) {
  final l = eventTags[tag];
  return l == null ? tag : tr(l.$1, l.$2);
}

String qualityLabel(int q) => switch (q) {
      3 => tr('Acte original', 'Original record'),
      2 => tr('Copie ou relevé', 'Copy or index'),
      1 => tr('Témoignage ou arbre d’un tiers', 'Testimony or someone else’s tree'),
      _ => tr('Déduction', 'Deduction'),
    };

class Citation {
  final GedNode node;
  Citation(this.node);
  String? get sourceId => node.pointer;
  String? get page => node.text('PAGE');
  /// L'acte recopié, propre à cette citation.
  String? get quote => node.child('DATA')?.text('TEXT') ?? node.text('TEXT');

  /// De 3 (acte original) à 0 (déduction), selon l'échelle du GEDCOM.
  int? get quality {
    final q = int.tryParse(node.text('QUAY') ?? '');
    return q != null && q >= 0 && q <= 3 ? q : null;
  }

  bool get hasImage => node.child('OBJE') != null;

  /// Dit quel acte regarder, et pas seulement dans quel registre.
  bool get precise => page != null || hasImage || quote != null;

  /// Une source décrite sur place, sans fiche (admis en 5.5.1).
  String? get inline => node.pointer == null && node.value.trim().isNotEmpty ? node.value.trim() : null;
}

/// Pose la transcription là où la citation la porte déjà, sinon dans `DATA`.
void writeQuote(GedNode cite, String text) {
  final direct = cite.child('DATA')?.child('TEXT') == null && (cite.child('TEXT') != null || cite.pointer == null);
  if (direct) return cite.setText('TEXT', text);
  final data = cite.child('DATA') ?? cite.add('DATA');
  data.setText('TEXT', text);
  if (data.children.isEmpty) cite.children.remove(data);
}

/// Un fait daté ou situé, porté par une personne ou par une famille.
class Event {
  final GedNode node;
  final String ownerId;
  final int index;
  Event(this.node, this.ownerId, this.index);

  String get tag => node.tag;
  late final GedDate? date = GedDate.parse(node.text('DATE'));
  late final String? place = node.text('PLAC');
  String? get note => node.all('NOTE').where((n) => n.pointer == null).map((n) => n.value).join('\n').nonEmpty;
  String? get detail => node.value == 'Y' ? null : node.value.trim().nonEmpty;
  String? get type => node.text('TYPE');
  List<Citation> get citations => [for (final s in node.all('SOUR')) Citation(s)];
  String? get symbol => eventSymbols[tag];
  String get label => (tag == 'EVEN' || tag == 'FACT') && type != null ? type! : eventLabel(tag);
}

extension NonEmpty on String {
  String? get nonEmpty => isEmpty ? null : this;
}

/// « Cluny, 71 » donne « Cluny ».
String shortPlace(String p) => p.split(',').first.trim();

abstract class Rec {
  final FamilyTree tree;
  final GedNode node;
  Rec(this.tree, this.node);
  String get id => node.xref!;

  late final List<Event> events = [
    for (var i = 0; i < node.children.length; i++)
      if (eventTags.containsKey(node.children[i].tag)) Event(node.children[i], id, i)
  ];
  late final List<Research> research = [
    for (var i = 0; i < node.children.length; i++)
      if (node.children[i].tag == researchTag && node.children[i].pointer == null) Research(this, i, node.children[i])
  ];
  Event? event(String tag) => events.where((e) => e.tag == tag).firstOrNull;
  List<Citation> get citations => [for (final s in node.all('SOUR')) Citation(s)];

  /// Personnes nommées dans l'acte [e], ou liées à la fiche sans acte précis.
  List<Witness> witnesses([Event? e]) => witnessesIn(tree, e?.node ?? node);
  late final List<Media> media = [
    for (var i = 0; i < node.children.length; i++)
      if (node.children[i].tag == 'OBJE') tree._media(node.children[i], id, i)
  ].nonNulls.toList();

  String? get note => node
      .all('NOTE')
      .followedBy(node.all('SNOTE'))
      .map((n) => n.pointer == null ? n.value : tree.record(n.pointer!)?.value ?? '')
      .where((t) => t.trim().isNotEmpty)
      .join('\n')
      .nonEmpty;
}

/// Dit si une image jointe montre la personne (Y) ou non (N).
const portraitTag = '_PORTRAIT';

class Media {
  /// Position du lien dans la fiche de la personne.
  final int index;
  final String ownerId;
  final String? recordId;
  final String file;
  final String? title;

  /// Choix de l'utilisateur : portrait ou non. Nul tant qu'il n'a rien dit.
  final bool? portrait;
  Media(this.ownerId, this.index, this.recordId, this.file, this.title, [this.portrait]);

  /// Un acte joint à la fiche se reconnaît souvent à son nom.
  bool get looksLikeRecord => RegExp(r'(^| )(acte|actes|registre|recensement|livret|matricule|certificat|census|certificate|register|parish record)( |$)').hasMatch(fold('${title ?? ''} ${file.split(RegExp(r'[/\\]')).last}').replaceAll(RegExp(r'[^a-z0-9]+'), ' '));
  bool get isImage => RegExp(r'\.(jpe?g|png|gif|webp|bmp)$', caseSensitive: false).hasMatch(file);
  String get label => title ?? file.split(RegExp(r'[/\\]')).last;
}

class Person extends Rec {
  Person(super.tree, super.node);

  final List<Family> parentFamilies = [];
  final List<Family> families = [];

  /// Actes des autres où cette personne est nommée.
  final List<(Rec, Event?, Witness)> appearances = [];

  /// Personnes rencontrées dans les actes : ses témoins, et ceux dont elle l'est.
  late final List<Person> company = {
    for (final Rec r in [this, ...families]) ...[
      for (final w in r.witnesses()) w.person,
      for (final e in r.events) for (final w in r.witnesses(e)) w.person
    ],
    for (final (r, _, _) in appearances) ...switch (r) { Person p => [p], Family f => f.partners, _ => const <Person>[] }
  }.nonNulls.where((p) => p != this).toList();

  late final GedNode? _name = node.child('NAME');
  late final String given = () {
    final v = _name?.value ?? '';
    final cut = v.indexOf('/');
    final g = (cut < 0 ? v : v.substring(0, cut)).trim();
    return g.isNotEmpty ? g : _name?.text('GIVN') ?? '';
  }();
  late final String surname = () {
    final m = RegExp(r'/([^/]*)/?').firstMatch(_name?.value ?? '');
    return m?[1]?.trim().nonEmpty ?? _name?.text('SURN') ?? '';
  }();
  late final String name = '$given $surname'.trim().nonEmpty ?? tr('Sans nom', 'Unnamed');
  late final String sortKey = fold('$surname $given');

  /// « ID_LAV_012 »
  String get ref => tree.refs.of[id]!;
  late final List<String> otherNames = [
    for (final n in node.all('NAME').skip(1)) n.value.replaceAll('/', '').trim()
  ].where((s) => s.isNotEmpty).toList();

  /// Premier prénom et nom, quand la place manque.
  String get shortName => given.contains(' ') && surname.isNotEmpty ? '$firstName $surname' : name;
  String get firstName => given.split(' ').first.nonEmpty ?? name;
  String get sex => node.text('SEX')?.toUpperCase() ?? 'U';
  bool get isFemale => sex == 'F';
  bool get isMale => sex == 'M';

  late final Event? birth = event('BIRT');
  late final Event? baptism = event('CHR') ?? event('BAPM');
  late final Event? death = event('DEAT');
  late final Event? burial = event('BURI') ?? event('CREM');
  late final GedDate? birthDate = birth?.date ?? baptism?.date;
  late final GedDate? deathDate = death?.date ?? burial?.date;
  int? get birthYear => birthDate?.year;
  int? get deathYear => deathDate?.year;
  String? get birthPlace => birth?.place ?? baptism?.place;

  Iterable<String> get occupations => events.where((e) => e.tag == 'OCCU').map((e) => e.detail ?? e.type).nonNulls;

  bool get isDead => death != null || burial != null;

  /// Sans décès connu, et rien ne dit qu'elle est née il y a 110 ans ou plus : on
  /// suppose la personne en vie. Sans aucune date, dans le doute, aussi.
  late final bool maybeLiving = tree.veiled.contains(id) || !isDead && (tree.latestBirth(id) ?? 9999) > DateTime.now().year - 110;

  /// Le signe colle à l'année, sauf devant « ca », « < » ou « > ».
  static String _mark(String sign, String when) => when.isEmpty || RegExp(r'^[\d(]').hasMatch(when) ? '$sign$when' : '$sign $when';

  /// « °1874 +1942 »
  late final String span = [_born, _died].where((s) => s.isNotEmpty).join('  ');

  /// « °1874  x1898  +1942 », avec chaque union.
  late final String vitals = [
    _born,
    for (var i = 0; i < families.length; i++)
      if (families[i].marriage != null)
        _mark('x' * min(families.length > 1 ? i + 1 : 1, 4), families[i].marriage!.date?.short ?? ''),
    _died
  ].where((s) => s.isNotEmpty).join('  ');

  String get _born => birth?.date != null
      ? _mark('°', birth!.date!.short)
      : baptism?.date != null
          ? _mark('~', baptism!.date!.short)
          : '';
  String get _died => deathDate != null ? _mark(death?.date != null ? '+' : '[]', deathDate!.short) : (isDead ? '+' : '');


  Person? get father => _parent(true);
  Person? get mother => _parent(false);
  Person? _parent(bool first) {
    for (final f in lineFamilies) {
      final p = first ? f.husband : f.wife;
      if (p != null && f.bond(this, p).lineal) return p;
    }
    return null;
  }

  /// La famille dont on suit la lignée : la première citée. Une seconde
  /// famille ne s'y mêle que si le fichier n'explique ni l'une ni l'autre.
  late final List<Family> lineFamilies = () {
    final l = parentFamilies.where((f) => f.partners.any((p) => f.bond(this, p).lineal)).toList();
    return [for (final f in l) if (f == l.first || (!f.explained(this) && !l.first.explained(this))) f];
  }();

  /// Parents par le sang ou l'adoption, dans la lignée suivie.
  late final List<Person> lineParents = {
    for (final f in lineFamilies) ...f.partners.where((p) => f.bond(this, p).lineal)
  }.toList();

  /// Le lien le plus fort quand un parent figure dans deux familles.
  Bond bondWith(Person parent) {
    final all = {for (final f in parentFamilies) if (f.partners.contains(parent)) f.bond(this, parent)};
    return Bond.values.where(all.contains).firstOrNull ?? Bond.birth;
  }

  bool status(BirthStatus s) => node.children.any(s.matches);

  late final List<Person> parents = {
    for (final f in parentFamilies) ...f.partners
  }.toList();
  late final List<Person> children = {for (final f in families) ...f.children}.toList();
  late final List<Person> partners = {
    for (final f in families) ...f.partners.where((p) => p != this)
  }.toList();
  late final List<Person> siblings = {
    for (final p in parentFamilies) ...p.children.where((c) => c != this),
    for (final p in parents) ...p.children.where((c) => c != this)
  }.toList()
    ..sort(byBirth);

  /// La personne ou un de ses faits s'appuie sur une source.
  late final bool sourced = citations.isNotEmpty || events.any((e) => e.citations.isNotEmpty);

  /// Un fait précis s'appuie sur une cote ou une page, pas seulement sur un livre.
  late final bool hasRecord = events.any((e) => e.citations.any((c) => c.page != null || c.hasImage));

  /// Tout ce qui est cité pour la personne et pour ses unions.
  late final List<Citation> allCitations = [
    for (final Rec r in [this, ...families]) ...[...r.citations, for (final e in r.events) ...e.citations]
  ];
}

/// Place d'un fait dans une vie. Un baptême dont on ne sait que l'année suit la
/// naissance de cette année-là.
double lifeOrder(Event e, [GedDate? birth]) {
  final at = e.date?.ordinal ?? switch (e.tag) { 'BIRT' => 0.0, 'CHR' || 'BAPM' => 1.0, 'DEAT' => 9998.0, 'BURI' || 'CREM' => 9999.0, _ => 5000.0 };
  if ((e.tag == 'CHR' || e.tag == 'BAPM') && e.date?.exact == false && birth?.ordinal != null && e.date!.year == birth!.year) return max(at, birth.ordinal!);
  return at;
}

int byBirth(Person a, Person b) =>
    (a.birthDate?.ordinal ?? 9999).compareTo(b.birthDate?.ordinal ?? 9999);

class Family extends Rec {
  Family(super.tree, super.node);
  Person? husband, wife;
  final List<Person> children = [];
  List<Person> get partners => [husband, wife].nonNulls.toList();
  Event? get marriage => event('MARR');
  Person? other(Person p) => husband == p ? wife : husband;

  final Map<Person, (Bond?, Bond?)> _bonds = {};

  /// Le lien écrit dans le fichier, null s'il n'en dit rien.
  Bond? stated(Person child, Person parent) {
    final b = _bonds[child] ??= readBonds(node, child.node);
    return parent == husband ? b.$1 : b.$2;
  }

  Bond bond(Person child, Person parent) => stated(child, parent) ?? Bond.birth;

  /// Vrai si un des parents ne l'est pas par le sang, et que le fichier le dit.
  bool explained(Person child) => partners.any((p) => bond(child, p) != Bond.birth);
}

class Source extends Rec {
  Source(super.tree, super.node);
  String get title => node.text('TITL') ?? node.text('ABBR') ?? tr('Source sans titre', 'Untitled source');
  String? get author => node.text('AUTH');
  String? get publication => node.text('PUBL');
  String? get text => node.text('TEXT');

  /// Où consulter la source, et sous quelle cote.
  String? get repository {
    final r = node.child('REPO');
    return r?.pointer == null ? r?.value.trim().nonEmpty : tree.record(r!.pointer!)?.text('NAME');
  }

  String? get callNumber => node.child('REPO')?.text('CALN');
  String? get where => [repository, callNumber].nonNulls.join(', ').nonEmpty;

  /// Fiches qui citent cette source, avec la page éventuelle.
  final List<(Rec, Citation, Event?)> uses = [];
}

/// Une version de l'arbre. Chaque modification en produit une nouvelle qui
/// partage les fiches inchangées ; l'annulation revient à la version d'avant.
class FamilyTree {
  final List<GedNode> roots;
  final Map<String, Person> persons = {};
  final Map<String, Family> families = {};
  final Map<String, Source> sources = {};
  final Map<String, GedNode> _records = {};

  /// Les personnes déjà masquées dans cette copie : elles restent en vie.
  final Set<String> veiled;

  FamilyTree(this.roots, {this.veiled = const {}}) {
    for (final r in roots) {
      final id = r.xref;
      if (id == null) continue;
      _records[id] = r;
      switch (r.tag) {
        case 'INDI':
          persons[id] = Person(this, r);
        case 'FAM':
          families[id] = Family(this, r);
        case 'SOUR':
          sources[id] = Source(this, r);
      }
    }
    for (final f in families.values) {
      Person? ref(String tag) => persons[f.node.child(tag)?.pointer];
      f.husband = ref('HUSB');
      f.wife = ref('WIFE');
      // Deux conjoints sous la même balise (couples de même sexe chez certains logiciels).
      if (f.wife == null) {
        f.wife = f.node.all('HUSB').skip(1).map((n) => persons[n.pointer]).nonNulls.firstOrNull;
      } else {
        f.husband ??= f.node.all('WIFE').skip(1).map((n) => persons[n.pointer]).nonNulls.firstOrNull;
      }
      for (final c in f.node.all('CHIL')) {
        final p = persons[c.pointer];
        if (p != null && !f.children.contains(p)) f.children.add(p);
      }
    }
    // Certains fichiers ne posent le lien que du côté de la personne.
    for (final p in persons.values) {
      for (final n in p.node.all('FAMC')) {
        final f = families[n.pointer];
        if (f != null && !f.children.contains(p)) f.children.add(p);
      }
      for (final n in p.node.all('FAMS')) {
        final f = families[n.pointer];
        if (f == null || f.partners.contains(p)) continue;
        if (f.husband == null && (!p.isFemale || f.wife != null)) {
          f.husband = p;
        } else {
          f.wife ??= p;
        }
      }
    }
    for (final f in families.values) {
      for (final p in f.partners) {
        p.families.add(f);
      }
      for (final c in f.children) {
        c.parentFamilies.add(f);
      }
    }
    for (final p in persons.values) {
      if (p.parentFamilies.length > 1) {
        final order = [for (final n in p.node.all('FAMC')) n.pointer];
        int at(Family f) => order.contains(f.id) ? order.indexOf(f.id) : order.length;
        final before = [...p.parentFamilies];
        p.parentFamilies.sort((a, b) => at(a) != at(b) ? at(a).compareTo(at(b)) : before.indexOf(a).compareTo(before.indexOf(b)));
      }
      if (p.families.length > 1) {
        double at(Family f) =>
            f.marriage?.date?.ordinal ?? f.children.map((c) => c.birthDate?.ordinal).nonNulls.firstOrNull ?? 9999;
        p.families.sort((a, b) => at(a).compareTo(at(b)));
      }
    }
    for (final Rec r in [...persons.values, ...families.values]) {
      for (final c in r.citations) {
        sources[c.sourceId]?.uses.add((r, c, null));
      }
      for (final w in r.witnesses()) {
        w.person?.appearances.add((r, null, w));
      }
      for (final e in r.events) {
        for (final c in e.citations) {
          sources[c.sourceId]?.uses.add((r, c, e));
        }
        for (final w in r.witnesses(e)) {
          w.person?.appearances.add((r, e, w));
        }
      }
    }
  }

  factory FamilyTree.empty() => FamilyTree(parseGedcom('0 HEAD\n1 SOUR FILIATION\n2 NAME Filiation\n'
      '1 SUBM @U1@\n1 GEDC\n2 VERS 5.5.1\n2 FORM LINEAGE-LINKED\n1 CHAR UTF-8\n'
      '0 @U1@ SUBM\n1 NAME Filiation\n0 TRLR'));

  GedNode? record(String id) => _records[id];
  late final Refs refs = Refs(this);
  late final List<Research> research = [for (final Rec r in [...persons.values, ...families.values]) ...r.research]..sort(byUrgency);
  Iterable<String> get repositories => {for (final r in roots) if (r.tag == 'REPO') r.text('NAME')}.nonNulls;

  /// Images rattachées à une citation. Elles se retirent en modifiant le fait.
  List<Media> mediaOf(Citation c) => [for (final n in c.node.all('OBJE')) _media(n, '', -1)].nonNulls.toList();

  Media? _media(GedNode n, String owner, int index) {
    final rec = n.pointer == null ? n : _records[n.pointer];
    final file = rec?.child('FILE');
    if (rec == null || file == null || file.value.trim().isEmpty) return null;
    return Media(owner, index, n.pointer, file.value.trim(),
        n.text('TITL') ?? file.text('TITL') ?? rec.text('TITL'), switch (n.text(portraitTag)) { 'Y' => true, 'N' => false, _ => null });
  }

  late final List<LineSheet> lineSheets = [for (final r in roots) if (r.tag == lineTag && r.xref != null) LineSheet(this, r)];

  /// Fichiers cités comme preuve quelque part : des actes, pas des portraits.
  late final Set<String> scans = () {
    final out = <String>{};
    void see(GedNode n, bool source) {
      if (source && n.tag == 'OBJE') {
        final m = _media(n, '', -1);
        if (m != null) out.add(m.file);
      }
      for (final c in n.children) {
        see(c, source || c.tag == 'SOUR');
      }
    }

    for (final r in roots) {
      see(r, r.tag == 'SOUR');
    }
    return out;
  }();

  /// Images où l'on peut voir la personne, la meilleure d'abord.
  List<Media> portraits(Rec who) => [
        for (final m in who.media)
          if (m.portrait == true && m.isImage) m,
        for (final m in who.media)
          if (m.portrait == null && m.isImage && !m.looksLikeRecord && !scans.contains(m.file)) m,
      ];

  late final Map<String, int> placeCounts = () {
    final m = <String, int>{};
    for (final Rec r in [...persons.values, ...families.values]) {
      for (final e in r.events) {
        if (e.place != null) m[e.place!] = (m[e.place!] ?? 0) + 1;
      }
    }
    return m;
  }();

  /// L'année la plus tardive où cette personne a pu naître, d'après sa date de
  /// naissance ou, sans elle, ce qu'elle et ses proches ont vécu. Nul si rien ne
  /// le dit. Au contraire de [estimatedYear], se trompe toujours du côté récent.
  int? latestBirth(String id) => _latest[id];
  late final Map<String, int> _latest = () {
    int? last(GedDate? d) => d == null || d.year == null ? null : d.qualifier == 'AFT' || d.qualifier == 'FROM' ? d.year! + 50 : max(d.year!, d.second?.gregorian.year ?? 0);
    final y = <String, int>{}, fixed = <String>{};
    void least(Person p, int? v) {
      if (v != null && v < (y[p.id] ?? 99999)) y[p.id] = v;
    }

    // Une boucle de parenté ferait reculer l'année sans fin : on n'y déduit rien.
    final left = {for (final p in persons.values) p: p.children.length}, free = [for (final e in left.entries) if (e.value == 0) e.key];
    for (var i = 0; i < free.length; i++) {
      for (final q in free[i].parents) {
        if ((left[q] = left[q]! - 1) == 0) free.add(q);
      }
    }
    final sound = free.toSet();
    for (final p in persons.values) {
      final own = last(p.birthDate);
      if (own != null) {
        y[p.id] = own;
        fixed.add(p.id);
        continue;
      }
      for (final e in p.events) {
        least(p, last(e.date));
      }
      for (final (_, e, _) in p.appearances) {
        least(p, last(e?.date));
      }
      for (final f in p.families) {
        for (final e in f.events) {
          if (last(e.date) case final v?) least(p, v - 12);
        }
      }
    }
    final queue = [for (final id in y.keys) persons[id]!];
    for (var i = 0; i < queue.length; i++) {
      final p = queue[i], v = y[p.id]!;
      void give(Person q, int w) {
        if (fixed.contains(q.id) || w >= (y[q.id] ?? 99999)) return;
        y[q.id] = w;
        queue.add(q);
      }

      for (final q in p.parents) {
        if (sound.contains(p) && sound.contains(q)) give(q, v - 12);
      }
      for (final q in p.children) {
        if (q.bondWith(p) == Bond.birth) give(q, v + (p.isFemale ? 50 : 75));
      }
      for (final q in p.partners) {
        give(q, v + 50);
      }
    }
    return y;
  }();

  /// Année de naissance, connue ou déduite des proches (28 ans par génération).
  int? estimatedYear(String id) => _years[id];
  late final Map<String, int> _years = () {
    final y = <String, int>{};
    for (final p in persons.values) {
      final b = p.birthYear;
      if (b != null) y[p.id] = b;
    }
    var frontier = [for (final id in y.keys) persons[id]!];
    void spread() {
      while (frontier.isNotEmpty) {
        final next = <Person>[];
        void give(Person q, int v) {
          if (y.containsKey(q.id)) return;
          y[q.id] = v;
          next.add(q);
        }

        for (final p in frontier) {
          final v = y[p.id]!;
          for (final q in p.parents) {
            give(q, v - 28);
          }
          for (final q in p.children) {
            give(q, v + 28);
          }
          for (final q in p.partners) {
            give(q, v);
          }
        }
        frontier = next;
      }
    }

    // Un mariage ou un décès daté renseigne mieux qu'un parent éloigné.
    for (final p in persons.values) {
      if (y.containsKey(p.id)) continue;
      final m = p.families.map((f) => f.marriage?.date?.year).nonNulls.firstOrNull;
      final d = p.deathYear;
      if (m != null) {
        y[p.id] = m - 26;
      } else if (d != null) {
        y[p.id] = d - 60;
      } else {
        continue;
      }
      frontier.add(p);
    }
    spread();
    return y;
  }();

  FamilyTree edit(void Function(TreeEdit e) change) {
    final e = TreeEdit._(this);
    change(e);
    e._clean();
    return FamilyTree(e._roots);
  }

  /// La même modification, sans rien garder : pour l'annoncer avant de la faire.
  void rehearse(void Function(TreeEdit e) change) => change(TreeEdit._(this));
}

/// Copie à l'écriture : seules les fiches touchées sont dupliquées.
class TreeEdit {
  final FamilyTree before;
  final List<GedNode> _roots;
  final Map<String, int> _at = {};
  final Set<String> _fresh = {};

  /// Propre à l'appareil quand l'arbre est partagé : deux fiches créées en
  /// même temps à deux endroits ne portent jamais le même numéro.
  static String suffix = '';

  TreeEdit._(this.before) : _roots = [...before.roots] {
    for (var i = 0; i < _roots.length; i++) {
      final x = _roots[i].xref;
      if (x != null) _at[x] = i;
    }
  }

  bool has(String id) => _at.containsKey(id);

  GedNode rec(String id) {
    final i = _at[id]!;
    if (_fresh.add(id)) _roots[i] = _roots[i].clone();
    return _roots[i];
  }

  String create(String tag) {
    final prefix = switch (tag) { 'INDI' => 'I', 'FAM' => 'F', 'SOUR' => 'S', 'OBJE' => 'M', 'REPO' => 'R', _ => 'X' };
    var n = _at.length + 1;
    while (_at.containsKey('$prefix$n$suffix')) {
      n++;
    }
    final id = '$prefix$n$suffix';
    var end = _roots.length;
    if (_roots.last.tag == 'TRLR') end--;
    _roots.insert(end, GedNode(tag, xref: id));
    _at[id] = end;
    _fresh.add(id);
    return id;
  }

  late final bool _v7 = isVersion7(before.roots);

  /// Retire la fiche et tous les liens qui y mènent. Un témoin reste nommé
  /// dans l'acte : supprimer sa fiche ne change pas ce que dit le registre.
  void delete(String id) {
    final gone = _roots[_at[id]!];
    final name = gone.tag == 'INDI' ? (gone.text('NAME') ?? '').replaceAll('/', '').replaceAll(RegExp(r'\s+'), ' ').trim() : '';
    bool refers(GedNode n) => n.pointer == id || n.children.any(refers);
    if (gone.tag == 'INDI') _moveSheets(gone);
    void strip(GedNode n) {
      for (final c in n.children) {
        if (name.isNotEmpty && isWitness(c) && c.pointer == id) writeWho(c, name: name, v7: _v7);
      }
      n.children.removeWhere((c) => c.pointer == id || (c.tag == proofTag && c.child(proofParentTag)?.pointer == id));
      n.children.forEach(strip);
    }

    for (final r in [..._roots]) {
      if (r.xref != null && r.xref != id && refers(r)) strip(rec(r.xref!));
    }
    _roots.removeAt(_at[id]!);
    _at.clear();
    for (var i = 0; i < _roots.length; i++) {
      final x = _roots[i].xref;
      if (x != null) _at[x] = i;
    }
  }

  /// La fiche de lignée d'une personne supprimée passe au plus proche du même nom.
  void _moveSheets(GedNode gone) {
    final sheets = [for (final r in _roots) if (r.tag == lineTag && r.child(headTag)?.pointer == gone.xref) r.xref!];
    if (sheets.isEmpty) return;
    String name(GedNode r) => fold(RegExp(r'/([^/]*)').firstMatch(r.text('NAME') ?? '')?[1] ?? '');
    Iterable<String> near(String link, List<String> tags) => [
          for (final f in gone.all(link))
            if (_at[f.pointer] case final i?)
              for (final c in _roots[i].children) if (tags.contains(c.tag)) c.pointer
        ].nonNulls.where((x) => _at.containsKey(x) && name(gone).isNotEmpty && name(_roots[_at[x]!]) == name(gone));
    final to = near('FAMC', const ['HUSB', 'WIFE']).followedBy(near('FAMS', const ['CHIL'])).firstOrNull;
    if (to == null) return;
    for (final s in sheets) {
      rec(s).child(headTag)!.value = '@$to@';
    }
  }

  String person({String given = '', String surname = '', String sex = 'U'}) {
    final id = create('INDI');
    final r = rec(id);
    r.add('NAME', nameValue(given, surname));
    if (sex != 'U') r.add('SEX', sex);
    return id;
  }

  /// Dépôt et cote d'une source. Un dépôt déjà nommé ailleurs est réutilisé.
  void keptAt(String sourceId, String repository, String callNumber) {
    final s = rec(sourceId), name = repository.trim();
    var link = s.child('REPO');
    if (link == null) {
      if (name.isEmpty && callNumber.trim().isEmpty) return;
      link = s.add('REPO');
    }
    final now = link.pointer == null || !_at.containsKey(link.pointer) ? link.value : _roots[_at[link.pointer]!].text('NAME') ?? '';
    if (now != name) {
      if (name.isEmpty) {
        link.value = _v7 ? '@VOID@' : '';
      } else {
        var id = _roots.where((r) => r.tag == 'REPO' && r.xref != null && fold(r.text('NAME') ?? '') == fold(name)).firstOrNull?.xref;
        if (id == null) {
          id = create('REPO');
          rec(id).add('NAME', name);
        }
        link.value = '@$id@';
      }
    }
    link.setText('CALN', callNumber);
    if (name.isEmpty && link.children.isEmpty) s.children.remove(link);
  }

  /// Décès connu, date inconnue. Sans effet si un décès ou une inhumation existe.
  void dead(String id) {
    final r = rec(id);
    if (!r.children.any((c) => const {'DEAT', 'BURI', 'CREM'}.contains(c.tag))) r.add('DEAT', 'Y');
  }

  static String nameValue(String given, String surname) =>
      '${given.trim()} /${surname.trim().replaceAll('/', '')}/'.trim();

  void rename(String id, String given, String surname) {
    final r = rec(id);
    final n = r.child('NAME') ?? r.add('NAME');
    n.value = nameValue(given, surname);
    if (n.child('GIVN') != null) n.setText('GIVN', given);
    if (n.child('SURN') != null) n.setText('SURN', surname);
  }

  void _link(String recId, String tag, String to) {
    final r = rec(recId);
    if (!r.all(tag).any((n) => n.pointer == to)) r.add(tag, '@$to@');
  }

  void addPartnerTo(String famId, String personId) {
    final f = rec(famId);
    final sex = rec(personId).text('SEX');
    var tag = sex == 'F' ? 'WIFE' : 'HUSB';
    if (f.child(tag) != null) tag = tag == 'WIFE' ? 'HUSB' : 'WIFE';
    if (f.child(tag) != null) return;
    f.children.insert(0, GedNode(tag, value: '@$personId@'));
    _link(personId, 'FAMS', famId);
  }

  void addChildTo(String famId, String childId) {
    _link(famId, 'CHIL', childId);
    _link(childId, 'FAMC', famId);
  }

  String family({List<String> partners = const [], List<String> children = const []}) {
    final id = create('FAM');
    for (final p in partners) {
      addPartnerTo(id, p);
    }
    for (final c in children) {
      addChildTo(id, c);
    }
    return id;
  }

  void addParent(String childId, String parentId) {
    // Relit les liens dans la version en cours de modification.
    for (final n in rec(childId).all('FAMC')) {
      final id = n.pointer;
      if (id == null || !_at.containsKey(id)) continue;
      final f = rec(id);
      if (f.child('HUSB') == null || f.child('WIFE') == null) return addPartnerTo(id, parentId);
    }
    family(partners: [parentId], children: [childId]);
  }

  void addPartner(String personId, String partnerId) {
    // Un enfant déjà saisi sans second parent : le conjoint complète cette famille.
    for (final f in before.persons[personId]?.families ?? const <Family>[]) {
      if (f.other(before.persons[personId]!) == null && before.persons[personId]!.families.length == 1) {
        return addPartnerTo(f.id, partnerId);
      }
    }
    family(partners: [personId, partnerId]);
  }

  /// [famId] : la famille choisie quand la personne a eu plusieurs conjoints.
  void addChild(String parentId, String childId, [String? famId]) {
    final f = famId ?? before.persons[parentId]?.families.firstOrNull?.id;
    if (f == null) {
      family(partners: [parentId], children: [childId]);
    } else {
      addChildTo(f, childId);
    }
  }

  void addSibling(String personId, String siblingId) {
    final f = before.persons[personId]?.parentFamilies.firstOrNull?.id;
    if (f == null) {
      family(children: [personId, siblingId]);
    } else {
      addChildTo(f, siblingId);
    }
  }

  /// Réunit deux fiches d'une même personne. Rien n'est perdu : une seconde
  /// date de naissance, par exemple, reste comme un fait supplémentaire.
  void merge(String keepId, String dropId) {
    // Les actes où la fiche écartée est nommée désignent maintenant l'autre.
    bool points(GedNode n) => (isWitness(n) || n.tag == proofParentTag) && n.pointer == dropId;
    bool named(GedNode n) => points(n) || n.children.any(named);
    void repoint(GedNode n) {
      if (points(n)) n.value = '@$keepId@';
      n.children.forEach(repoint);
    }

    for (final r in [..._roots]) {
      if (r.xref != null && r.children.any(named)) rec(r.xref!).children.forEach(repoint);
    }
    final keep = rec(keepId), drop = rec(dropId);
    String flat(GedNode n) => '${n.tag}|${n.value}|${n.children.map(flat).join(';')}';
    void absorb(GedNode twin, GedNode c) {
      if (twin.value.isEmpty || twin.value == 'Y') twin.value = c.value;
      for (final d in c.children) {
        final several = d.tag == 'SOUR' || d.tag == 'NOTE' || d.tag == proofTag || isWitness(d);
        if (!twin.children.any((k) => several ? flat(k) == flat(d) : k.tag == d.tag)) twin.children.add(d.clone());
      }
    }

    for (final c in drop.children) {
      final same = keep.children.where((k) => k.tag == c.tag);
      if (same.any((k) => flat(k) == flat(c))) continue;
      if (c.tag == 'SEX' && same.isNotEmpty) continue;
      final link = same.where((k) => (c.tag == 'FAMC' || c.tag == 'FAMS') && k.value == c.value).firstOrNull;
      if (link != null) {
        absorb(link, c);
        continue;
      }
      if (c.tag == 'NAME' && same.any((k) => fold(k.value) == fold(c.value))) continue;
      final twin = same.where((k) => eventTags.containsKey(c.tag) && _agrees(k, c)).firstOrNull;
      if (twin == null) {
        keep.children.add(c.clone());
        continue;
      }
      absorb(twin, c);
    }
    for (final f in [..._roots]) {
      if (f.tag != 'FAM' || !f.children.any((c) => c.pointer == dropId)) continue;
      final r = rec(f.xref!);
      for (final c in r.children.where((c) => c.pointer == dropId).toList()) {
        r.children.any((k) => k.pointer == keepId && k.tag == c.tag) ? r.children.remove(c) : c.value = '@$keepId@';
      }
    }
    for (final r in [..._roots]) {
      if (r.tag == lineTag && r.child(headTag)?.pointer == dropId) rec(r.xref!).child(headTag)!.value = '@$keepId@';
    }
    delete(dropId);
    // Deux fiches de famille pour le même couple n'en font plus qu'une.
    final fams = [for (final n in rec(keepId).all('FAMS')) n.pointer].nonNulls.where(_at.containsKey).toSet().toList();
    String couple(String id) => ([for (final t in ['HUSB', 'WIFE']) ...rec(id).all(t).map((n) => n.value)]..sort()).join();
    for (var i = 0; i < fams.length; i++) {
      for (var j = fams.length - 1; j > i; j--) {
        if (couple(fams[i]) != couple(fams[j]) || rec(fams[i]).child('HUSB') == null || rec(fams[i]).child('WIFE') == null) continue;
        final a = rec(fams[i]), b = rec(fams[j]);
        for (final c in b.children) {
          if (a.children.any((k) => flat(k) == flat(c))) continue;
          final twin = a.children.where((k) => k.tag == c.tag && eventTags.containsKey(k.tag) && _agrees(k, c)).firstOrNull;
          if (twin != null) {
            absorb(twin, c);
            continue;
          }
          a.children.add(c.clone());
          if (c.tag == 'CHIL') _link(c.pointer!, 'FAMC', fams[i]);
        }
        final from = fams.removeAt(j);
        for (final c in rec(fams[i]).all('CHIL').toList()) {
          final kid = _at.containsKey(c.pointer) ? rec(c.pointer!) : null;
          final was = kid?.all('FAMC').where((n) => n.pointer == from).firstOrNull, now = kid?.all('FAMC').where((n) => n.pointer == fams[i]).firstOrNull;
          if (was == null || now == null) continue;
          now.children.addAll([for (final x in was.all(proofTag)) if (!now.children.any((k) => flat(k) == flat(x))) x.clone()]);
        }
        delete(from);
      }
    }
  }

  static bool _agrees(GedNode a, GedNode b) {
    bool ok(String t) => a.text(t) == null || b.text(t) == null || fold(a.text(t)!) == fold(b.text(t)!);
    return ok('DATE') && ok('PLAC') && (a.value == b.value || a.value.isEmpty || b.value.isEmpty || a.value == 'Y' || b.value == 'Y');
  }

  void unlink(String famId, String personId) {
    rec(famId).children.removeWhere((c) => ['HUSB', 'WIFE', 'CHIL'].contains(c.tag) && c.pointer == personId);
    rec(personId).children.removeWhere((c) => ['FAMC', 'FAMS'].contains(c.tag) && c.pointer == famId);
  }

  /// Une famille réduite à une seule personne et sans aucun fait ne dit plus rien.
  void _clean() {
    for (final id in _fresh.toList()) {
      final i = _at[id];
      if (i == null || _roots[i].tag != 'FAM') continue;
      final links = _roots[i].children.where((c) => ['HUSB', 'WIFE', 'CHIL'].contains(c.tag)).length;
      final facts = _roots[i].children.where((c) => !['HUSB', 'WIFE', 'CHIL', 'CHAN'].contains(c.tag)).length;
      if (links < 2 && facts == 0) delete(id);
    }
  }
}
