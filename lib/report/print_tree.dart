/// Arbres pour l'impression : choix des personnes, mise en page sur papier et
/// découpage en feuilles. L'aperçu et le PDF lisent le même dessin.
///
/// Les longueurs sont en points (1/72 de pouce), y vers le bas.
library;

import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show Matrix4;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';

import '../i18n.dart';
import '../model/kinship.dart';
import '../model/bond.dart';
import '../model/tree.dart';

enum PrintKind { up, down, hourglass, wheel, half }

extension PrintKindInfo on PrintKind {
  String get label => switch (this) {
        PrintKind.up => tr('Ascendant', 'Ancestors'),
        PrintKind.down => tr('Descendant', 'Descendants'),
        PrintKind.hourglass => tr('Sablier', 'Hourglass'),
        PrintKind.wheel => tr('Cercle', 'Circle'),
        PrintKind.half => tr('Hémicycle', 'Half circle'),
      };
  bool get goesUp => this != PrintKind.down;
  bool get goesDown => this == PrintKind.down || this == PrintKind.hourglass;
  bool get round => this == PrintKind.wheel || this == PrintKind.half;
}

const mm = 72 / 25.4;

/// Formats du plus petit au plus grand, petit côté d'abord, en millimètres.
const papers = [('A4', 210.0, 297.0), ('A3', 297.0, 420.0), ('A2', 420.0, 594.0), ('A1', 594.0, 841.0), ('A0', 841.0, 1189.0)];

/// Rang d'un arbre plus grand que l'A0, tiré à sa taille exacte.
const customSize = 5;

/// En dessous, les dates passent sous 6 points et se lisent mal.
const readable = .75;

class PrintRequest {
  PrintKind kind = PrintKind.up;

  /// Générations au-delà de la personne de départ ; 0 pour toutes.
  int up = 5, down = 3;
  bool hideLiving = false, title = true, colors = true, sosa = true;

  /// Personnes retirées avec tout ce qui vient derrière elles.
  final Set<String> cut = {};

  /// Sens de lecture : null laisse choisir celui qui remplit le mieux la page.
  bool? sideways;

  /// Papier de l'imprimante ; null pour un tirage chez un imprimeur.
  int? sheet = 0;

  /// Taille du tirage ; null suit le conseil.
  int? size;

  /// Tout sur une feuille, quitte à n'afficher qu'une partie des personnes.
  bool single = false;
  double margin = 10; // mm
}

/// Recouvrement entre deux feuilles à coller.
const overlapMm = 8.0;

// ------------------------------------------------------------------- dessin

sealed class Mark {
  (double, double, double, double) get bounds;
}

class Shape extends Mark {
  final List<(double, double)> points;
  final bool closed;
  final int? fill, stroke;
  final double width;
  Shape(this.points, {this.closed = false, this.fill, this.stroke, this.width = .8});
  @override
  late final bounds = () {
    var a = double.infinity, b = double.infinity, c = -double.infinity, d = -double.infinity;
    for (final (x, y) in points) {
      a = min(a, x);
      b = min(b, y);
      c = max(c, x);
      d = max(d, y);
    }
    return (a - width, b - width, c + width, d + width);
  }();
}

/// Texte posé sur sa ligne de base, tourné autour de (x, y).
class Label extends Mark {
  final String text;
  final double x, y, size, width, angle;
  final int font, color; // police : 0 normale, 1 grasse, 2 titre
  Label(this.text, this.x, this.y, this.size, this.width, {this.font = 0, this.color = _ink, this.angle = 0});
  @override
  late final bounds = () {
    final c = cos(angle), s = sin(angle);
    final xs = <double>[], ys = <double>[];
    for (final (u, v) in [(0.0, -size), (width, -size), (0.0, size * .35), (width, size * .35)]) {
      xs.add(x + u * c - v * s);
      ys.add(y + u * s + v * c);
    }
    return (xs.reduce(min), ys.reduce(min), xs.reduce(max), ys.reduce(max));
  }();
}

const _ink = 0xFF1A1C1C, _dim = 0xFF5A605D, _rule = 0xFF8F958F, _red = 0xFFB3200F;
const _lines = [0xFFC88D0C, 0xFF2F7FBE, 0xFFC4557F, 0xFF4F8A29, 0xFF7C62CC, 0xFFA8602A];

int _tint(int c, double k) {
  int f(int s) => (255 - (255 - ((c >> s) & 255)) * k).round();
  return 0xFF000000 | f(16) << 16 | f(8) << 8 | f(0);
}

/// Mesure les textes avec les polices du PDF.
class PrintFonts {
  final List<Uint8List> bytes;
  late final List<PdfTtfFont> _fonts = () {
    final doc = PdfDocument();
    return [for (final b in bytes) PdfTtfFont(doc, ByteData.sublistView(b))];
  }();
  PrintFonts(this.bytes);

  static Future<PrintFonts> load() async => PrintFonts([
        for (final n in ['AlegreyaSans-Regular', 'AlegreyaSans-Bold', 'AlfaSlabOne']) (await rootBundle.load('assets/fonts/$n.ttf')).buffer.asUint8List()
      ]);

  /// Un caractère absent de la police ferait un trou sans rien dire.
  String clean(String s, int font) => String.fromCharCodes([for (final r in s.runes) _fonts[font].isRuneSupported(r) ? r : 0x3F]);
  double width(String s, int font, double size) => s.isEmpty ? 0 : _fonts[font].stringMetrics(s).advanceWidth * size;

  String fit(String s, int font, double size, double room) {
    if (width(s, font, size) <= room) return s;
    var a = s;
    while (a.isNotEmpty && width('$a…', font, size) > room) {
      a = a.substring(0, a.length - 1).trimRight();
    }
    return a.isEmpty ? '' : '$a…';
  }
}

