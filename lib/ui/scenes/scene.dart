/// La surface zoomable commune à toutes les vues dessinées.
library;

import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../i18n.dart';
import '../../model/tree.dart';
import '../arrangement.dart';
import '../state.dart';
import '../look.dart';
import '../theme.dart';

class Camera {
  Offset center; // point du monde au milieu de la fenêtre
  double sx, sy; // pixels par unité
  Camera(this.center, this.sx, this.sy);

  Offset toScreen(Offset w, Size s) =>
      Offset((w.dx - center.dx) * sx + s.width / 2, (w.dy - center.dy) * sy + s.height / 2);
  Offset toWorld(Offset p, Size s) =>
      Offset((p.dx - s.width / 2) / sx + center.dx, (p.dy - s.height / 2) / sy + center.dy);
}

/// Ce que le dessin doit savoir de l'instant présent.
class Moment {
  final AppState state;
  final Person? hovered;
  final double morph; // passage d'une disposition à l'autre
  final double pull; // avancée du fil rouge
  final bool export;
  const Moment(this.state, {this.hovered, this.morph = 1, this.pull = 1, this.export = false});

  Color colorOf(Person p) {
    final l = state.lineOf[p];
    if (l != null) return C.lines[l % C.lines.length];
    return state.kinship.rootAncestors.containsKey(p) ? C.trunk : C.other;
  }

  bool faded(Person p) => state.highlightLabel != null && !state.highlight.contains(p);
}

abstract class Scene {
  Rect get bounds;
  bool get isotropic => true;
  double get maxSx => 4;
  double get maxSy => 4;
  EdgeInsets get margin => const EdgeInsets.fromLTRB(40, 84, 90, 40);

  void paint(Canvas c, Size s, Camera cam, Moment m);
  Person? hit(Offset p, Size s, Camera cam);
  Offset? whereIs(Person p);

  /// Prévient quand le dessin doit être refait sans que la vue ait bougé.
  Listenable? get redraw => null;

  /// Reprend les positions de la vue précédente pour animer le passage.
  void continueFrom(Scene? old) {}

  /// Clic sur autre chose qu'une personne ; vrai si la vue s'en est servie.
  bool tap(Offset p, Size s, Camera cam, AppState state) => false;

  Camera fit(Size s) {
    final b = bounds, m = margin;
    final w = max(s.width - m.horizontal, 100.0), h = max(s.height - m.vertical, 100.0);
    var sx = min(w / max(b.width, .001), maxSx), sy = min(h / max(b.height, .001), maxSy);
    if (isotropic) sx = sy = min(sx, sy);
    final shift = Offset((m.right - m.left) / 2 / sx, (m.bottom - m.top) / 2 / sy);
    return Camera(b.center + shift, sx, sy);
  }

  void zoom(Camera cam, double f, Offset focal, Size s) {
    final least = fit(s);
    final w = cam.toWorld(focal, s);
    final lo = isotropic ? .5 : .7;
    cam.sx = (cam.sx * f).clamp(least.sx * lo, max(maxSx, least.sx));
    cam.sy = isotropic ? cam.sx : (cam.sy * f).clamp(least.sy * lo, max(maxSy, least.sy));
    cam.center += w - cam.toWorld(focal, s);
  }
}

// ------------------------------------------------------------------- textes

final Map<(String, TextStyle, double), TextPainter> _texts = {};

/// Le nom entier s'il tient, sinon le premier prénom et le nom.
TextPainter layoutName(Person p, TextStyle style, double maxWidth) {
  final full = layoutText(p.name, style, maxWidth: maxWidth);
  return full.didExceedMaxLines || full.maxIntrinsicWidth > maxWidth ? layoutText(p.shortName, style, maxWidth: maxWidth) : full;
}

