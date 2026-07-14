import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'child_detail_screen.dart';
import 'link_child_screen.dart';
import 'parent_home.dart';
import 'parent_widgets.dart';

/// Everything under `/parent`. Mounted as children of the shell route, so the
/// guard that keeps a teacher out of the parent product covers them for free.
final List<RouteBase> parentRoutes = <RouteBase>[
  GoRoute(
    path: 'children/:studentId',
    builder: (context, state) => ChildDetailScreen(
      studentId: state.pathParameters['studentId'] ?? '',
    ),
  ),
  GoRoute(
    path: 'link',
    builder: (_, __) => const LinkChildScreen(),
  ),
];

/// The parent product.
///
/// Two tabs, and that is the whole app: the children you are linked to, and
/// you. There is no marks tab, no ranking tab and no league table, because a
/// parent's question is not "what did they score" — it is "how are they doing,
/// and what can I do about it".
class ParentShell extends ConsumerStatefulWidget {
  const ParentShell({super.key});

  @override
  ConsumerState<ParentShell> createState() => _ParentShellState();
}

class _ParentShellState extends ConsumerState<ParentShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack, so a scroll position survives a trip to the Profile tab.
      body: IndexedStack(
        index: _index,
        children: const [
          ParentHome(),
          _ProfileTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.family_restroom_outlined),
            selectedIcon: Icon(Icons.family_restroom_rounded),
            label: 'Children',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Profile
// ---------------------------------------------------------------------------

class _ProfileTab extends ConsumerWidget {
  const _ProfileTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final user = ref.watch(currentUserProvider);
    final mode = ref.watch(themeModeProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
        children: [
          Reveal(
            child: Panel(
              padding: const EdgeInsets.all(22),
              child: Row(
                children: [
                  ChildAvatar(user?.initials ?? '?', size: 58),
                  Gap.l,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.name.isNotEmpty == true ? user!.name : 'Parent',
                          style: t.textTheme.titleLarge,
                        ),
                        if (user != null && user.email.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            user.email,
                            style: t.textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                        Gap.s,
                        const Pill('Parent', icon: Icons.family_restroom_rounded),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Gap.xxl,

          // The contract, stated plainly rather than buried in fine print. A
          // parent who knows they will never be handed a rank stops asking their
          // child where they came in the class.
          Reveal(
            index: 1,
            child: Panel(
              filled: true,
              padding: const EdgeInsets.all(22),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.shield_outlined, size: 20, color: scheme.primary),
                  Gap.m,
                  Expanded(
                    child: Text(
                      'Mindrion shows you growth and guidance — what your child is '
                      'learning well, what they are finding hard, and one thing you '
                      'can do to help. It will never show you a scoreboard, and it '
                      'will never rank your child against another child.',
                      style: t.textTheme.bodyMedium?.copyWith(height: 1.6),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Gap.xxl,

          const SectionHeader(
            'Appearance',
            subtitle: 'Follow your phone, or pick one and stay there.',
          ),
          Reveal(
            index: 2,
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_rounded, size: 17),
                    label: Text('Light'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_rounded, size: 17),
                    label: Text('System'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_rounded, size: 17),
                    label: Text('Dark'),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: (selection) =>
                    ref.read(themeModeProvider.notifier).set(selection.first),
              ),
            ),
          ),
          Gap.xxl,

          Reveal(
            index: 3,
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => context.push('/parent/link'),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: const Text('Link a child'),
              ),
            ),
          ),
          Gap.m,
          Reveal(
            index: 4,
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => ref.read(authProvider.notifier).signOut(),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Sign out'),
                style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
