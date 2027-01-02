/// Comment la fenêtre principale est rangée : la disposition d'origine, des
/// onglets, ou trois volets.
library;

import 'dart:io';

import 'package:flutter/services.dart';

import '../i18n.dart';
import '../model/tree.dart';
import 'state.dart';

/// Les noms sont écrits dans les réglages : ne pas les changer.
enum Arrangement { fil, onglets, volets }

extension ArrangementInfo on Arrangement {
  String get label => switch (this) { Arrangement.fil => tr('Classique', 'Classic'), Arrangement.onglets => tr('Onglets', 'Tabs'), Arrangement.volets => tr('Trois volets', 'Three panes') };
  String get note => switch (this) {
        Arrangement.fil => tr('Le panneau à gauche, le dessin à droite.', 'The panel on the left, the drawing on the right.'),
        Arrangement.onglets => tr('Chaque personne et chaque vue que vous ouvrez garde son onglet.', 'Each person and each view you open keeps its tab.'),
        Arrangement.volets => tr('La liste des personnes à gauche, la famille au centre, les outils à droite.', 'The list of people on the left, the family in the centre, the tools on the right.'),
      };
}

/// Un onglet : une vue, ou la fiche d'une personne (par son identifiant, qui
/// survit aux modifications).
class WorkTab {
  final ViewKind? view;
  String? person;
  WorkTab.view(ViewKind this.view);
  WorkTab.person(String this.person) : view = null;

  Map<String, String> toJson() => view != null ? {'vue': view!.name} : {'fiche': person!};

  /// Nul si l'onglet ne veut plus rien dire : vue inconnue, fiche disparue.
  static WorkTab? read(Object? json, FamilyTree t) {
    if (json is! Map) return null;
    final v = ViewKind.values.where((v) => v.name == json['vue']).firstOrNull;
    if (v != null) return WorkTab.view(v);
    final id = json['fiche'];
    return id is String && t.persons.containsKey(id) ? WorkTab.person(id) : null;
  }
}

/// Ce qui recouvre les dessins dans les trois volets : les proches, ou la fiche.
enum Cover { near, data }

/// Les cinq onglets du centre, dans les trois volets.
enum Desk { family, data, history, search, graphs }

extension DeskInfo on Desk {
  String get label => switch (this) {
        Desk.family => tr('Famille', 'Family'),
        Desk.data => tr('Données', 'Data'),
        Desk.history => tr('Histoire', 'History'),
        Desk.search => tr('Recherche', 'Search'),
        Desk.graphs => tr('Graphiques', 'Charts'),
      };

  /// Ses vues, en plus des proches pour la famille.
  List<ViewKind> get views => switch (this) {
        Desk.family => const [ViewKind.up, ViewKind.down],
        Desk.data => const [],
        Desk.history => const [ViewKind.trip, ViewKind.map, ViewKind.time],
        Desk.search => const [ViewKind.list, ViewKind.checks, ViewKind.journal],
        Desk.graphs => const [ViewKind.thread, ViewKind.wheel, ViewKind.hourglass, ViewKind.relations, ViewKind.frame],
      };
}

Desk deskOf(AppState st) => switch (st.cover) { Cover.near => Desk.family, Cover.data => Desk.data, null => Desk.values.firstWhere((d) => d.views.contains(st.view)) };

/// La touche qui ouvre à part : Cmd sur un Mac, Ctrl ailleurs.
bool get opensApart {
  final h = HardwareKeyboard.instance;
  return Platform.isMacOS ? h.isMetaPressed : h.isControlPressed;
}

/// Un clic sur quelqu'un : sa fiche, ou son propre onglet avec Cmd ou Ctrl.
void pick(AppState st, Person p) => st.arrangement == Arrangement.onglets && opensApart ? st.openPerson(p) : st.select(p);