TextPainter layoutText(String t, TextStyle style, {double? maxWidth}) {
  final width = maxWidth ?? 400 * max(1.0, drawingScale);
  if (_texts.length > 6000) _texts.clear();
  return _texts.putIfAbsent(
      (t, style, width),
      () => TextPainter(
          text: TextSpan(text: t, style: style), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')
        ..layout(maxWidth: width));
}

/// Styles du dessin, refaits quand le thème ou la taille change.
class _Styles {
  final Look look = C.look;
  final double k = drawingScale;
  late final _base = TextStyle(fontFamily: 'Bricolage', fontSize: 13 * k, height: 1.2, fontWeight: FontWeight.w600);
  late final label = _base.copyWith(color: C.wool, shadows: [for (final b in const [3.0, 6.0, 6.0]) Shadow(color: C.cloth, blurRadius: b)]);
  late final chip = _base.copyWith(color: C.deep);
  late final card = _base.copyWith(color: C.cloth, fontSize: 13.5 * k);
  late final cardDim = _base.copyWith(color: C.inkDim, fontSize: 12 * k, fontWeight: FontWeight.w400);
  late final axis = _base.copyWith(color: C.dim);
}

_Styles? _cached;
_Styles get _styles => identical(_cached?.look, C.look) && _cached!.k == drawingScale ? _cached! : _cached = _Styles();
TextStyle get labelStyle => _styles.label;
TextStyle get chipStyle => _styles.chip;
TextStyle get cardStyle => _styles.card;
TextStyle get cardDim => _styles.cardDim;
TextStyle get axisStyle => _styles.axis;

/// Pose les étiquettes sans chevauchement, les premières servies d'abord.
class Labels {
  final Size size;
  final List<Rect> _used = [];
  Labels(this.size);
  bool take(Rect r) {
    if (r.right < 0 || r.left > size.width || r.bottom < 0 || r.top > size.height) return false;
    for (final u in _used) {
      if (u.overlaps(r)) return false;
    }
    _used.add(r);
    return true;
  }

  void draw(Canvas c, String text, Offset at, {Color? chip, bool force = false, TextAlign align = TextAlign.left}) {
    final t = layoutText(text, chip == null ? labelStyle : chipStyle);
    final o = at -
        Offset(align == TextAlign.center ? t.width / 2 : (align == TextAlign.right ? t.width : 0), t.height / 2);
    final r = Rect.fromLTWH(o.dx - 6, o.dy - 2, t.width + 12, t.height + 4);
    if (!take(r) && !force) return;
    if (chip != null) c.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)), Paint()..color = chip);
    t.paint(c, o);
  }
}

// ------------------------------------------------------------ fil et textile

/// Le même tracé en tirets, pour un lien qui n'est pas de sang.
Path dashed(Path path, [double on = 9, double off = 6]) {
  final out = Path();
  for (final k in path.computeMetrics()) {
    for (var d = 0.0; d < k.length; d += on + off) {
      out.addPath(k.extractPath(d, d + on), Offset.zero);
    }
  }
  return out;
}

/// Tire un brin de laine le long de [path], avec ses torsades quand il est épais.
void drawWool(Canvas c, Path path, Color color, double w, {double alpha = 1, bool shadow = true}) {
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  if (w >= 2.4 && shadow) {
    c.drawPath(
        path.shift(Offset(w * .18, w * .38)),
        stroke
          ..strokeWidth = w
          ..color = C.shade(.5 * alpha));
  }
  c.drawPath(
      path,
      stroke
        ..strokeWidth = w
        ..color = color.withValues(alpha: alpha));
  if (w < 3.4) return;
  final dark = <Offset>[], light = <Offset>[];
  for (final m in path.computeMetrics()) {
    final step = w * .62;
    for (var d = step / 2; d < m.length; d += step) {
      final t = m.getTangentForOffset(d);
      if (t == null) continue;
      final n = Offset(-t.vector.dy, t.vector.dx) * (w * .43), a = t.vector * (w * .42);
      dark
        ..add(t.position + n + a)
        ..add(t.position - n - a);
      final k = t.vector * (step * .45);
      light
        ..add(t.position + n * .7 + a * .7 + k)
        ..add(t.position - n * .7 - a * .7 + k);
    }
  }
  c.drawPoints(
      ui.PointMode.lines,
      dark,
      Paint()
        ..strokeWidth = max(.7, w * .13)
        ..color = C.shade(.42 * alpha));
  c.drawPoints(
      ui.PointMode.lines,
      light,
      Paint()
        ..strokeWidth = max(.6, w * .12)
        ..color = Colors.white.withValues(alpha: .2 * alpha));
}

