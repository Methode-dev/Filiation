import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'i18n.dart';
import 'ui/home.dart';
import 'ui/scenes/scene.dart';
import 'ui/state.dart';
import 'ui/theme.dart';
import 'ui/update_bar.dart';
import 'ui/workspace.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  final state = AppState(Prefs(File(p.join(dir.path, 'reglages.json'))));
  await prepareCloth();
  final file = args.where((a) => a.toLowerCase().endsWith('.ged')).firstOrNull;
  if (file != null) {
    try {
      await state.open(file);
    } catch (_) {
      // L'accueil s'affiche : le fichier peut être rouvert à la main.
    }
  }
  runApp(FiliationApp(state));
  if (state.checksUpdates) unawaited(state.updater.check());
}

class FiliationApp extends StatefulWidget {
  final AppState state;
  const FiliationApp(this.state, {super.key});
  @override
  State<FiliationApp> createState() => _FiliationAppState();
}

class _FiliationAppState extends State<FiliationApp> {
  late final AppLifecycleListener _life;
  final _nav = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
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