// --------------------------------------------------------------- personnes

class PNode {
  final Person person;
  final int level; // positif vers les ancêtres, négatif vers les descendants
  final PNode? from;
  final BigInt? sosa;

  /// Vrai pour le conjoint d'un descendant.
  final bool partner;

  /// Déjà développée ailleurs dans l'arbre : on ne répète pas sa suite.
  PNode? twin;
  int line = -1;
  final List<PNode> parents = [];
  final List<PUnion> unions = [];
  bool on = true, masked = false;
  double rank = 0;
  PNode(this.person, this.level, this.from, {this.sosa, this.partner = false});

  Iterable<PNode> get kids => unions.expand((u) => u.kids);
  Iterable<PNode> get next => parents.followedBy(unions.expand((u) => [if (u.partner != null) u.partner!, ...u.kids]));
}

class PUnion {
  final Family family;
  PNode? partner;
  final List<PNode> kids = [];
  PUnion(this.family);
}

class _People {
  final PrintRequest r;
  final PNode root;
  final List<PNode> all = [];
  final Map<Person, int> _behind = {}, _ahead = {};

  _People(Person who, this.r) : root = PNode(who, 0, null, sosa: BigInt.one) {
    if (r.kind.goesUp) _up();
    if (r.kind.goesDown) _down();
    if (r.hideLiving) _hide(root);
    void collect(PNode n) {
      all.add(n);
      n.next.forEach(collect);
    }

    collect(root);
    _rank();
  }

  void _up() {
    final limit = r.up == 0 ? 999 : r.up;
    final seen = {root.person: root}, queue = [root];
    for (var i = 0; i < queue.length; i++) {
      final n = queue[i], p = n.person;
      if (n.level >= limit || n.twin != null) continue;
      final two = [p.father, p.mother];
      if (two.nonNulls.isEmpty) two.setRange(0, min(2, p.lineParents.length), p.lineParents);
      for (final (k, q) in two.indexed) {
        if (q == null || r.cut.contains(q.id)) continue;
        final m = PNode(q, n.level + 1, n, sosa: n.sosa! * BigInt.two + BigInt.from(k));
        // Une couleur par grand-parent.
        m.line = m.level < 2 ? -1 : m.level == 2 ? m.sosa!.toInt() - 4 : n.line;
        m.twin = seen[q];
        seen.putIfAbsent(q, () => m);
        n.parents.add(m);
        queue.add(m);
      }
    }
  }

  void _down() {
    final limit = r.down == 0 ? 999 : r.down;
    final seen = {root.person: root}, done = <Family>{}, queue = [root];
    for (var i = 0; i < queue.length; i++) {
      final n = queue[i];
      if (n.twin != null) continue;
      for (final f in n.person.families) {
        final o = f.other(n.person);
        if (o != null && r.cut.contains(o.id)) continue;
        final u = PUnion(f);
        if (o != null) u.partner = PNode(o, n.level, n, partner: true)..line = n.line;
        // Deux cousins mariés : leurs enfants ne figurent qu'une fois.
        if (-n.level < limit && done.add(f)) {
          for (final c in f.children) {
            if (r.cut.contains(c.id)) continue;
            final m = PNode(c, n.level - 1, n);
            m.twin = seen[c];
            seen.putIfAbsent(c, () => m);
            u.kids.add(m);
            queue.add(m);
          }
        }
        if (u.partner != null || u.kids.isNotEmpty) n.unions.add(u);
      }
    }
    for (final (i, k) in root.kids.indexed) {
      void paint(PNode n) {
        n.line = i % _lines.length;
        n.next.forEach(paint);
      }

      paint(k);
    }
  }

  /// Une personne en vie disparaît, sauf si elle relie d'autres personnes :
  /// elle garde alors une case sans prénom ni dates.
  bool _hide(PNode n) {
    n.parents.removeWhere((k) => !_hide(k));
    for (final u in n.unions) {
      u.kids.removeWhere((k) => !_hide(k));
      final o = u.partner;
      if (o != null && o.person.maybeLiving) u.kids.isEmpty ? u.partner = null : o.masked = true;
    }
    n.unions.removeWhere((u) => u.partner == null && u.kids.isEmpty);
    n.masked = n.person.maybeLiving;
    return !n.masked || n.parents.isNotEmpty || n.unions.isNotEmpty || n == root;
  }

  int behind(Person p) => _behind[p] ??= ancestors(p).length;
  int ahead(Person p) => _ahead[p] ??= () {
        final seen = {p}, queue = [p];
        while (queue.isNotEmpty) {
          for (final c in queue.removeLast().children) {
            if (seen.add(c)) queue.add(c);
          }
        }
        return seen.length;
      }();

  /// Ordre dans lequel on garde les personnes quand la place manque : les
  /// proches d'abord, puis les fiches renseignées et les lignées qui continuent.
  void _rank() {
    for (final n in all.skip(1)) {
      final p = n.person;
      double own = n.level.abs() + (p.birthYear == null && p.deathYear == null ? .7 : 0) + (p.given.isEmpty || p.surname.isEmpty ? .5 : 0);
      if (n.partner) {
        own = n.from!.rank + .3;
      } else if (n.twin != null) {
        own += .5;
      } else {
        own -= min(.6, log(n.level > 0 ? behind(p) : ahead(p)) / 8);
      }
      n.rank = max(own, n.from!.rank + 1e-6);
    }
  }

  late final Set<Person> _withKids = {for (final x in all) if (x.on && x.kids.isNotEmpty) x.person};