/// Le fil rouge et son aiguille. [t] va de 0 (rien) à 1 (tiré jusqu'au bout).
void drawRedThread(Canvas c, List<Path> parts, double t, double w) {
  if (t <= 0 || parts.isEmpty) return;
  final all = [for (final p in parts) ...p.computeMetrics()];
  final total = all.fold(0.0, (a, m) => a + m.length);
  var left = total * t;
  final drawn = Path();
  ui.Tangent? tip;
  for (final m in all) {
    if (left <= 0) break;
    drawn.addPath(m.extractPath(0, min(left, m.length)), Offset.zero);
    tip = m.getTangentForOffset(min(left, m.length));
    left -= m.length;
  }
  drawWool(c, drawn, C.red, w);
  if (tip == null || t >= 1) return;
  c.save();
  c.translate(tip.position.dx, tip.position.dy);
  c.rotate(atan2(tip.vector.dy, tip.vector.dx));
  final needle = Path()
    ..moveTo(-4, -3.4)
    ..lineTo(10, -3.4)
    ..cubicTo(26, -3, 48, -1.6, 66, 0)
    ..cubicTo(48, 1.6, 26, 3, 10, 3.4)
    ..lineTo(-4, 3.4)
    ..close();
  c.drawPath(needle.shift(const Offset(2, 4)), Paint()..color = C.shade(0.47));
  c.drawPath(needle, Paint()..color = C.look.dark ? const Color(0xFFE9ECEB) : const Color(0xFF5C6664));
  c.drawLine(
      const Offset(0, 0),
      const Offset(9, 0),
      Paint()
        ..color = C.cloth
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round);
  c.restore();
}

