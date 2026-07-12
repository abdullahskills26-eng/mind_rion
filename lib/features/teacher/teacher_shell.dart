import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'class_detail_screen.dart';
import 'lesson_plan_screen.dart';
import 'student_detail_screen.dart';
import 'teacher_home.dart';

/// The teacher product.
///
/// Three tabs, in the order a teacher actually thinks: WHO am I teaching
/// (classes), WHAT went wrong (insights), and WHAT DO I DO TOMORROW (lesson
/// plans). An IndexedStack keeps each tab's scroll position, because a teacher
/// hopping between the heatmap and a plan should not lose their place.
class TeacherShell extends ConsumerStatefulWidget {
  const TeacherShell({super.key});

  @override
  ConsumerState<TeacherShell> createState() => _TeacherShellState();
}

class _TeacherShellState extends ConsumerState<TeacherShell> {
  int _index = 0;

  void _select(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          TeacherHome(onOpenInsights: () => _select(1)),
          const TeacherInsights(),
          const LessonPlanScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _select,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.groups_2_outlined),
            selectedIcon: Icon(Icons.groups_2_rounded),
            label: 'Classes',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights_rounded),
            label: 'Insights',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book_rounded),
            label: 'Lesson Plans',
          ),
        ],
      ),
    );
  }
}

/// Everything under `/teacher`. The router mounts these as children of the
/// shell route, so the guard that keeps a parent out of the teacher product
/// covers them for free.
final List<RouteBase> teacherRoutes = [
  GoRoute(
    path: 'classes/:classId',
    builder: (context, state) => ClassDetailScreen(
      classId: state.pathParameters['classId'] ?? '',
    ),
  ),
  GoRoute(
    path: 'students/:studentId',
    builder: (context, state) => StudentDetailScreen(
      studentId: state.pathParameters['studentId'] ?? '',
    ),
  ),
];
