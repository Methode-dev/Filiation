import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'i18n.dart';
import 'install.dart';
import 'news.dart';
import 'ui/home.dart';
import 'ui/scenes/scene.dart';
import 'ui/settings.dart';
import 'ui/state.dart';
import 'ui/theme.dart';
import 'ui/update_bar.dart';
import 'update.dart';
import 'ui/workspace.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (args.length == 2 && args.first == replaceFlag && Platform.isWindows) {
    await Installation(args.last, 'windows').takeOver();
    exit(0);
  }
  final dir = await getApplicationSupportDirectory();
  final state = AppState(Prefs(File(p.join(dir.path, 'reglages.json'))));
  await prepareCloth();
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
  final fresh = newsSince(seen, known: state.prefs.data.isNotEmpty);
  if (seen != appVersion) state.prefs.set('version', appVersion);
  runApp(FiliationApp(state, news: fresh));
  unawaited(state.updater.place?.cleanUp());
  unawaited(state.assistant.begin(dir));
  if (state.checksUpdates || args.contains(failedFlag)) {
    unawaited(state.updater.check().then((found) => found == true && args.contains(failedFlag) ? state.updater.failed() : null));
  }
}

class FiliationApp extends StatefulWidget {
  final AppState state;

  /// Montrées une fois, au premier démarrage d'une nouvelle version.
  final List<(String, List<(String, String)>)> news;
  const FiliationApp(this.state, {super.key, this.news = const []});
  @override
  State<FiliationApp> createState() => _FiliationAppState();
}

class _FiliationAppState extends State<FiliationApp> {
  late final AppLifecycleListener _life;
  final _nav = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    if (widget.news.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _nav.currentContext;
        if (c != null) showNews(c, widget.news);
      });
    }
    _life = AppLifecycleListener(onResume: widget.state.checkDisk, onShow: widget.state.checkDisk, onExitRequested: () async {
      final c = _nav.currentContext;
      if (c != null && !await canLeave(c, widget.state)) return AppExitResponse.cancel;
      return AppExitResponse.exit;
    });
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: widget.state,
      builder: (_, __) => MaterialApp(
          title: 'Filiation',
          navigatorKey: _nav,
          debugShowCheckedModeBanner: false,
          theme: appTheme(),
          locale: Locale(isFrench ? 'fr' : 'en'),
          supportedLocales: const [Locale('fr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Column(children: [
            Expanded(child: widget.state.isOpen ? Workspace(widget.state) : Home(widget.state)),
            UpdateBar(widget.state),
          ])));
}