/// Bouton cousu : carré pour un homme, rond pour une femme.
void drawButton(Canvas c, Offset o, double r, Person p, Color color, {double alpha = 1, bool ring = false}) {
  final paint = Paint()..color = color.withValues(alpha: alpha);
  final shape = p.isFemale
      ? RRect.fromRectAndRadius(Rect.fromCircle(center: o, radius: r), Radius.circular(r))
      : RRect.fromRectAndRadius(Rect.fromCircle(center: o, radius: r * .9), Radius.circular(r * .25));
  if (ring) {
    c.drawRRect(
        shape.inflate(max(1.5, r * .5)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(.8, r * .16)
          ..color = color.withValues(alpha: alpha));
  }
  c.drawRRect(shape, paint);
  if (r < 5) return;
  c.drawRRect(
      shape.deflate(r * .22),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * .12
        ..color = C.shade(0.27));
  final hole = Paint()..color = C.deep.withValues(alpha: 0.8);
  c.drawCircle(o - Offset(r * .26, 0), r * .13, hole);
  c.drawCircle(o + Offset(r * .26, 0), r * .13, hole);
}

ui.Image? _twill;
Future<void> prepareCloth() async {
  if (_twill != null) return;
  const n = 128;
  final px = Uint8List(n * n * 4);
  final rnd = Random(4);
  for (var y = 0; y < n; y += 1) {
    for (var x = 0; x < n; x += 1) {
      // Sergé : deux fils dessus, deux dessous, décalés d'un cran par rang.
      final cx = x ~/ 4, cy = y ~/ 4, fx = x % 4, fy = y % 4;
      final over = (cx + cy) % 4 < 2;
      final edge = over ? (fy == 0 || fy == 3) : (fx == 0 || fx == 3);
      final v = (over ? 150 : 118) - (edge ? 46 : 0) + rnd.nextInt(18);
      final i = (y * n + x) * 4;
      px[i] = px[i + 1] = px[i + 2] = v;
      px[i + 3] = 255;
    }
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(px);
  final d = ui.ImageDescriptor.raw(buffer, width: n, height: n, pixelFormat: ui.PixelFormat.rgba8888);
  _twill = (await (await d.instantiateCodec()).getNextFrame()).image;
}

void paintCloth(Canvas c, Size s) {
  final r = Offset.zero & s;
  c.drawRect(r, Paint()..color = C.cloth);
  if (_twill != null && C.look.texture) {
    final m = Matrix4.diagonal3Values(.5, .5, 1).storage;
    c.drawRect(
        r,
        Paint()
          ..blendMode = BlendMode.softLight
          ..color = Color(C.look.dark ? 0x73000000 : 0x40000000)
          ..shader = ImageShader(_twill!, TileMode.repeated, TileMode.repeated, m));
  }
  c.drawRect(
      r,
      Paint()
        ..shader = ui.Gradient.radial(r.center, s.longestSide * .72,
            [C.look.texture ? C.other.withValues(alpha: .1) : Colors.transparent, Colors.transparent, C.look.texture ? C.shade(.35) : Colors.transparent], const [0, .5, 1]));
}

// ----------------------------------------------------------------- le widget

class SceneView extends StatefulWidget {
  final AppState state;
  final Scene Function() build;

  /// Où l'on en était dans chaque onglet, et celui de devant ; nuls, rien n'est retenu.
  final Expando<(Object, Camera)>? places;
  final Object? at;
  const SceneView({super.key, required this.state, required this.build, this.places, this.at});
  @override
  State<SceneView> createState() => SceneViewState();
}

class SceneViewState extends State<SceneView> with TickerProviderStateMixin {
  late Scene scene;
  Camera cam = Camera(Offset.zero, 1, 1);
  Size size = Size.zero;
  Person? hovered;
  int _rev = -1;
  ViewKind? _view;
  Object? _at, _drawn;
  Person? _selected;
  Camera? _from, _to;

  /// Vrai dès que l'utilisateur a déplacé la vue : on ne la recadre plus d'office.
  bool _free = false;
  double _pinch = 1;

  late final _morph = AnimationController(vsync: this, duration: const Duration(milliseconds: 650), value: 1);
  late final _pull = AnimationController(vsync: this, duration: const Duration(milliseconds: 900), value: 1);
  late final _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 450), value: 1);

  @override
  void initState() {
    super.initState();
    _move.addListener(() {
      final a = _from, b = _to;
      if (a == null || b == null) return;
      final t = Curves.easeInOutCubic.transform(_move.value);
      cam
        ..center = Offset.lerp(a.center, b.center, t)!
        ..sx = ui.lerpDouble(a.sx, b.sx, t)!
        ..sy = ui.lerpDouble(a.sy, b.sy, t)!;
    });
    prepareCloth().then((_) => mounted ? setState(() {}) : null);
    _sync(first: true);
  }

  @override
  void didUpdateWidget(SceneView old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _leave();
    _morph.dispose();
    _pull.dispose();
    _move.dispose();
    super.dispose();
  }

  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  void _sync({bool first = false}) {
    final st = widget.state;
    final moved = _view != st.view || _at != widget.at;
    if (_rev != st.revision || moved) {
      if (moved) _leave();
      final next = widget.build();
      final sameView = !moved;
      if (!first) next.continueFrom(scene);
      scene = next;
      hovered = null;
      _rev = st.revision;
      _view = st.view;
      _at = widget.at;
      _drawn = st.drawn;
      if (!first) {
        _still ? _morph.value = 1 : _morph.forward(from: 0);
        _free = false;
        if (size != Size.zero) sameView && !first ? _goTo(scene.fit(size)) : cam = scene.fit(size);
      }
      if (!sameView) _return();
    }
    if (_selected?.id != st.selected?.id) {
      if (st.threadPath.isNotEmpty) first || _still ? _pull.value = 1 : _pull.forward(from: 0);
      if (st.selected != null && size != Size.zero) _reveal(st.selected!);
    }
    _selected = st.selected;
  }

  /// Retient la place d'une vue que l'utilisateur a déplacée, tant que le
  /// dessin reste le même.
  void _leave() {
    final at = _at, drawn = _drawn;
    if (at != null && drawn != null) widget.places?[at] = _free ? (drawn, Camera(cam.center, cam.sx, cam.sy)) : null;
  }

  void _return() {
    final at = widget.at, was = at == null ? null : widget.places?[at];
    if (was == null || was.$1 != widget.state.drawn) return;
    _move.stop();
    _free = true;
    cam = Camera(was.$2.center, was.$2.sx, was.$2.sy);
  }

  void _goTo(Camera to) {
    if (_still) {
      cam = to;
      return;
    }
    _from = Camera(cam.center, cam.sx, cam.sy);
    _to = to;
    _move.forward(from: 0);
  }

  /// Ramène la personne choisie dans la fenêtre si elle en est sortie.
  void _reveal(Person p) {
    final w = scene.whereIs(p);
    if (w == null) return;
    final o = cam.toScreen(w, size);
    if (Rect.fromLTRB(20, 70, size.width - 40, size.height - 30).contains(o)) return;
    _free = true;
    _goTo(Camera(w, cam.sx, cam.sy));
  }

  @visibleForTesting
  bool get moving => _morph.isAnimating || _pull.isAnimating || _move.isAnimating;

  void fitAll() => setState(() {
        _free = false;
        _goTo(scene.fit(size));
      });
  /// La zone du monde visible en ce moment.
  Rect get seen => Rect.fromPoints(cam.toWorld(Offset.zero, size), cam.toWorld(size.bottomRight(Offset.zero), size));

  /// Montre la zone [r] de la carte.
  void goTo(Rect r) => setState(() {
        _free = true;
        final k = min(min(size.width / r.width, size.height / r.height) * .8, scene.maxSx);
        _goTo(Camera(r.center, k, k));
      });
  void zoomBy(double f) {
    _free = true;
    final to = Camera(cam.center, cam.sx, cam.sy);
    scene.zoom(to, f, size.center(Offset.zero), size);
    setState(() => _goTo(to));
  }

  /// Image de la vue entière, pour l'export.
  Future<ui.Image> render(int width, int height) async {
    await prepareCloth();
    final k = width / 1600;
    final s = Size(width / k, height / k);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..scale(k);
    c.clipRect(Offset.zero & s);
    paintCloth(c, s);
    scene.paint(c, s, scene.fit(s), Moment(widget.state, export: true));
    return rec.endRecording().toImage(width, height);
  }

  void _zoomAt(double f, Offset at) {
    _move.stop();
    _free = true;
    setState(() => scene.zoom(cam, f, at, size));
  }

  /// Ce qu'un lecteur d'écran dit du dessin : la vue, puis la personne choisie.
  String get _spoken {
    final st = widget.state, p = st.selected;
    return p == null
        ? tr('${st.view.label}, autour de ${st.root.name}. Les flèches passent d’une personne à l’autre.', '${st.view.label}, around ${st.root.name}. Arrow keys move from one person to the next.')
        : [p.name, p.span, st.kinship.relation(p)].where((s) => s.isNotEmpty).join(', ');
  }

  Offset? _down;
  DateTime _lastTap = DateTime(0);
  Person? _lastPerson;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (box.biggest != size) {
          size = box.biggest;
          if (!_free) {
            _move.stop();
            cam = scene.fit(size);
          }
        }
        return Listener(
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) {
              final k = HardwareKeyboard.instance;
              // Le pavé tactile envoie des gestes à part ; ceci est une molette.
              if (k.isShiftPressed) {
                setState(() => cam.center += Offset(e.scrollDelta.dy / cam.sx, 0));
              } else {
                _zoomAt(exp(-e.scrollDelta.dy / 420), e.localPosition);
              }
            } else if (e is PointerScaleEvent) {
              _zoomAt(e.scale, e.localPosition);
            }
          },
          onPointerPanZoomStart: (_) => _pinch = 1,
          onPointerPanZoomUpdate: (e) {
            _move.stop();
            _free = true;
            setState(() {
              cam.center -= Offset(e.localPanDelta.dx / cam.sx, e.localPanDelta.dy / cam.sy);
              if (e.scale != _pinch) {
                scene.zoom(cam, e.scale / _pinch, e.localPosition, size);
                _pinch = e.scale;
              }
            });
          },
          child: MouseRegion(
            cursor: hovered == null ? SystemMouseCursors.grab : SystemMouseCursors.click,
            onHover: (e) {
              final h = scene.hit(e.localPosition, size, cam);
              if (h != hovered) setState(() => hovered = h);
            },
            onExit: (_) => setState(() => hovered = null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true, // les flèches et la fiche en tiennent lieu
              supportedDevices: const {PointerDeviceKind.mouse, PointerDeviceKind.touch, PointerDeviceKind.stylus},
              onPanStart: (_) {
                _move.stop();
                _free = true;
              },
              onPanUpdate: (d) =>
                  setState(() => cam.center -= Offset(d.delta.dx / cam.sx, d.delta.dy / cam.sy)),
              onTertiaryTapUp: widget.state.arrangement != Arrangement.onglets
                  ? null
                  : (d) {
                      final p = scene.hit(d.localPosition, size, cam);
                      if (p != null) widget.state.openPerson(p);
                    },
              onTapDown: (d) => _down = d.localPosition,
              onTap: () {
                final at = _down!;
                final p = scene.hit(at, size, cam);
                final now = DateTime.now();
                // Le double clic est lu ici : le simple reste ainsi immédiat.
                if (p != null && p == _lastPerson && now.difference(_lastTap).inMilliseconds < 380) {
                  widget.state.center(p);
                } else if (p != null) {
                  pick(widget.state, p);
                } else if (!scene.tap(at, size, cam, widget.state)) {
                  widget.state.select(null);
                }
                _lastTap = now;
                _lastPerson = p;
              },
              child: Semantics(
                container: true,
                image: true,
                liveRegion: true,
                label: _spoken,
                child: ClipRect(
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_morph, _pull, _move, scene.redraw]),
                    builder: (_, __) => CustomPaint(
                      size: Size.infinite,
                      painter: _ScenePainter(
                          scene,
                          cam,
                          Moment(widget.state,
                              hovered: hovered,
                              morph: Curves.easeInOutCubic.transform(_morph.value),
                              pull: Curves.easeInOut.transform(_pull.value))),
                    ),
                  ),
                ),
              ),
              ),
            ),
          ),
        );
      });
}

class _ScenePainter extends CustomPainter {
  final Scene scene;
  final Camera cam;
  final Moment m;
  _ScenePainter(this.scene, this.cam, this.m);
  @override
  void paint(Canvas c, Size s) {
    paintCloth(c, s);
    scene.paint(c, s, cam, m);
  }

  @override
  bool shouldRepaint(_ScenePainter old) => true;

  @override
  SemanticsBuilderCallback get semanticsBuilder => (s) => [
        CustomPainterSemantics(
            rect: Offset.zero & s,
            properties: SemanticsProperties(
                textDirection: TextDirection.ltr,
                label: tr('Dessin de l’arbre. La fiche, à gauche, permet la même navigation.',
                    'Tree drawing. The card on the left offers the same navigation.')))
      ];
}
