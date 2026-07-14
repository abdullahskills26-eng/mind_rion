import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/router.dart';
import 'app/theme.dart';
import 'models/models.dart';
import 'providers/auth_provider.dart';
import 'providers/data_providers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: MindrionApp()));
}

class MindrionApp extends ConsumerWidget {
  const MindrionApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final mode = ref.watch(themeModeProvider);

    // The app takes its accent from whoever is signed in — violet for a student,
    // teal for a teacher, amber for a parent — so you always know which of the
    // three Mindrions you are looking at. Both brightnesses are built from the
    // same seed, so dark mode is not a second design, it is the same one.
    final role = ref.watch(currentUserProvider)?.role ?? Role.student;

    return MaterialApp.router(
      title: 'Mindrion',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(role.wire),
      darkTheme: AppTheme.dark(role.wire),
      themeMode: mode,
      routerConfig: router,
    );
  }
}
