/// Le guide, dans le programme : les pages de docs/guide, lues sans connexion,
/// une recherche, et F1 pour la page de l'endroit où l'on se trouve.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import 'guide_spots.dart';
import 'state.dart';
import 'theme.dart';

/// Les pages, dans l'ordre de lecture : nom français, nom anglais.
const guidePages = [
  ('README', 'README'), ('premiers-pas', 'first-steps'), ('explorer', 'explore'), ('clavier', 'keyboard'), ('confort', 'comfort'), ('dispositions', 'layouts'), //
  ('autre-logiciel', 'other-program'), ('epoques', 'times'), ('lignees', 'lines'), ('preuves', 'proofs'), ('registres', 'registers'),
  ('imprimer', 'print'), ('partage', 'sharing'), ('assistant', 'assistant'), ('mots', 'words'), ('problemes', 'problems'),
];

/// Ce que F1 ouvre selon l'endroit : la page, et le rang de la partie (0 pour
/// le début). Les deux langues ont les mêmes parties dans le même ordre.
const guideTopics = <String, (String, int)>{
  'accueil': ('README', 0), 'premiers-pas': ('premiers-pas', 0), 'dessin': ('explorer', 1), 'fiche': ('explorer', 3), //
  'filtrer': ('explorer', 6), 'liste': ('explorer', 7), 'anomalies': ('explorer', 8), 'clavier': ('clavier', 1), 'confort': ('confort', 1), 'couleurs': ('confort', 3),
  'disposition': ('dispositions', 1), 'onglets': ('dispositions', 2), 'volets': ('dispositions', 3), 'proches': ('explorer', 4),
  'acte': ('premiers-pas', 3), 'sauvegardes': ('premiers-pas', 5), 'import': ('autre-logiciel', 0), 'epoques': ('epoques', 0), 'contexte': ('epoques', 3), 'video': ('epoques', 4),
  'lignee': ('lignees', 1), 'comparer': ('lignees', 3), 'preuve': ('preuves', 1), 'consolider': ('preuves', 3), 'chemin': ('preuves', 4),
  'recherche': ('registres', 1), 'registres': ('registres', 2), 'lecture': ('registres', 3), 'imprimer': ('imprimer', 1), 'cadre': ('imprimer', 2), 'exporter': ('imprimer', 3),
  'partage': ('partage', 0), 'assistant': ('assistant', 0), 'propositions': ('assistant', 3), 'medias': ('problemes', 6), 'mise-a-jour': ('problemes', 7),
};

/// Nomme l'endroit où l'on est. La dernière fenêtre ouverte l'emporte.
class HelpTopic extends StatefulWidget {
  final String id;
  final Widget child;
  const HelpTopic(this.id, {super.key, required this.child});

  static final List<_HelpTopicState> _open = [];
  static String? get current => _open.lastOrNull?.widget.id;

  @override
  State<HelpTopic> createState() => _HelpTopicState();
}

class _HelpTopicState extends State<HelpTopic> {
  @override
  void initState() {
    super.initState();
    HelpTopic._open.add(this);
  }

  @override
  void dispose() {
    HelpTopic._open.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// F1, ou ⌘? sur un Mac, où que soit le curseur.
bool asksHelp(KeyEvent e) {
  if (e is! KeyDownEvent) return false;
  final h = HardwareKeyboard.instance, k = e.logicalKey;
  return k == LogicalKeyboardKey.f1 || Platform.isMacOS && h.isMetaPressed && (k == LogicalKeyboardKey.question || k == LogicalKeyboardKey.slash && h.isShiftPressed);
}

// ------------------------------------------------------------------ les pages

enum BlockKind { title, text, step, bullet, image, table }

class Block {
  final BlockKind kind;
  final String text;
  final String target; // l'image, ou le numéro de l'étape
  final List<List<String>> rows;
  const Block(this.kind, this.text, {this.target = '', this.rows = const []});
}

/// Une partie : son titre, ce qui suit, et l'endroit qu'elle peut montrer.
class GuidePart {
  final String title;
  final blocks = <Block>[];
  String? spot;
  GuidePart(this.title);

  String get plain => [for (final b in blocks) b.kind == BlockKind.table ? [for (final r in b.rows) r.join(' ')].join(' ') : b.text].join(' ').replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1]!).replaceAll(RegExp(r'\*\*|`'), '');
}

class GuidePage {
  final String name; // le nom français, quelle que soit la langue
  final List<GuidePart> parts;
  GuidePage(this.name, this.parts);
  String get title => parts.first.title;

