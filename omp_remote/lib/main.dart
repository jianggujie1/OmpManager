import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme.dart';
import 'features/home/dashboard_screen.dart';
import 'providers/bridge_providers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: OmpRemoteApp()));
}

class OmpRemoteApp extends ConsumerStatefulWidget {
  const OmpRemoteApp({super.key});

  @override
  ConsumerState<OmpRemoteApp> createState() => _OmpRemoteAppState();
}

class _OmpRemoteAppState extends ConsumerState<OmpRemoteApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Immediately check WebSocket health and replay missed events when returning to foreground.
      ref.read(wsControllerProvider.notifier).ensureConnected();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OMP Remote',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: const DashboardScreen(),
    );
  }
}
