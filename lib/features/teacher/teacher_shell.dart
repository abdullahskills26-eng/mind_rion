import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'assignment_editor_screen.dart';
import 'class_detail_screen.dart';
import 'class_report_screen.dart';
import 'submissions_screen.dart';
import 'teacher_home.dart';
import 'teacher_widgets.dart';
import 'topic_editor_screen.dart';

/// The teacher product.
///
/// Two rooms, because a teacher only has two: the classes they teach, and
/// themselves. Everything else — a topic, an assignment, a pile of submissions,
/// Gemma's read of the class — is reached *from* a class, so it is pushed rather
/// than tabbed.
///
/// The tabs are an IndexedStack: a scroll position in a long class list should
/// survive a trip to Profile and back.
class TeacherShell extends ConsumerStatefulWidget {
  const TeacherShell({super.key});

  @override
  ConsumerState<TeacherShell> createState() => _TeacherShellState();
}

class _TeacherShellState extends ConsumerState<TeacherShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          TeacherHome(),
          _ProfileTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.groups_2_outlined),
            selectedIcon: Icon(Icons.groups_2_rounded),
            label: 'Classes',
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
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          Reveal(
            child: Panel(
              child: Row(
                children: [
                  InitialsAvatar(user?.initials ?? '?', size: 52),
                  Gap.l,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.name.isNotEmpty == true ? user!.name : 'Teacher',
                          style: t.textTheme.titleLarge,
                        ),
                        if (user != null && user.email.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            user.email,
                            style: t.textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                        if (user?.school?.isNotEmpty == true) ...[
                          const SizedBox(height: 2),
                          Text(
                            user!.school!,
                            style: t.textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Pill('Teacher', icon: Icons.school_rounded),
                ],
              ),
            ),
          ),
          Gap.xl,

          const SectionHeader(
            'Appearance',
            subtitle: 'Follow the system, or pin it.',
          ),
          Reveal(
            index: 1,
            child: Panel(
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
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
                  showSelectedIcon: false,
                  onSelectionChanged: (selection) =>
                      ref.read(themeModeProvider.notifier).set(selection.first),
                ),
              ),
            ),
          ),
          Gap.xl,

          const SectionHeader(
            'How Mindrion helps you',
            subtitle: 'What the AI does, and what it never does.',
          ),
          Reveal(
            index: 2,
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Promise(
                    icon: Icons.auto_awesome_rounded,
                    color: scheme.primary,
                    text: 'Gemma grades every submission the moment it lands, '
                        'and says why — not just what.',
                  ),
                  _Promise(
                    icon: Icons.psychology_alt_rounded,
                    color: scheme.primary,
                    text: 'The class report names the wrong idea a student is '
                        'holding, so you can teach against it.',
                  ),
                  _Promise(
                    icon: Icons.shield_moon_rounded,
                    color: scheme.onSurfaceVariant,
                    text: 'Nothing on these screens is invented. If the AI '
                        'cannot answer, Mindrion says so rather than guessing.',
                  ),
                ],
              ),
            ),
          ),
          Gap.xl,

          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => ref.read(authProvider.notifier).signOut(),
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('Sign out'),
              style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
            ),
          ),
        ],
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
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 16, color: color),
          ),
          Gap.m,
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Routes
// ---------------------------------------------------------------------------

/// Everything under `/teacher`. Mounted by the router as children of the shell
/// route, so the guard that keeps a student out of the teacher product covers
/// every screen below for free.
///
/// `topics/new` is declared before `topics/:topicId` — otherwise the literal
/// "new" would be swallowed as a topic id.
final List<RouteBase> teacherRoutes = <RouteBase>[
  GoRoute(
    path: 'classes/:classId/topics/new',
    builder: (context, state) => TopicEditorScreen(
      classId: state.pathParameters['classId'] ?? '',
    ),
  ),
  GoRoute(
    path: 'classes/:classId/topics/:topicId',
    builder: (context, state) => TopicEditorScreen(
      classId: state.pathParameters['classId'] ?? '',
      topicId: state.pathParameters['topicId'],
    ),
  ),
  GoRoute(
    path: 'classes/:classId/assignments/new',
    builder: (context, state) => AssignmentEditorScreen(
      classId: state.pathParameters['classId'] ?? '',
    ),
  ),
  GoRoute(
    path: 'classes/:classId/report',
    builder: (context, state) => ClassReportScreen(
      classId: state.pathParameters['classId'] ?? '',
    ),
  ),
  GoRoute(
    path: 'classes/:classId',
    builder: (context, state) => ClassDetailScreen(
      classId: state.pathParameters['classId'] ?? '',
    ),
  ),
  GoRoute(
    path: 'assignments/:assignmentId/submissions',
    builder: (context, state) => SubmissionsScreen(
      assignmentId: state.pathParameters['assignmentId'] ?? '',
    ),
  ),
];
