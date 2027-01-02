import 'package:flutter/material.dart';

import 'look.dart';

/// Les couleurs du thème en cours, par rôle.
abstract class C {
  static Look look = defaultLook;
  static Color get cloth => look.ground;
  static Color get deep => look.panel;
  static Color get wool => look.text;
  static Color get dim => look.text2;
  static Color get inkDim => look.inkDim;
  static Color get red => look.accent;
  static Color get redSoft => look.accentText;
  static Color get redInk => look.accentInk;
  static Color get other => look.neutral;
  static Color get trunk => look.trunk;
  static Color get banner => look.banner;
  static Color get land => look.land;
  static List<Color> get lines => look.lines;
  static Color get line => veil(.15);
  static Color get lift => veil(.11);
  static Color on(Color background) => look.on(background);

  /// La couleur du texte, transparente : filets, survols, quadrillages.
  static Color veil(double a) => look.text.withValues(alpha: a);

  /// Ombre portée, plus légère sur les thèmes clairs.
  static Color shade(double a) => look.shadow.withValues(alpha: a * look.shade);
}

/// Redessine tout, y compris les morceaux que Flutter croit inchangés.
void repaintEverything() {
  void visit(Element e) {
    e.markNeedsBuild();
    final r = e is RenderObjectElement ? e.renderObject : null;
    if (r != null && r.attached) r.markNeedsPaint();
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
}

ThemeData appTheme() {
  final scheme = (C.look.dark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(
      primary: C.red, onPrimary: C.deep, secondary: C.wool, onSecondary: C.deep, //
      surface: C.deep, onSurface: C.wool, error: C.redSoft, outline: C.line, outlineVariant: C.line);
  OutlineInputBorder border(Color c, [double w = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: c, width: w));
  const strong = TextStyle(fontFamily: 'Bricolage', fontWeight: FontWeight.w600, fontSize: 14.5);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(6));
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Bricolage',
    scaffoldBackgroundColor: C.cloth,
    visualDensity: VisualDensity.compact,
    splashFactory: NoSplash.splashFactory,
    hoverColor: C.lift,
    highlightColor: C.dim.withValues(alpha: .18), // aussi la ligne choisie d'un menu
    textTheme: TextTheme(
        bodyMedium: TextStyle(fontSize: 15, height: 1.42, color: C.wool),
        bodyLarge: TextStyle(fontSize: 15, height: 1.3, color: C.wool)),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      enabledBorder: border(C.veil(0.33)),
      focusedBorder: border(C.wool, 1.6),
      errorBorder: border(C.redSoft),
      focusedErrorBorder: border(C.redSoft, 1.6),
      labelStyle: TextStyle(color: C.dim),
      floatingLabelStyle: TextStyle(color: C.wool),
      hintStyle: TextStyle(color: C.dim),
      helperStyle: TextStyle(color: C.dim, fontSize: 13),
      errorStyle: TextStyle(color: C.redSoft, fontSize: 13),
    ),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            backgroundColor: C.wool, foregroundColor: C.deep, textStyle: strong, shape: shape, //
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16))),
    textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
            foregroundColor: C.wool, textStyle: strong, shape: shape,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16))),
    dialogTheme: DialogTheme(
        backgroundColor: C.deep,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10), side: BorderSide(color: C.line)),
        titleTextStyle: TextStyle(
            fontFamily: 'Bricolage', fontWeight: FontWeight.w800, fontSize: 24, color: C.wool, letterSpacing: -.3)),
    popupMenuTheme: PopupMenuThemeData(
        color: C.wool,
        surfaceTintColor: Colors.transparent,
        shape: shape,
        iconColor: C.deep,
        textStyle: strong.copyWith(color: C.deep),
        // Flutter lit ce style-ci pour chaque ligne, et non le précédent.
        labelTextStyle: WidgetStateProperty.resolveWith((s) => strong.copyWith(color: s.contains(WidgetState.disabled) ? C.deep.withValues(alpha: .6) : C.deep))),
    tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(color: C.wool, borderRadius: BorderRadius.circular(4)),
        textStyle: TextStyle(color: C.deep, fontSize: 13)),
    snackBarTheme: SnackBarThemeData(
        backgroundColor: C.wool,
        contentTextStyle: TextStyle(fontFamily: 'Bricolage', color: C.deep, fontWeight: FontWeight.w600),
        actionTextColor: C.redInk,
        behavior: SnackBarBehavior.floating,
        width: 460),
    scrollbarTheme: ScrollbarThemeData(thumbColor: WidgetStatePropertyAll(C.veil(0.33))),
    dividerColor: C.line,
  );
}

/// Agrandissement des noms dans les dessins : 1 d'ordinaire.
double drawingScale = 1;

/// Grossissement du texte demandé par l'ordinateur : 1 d'ordinaire, 2 à 200 %.
double textGrowth(BuildContext c) => MediaQuery.textScalerOf(c).scale(14) / 14;