  /// Le peu de Markdown dont le guide se sert.
  factory GuidePage.read(String name, String text) {
    final parts = <GuidePart>[];
    List<List<String>>? table;
    for (final raw in text.split('\n')) {
      final l = raw.trim();
      if (!l.startsWith('|')) table = null;
      if (l.isEmpty || RegExp(r'^\[(Guide|English|Français)\]\(').hasMatch(l)) continue;
      final head = RegExp(r'^##? (.+)$').firstMatch(l), spot = RegExp(r'^<!-- montrer: ([\w-]+) -->$').firstMatch(l);
      if (head != null) {
        parts.add(GuidePart(head[1]!));
      } else if (spot != null) {
        parts.last.spot = spot[1];
      } else if (RegExp(r'^!\[([^\]]*)\]\(([^)]+)\)$').firstMatch(l) case final m?) {
        parts.last.blocks.add(Block(BlockKind.image, m[1]!, target: m[2]!));
      } else if (RegExp(r'^(\d+)\. (.+)$').firstMatch(l) case final m?) {
        parts.last.blocks.add(Block(BlockKind.step, m[2]!, target: m[1]!));
      } else if (l.startsWith('- ')) {
        parts.last.blocks.add(Block(BlockKind.bullet, l.substring(2)));
      } else if (l.startsWith('|')) {
        final cells = [for (final c in l.substring(1, l.length - 1).split('|')) c.trim()];
        if (cells.every((c) => RegExp(r'^:?-+:?$').hasMatch(c))) continue;
        if (table == null) parts.last.blocks.add(Block(BlockKind.table, '', rows: table = []));
        table.add(cells);
      } else {
        parts.last.blocks.add(Block(BlockKind.text, l));
      }
    }
    return GuidePage(name, parts);
  }
}

String guideFolder([bool? french]) => 'docs/guide/${french ?? isFrench ? 'fr' : 'en'}';
Map<bool, List<GuidePage>> _read = {};

Future<List<GuidePage>> readGuide() async => _read[isFrench] ??= await Future.wait([
      for (final (fr, en) in guidePages) rootBundle.loadString('${guideFolder()}/${tr(fr, en)}.md').then((t) => GuidePage.read(fr, t)),
    ]);

/// Les parties qui contiennent tous les mots, celles dont c'est le titre d'abord.
List<(GuidePage, int, String)> searchGuide(List<GuidePage> pages, String query) {
  String norm(String s) => fold(s.replaceAll('’', "'")).replaceAll(RegExp(r'[^a-z0-9+?]+'), ' ');
  final words = norm(query).split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  final hits = <(int, GuidePage, int, String)>[];
  for (final p in pages.skip(1)) {
    for (final (i, part) in p.parts.indexed) {
      final title = ' ${norm(part.title)}', page = ' ${norm(p.title)}', text = ' ${norm(part.plain)}';
      var score = 0;
      for (final w in words) {
        final s = (title.contains(' $w') ? 8 : 0) + (page.contains(' $w') ? 3 : 0) + (text.contains(' $w') ? 1 : 0);
        if (s == 0) {
          score = 0;
          break;
        }
        score += s;
      }
      if (score > 0) hits.add((score, p, i, _extract(part.plain, words, norm)));
    }
  }
  final order = {for (final (i, h) in hits.indexed) h: i};
  hits.sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : order[a]!.compareTo(order[b]!));
  return [for (final h in hits) (h.$2, h.$3, h.$4)];
}

/// La phrase où se trouve le premier mot cherché.
String _extract(String text, List<String> words, String Function(String) norm) {
  final all = text.split(RegExp(r'(?<=[.:?!]) '));
  return all.where((s) => words.any((w) => ' ${norm(s)}'.contains(' $w'))).firstOrNull ?? all.first;
}

// ----------------------------------------------------------------- la fenêtre

bool _shown = false;

/// [topic] : l'endroit dont on vient. À défaut, la page de l'accueil du guide.
Future<void> showGuide(BuildContext context, AppState st, {String? topic, (String, int)? at}) async {
  if (_shown) return;
  _shown = true;
  clearDrop();
  // Montrer un endroit fermerait une fenêtre en cours de saisie.
  final free = st.isOpen && ModalRoute.of(context)?.isCurrent != false && !Navigator.of(context).canPop();
  final before = FocusManager.instance.primaryFocus;
  try {
    final spot = await showDialog<(String, (String, int))>(
        context: context,
        builder: (_) => Dialog(insetPadding: const EdgeInsets.all(20), clipBehavior: Clip.antiAlias, child: GuideView(at: at ?? guideTopics[topic] ?? const ('README', 0), canShow: free)));
    if (spot != null && context.mounted) {
      await showSpot(context, st, spot.$1, back: () => showGuide(context, st, at: spot.$2));
    } else if (before?.context?.mounted ?? false) {
      before!.requestFocus();
    }
  } finally {
    _shown = false;
  }
}

class GuideView extends StatefulWidget {
  final (String, int) at;
  final bool canShow;
  const GuideView({super.key, required this.at, this.canShow = false});
  @override
  State<GuideView> createState() => _GuideViewState();
}