  /// Personnes connues juste après [n] et qui ne sont pas dessinées.
  int hidden(PNode n) {
    if (n.twin != null || n.masked || n.partner) return 0;
    var c = 0;
    if (n.level >= 0 && r.kind.goesUp) {
      final shown = {for (final k in n.parents) if (k.on) k.person};
      for (final q in n.person.lineParents) {
        if (!shown.contains(q) && !r.cut.contains(q.id) && !(r.hideLiving && q.maybeLiving)) c += behind(q);
      }
    }
    if (n.level <= 0 && r.kind.goesDown) {
      final shown = {for (final k in n.kids) if (k.on) k.person};
      for (final f in n.person.families) {
        final o = f.other(n.person);
        if (o != null && r.cut.contains(o.id)) continue;
        // Les enfants d'un couple de cousins sont dessinés chez l'autre.
        if (o != null && _withKids.contains(o)) continue;
        for (final q in f.children) {
          if (!shown.contains(q) && !r.cut.contains(q.id) && !(r.hideLiving && q.maybeLiving)) c += ahead(q);
        }
      }
    }
    return c;
  }
}

// ------------------------------------------------------------- mise en page

class _Box {
  final double x, y, w, h;
  const _Box(this.x, this.y, this.w, this.h);
  double get cx => x + w / 2;
  double get cy => y + h / 2;
}

/// Encombrement d'une branche, génération par génération, autour de sa tête.
class _Extent {
  final List<double> lo, hi;
  _Extent(this.lo, this.hi);
}

/// Place les cases et dit la taille du dessin, sans rien dessiner encore.
class _Blocks {
  static const _pair = 5.0;
  final _People people;
  final bool sideways;
  final Map<PNode, _Box> at = {};
  final Map<PNode, List<double>> _shift = {};
  late double w, h;

  double get bw => sideways ? 164 : 106; // largeur d'une case
  double get bh => sideways ? 29 : 47;
  double get gap => sideways ? 46 : 36; // entre deux générations
  double get across => sideways ? bh : bw;
  double get along => (sideways ? bw : bh) + gap;

  _Blocks(this.people, this.sideways) {
    final root = people.root;
    final up = _extent(root, true), down = _extent(root, false);
    final flip = sideways && people.r.kind == PrintKind.hourglass ? -1.0 : 1.0;
    _put(root, 0, true, flip);
    _put(root, _partnersOn(root) * (across + _pair) / 2, false, flip);
    // Le conjoint de la racine ne doit pas décaler l'ascendance : elle part de sa case.
    assert(up.lo.isNotEmpty && down.lo.isNotEmpty);
    var a = double.infinity, b = double.infinity, c = -double.infinity, d = -double.infinity;
    for (final k in at.values) {
      a = min(a, k.x);
      b = min(b, k.y);
      c = max(c, k.x + k.w);
      d = max(d, k.y + k.h);
    }
    const edge = 26.0; // place des « +12 » au bout des branches
    at.updateAll((_, k) => _Box(k.x - a + edge, k.y - b + edge / 2, k.w, k.h));
    w = c - a + 2 * edge;
    h = d - b + edge;
  }

  static int _partnersOn(PNode n) => n.unions.where((u) => u.partner?.on ?? false).length;
  static List<PNode> _out(PNode n, bool up) => [for (final k in up ? n.parents : n.kids) if (k.on) k];

  _Extent _extent(PNode n, bool up) {
    final half = (across + (up ? 0 : _partnersOn(n) * (across + _pair))) / 2;
    final kids = _out(n, up);
    final lo = [-half], hi = [half];
    if (kids.isEmpty) return _Extent(lo, hi);
    final room = sideways ? 7.0 : 11.0;
    final offs = <double>[], a = <double>[], b = <double>[];
    for (final k in kids) {
      final s = _extent(k, up);
      var d = offs.isEmpty ? 0.0 : double.negativeInfinity;
      for (var i = 0; i < min(b.length, s.lo.length); i++) {
        d = max(d, b[i] - s.lo[i] + room);
      }
      offs.add(d);
      for (var i = 0; i < s.lo.length; i++) {
        if (i < a.length) {
          a[i] = min(a[i], s.lo[i] + d);
          b[i] = max(b[i], s.hi[i] + d);
        } else {
          a.add(s.lo[i] + d);
          b.add(s.hi[i] + d);
        }
      }
    }
    final mid = (offs.first + offs.last) / 2;
    final list = [for (final o in offs) o - mid];
    if (up) {
      _shift[n] = list;
    } else {
      _shiftDown[n] = list;
    }
    return _Extent([...lo, for (final x in a) x - mid], [...hi, for (final x in b) x - mid]);
  }

  final Map<PNode, List<double>> _shiftDown = {};

  void _put(PNode n, double c, bool up, double flip) {
    // Ancêtres en haut, ou vers la droite quand l'arbre est couché.
    final depth = (sideways ? 1 : -1) * flip * (sideways && !up && people.r.kind == PrintKind.down ? -1 : 1) * n.level * along;
    _Box box(double m) => sideways ? _Box(depth, m - bh / 2, bw, bh) : _Box(m - bw / 2, depth, bw, bh);
    final partners = up ? 0 : _partnersOn(n);
    var m = c - partners * (across + _pair) / 2;
    at[n] = box(m);
    if (!up) {
      for (final u in n.unions) {
        if (u.partner?.on ?? false) at[u.partner!] = box(m += across + _pair);
      }
    }
    final kids = _out(n, up), off = (up ? _shift : _shiftDown)[n];
    for (var i = 0; i < kids.length; i++) {
      _put(kids[i], c + off![i], up, flip);
    }
  }
}