TextStyle get small => TextStyle(fontSize: 13.5, height: 1.35, color: C.dim);
const strong = TextStyle(fontWeight: FontWeight.w600);
const h2 = TextStyle(fontSize: 26, height: 1.06, fontWeight: FontWeight.w800, letterSpacing: -.4);
const h3 = TextStyle(fontSize: 17, height: 1.2, fontWeight: FontWeight.w800);

/// Bouton texte sur fond discret, rouge ou laine au survol.
/// Un réglage à allumer ou à éteindre, avec son explication.
class SwitchLine extends StatelessWidget {
  final String title, note;
  final bool on;
  final ValueChanged<bool>? f;
  const SwitchLine(this.title, this.note, this.on, this.f, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: MergeSemantics(
          child: InkWell(
              onTap: f == null ? null : () => f!(!on),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: strong), const SizedBox(height: 2), Text(note, style: small)])),
                const SizedBox(width: 16),
                Switch(value: on, onChanged: f, activeColor: C.deep, activeTrackColor: C.red, inactiveThumbColor: C.wool, inactiveTrackColor: C.lift),
              ]))));
}

class Btn extends StatelessWidget {
  final String? label;
  final IconData? icon;
  final VoidCallback? onTap;
  final String? tip;
  final bool on, danger;
  final FocusNode? focus;
  const Btn({super.key, this.label, this.icon, this.onTap, this.tip, this.on = false, this.danger = false, this.focus});

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith((s) => on
          ? C.wool
          : s.contains(WidgetState.hovered)
              ? (danger ? C.red : C.wool)
              : C.lift),
      foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled)
          ? C.dim
          : on || s.contains(WidgetState.hovered)
              ? C.deep
              : C.wool),
      side: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.focused) ? BorderSide(color: on ? C.red : C.wool, width: 2) : BorderSide.none),
      // Seule sur un bouton rempli, l'icône doit se lire sans l'aide d'un mot.
      iconColor: WidgetStateProperty.resolveWith((s) => label == null && !s.contains(WidgetState.disabled) && (on || s.contains(WidgetState.hovered) && !danger) ? C.redInk : null),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: label == null ? 0 : 12, vertical: 12)),
      minimumSize: const WidgetStatePropertyAll(Size(38, 38)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const WidgetStatePropertyAll(
          TextStyle(fontFamily: 'Bricolage', fontWeight: FontWeight.w600, fontSize: 14)),
    );
    final b = TextButton(
        onPressed: onTap,
        focusNode: focus,
        style: style,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) Icon(icon, size: 19, semanticLabel: label == null ? tip : null),
          if (icon != null && label != null) const SizedBox(width: 7),
          if (label != null) Flexible(child: Text(label!, overflow: TextOverflow.ellipsis)),
        ]));
    return tip == null ? b : Tooltip(message: tip!, excludeFromSemantics: true, child: b);
  }
}

/// Ligne cliquable sur toute sa largeur.
class RowTap extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  /// Le clic du milieu, pour ouvrir à part.
  final VoidCallback? onMiddle;
  final bool on;
  final EdgeInsets padding;
  const RowTap(
      {super.key,
      required this.child,
      this.onTap,
      this.onDoubleTap,
      this.onMiddle,
      this.on = false,
      this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 7)});

  @override
  Widget build(BuildContext context) => Material(
      color: on ? C.lift : Colors.transparent,
      borderRadius: BorderRadius.circular(5),
      child: InkWell(
          borderRadius: BorderRadius.circular(5),
          focusColor: C.veil(0.25),
          onTap: onTap,
          onDoubleTap: onDoubleTap,
          child: onMiddle == null ? Padding(padding: padding, child: child) : MiddleTap(onMiddle!, child: Padding(padding: padding, child: child))));
}

/// Le clic du milieu, que les boutons de Flutter ne lisent pas.
class MiddleTap extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;
  const MiddleTap(this.onTap, {super.key, required this.child});
  @override
  Widget build(BuildContext context) => GestureDetector(behavior: HitTestBehavior.opaque, excludeFromSemantics: true, onTertiaryTapUp: (_) => onTap(), child: child);
}

/// Carré pour un homme, rond pour une femme, losange sinon.
class SexMark extends StatelessWidget {
  final String sex;
  final Color? color;
  const SexMark(this.sex, {super.key, this.color});
  @override
  Widget build(BuildContext context) => Transform.rotate(
      angle: sex == 'M' || sex == 'F' ? 0 : .785,
      child: Container(
          width: sex == 'F' ? 11 : 10,
          height: sex == 'F' ? 11 : 10,
          decoration: BoxDecoration(color: color ?? C.wool, borderRadius: BorderRadius.circular(sex == 'F' ? 6 : 2))));
}

class Section extends StatelessWidget {
  final String title;
  final String? note;
  final Widget? action;
  const Section(this.title, {super.key, this.note, this.action});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Semantics(header: true, child: Text(title, style: h3))),
          if (action != null) action!
        ]),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(note!, style: small)),
      ]));
}