class _GuideViewState extends State<GuideView> {
  List<GuidePage>? pages;
  late (String, int) at = widget.at;
  final _past = <(String, int)>[];
  final _query = TextEditingController();
  final _search = FocusNode(debugLabel: 'chercher dans le guide');
  final _scroll = ScrollController();
  final _links = <TapGestureRecognizer>[];
  List<GlobalKey> _heads = const [];

  /// Dans une fenêtre étroite, la table des matières remplace la page.
  bool _contents = false;

  @override
  void initState() {
    super.initState();
    readGuide().then((p) {
      if (!mounted) return;
      setState(() => pages = p);
      _land();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _search.requestFocus() : null);
  }

  @override
  void dispose() {
    for (final l in _links) {
      l.dispose();
    }
    _query.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _go(String page, [int part = 0]) {
    setState(() {
      if (at != (page, part)) _past.add(at);
      at = (page, part);
      _contents = false;
    });
    _land();
  }

  void _back() {
    if (_past.isEmpty) return;
    setState(() => at = _past.removeLast());
    _land();
  }

  /// Amène la partie demandée en haut. Les images ont une place réservée : rien
  /// ne bouge quand elles arrivent.
  void _land() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final head = at.$2 < _heads.length ? _heads[at.$2].currentContext : null;
        if (at.$2 == 0 || head == null) {
          _scroll.jumpTo(0);
        } else {
          Scrollable.ensureVisible(head);
        }
      });

  void _follow(String to) {
    if (to.startsWith('http')) {
      unawaited(launchUrl(Uri.parse(to)));
      return;
    }
    final [path, ...rest] = to.split('#');
    final name = path.replaceAll('.md', '');
    final known = guidePages.where((p) => tr(p.$1, p.$2) == name).firstOrNull;
    if (known != null) return _go(known.$1);
    // Les autres documents restent sur le site du projet.
    final full = Uri.parse('https://github.com/Methode-dev/Filiation/blob/main/${guideFolder()}/').resolve(path);
    unawaited(launchUrl(rest.isEmpty ? full : full.replace(fragment: rest.single)));
  }

  TextSpan _inline(String s, {TextStyle? style}) {
    final out = <InlineSpan>[];
    var last = 0;
    for (final m in RegExp(r'\[([^\]]+)\]\(([^)]+)\)|\*\*(.+?)\*\*|`([^`]+)`').allMatches(s)) {
      if (m.start > last) out.add(TextSpan(text: s.substring(last, m.start)));
      last = m.end;
      if (m[1] != null) {
        final tap = TapGestureRecognizer()..onTap = () => _follow(m[2]!);
        _links.add(tap);
        out.add(TextSpan(text: m[1], recognizer: tap, style: TextStyle(color: C.redSoft, fontWeight: FontWeight.w600, decoration: TextDecoration.underline, decorationColor: C.redSoft)));
      } else {
        out.add(TextSpan(text: m[3] ?? m[4], style: strong));
      }
    }
    if (last < s.length) out.add(TextSpan(text: s.substring(last)));
    return TextSpan(children: out, style: style);
  }