class _Ring {
  final double inner, outer;
  final bool tangent;
  const _Ring(this.inner, this.outer, this.tangent);
}

/// Roue ou hémicycle : un anneau par génération.
class _Round {
  static const hub = 48.0, _need = 21.0;
  final _People people;
  final bool half;
  final Map<PNode, (double, double)> at = {}; // début et ouverture, en part du tour
  final List<_Ring> rings = [];
  double get span => half ? pi : 2 * pi;
  double get radius => rings.isEmpty ? hub : rings.last.outer;
  double get w => 2 * radius + 40;
  double get h => (half ? radius + hub : 2 * radius) + 40;

  _Round(this.people, this.half) {
    // Parts égales comme sur une roue classique, sauf si des branches vides
    // feraient grandir le papier pour rien.
    _share(true);
    _rings();
    final equal = radius, a = Map.of(at), b = [...rings];
    _share(false);
    _rings();
    if (equal <= radius * 1.12) {
      at
        ..clear()
        ..addAll(a);
      rings
        ..clear()
        ..addAll(b);
    }
  }

  void _share(bool equal) {
    at.clear();
    double weight(PNode n) => max(1 / max(1, n.level), n.parents.where((k) => k.on).fold(0.0, (s, k) => s + weight(k)));
    void give(PNode n, double from, double size) {
      at[n] = (from, size);
      final kids = [for (final k in n.parents) if (k.on) k];
      if (equal) {
        for (final k in kids) {
          give(k, k.sosa!.isOdd ? from + size / 2 : from, size / 2);
        }
      } else {
        final total = kids.fold(0.0, (s, k) => s + weight(k));
        var x = from;
        for (final k in kids) {
          final part = size * weight(k) / total;
          give(k, x, part);
          x += part;
        }
      }
    }

    give(people.root, 0, 1);
  }

  void _rings() {
    rings.clear();
    final least = <int, double>{};
    at.forEach((n, a) => least[n.level] = min(least[n.level] ?? 1, a.$2));
    var from = hub;
    for (var g = 1; least.containsKey(g); g++) {
      final a = least[g]! * span;
      if (_need / a > from) {
        // L'anneau d'avant s'élargit pour laisser la place aux noms.
        from = _need / a;
        if (rings.isNotEmpty) rings.last = _Ring(rings.last.inner, from, rings.last.tangent);
      }
      final flat = a < 2.6 && a * (from + 27) >= 100;
      final to = from + (flat ? 54 : 108);
      rings.add(_Ring(from, to, flat));
      from = to;
    }
  }
}

// ------------------------------------------------------------------- calcul

class Sheet {
  final int column, row;
  final bool blank;
  const Sheet(this.column, this.row, this.blank);
  String get name => '${String.fromCharCode(65 + row % 26)}${column + 1}';
}

class PrintPlan {
  final PrintRequest request;
  final String title;
  final List<Mark> marks = [];

  /// Case de chaque personne dans le dessin, pour la retirer d'un clic.
  final List<(PNode, double, double, double, double)> spots = [];
  late double width, height; // du dessin, à l'échelle 1
  late double scale;
  late bool sideways;

  /// Format conseillé, puis format retenu ([customSize] au-delà de l'A0).
  late int suggested, size;

  /// Page et partie imprimée d'une feuille, en points.
  late double pageW, pageH, usableW, usableH;
  late int columns, rows;
  late double left, top; // décalage du dessin dans l'ensemble des feuilles
  final List<Sheet> sheets = [];
  int shown = 0, known = 0;

  double get _lap => overlapMm * mm;
  double get gridW => columns * usableW - (columns - 1) * _lap;
  double get gridH => rows * usableH - (rows - 1) * _lap;
  double get stepX => usableW - _lap;
  double get stepY => usableH - _lap;
  double get nameSize => 10 * scale;
  bool get legible => scale >= readable - .001;
  int get printed => sheets.where((s) => !s.blank).length;

  PrintPlan(Person who, this.request, PrintFonts fonts) : title = _title(who, request) {
    final r = request, people = _People(who, r);
    known = {for (final n in people.all) n.person}.length;
    final head = r.title ? 50.0 : 0.0;

    // Une seule mesure pour tout : largeur, hauteur et sens du dessin.
    (double, double, Object) measure(bool side) {
      if (r.kind.round) {
        final d = _Round(people, r.kind == PrintKind.half);
        return (d.w, d.h + head, d);
      }
      final d = _Blocks(people, side);
      return (d.w, d.h + head, d);
    }

    final ways = r.kind.round ? [false] : [if (r.sideways != true) false, if (r.sideways != false) true];
    (double, bool, (double, double, Object)) best(int paper) {
      (double, bool, (double, double, Object))? top;
      for (final side in ways) {
        final m = measure(side), k = _scaleOn(paper, m.$1, m.$2, r.margin);
        if (top == null || k > top.$1) top = (k, side, m);
      }
      return top!;
    }

    var found = best(0);
    suggested = 0;
    while (suggested < customSize && found.$1 < readable) {
      suggested++;
      if (suggested < customSize) found = best(suggested);
    }
    final sheet = r.sheet;
    // Une feuille plus grande que nécessaire sert telle quelle.
    size = r.single ? (sheet ?? r.size ?? suggested) : max(r.size ?? suggested, sheet ?? 0);
    if (r.single && size < customSize && best(size).$1 < readable) _select(people, () => best(size).$1 >= readable);
    if (size == customSize) {
      // Au-delà de l'A0, le dessin garde sa taille naturelle.
      final a = [for (final s in ways) (measure(s), s)]..sort((x, y) => (x.$1.$1 * x.$1.$2).compareTo(y.$1.$1 * y.$1.$2));
      found = (1, a.first.$2, a.first.$1);
    } else {
      found = best(size);
    }
    scale = min(found.$1, 1.6);
    sideways = found.$2;
    width = found.$3.$1;
    height = found.$3.$2;
    shown = {for (final n in people.all) if (n.on) n.person}.length;
    _draw(found.$3.$3, people, fonts, head);
    _tile();
  }

