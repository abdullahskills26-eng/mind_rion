import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/auth_screen.dart';
import '../features/auth/splash_screen.dart';
import '../features/parent/parent_shell.dart';
import '../features/student/student_shell.dart';
import '../features/teacher/teacher_shell.dart';
import '../models/models.dart';
import '../providers/auth_provider.dart';

/// Role-guarded routing.
///
/// Two rules, enforced on every navigation:
///   1. Signed out  -> you can only reach /auth.
///   2. Signed in   -> you can only reach YOUR role's tree. A parent who types
///                     /teacher is redirected to /parent, not shown a broken
///                     screen and not left to discover a 403 from the API.
///
/// This is the client half of the guarantee. The server enforces the same thing
/// independently via `require_student` / `require_teacher` / `require_parent`,
/// because a client-side check protects the user experience, not the data.
final routerProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authProvider);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: _AuthListenable(ref),
    redirect: (context, state) {
      final path = state.matchedLocation;

      switch (auth) {
        case AuthRestoring():
          // Hold on the splash until we know who this is. Redirecting early is
          // what makes an app flash the login screen at an already-signed-in user.
          return path == '/' ? null : '/';

        case SignedOut():
          return path == '/auth' ? null : '/auth';

        case SignedIn(user: final user):
          final home = user.role.home;

          // Landing on the splash or the auth screen while signed in: go home.
          if (path == '/' || path == '/auth') return home;

          // In someone else's product: send them to their own.
          final allowed = path.startsWith(home);
          return allowed ? null : home;
      }
    },
    routes: [
      GoRoute(path: '/', builder: (_, __) => const SplashScreen()),
      GoRoute(path: '/auth', builder: (_, __) => const AuthScreen()),

      // Each role's tree is a shell with its own bottom navigation. They share
      // no screens — that is the point.
      GoRoute(
        path: '/student',
        builder: (_, __) => const StudentShell(),
        routes: studentRoutes,
      ),
      GoRoute(
        path: '/teacher',
        builder: (_, __) => const TeacherShell(),
        routes: teacherRoutes,
      ),
      GoRoute(
        path: '/parent',
        builder: (_, __) => const ParentShell(),
        routes: parentRoutes,
      ),
    ],
    errorBuilder: (context, state) => _RouteError(
      path: state.matchedLocation,
      onHome: () {
        final user = ref.read(currentUserProvider);
        context.go(user?.role.home ?? '/auth');
      },
    ),
  );
});

/// Bridges Riverpod's auth state into GoRouter's Listenable-based refresh.
class _AuthListenable extends ChangeNotifier {
  _AuthListenable(Ref ref) {
    ref.listen(authProvider, (_, __) => notifyListeners());
  }
}

class _RouteError extends StatelessWidget {
  const _RouteError({required this.path, required this.onHome});

  final String path;
  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.explore_off_outlined, size: 48),
              const SizedBox(height: 16),
              Text('No screen at $path',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 20),
              FilledButton(onPressed: onHome, child: const Text('Back to safety')),
            ],
          ),
        ),
      ),
    );
  }
}

/// A theme that follows the signed-in role, so the whole app is tinted by who
/// you are the moment you sign in.
final themeProvider = Provider((ref) {
  final role = ref.watch(currentUserProvider)?.role ?? Role.student;
  return role;
});
