import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'i18n.dart';
import 'install.dart';
import 'motion.dart';
import 'news.dart';
import 'ui/guide.dart';
import 'ui/home.dart';
import 'ui/scenes/scene.dart';
import 'ui/reading.dart';
import 'ui/settings.dart';
import 'ui/state.dart';
import 'ui/theme.dart';
import 'ui/update_bar.dart';
import 'update.dart';
import 'ui/first_steps.dart';
import 'ui/workspace.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (args.length == 2 && args.first == replaceFlag && Platform.isWindows) {
    await Installation(args.last, 'windows').takeOver();
    exit(0);
  }
  final dir = await getApplicationSupportDirectory();
  final state = AppState(Prefs(File(p.join(dir.path, 'reglages.json'))));
  await readMotion();
  await prepareCloth();
  state.share.support = dir;
  // Après une mise à jour, l'arbre qui était ouvert revient.
  final resume = state.prefs.data['reprendre'] as String?;
  if (resume != null) state.prefs.set('reprendre', null);
  final file = args.where((a) => a.toLowerCase().endsWith('.ged')).firstOrNull ?? resume;
  if (file != null) {
    try {
      await state.open(file);
    } catch (_) {
      // L'accueil s'affiche : le fichier peut être rouvert à la main.
    }
  }
  final seen = state.prefs.data['version'] as String?;
  final fresh = newsSince(seen, known: !state.mustChooseLook);
  state.greet = mustGreet(state.prefs, seen, known: !state.mustChooseLook);
  if (seen != appVersion) state.prefs.set('version', appVersion);
  runApp(FiliationApp(state, news: fresh));
  unawaited(state.updater.place?.cleanUp());
  unawaited(state.assistant.begin(dir));
  if (state.checksUpdates || args.contains(failedFlag)) {
    unawaited(state.updater.check().then((found) => found == true && args.contains(failedFlag) ? state.updater.failed() : null));
  }
}

/// Compte les fenêtres ouvertes : l'arbre reçu d'ailleurs attend leur fermeture.
class OpenWindows extends NavigatorObserver {
  int count = 0;
  VoidCallback? onClear;
  void _closed(Route<dynamic>? r) {
    if (r is! PopupRoute || count == 0) return;
    // La fenêtre applique souvent sa saisie juste après s'être fermée.
    if (--count == 0) Timer(const Duration(milliseconds: 400), () => count == 0 ? onClear?.call() : null);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => route is PopupRoute ? count++ : null;
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _closed(route);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _closed(route);
}

class FiliationApp extends StatefulWidget {
  final AppState state;

  /// Montrées une fois, au premier démarrage d'une nouvelle version.
  final List<(String, List<(String, String)>)> news;
  const FiliationApp(this.state, {super.key, this.news = const []});
  @override
  State<FiliationApp> createState() => _FiliationAppState();
}

class _FiliationAppState extends State<FiliationApp> with WidgetsBindingObserver {
  late final AppLifecycleListener _life;
  final _nav = GlobalKey<NavigatorState>();
  final _windows = OpenWindows();
  bool _announced = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_key);
    widget.state.followSystem(_dark, quiet: true);
    if (widget.news.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _nav.currentContext;
        if (c != null) showNews(c, widget.news);
      });
    }
    widget.state.share
      ..held = (() => _windows.count > 0)
      ..arrived.addListener(_arrived);
    _windows.onClear = () {
      unawaited(widget.state.share.sync());
      _announce();
    };
    widget.state.addListener(_announce);
    widget.state.updater.addListener(_announce);
    void back() {
      unawaited(readMotion());
      widget.state.checkDisk();
      unawaited(widget.state.share.sync());
    }

    _life = AppLifecycleListener(onResume: back, onShow: back, onExitRequested: () async {
      final c = _nav.currentContext;
      if (c != null && !await canLeave(c, widget.state)) return AppExitResponse.cancel;
      return AppExitResponse.exit;
    });
  }

  /// Le guide et la taille du texte répondent partout, fenêtres comprises.
  bool _key(KeyEvent e) {
    if (resizeText(widget.state, e)) return true;
    final c = _nav.currentState?.overlay?.context;
    if (c == null || !asksHelp(e) || widget.state.mustChooseLook) return false;
    unawaited(showGuide(c, widget.state, topic: HelpTopic.current));
    return true;
  }

  bool get _dark => WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
  @override
  void didChangePlatformBrightness() => widget.state.followSystem(_dark);

  /// Le message de mise à jour attend son tour : ni pendant le choix du thème,
  /// ni par-dessus une autre fenêtre.
  void _announce() {
    final u = widget.state.updater, c = _nav.currentContext;
    if (!u.asking || _announced || c == null || _windows.count > 0 || widget.state.mustChooseLook) return;
    _announced = true;
    unawaited(showUpdate(c, widget.state).whenComplete(() {
      _announced = false;
      if (mounted) u.asked();
    }));
  }

  void _arrived() {
    final text = widget.state.share.arrived.value, c = _nav.currentContext;
    if (text != null && c != null) ScaffoldMessenger.maybeOf(c)?.showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    WidgetsBinding.instance.removeObserver(this);
    widget.state.share.arrived.removeListener(_arrived);
    widget.state.removeListener(_announce);
    widget.state.updater.removeListener(_announce);
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: widget.state,
      builder: (_, __) => MaterialApp(
          title: 'Filiation',
          navigatorKey: _nav,
          navigatorObservers: [_windows],
          debugShowCheckedModeBanner: false,
          theme: appTheme(),
          locale: Locale(isFrench ? 'fr' : 'en'),
          supportedLocales: const [Locale('fr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => ValueListenableBuilder(
              valueListenable: calmed,
              builder: (_, calm, __) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: ownScaler(MediaQuery.textScalerOf(context), widget.state.textSize), disableAnimations: calm || MediaQuery.disableAnimationsOf(context)), child: child!)),
          home: Column(children: [
            Expanded(child: widget.state.mustChooseLook ? FirstLook(widget.state) : widget.state.isOpen ? Workspace(widget.state) : Home(widget.state)),
            UpdateBar(widget.state),
          ])));
}
