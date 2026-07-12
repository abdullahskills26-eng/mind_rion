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

/// The parent product's routes, hung off `/parent` by the router.
final List<RouteBase> parentRoutes = [
  GoRoute(
    path: 'children/:studentId',
    builder: (context, state) => ChildDetailScreen(
      studentId: state.pathParameters['studentId'] ?? '',
    ),
  ),
  GoRoute(
    path: 'link',
    builder: (context, state) => const LinkChildScreen(),
  ),
];

/// The narrowest of the three shells, deliberately.
///
/// A parent gets growth, wellbeing, and one thing to do this week. There is no
/// tab here for marks, because there is no marks screen to put in it.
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
      body: IndexedStack(
        index: _index,
        children: const [
          ParentHome(),
          _WellbeingTab(),
          _SettingsTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.family_restroom_outlined),
            selectedIcon: Icon(Icons.family_restroom_rounded),
            label: 'Children',
          ),
          NavigationDestination(
            icon: Icon(Icons.favorite_outline_rounded),
            selectedIcon: Icon(Icons.favorite_rounded),
            label: 'Wellbeing',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'You',
          ),
        ],
      ),
    );
  }
}

/// Wellbeing for every child in one place — the burnout detector, given a room
/// of its own rather than being buried in a report.
class _WellbeingTab extends ConsumerWidget {
  const _WellbeingTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final children = ref.watch(childrenProvider);

    Future<void> refresh() async {
      ref.invalidate(childrenProvider);
      for (final child in children.valueOrNull ?? const []) {
        ref.invalidate(childWellbeingProvider(child.id));
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Wellbeing')),
      body: children.when(
        loading: () => const Loading(),
        error: (error, _) => PullToRefresh(
          onRefresh: refresh,
          child: ErrorState(error: error, onRetry: refresh),
        ),
        data: (list) => PullToRefresh(
          onRefresh: refresh,
          child: list.isEmpty
              ? EmptyState(
                  icon: Icons.favorite_outline_rounded,
                  title: 'Nobody to check in on yet',
                  message:
                      'Once you link a child, Mindrion watches for the signals '
                      'of burnout — late-night cramming, a run of frustration, '
                      'effort going up while results go down — and tells you '
                      'here, before it becomes a problem.',
                  action: ElevatedButton.icon(
                    onPressed: () => context.push('/parent/link'),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                    label: const Text('Link a child'),
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'How they are holding up',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      Gap.s,
                      Text(
                        'Not how they are performing. How they are coping.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      Gap.xl,
                      for (final child in list) ...[
                        ChildWellbeingTile(child: child),
                        Gap.xl,
                      ],
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _SettingsTab extends ConsumerWidget {
  const _SettingsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('You')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Panel(
              child: Row(
                children: [
                  ChildAvatar(user?.initials ?? '?'),
                  Gap.l,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(user?.name ?? 'Parent', style: text.titleLarge),
                        if (user != null && user.email.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(user.email, style: text.bodySmall),
                        ],
                      ],
                    ),
                  ),
                  const Pill('Parent', color: AppTheme.parent),
                ],
              ),
            ),
            Gap.xl,

            // Stating this plainly is part of the product, not fine print. A
            // parent who knows they will never be handed a mark stops asking
            // their child for one.
            const SectionHeader(
              'What you see, and what you do not',
              subtitle: 'The same for every parent on Mindrion.',
            ),
            Panel(
              child: Column(
                children: const [
                  _Promise(
                    icon: Icons.trending_up_rounded,
                    color: AppTheme.good,
                    text: 'You see growth: what is improving, and by how much.',
                  ),
                  _Promise(
                    icon: Icons.favorite_rounded,
                    color: AppTheme.good,
                    text: 'You see wellbeing, and one concrete way to help.',
                  ),
                  _Promise(
                    icon: Icons.block_rounded,
                    color: AppTheme.inkFaint,
                    text: 'You do not see marks, grades or percentages.',
                  ),
                  _Promise(
                    icon: Icons.block_rounded,
                    color: AppTheme.inkFaint,
                    text: 'You do not see their individual quiz answers.',
                  ),
                  _Promise(
                    icon: Icons.block_rounded,
                    color: AppTheme.inkFaint,
                    text: 'You never see them ranked against another child.',
                  ),
                ],
              ),
            ),
            Gap.xl,
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => context.push('/parent/link'),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: const Text('Link a child'),
              ),
            ),
            Gap.m,
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => ref.read(authProvider.notifier).signOut(),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Sign out'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.critical,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Promise extends StatelessWidget {
  const _Promise({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          Gap.m,
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
