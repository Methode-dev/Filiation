/// « Personnalisation » : la disposition, le thème et le texte dans une seule
/// fenêtre à onglets.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../i18n.dart';
import 'guide.dart';
import 'reading.dart';
import 'settings.dart';
import 'state.dart';
import 'theme.dart';

enum Custom { layout, theme, text }

extension CustomInfo on Custom {
  String get label => switch (this) { Custom.layout => tr('Disposition', 'Layout'), Custom.theme => tr('Thème', 'Theme'), Custom.text => tr('Texte', 'Text') };
  IconData get icon => switch (this) { Custom.layout => Icons.space_dashboard_outlined, Custom.theme => Icons.palette_outlined, Custom.text => Icons.text_increase };

  /// Ce que F1 explique dans cet onglet.
  String get topic => switch (this) { Custom.layout => 'disposition', Custom.theme => 'couleurs', Custom.text => 'confort' };
}

Future<void> showCustomize(BuildContext context, AppState st, [Custom at = Custom.layout]) => showDialog<void>(context: context, builder: (_) => _Customize(st, at));

class _Customize extends StatefulWidget {
  final AppState st;
  final Custom at;
  const _Customize(this.st, this.at);
  @override
  State<_Customize> createState() => _CustomizeState();
}

class _CustomizeState extends State<_Customize> {
  late Custom at = widget.at;

  Widget _tab(Custom c) {
    final on = c == at;
    return Semantics(
        selected: on,
        button: true,
        child: InkWell(
            focusColor: C.veil(.25),
            onTap: () => setState(() => at = c),
            child: Container(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 7),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(width: 3, color: on ? C.red : Colors.transparent))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(c.icon, size: 18, color: on ? C.red : C.dim),
                  const SizedBox(width: 7),
                  Text(c.label, style: strong.copyWith(color: on ? C.wool : C.dim)),
                ]))));
  }

  @override
  Widget build(BuildContext context) => HelpTopic(at.topic,
      child: ListenableBuilder(
          listenable: widget.st,
          builder: (context, _) => AlertDialog(
                  title: Text(tr('Personnalisation', 'Personalisation')),
                  content: SizedBox(
                      width: 580,
                      // La même hauteur pour les trois : la fenêtre ne saute pas d'un onglet à l'autre.
                      height: min(560 * textGrowth(context), MediaQuery.sizeOf(context).height),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Wrap(spacing: 18, children: [for (final c in Custom.values) _tab(c)]),
                        const Divider(height: 1),
                        Expanded(
                            child: SingleChildScrollView(
                                key: ValueKey(at),
                                padding: const EdgeInsets.only(top: 16, bottom: 8),
                                child: switch (at) { Custom.layout => LayoutPage(widget.st), Custom.theme => ThemePage(widget.st), Custom.text => TextPage(widget.st) })),
                      ])),
                  actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Fermer', 'Close')))])));
}
