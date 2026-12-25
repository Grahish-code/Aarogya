import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/app_database.dart';
import 'services/health_service.dart';
import 'services/notification_service.dart';
import 'state/app_state.dart';
import 'ui/screens/home_shell.dart';
import 'ui/screens/onboarding_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final notifier = NotificationService();
  await notifier.init();
  final state = AppState(
    db: AppDatabase(),
    prefs: prefs,
    health: HealthService(),
    notifier: notifier,
  );
  runApp(ArogyaCharyaApp(state: state));
}

class ArogyaCharyaApp extends StatefulWidget {
  final AppState state;
  const ArogyaCharyaApp({super.key, required this.state});

  @override
  State<ArogyaCharyaApp> createState() => _ArogyaCharyaAppState();
}

class _ArogyaCharyaAppState extends State<ArogyaCharyaApp> with WidgetsBindingObserver {
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.state.init().catchError((Object e) {
      if (mounted) setState(() => _error = e.toString());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      widget.state.onResume();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppState>.value(
      value: widget.state,
      child: MaterialApp(
        title: 'Aarogya',
        debugShowCheckedModeBanner: false,
        theme: Mq.theme(Brightness.light),
        darkTheme: Mq.theme(Brightness.dark),
        themeMode: ThemeMode.system,
        builder: (context, child) => GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: child,
        ),
        home: _error != null
            ? Scaffold(
                body: Center(
                    child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('ArogyaCharya could not start.\n\n$_error', textAlign: TextAlign.center),
                )),
              )
            : Consumer<AppState>(
                builder: (context, s, _) {
                  if (!s.ready) {
                    return const Scaffold(body: Center(child: CircularProgressIndicator()));
                  }
                  return s.hasProfile ? const HomeShell() : const OnboardingScreen();
                },
              ),
      ),
    );
  }
}