  static double _scaleOn(int paper, double w, double h, double margin) {
    if (paper >= customSize) return 1;
    final (_, a, b) = papers[paper];
    final s = (a - 2 * margin) * mm, l = (b - 2 * margin) * mm;
    return max(min(s / w, l / h), min(l / w, s / h));
  }

  static String _title(Person p, PrintRequest r) {
    final name = r.hideLiving && p.maybeLiving ? tr('la famille ${p.surname}', 'the ${p.surname} family') : p.name;
    // « d'Anne », mais « de Jean ».
    final of = RegExp('^[aeiouyhàâéèêëîïôû]', caseSensitive: false).hasMatch(name) ? 'd’$name' : 'de $name';
    return switch (r.kind) {
      PrintKind.down => tr('Descendance $of', 'Descendants of $name'),
      PrintKind.hourglass => tr('Arbre $of', 'Family tree of $name'),
      _ => tr('Ascendance $of', 'Ancestors of $name'),
    };
  }

  /// Garde le plus de personnes possible, dans l'ordre de leur importance.
  void _select(_People people, bool Function() fits) {
    final order = people.all.skip(1).toList()..sort((a, b) => a.rank.compareTo(b.rank));
    void keep(int n) {
      for (final (i, p) in order.indexed) {
        p.on = i < n;
      }
    }

    var lo = 0, hi = order.length;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      keep(mid);
      fits() ? lo = mid : hi = mid - 1;
    }
    keep(lo);
    // Une branche courte tient souvent là où la suivante débordait.
    var tries = 0;
    for (final n in order.skip(lo)) {
      if (!n.from!.on) continue;
      if (++tries > 120) break;
      n.on = true;
      if (!fits()) n.on = false;
    }
  }

  // ---------------------------------------------------------------- feuilles

  void _tile() {
    final r = request, m = r.margin * mm;
    var dw = width * scale, dh = height * scale;
    final whole = r.sheet == null || r.single || size <= r.sheet!;
    if (whole && size == customSize) {
      columns = rows = 1;
      usableW = dw;
      usableH = dh;
    } else if (whole) {
      final (_, a, b) = papers[size];
      final s = a * mm - 2 * m, l = b * mm - 2 * m;
      final land = min(l / width, s / height) > min(s / width, l / height);
      columns = rows = 1;
      usableW = land ? l : s;
      usableH = land ? s : l;
    } else {
      final (_, a, b) = papers[r.sheet!];
      final s = a * mm - 2 * m, l = b * mm - 2 * m;
      (int, double, int, int, bool)? best;
      // Rétrécir un peu évite parfois toute une rangée de feuilles.
      for (final k in [1.0, .97, .94, .91]) {
        if (k < 1 && scale * k < readable) break;
        for (final land in [false, true]) {
          final (uw, uh) = land ? (l, s) : (s, l);
          final nx = max(1, ((dw * k - _lap - .01) / (uw - _lap)).ceil()), ny = max(1, ((dh * k - _lap - .01) / (uh - _lap)).ceil());
          if (best == null || nx * ny < best.$1) best = (nx * ny, k, nx, ny, land);
        }
      }
      final (_, k, nx, ny, land) = best!;
      scale *= k;
      dw *= k;
      dh *= k;
      columns = nx;
      rows = ny;
      usableW = land ? l : s;
      usableH = land ? s : l;
    }
    pageW = usableW + 2 * m;
    pageH = usableH + 2 * m;
    left = (gridW - dw) / 2;
    top = (gridH - dh) / 2;
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < columns; x++) {
        sheets.add(Sheet(x, y, !marks.any((k) => _on(k, x, y))));
      }
    }
  }

  bool _on(Mark k, int x, int y) {
    final (a, b, c, d) = k.bounds;
    final u = x * stepX, v = y * stepY;
    return left + c * scale > u && left + a * scale < u + usableW && top + d * scale > v && top + b * scale < v + usableH;
  }

  // ------------------------------------------------------------------ dessin

  void _draw(Object layout, _People people, PrintFonts f, double head) {
    void text(String s, double cx, double y, double size, double room, {int font = 0, int color = _ink, double angle = 0, double align = .5}) {
      final t = f.fit(f.clean(s, font), font, size, room);
      if (t.isEmpty) return;
      final w = f.width(t, font, size);
      marks.add(Label(t, cx - w * align * cos(angle), y - w * align * sin(angle), size, w, font: font, color: color, angle: angle));
    }

    if (head > 0) {
      final room = width - 32;
      var size = 21.0;
      final t = f.clean(title, 2);
      while (size > 9 && f.width(t, 2, size) > room) {
        size -= 1;
      }
      text(t, 16, 27, size, room, font: 2, align: 0);
      final people = count(shown, tr('personne', 'person'), tr('personnes', 'people'));
      text(shown < known ? tr('$people sur $known, les plus proches et les mieux connues', '$people of $known, the closest and best documented') : people, 16, 42, 9.5, room, color: _dim, align: 0);
    }
    switch (layout) {
      case _Blocks():
        _blocks(layout, people, f, head, text);
      case _Round():
        _round(layout, people, f, head, text);
    }
  }

  int _color(PNode n) => !request.colors || n.line < 0 ? _rule : _lines[n.line % _lines.length];
  int? _fill(PNode n) => !request.colors ? null : n.line < 0 ? 0xFFF3EFE4 : _tint(_color(n), .15);

  /// Prénoms, nom et dates, selon ce que l'on accepte de montrer.
  (String, String, String) _words(PNode n) {
    final p = n.person;
    if (n.masked) return ('', p.surname, tr('en vie', 'living'));
    return (p.given, p.given.isEmpty && p.surname.isEmpty ? '?' : p.surname, n.twin?.sosa != null && n.sosa != null ? tr('voir n° ${n.twin!.sosa}', 'see no. ${n.twin!.sosa}') : p.span);
  }

  String _wedding(Family? fam, bool masked) {
    final m = fam?.marriage;
    if (m == null || masked) return '';
    return 'x${m.date == null ? '' : ' ${m.date!.short}'}';
  }

  void _blocks(_Blocks d, _People people, PrintFonts f, double head, _Text text) {
    final side = d.sideways;
    _Box at(PNode n) {
      final b = d.at[n]!;
      return _Box(b.x, b.y + head, b.w, b.h);
    }

    void join(double x0, double y0, Iterable<_Box> to, int color, double k) {
      final pts = to.toList();
      if (pts.isEmpty) return;
      // Coude à mi-chemin entre les deux générations.
      if (side) {
        final right = pts.first.x > x0, edge = right ? pts.first.x : pts.first.x + pts.first.w;
        final m = x0 + (edge - x0) * k;
        marks.add(Shape([(x0, y0), (m, y0)], stroke: color, width: 1));
        marks.add(Shape([(m, [y0, ...pts.map((b) => b.cy)].reduce(min)), (m, [y0, ...pts.map((b) => b.cy)].reduce(max))], stroke: color, width: 1));
        for (final b in pts) {
          marks.add(Shape([(m, b.cy), (edge, b.cy)], stroke: color, width: 1));
        }
      } else {
        final below = pts.first.y > y0, edge = below ? pts.first.y : pts.first.y + pts.first.h;
        final m = y0 + (edge - y0) * k;
        marks.add(Shape([(x0, y0), (x0, m)], stroke: color, width: 1));
        marks.add(Shape([([x0, ...pts.map((b) => b.cx)].reduce(min), m), ([x0, ...pts.map((b) => b.cx)].reduce(max), m)], stroke: color, width: 1));
        for (final b in pts) {
          marks.add(Shape([(b.cx, m), (b.cx, edge)], stroke: color, width: 1));
        }
      }
    }

    for (final n in d.at.keys) {
      final b = at(n);
      final ups = [for (final k in n.parents) if (k.on) k];
      if (ups.isNotEmpty) {
        final to = [for (final k in ups) at(k)];
        final right = side && to.first.x > b.x;
        join(side ? (right ? b.x + b.w : b.x) : b.cx, side ? b.cy : b.y, to, _color(n), .5);
        final fam = n.person.parentFamilies.where((x) => ups.every((k) => x.partners.contains(k.person))).firstOrNull;
        final w = _wedding(fam, ups.any((k) => k.masked));
        if (w.isNotEmpty && ups.length == 2) {
          if (side) {
            final m = right ? b.x + b.w + d.gap / 2 + 3 : b.x - d.gap / 2 - 3;
            text(w, m, b.cy + 2.6, 7.5, d.gap / 2 + 30, color: _dim, align: right ? 0 : 1);
          } else {
            text(w, b.cx, b.y - d.gap / 2 - 3, 7.5, 80, color: _dim);
          }
        }
      }
      if (!n.partner) {
        var last = b;
        for (final (i, u) in n.unions.indexed) {
          final o = u.partner != null && u.partner!.on ? at(u.partner!) : null;
          final kids = [for (final k in u.kids) if (k.on) at(k)];
          var x0 = side ? b.x + b.w : b.cx, y0 = side ? b.cy : b.y + b.h;
          final right = side && kids.isNotEmpty && kids.first.x > b.x;
          if (side && !right) x0 = b.x;
          if (o != null) {
            // Le trait part d'entre les deux conjoints.
            if (side) {
              y0 = o.y - _Blocks._pair / 2;
              if (kids.isNotEmpty) marks.add(Shape([(b.cx, y0), (x0, y0)], stroke: _color(n), width: 1));
            } else {
              x0 = o.x - _Blocks._pair / 2;
              marks.add(Shape([(last.x + last.w, b.cy), (o.x, b.cy)], stroke: _color(n), width: 1));
              if (kids.isNotEmpty) {
                marks.add(Shape([(x0, b.cy), (x0, y0)], stroke: _color(n), width: 1));
              }
            }
            last = o;
          }
          join(x0, y0, kids, _color(n), .35 + .12 * (i % 4));
        }
      }
    }

    final union = {
      for (final n in d.at.keys)
        for (final u in n.unions)
          if (u.partner != null) u.partner!: u
    };
    for (final n in d.at.keys) {
      final b = at(n);
      final (given, surname, dates) = _words(n);
      // Coins vifs pour un homme, arrondis pour une femme.
      final round = n.person.isFemale ? 9.0 : n.person.isMale ? 1.0 : 4.0;
      marks.add(Shape(_rounded(b, round), closed: true, fill: _fill(n) ?? 0xFFFFFFFF, stroke: n.level == 0 && !n.partner ? _red : _color(n), width: n.level == 0 && !n.partner ? 1.6 : .8));
      spots.add((n, b.x, b.y, b.w, b.h));
      final wed = union[n] == null ? '' : _wedding(union[n]!.family, n.masked || n.from!.masked);
      // Un lien qui n'est pas de sang se lit sur la carte de l'enfant.
      final ties = {
        for (final k in n.parents) if (k.on && !k.masked) n.person.bondWith(k.person).child(n.person),
        if (n.from != null && !n.partner && n.level < 0 && !n.from!.masked) n.person.bondWith(n.from!.person).child(n.person)
      }..remove('');
      final facts = [if (!n.masked) ...ties, wed, dates].where((s) => s.isNotEmpty).join('  ');
      final no = request.sosa && n.sosa != null && n.level > 0 ? '${n.sosa}' : '';
      if (side) {
        final all = '$given $surname'.trim(), room = b.w - 14;
        final name = f.width(f.clean(all, 1), 1, 10) <= room ? all : '${given.split(' ').first} $surname'.trim();
        text(name, b.x + 7, b.y + 12, 10, room, font: 1, align: 0);
        text(facts, b.x + 7, b.y + 23, 8, room - (no.isEmpty ? 0 : 26), align: 0, color: _dim);
        if (no.isNotEmpty) text(no, b.x + b.w - 6, b.y + 23, 6.5, 40, align: 1, color: _dim);
      } else {
        final room = b.w - 10, first = f.width(f.clean(given, 0), 0, 9.5) <= room - 20 ? given : given.split(' ').first;
        text(first, b.cx, b.y + 14, 9.5, room - 20);
        text(surname, b.cx, b.y + 26, 10, room, font: 1);
        text(facts, b.cx, b.y + 39, 8, room, color: _dim);
        if (no.isNotEmpty) text(no, b.x + 4, b.y + 8, 6, 24, align: 0, color: _dim);
      }
      final more = people.hidden(n);
      if (more > 0) {
        // À côté du trait quand un des deux parents est dessiné.
        final beside = n.next.any((k) => k.on && !k.partner);
        final up = n.level > 0 || (n.level == 0 && request.kind.goesUp && !n.parents.any((k) => k.on));
        if (side) {
          final right = up != (request.kind == PrintKind.hourglass);
          text('+$more', right || request.kind == PrintKind.down ? b.x + b.w + 3 : b.x - 3, b.cy + (beside ? -3 : 2.5), 7, 40, color: _dim, align: right || request.kind == PrintKind.down ? 0 : 1);
        } else {
          text('+$more', b.cx + (beside ? 4 : 0), up ? b.y - 3.5 : b.y + b.h + 8, 7, 60, color: _dim, align: beside ? 0 : .5);
        }
      }
    }
  }

  static List<(double, double)> _rounded(_Box b, double r) => [
        for (final (cx, cy, from) in [(b.x + b.w - r, b.y + r, -pi / 2), (b.x + b.w - r, b.y + b.h - r, 0.0), (b.x + r, b.y + b.h - r, pi / 2), (b.x + r, b.y + r, pi)])
          for (var i = 0; i <= 6; i++) (cx + r * cos(from + i * pi / 12), cy + r * sin(from + i * pi / 12))
      ];

  void _round(_Round d, _People people, PrintFonts f, double head, _Text text) {
    final cx = d.w / 2, cy = head + 20 + d.radius;
    // Le père à gauche, la mère à droite.
    final zero = d.half ? pi : pi / 2;
    (double, double) on(double r, double a) => (cx + r * cos(a), cy + r * sin(a));
    for (final e in d.at.entries) {
      final n = e.key;
      final (given, surname, dates) = _words(n);
      if (n.level == 0) {
        marks.add(Shape([for (var i = 0; i < 90; i++) on(_Round.hub, i * pi / 45)], closed: true, fill: _fill(n) ?? 0xFFFFFFFF, stroke: _red, width: 1.6));
        final first = f.width(f.clean(given, 0), 0, 11) <= 80 ? given : given.split(' ').first;
        text(first, cx, cy - 8, 11, 82);
        text(surname, cx, cy + 6, 12, 88, font: 1);
        text(dates, cx, cy + 20, 8.5, 78, color: _dim);
        spots.add((n, cx - _Round.hub, cy - _Round.hub, 2 * _Round.hub, 2 * _Round.hub));
        continue;
      }
      final ring = d.rings[n.level - 1];
      final a0 = zero + e.value.$1 * d.span, a = e.value.$2 * d.span, mid = a0 + a / 2;
      final steps = max(1, (a / .035).ceil());
      marks.add(Shape([
        for (var i = 0; i <= steps; i++) on(ring.outer, a0 + a * i / steps),
        for (var i = steps; i >= 0; i--) on(ring.inner, a0 + a * i / steps),
      ], closed: true, fill: _fill(n), stroke: _color(n), width: .7));
      final no = request.sosa ? '${n.sosa}  ' : '';
      final r = (ring.inner + ring.outer) / 2;
      final (x, y) = on(r, mid);
      var turn = ring.tangent ? mid + pi / 2 : mid;
      if (cos(turn) < -1e-6) turn += pi;
      // Décale une ligne de texte perpendiculairement à sa direction.
      void line(String s, double dy, double size, double room, {int font = 0, int color = _ink}) =>
          text(s, x - dy * sin(turn), y + dy * cos(turn), size, room, font: font, color: color, angle: turn);
      final open = ring.tangent ? min(2 * ring.inner * sin(min(a, pi) / 2), 2 * r * sin(min(a, pi) / 2)) - 8 : ring.outer - ring.inner - 8;
      if (ring.tangent || a * r > 40) {
        final first = f.width(f.clean(given, 0), 0, 9.5) <= open ? given : given.split(' ').first;
        line(first, -8, 9.5, open);
        line(surname, 3, 10, open, font: 1);
        line('$no$dates', 14, 8, open, color: _dim);
      } else {
        final all = '$given $surname'.trim();
        line(f.width(f.clean(all, 1), 1, 9.5) <= open ? all : '${given.split(' ').first} $surname'.trim(), -1, 9.5, open, font: 1);
        line('$no$dates', 7.5, 7.5, open, color: _dim);
      }
      spots.add((n, x - 22, y - 22, 44, 44));
      final more = people.hidden(n);
      if (more > 0) {
        final (mx, my) = on(ring.outer + 9, mid);
        text('+$more', mx, my + 2.5, 7, 40, color: _dim);
      }
    }
  }

  /// Personne dessinée en (x, y), ou la plus proche sur une roue.
  PNode? hit(double x, double y) {
    PNode? best;
    var near = double.infinity;
    for (final (n, a, b, w, h) in spots) {
      if (x < a || y < b || x > a + w || y > b + h) continue;
      final d = pow(x - a - w / 2, 2) + pow(y - b - h / 2, 2).toDouble();
      if (d < near) (best, near) = (n, d.toDouble());
    }
    return best;
  }
}

