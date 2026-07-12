import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import 'coach_screen.dart';
import 'dna_screen.dart';
import 'exam_screen.dart';
import 'notes_screen.dart';
import 'student_home.dart';
import 'student_widgets.dart';
import 'timeline_screen.dart';

/// The student product.
///
/// Five surfaces, one twin: what to do today (Home), what the twin believes
/// about you (Twin), what it will ask you (Exam), what it would have you do with
/// the next hour (Coach), and what it has watched you learn and forget (Timeline).
///
/// The tabs are an IndexedStack rather than a swapped child, so a half-finished
/// exam survives a trip to the Coach and back — losing an in-progress paper to a
/// stray tab tap would be unforgivable.
class StudentShell extends ConsumerWidget {
  const StudentShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(studentTabProvider);

    return Scaffold(
      body: IndexedStack(
        index: index,
        children: const [
          StudentHome(),
          DnaScreen(),
          ExamScreen(),
          CoachScreen(),
          TimelineScreen(),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppTheme.hairline)),
        ),
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) =>
              ref.read(studentTabProvider.notifier).state = i,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.today_outlined),
              selectedIcon: Icon(Icons.today_rounded),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.hub_outlined),
              selectedIcon: Icon(Icons.hub_rounded),
              label: 'Twin',
            ),
            NavigationDestination(
              icon: Icon(Icons.assignment_outlined),
              selectedIcon: Icon(Icons.assignment_rounded),
              label: 'Exam',
            ),
            NavigationDestination(
              icon: Icon(Icons.bolt_outlined),
              selectedIcon: Icon(Icons.bolt_rounded),
              label: 'Coach',
            ),
            NavigationDestination(
              icon: Icon(Icons.timeline_outlined),
              selectedIcon: Icon(Icons.timeline_rounded),
              label: 'Timeline',
            ),
          ],
        ),
      ),
    );
  }
}

/// Detail pages that sit outside the tab bar. Pushed, not switched — they are
/// destinations you come back from, not places you live in.
final List<RouteBase> studentRoutes = <RouteBase>[
  GoRoute(
    path: 'notes',
    builder: (_, __) => const NotesScreen(),
  ),
];