  Widget _block(Block b) {
    const base = TextStyle(fontSize: 15, height: 1.5);
    Widget marked(Widget mark, double w) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: w * textGrowth(context), child: mark), Expanded(child: Text.rich(_inline(b.text, style: base)))]));
    return switch (b.kind) {
      BlockKind.title => const SizedBox.shrink(),
      BlockKind.text => Padding(padding: const EdgeInsets.only(bottom: 12), child: Text.rich(_inline(b.text, style: base))),
      BlockKind.step => marked(Text('${b.target}.', style: base.copyWith(fontWeight: FontWeight.w800, color: C.redSoft)), 26),
      BlockKind.bullet => marked(Text('•', style: base.copyWith(color: C.redSoft)), 18),
      BlockKind.image => Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 18),
          child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: AspectRatio(aspectRatio: 1400 / 910, child: Image.asset('${guideFolder()}/${b.target}', semanticLabel: b.text, fit: BoxFit.contain, filterQuality: FilterQuality.medium)))),
      BlockKind.table => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Table(
              border: TableBorder(horizontalInside: BorderSide(color: C.line)),
              columnWidths: b.rows.first.length == 2 && b.rows.every((r) => r.first.length < 24) ? const {0: FlexColumnWidth(2), 1: FlexColumnWidth(5)} : null,
              children: [
                for (final (i, r) in b.rows.indexed)
                  TableRow(children: [
                    for (final c in r) Padding(padding: const EdgeInsets.fromLTRB(0, 7, 14, 7), child: Text.rich(_inline(c, style: i == 0 ? strong : const TextStyle(height: 1.4)))),
                  ])
              ])),
    };
  }

  Widget _article(GuidePage p) {
    for (final l in _links) {
      l.dispose();
    }
    _links.clear();
    if (_heads.length != p.parts.length) _heads = [for (final _ in p.parts) GlobalKey()];
    final i = guidePages.indexWhere((x) => x.$1 == p.name), next = i + 1 < pages!.length ? pages![i + 1] : null;
    return Scrollbar(
        controller: _scroll,
        child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(30, 20, 34, 34),
            child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: 680 * textGrowth(context)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (final (i, part) in p.parts.indexed) ...[
                        Padding(key: _heads[i], padding: EdgeInsets.only(top: i == 0 ? 0 : 20, bottom: 10), child: Semantics(header: true, child: Text(part.title, style: i == 0 ? h2 : h3.copyWith(fontSize: 19)))),
                        if (part.spot != null && widget.canShow)
                          Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Btn(icon: Icons.location_on_outlined, label: tr('Montrer dans Filiation', 'Show me in Filiation'), onTap: () => Navigator.pop(context, (part.spot!, (p.name, i))))),
                        for (final b in part.blocks) _block(b),
                      ],
                      if (next != null) ...[
                        const SizedBox(height: 18),
                        Btn(icon: Icons.arrow_forward, label: tr('Page suivante : ${next.title}', 'Next page: ${next.title}'), onTap: () => _go(next.name)),
                      ]
                    ])))));
  }

  Widget _index() {
    final q = _query.text.trim(), hits = pages == null || q.isEmpty ? null : searchGuide(pages!, q);
    return ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 20), children: [
      if (hits == null)
        for (final p in pages ?? const <GuidePage>[])
          Semantics(selected: p.name == at.$1, child: RowTap(on: p.name == at.$1, onTap: () => _go(p.name), child: Text(p.name == 'README' ? tr('Sommaire', 'Contents') : p.title, style: strong)))
      else if (hits.isEmpty)
        Padding(padding: const EdgeInsets.all(8), child: Text(tr('Aucune page ne contient ces mots. Essayez-en un seul, ou un synonyme.', 'No page has these words. Try just one, or another word for it.'), style: small))
      else
        for (final (p, i, text) in hits.take(20))
          RowTap(
              on: (p.name, i) == at,
              onTap: () => _go(p.name, i),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.parts[i].title, style: strong),
                if (i > 0) Text(p.title, style: small.copyWith(color: C.redSoft)),
                Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: small),
              ])),
    ]);
  }

  @override
  Widget build(BuildContext context) => HelpTopic(at.$1,
      child: CallbackShortcuts(
          bindings: {
            SingleActivator(LogicalKeyboardKey.keyF, meta: Platform.isMacOS, control: !Platform.isMacOS): _search.requestFocus,
            const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): _back,
          },
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120, maxHeight: 860),
              child: LayoutBuilder(builder: (_, box) {
                final k = textGrowth(context), side = 290 * k, wide = box.maxWidth > side + 430 * k;
                final page = pages?.where((p) => p.name == at.$1).firstOrNull, q = _query.text.trim().isNotEmpty;
                final article = page == null ? const SizedBox.expand() : _article(page);
                return Column(children: [
                  Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
                      child: Row(children: [
                        if (_past.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 8), child: Btn(icon: Icons.arrow_back, tip: tr('Page précédente', 'Previous page'), onTap: _back)),
                        if (!wide) Padding(padding: const EdgeInsets.only(right: 8), child: Btn(icon: Icons.toc, tip: tr('Sommaire', 'Contents'), on: _contents, onTap: () => setState(() => _contents = !_contents))),
                        Expanded(
                            child: TextField(
                                controller: _query,
                                focusNode: _search,
                                onChanged: (_) => setState(() => _contents = !wide),
                                onSubmitted: (_) {
                                  final hit = pages == null ? null : searchGuide(pages!, _query.text).firstOrNull;
                                  if (hit != null) _go(hit.$1.name, hit.$2);
                                },
                                decoration: InputDecoration(
                                    prefixIcon: const Icon(Icons.search, size: 20),
                                    hintText: tr('Chercher dans le guide', 'Search the guide'),
                                    suffixIcon: !q ? null : IconButton(icon: const Icon(Icons.close, size: 18), tooltip: tr('Effacer', 'Clear'), onPressed: () => setState(_query.clear))))),
                        const SizedBox(width: 8),
                        Btn(icon: Icons.close, tip: tr('Fermer le guide', 'Close the guide'), onTap: () => Navigator.pop(context)),
                      ])),
                  const Divider(height: 1),
                  Expanded(
                      child: wide
                          ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SizedBox(width: min(side, box.maxWidth * .4), child: _index()), VerticalDivider(width: 1, color: C.line), Expanded(child: article)])
                          : _contents
                              ? _index()
                              : article),
                ]);
              }))));
}