typedef _Text = void Function(String s, double cx, double y, double size, double room, {int font, int color, double angle, double align});

// ---------------------------------------------------------------------- PDF

/// Ce qu'il faut pour écrire le PDF, sans traîner l'arbre dans l'autre fil.
Future<Uint8List> printPdf(PrintPlan p, PrintFonts fonts) {
  final marks = [...p.marks], bytes = fonts.bytes, title = p.title;
  final pages = [for (final s in p.sheets) if (!s.blank) (s.column, s.row, s.name)];
  final (pw, ph, uw, uh, k) = (p.pageW, p.pageH, p.usableW, p.usableH, p.scale);
  final (dx, dy, sx, sy, columns, rows) = (p.left, p.top, p.stepX, p.stepY, p.columns, p.rows);
  final many = columns * rows > 1;
  final hint = [for (final (c, r, n) in pages) many ? tr('$n   rangée ${r + 1} sur $rows, colonne ${c + 1} sur $columns', '$n   row ${r + 1} of $rows, column ${c + 1} of $columns') : ''];
  return Isolate.run(() => _pdf(marks, bytes, title, pages, hint, (pw, ph, uw, uh), k, (dx, dy, sx, sy), columns, rows));
}

Future<Uint8List> _pdf(List<Mark> marks, List<Uint8List> bytes, String title, List<(int, int, String)> pages, List<String> hints,
    (double, double, double, double) page, double k, (double, double, double, double) place, int columns, int rows) {
  final (pw, ph, uw, uh) = page;
  final (dx, dy, sx, sy) = place;
  final mx = (pw - uw) / 2, my = (ph - uh) / 2;
  final doc = PdfDocument();
  PdfInfo(doc, title: title, creator: 'Filiation');
  final fonts = [for (final b in bytes) PdfTtfFont(doc, ByteData.sublistView(b))];
  for (final (i, (c, r, _)) in pages.indexed) {
    final g = PdfPage(doc, pageFormat: PdfPageFormat(pw, ph)).getGraphics();
    final u = c * sx, v = r * sy;
    double px(double x) => mx + dx + x * k - u;
    double py(double y) => ph - (my + dy + y * k - v);
    g
      ..saveContext()
      ..drawRect(mx, my, uw, uh)
      ..clipPath();
    for (final m in marks) {
      final (a, b, e, d) = m.bounds;
      if (px(e) < mx || px(a) > mx + uw || py(b) < my || py(d) > my + uh) continue;
      switch (m) {
        case Shape():
          g.setLineWidth(m.width * k);
          if (m.stroke != null) g.setStrokeColor(PdfColor.fromInt(m.stroke!));
          if (m.fill != null) g.setFillColor(PdfColor.fromInt(m.fill!));
          for (final (j, (x, y)) in m.points.indexed) {
            j == 0 ? g.moveTo(px(x), py(y)) : g.lineTo(px(x), py(y));
          }
          if (m.closed) g.closePath();
          m.fill != null && m.stroke != null ? g.fillAndStrokePath() : m.fill != null ? g.fillPath() : g.strokePath();
        case Label():
          g.setFillColor(PdfColor.fromInt(m.color));
          if (m.angle == 0) {
            g.drawString(fonts[m.font], m.size * k, m.text, px(m.x), py(m.y));
          } else {
            g
              ..saveContext()
              ..setTransform(Matrix4.translationValues(px(m.x), py(m.y), 0)..rotateZ(-m.angle))
              ..drawString(fonts[m.font], m.size * k, m.text, 0, 0)
              ..restoreContext();
          }
      }
    }
    g.restoreContext();
    if (hints[i].isEmpty) continue;
    // Repères : couper sur les tirets, coller sur la bande.
    g
      ..setStrokeColor(const PdfColor.fromInt(0xFF9AA09C))
      ..setLineWidth(.4)
      ..setLineDashPattern([4, 4]);
    if (c > 0) g.drawLine(mx, my, mx, my + uh);
    if (r > 0) g.drawLine(mx, my + uh, mx + uw, my + uh);
    if (c < columns - 1) g.drawLine(mx + sx, my, mx + sx, my + uh);
    if (r < rows - 1) g.drawLine(mx, my + uh - sy, mx + uw, my + uh - sy);
    g
      ..strokePath()
      ..setLineDashPattern()
      ..setFillColor(const PdfColor.fromInt(_dim))
      ..drawString(fonts[0], 7, hints[i], mx + 2, my - 8);
  }
  return doc.save();
}
