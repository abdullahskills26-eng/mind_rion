import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/models.dart';
import 'assessment_screen.dart';
import 'assignment_screen.dart';
import 'classes_screen.dart';
import 'student_home.dart';
import 'student_widgets.dart';
import 'study_planner_screen.dart';
import 'topic_screen.dart';
import 'tutor_screen.dart';

/// The student product.
///
/// Five tabs, in the order a student actually needs them: what is due (Home),
/// where it comes from (Classes), what the AI thinks of how they learn (Assess),
/// what to do with tonight (Plan), and someone to ask (Tutor).
///
/// An IndexedStack rather than a swapped child, so a half-answered assessment
/// or a half-typed assignment survives a stray tab tap. Losing an in-progress
/// adaptive assessment to a mis-tap would be unforgivable.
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
          ClassesScreen(),
          AssessmentScreen(),
          StudyPlannerScreen(),
          TutorScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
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
            icon: Icon(Icons.class_outlined),
            selectedIcon: Icon(Icons.class_rounded),
            label: 'Classes',
          ),
          NavigationDestination(
            icon: Icon(Icons.psychology_outlined),
            selectedIcon: Icon(Icons.psychology_rounded),
            label: 'Assess',
          ),
          NavigationDestination(
            icon: Icon(Icons.event_note_outlined),
            selectedIcon: Icon(Icons.event_note_rounded),
            label: 'Plan',
          ),
          NavigationDestination(
            icon: Icon(Icons.forum_outlined),
            selectedIcon: Icon(Icons.forum_rounded),
            label: 'Tutor',
          ),
        ],
      ),
    );
  }
}

/// Everything under `/student` that is pushed rather than switched to. The
/// router mounts these as children of the shell route, so the guard that keeps a
/// teacher out of the student product covers them for free.
final List<RouteBase> studentRoutes = <RouteBase>[
  GoRoute(
    path: 'classes/:classId/topics',
    builder: (context, state) => ClassTopicsScreen(
      classId: state.pathParameters['classId'] ?? '',
    ),
  ),
  GoRoute(
    path: 'topics/:topicId',
    builder: (context, state) => TopicScreen(
      topicId: state.pathParameters['topicId'] ?? '',
      classId: state.uri.queryParameters['classId'],
      topic: state.extra is Topic ? state.extra as Topic : null,
    ),
  ),
  GoRoute(
    path: 'assignments/:assignmentId',
    builder: (context, state) => AssignmentScreen(
      assignmentId: state.pathParameters['assignmentId'] ?? '',
    ),
  ),
];
