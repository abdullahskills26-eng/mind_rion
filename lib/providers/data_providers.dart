import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/ai_service.dart';
import '../core/api_client.dart';
import '../models/models.dart';

/// Every server call the three products make.
///
/// Screens depend on the providers below, never on ApiClient directly. Anything
/// AI-powered goes through [AIService] — see `core/ai_service.dart`.
final _api = ApiClient.instance;
final ai = AIService.instance;

Map<String, dynamic> _map(dynamic v) => Map<String, dynamic>.from(v as Map);
List<Map<String, dynamic>> _list(dynamic v) => (v as List? ?? [])
    .whereType<Map>()
    .map((e) => Map<String, dynamic>.from(e))
    .toList();

// ===========================================================================
// Theme mode — the dark/light switch, persisted
// ===========================================================================

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier() : super(ThemeMode.system) {
    _restore();
  }

  static const _key = 'mindrion.theme_mode';

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    state = switch (prefs.getString(_key)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, mode.name);
  }

  Future<void> toggle() => set(
        state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
      );
}

final themeModeProvider =
    StateNotifierProvider<ThemeModeNotifier, ThemeMode>((_) => ThemeModeNotifier());

// ===========================================================================
// Student
// ===========================================================================

final studentDashboardProvider = FutureProvider<StudentDashboard>((ref) async {
  return StudentDashboard.fromJson(_map(await _api.get('/student/dashboard')));
});

final studentClassesProvider = FutureProvider<List<StudentClass>>((ref) async {
  return _list(await _api.get('/student/classes'))
      .map(StudentClass.fromJson)
      .toList();
});

final classTopicsProvider =
    FutureProvider.family<List<Topic>, String>((ref, classId) async {
  return _list(await _api.get('/student/classes/$classId/topics'))
      .map(Topic.fromJson)
      .toList();
});

final studentAssignmentsProvider = FutureProvider<List<Assignment>>((ref) async {
  return _list(await _api.get('/student/assignments'))
      .map(Assignment.fromJson)
      .toList();
});

final assignmentDetailProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, id) async {
  return _map(await _api.get('/student/assignments/$id'));
});

final studentSubmissionsProvider = FutureProvider<List<Submission>>((ref) async {
  return _list(await _api.get('/student/submissions'))
      .map(Submission.fromJson)
      .toList();
});

final assessmentHistoryProvider =
    FutureProvider<List<AssessmentSummary>>((ref) => ai.assessmentHistory());

final latestStudyPlanProvider =
    FutureProvider<StudyPlan?>((ref) => ai.latestStudyPlan());

final chatHistoryProvider =
    FutureProvider<List<ChatMessage>>((ref) => ai.chatHistory());

class StudentActions {
  const StudentActions(this.ref);
  final Ref ref;

  Future<StudentClass> joinClass(String code) async {
    final json =
        await _api.post('/student/classes/join', body: {'join_code': code});
    ref
      ..invalidate(studentDashboardProvider)
      ..invalidate(studentClassesProvider)
      ..invalidate(studentAssignmentsProvider);
    return StudentClass.fromJson(_map(json));
  }

  Future<void> leaveClass(String classId) async {
    await _api.delete('/student/classes/$classId');
    ref
      ..invalidate(studentDashboardProvider)
      ..invalidate(studentClassesProvider)
      ..invalidate(studentAssignmentsProvider);
  }

  /// Submit an answer. Gemma grades it before this returns. Everything the
  /// score feeds into is invalidated so the UI cannot show a stale figure.
  Future<Submission> submit(String assignmentId, String answer) async {
    final result = await ai.submitAssignment(assignmentId, answer);
    ref
      ..invalidate(studentDashboardProvider)
      ..invalidate(studentAssignmentsProvider)
      ..invalidate(studentSubmissionsProvider)
      ..invalidate(assignmentDetailProvider(assignmentId));
    return result;
  }

  Future<StudyPlan> createPlan({
    required List<String> subjects,
    List<String> weakSubjects = const [],
    double dailyHours = 2,
    DateTime? examDate,
    String? goals,
  }) async {
    final plan = await ai.createStudyPlan(
      subjects: subjects,
      weakSubjects: weakSubjects,
      dailyHours: dailyHours,
      examDate: examDate,
      goals: goals,
    );
    ref.invalidate(latestStudyPlanProvider);
    return plan;
  }

  Future<void> refreshAfterAssessment() async {
    ref
      ..invalidate(studentDashboardProvider)
      ..invalidate(assessmentHistoryProvider);
  }
}

final studentActionsProvider = Provider(StudentActions.new);

// ===========================================================================
// Teacher
// ===========================================================================

final teacherDashboardProvider = FutureProvider<TeacherDashboard>((ref) async {
  return TeacherDashboard.fromJson(_map(await _api.get('/teacher/dashboard')));
});

final teacherClassProvider =
    FutureProvider.family<SchoolClass, String>((ref, classId) async {
  return SchoolClass.fromJson(_map(await _api.get('/teacher/classes/$classId')));
});

final teacherTopicsProvider =
    FutureProvider.family<List<Topic>, String>((ref, classId) async {
  return _list(await _api.get('/teacher/classes/$classId/topics'))
      .map(Topic.fromJson)
      .toList();
});

final teacherAssignmentsProvider =
    FutureProvider.family<List<Assignment>, String>((ref, classId) async {
  return _list(await _api.get('/teacher/classes/$classId/assignments'))
      .map(Assignment.fromJson)
      .toList();
});

final classStudentsProvider =
    FutureProvider.family<List<ClassMember>, String>((ref, classId) async {
  return _list(await _api.get('/teacher/classes/$classId/students'))
      .map(ClassMember.fromJson)
      .toList();
});

final assignmentSubmissionsProvider =
    FutureProvider.family<List<Submission>, String>((ref, assignmentId) async {
  return _list(await _api.get('/teacher/assignments/$assignmentId/submissions'))
      .map(Submission.fromJson)
      .toList();
});

/// The last report Gemma wrote for this class. Null when none exists yet — that
/// is an empty state, not an error.
final classReportProvider =
    FutureProvider.family<ClassReport?, String>((ref, classId) {
  return ai.latestClassReport(classId);
});

final teacherStudentProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, studentId) async {
  return _map(await _api.get('/teacher/students/$studentId'));
});

class TeacherActions {
  const TeacherActions(this.ref);
  final Ref ref;

  void _refreshDash() => ref.invalidate(teacherDashboardProvider);

  Future<SchoolClass> createClass({
    required String name,
    required String subject,
    String? description,
    String? gradeLevel,
  }) async {
    final json = await _api.post('/teacher/classes', body: {
      'name': name,
      'subject': subject,
      if (description?.trim().isNotEmpty == true) 'description': description,
      if (gradeLevel?.trim().isNotEmpty == true) 'grade_level': gradeLevel,
    });
    _refreshDash();
    return SchoolClass.fromJson(_map(json));
  }

  Future<SchoolClass> updateClass(
    String classId, {
    String? name,
    String? subject,
    String? description,
    String? gradeLevel,
  }) async {
    final json = await _api.patch('/teacher/classes/$classId', body: {
      if (name != null) 'name': name,
      if (subject != null) 'subject': subject,
      if (description != null) 'description': description,
      if (gradeLevel != null) 'grade_level': gradeLevel,
    });
    _refreshDash();
    ref.invalidate(teacherClassProvider(classId));
    return SchoolClass.fromJson(_map(json));
  }

  Future<void> deleteClass(String classId) async {
    await _api.delete('/teacher/classes/$classId');
    _refreshDash();
  }

  // ---- Topics ----

  Future<Topic> createTopic(
    String classId, {
    required String title,
    String content = '',
    String? resourceUrl,
  }) async {
    final json = await _api.post('/teacher/classes/$classId/topics', body: {
      'title': title,
      'content': content,
      if (resourceUrl?.trim().isNotEmpty == true) 'resource_url': resourceUrl,
    });
    ref.invalidate(teacherTopicsProvider(classId));
    _refreshDash();
    return Topic.fromJson(_map(json));
  }

  Future<Topic> updateTopic(
    String topicId,
    String classId, {
    String? title,
    String? content,
    String? resourceUrl,
  }) async {
    final json = await _api.patch('/teacher/topics/$topicId', body: {
      if (title != null) 'title': title,
      if (content != null) 'content': content,
      if (resourceUrl != null) 'resource_url': resourceUrl,
    });
    ref.invalidate(teacherTopicsProvider(classId));
    return Topic.fromJson(_map(json));
  }

  Future<void> deleteTopic(String topicId, String classId) async {
    await _api.delete('/teacher/topics/$topicId');
    ref.invalidate(teacherTopicsProvider(classId));
    _refreshDash();
  }

  // ---- Assignments ----

  Future<Assignment> createAssignment(
    String classId, {
    required String title,
    String instructions = '',
    String? topicId,
    DateTime? dueAt,
    int maxPoints = 100,
  }) async {
    final json = await _api.post('/teacher/classes/$classId/assignments', body: {
      'title': title,
      'instructions': instructions,
      'max_points': maxPoints,
      if (topicId != null) 'topic_id': topicId,
      if (dueAt != null) 'due_at': dueAt.toUtc().toIso8601String(),
    });
    ref.invalidate(teacherAssignmentsProvider(classId));
    _refreshDash();
    return Assignment.fromJson(_map(json));
  }

  Future<Assignment> updateAssignment(
    String assignmentId,
    String classId, {
    String? title,
    String? instructions,
    DateTime? dueAt,
    int? maxPoints,
  }) async {
    final json = await _api.patch('/teacher/assignments/$assignmentId', body: {
      if (title != null) 'title': title,
      if (instructions != null) 'instructions': instructions,
      if (dueAt != null) 'due_at': dueAt.toUtc().toIso8601String(),
      if (maxPoints != null) 'max_points': maxPoints,
    });
    ref.invalidate(teacherAssignmentsProvider(classId));
    return Assignment.fromJson(_map(json));
  }

  Future<void> deleteAssignment(String assignmentId, String classId) async {
    await _api.delete('/teacher/assignments/$assignmentId');
    ref.invalidate(teacherAssignmentsProvider(classId));
    _refreshDash();
  }

  /// Ask Gemma to read every submission and say who is weak, in what, and why.
  Future<ClassReport> generateReport(String classId) async {
    final report = await ai.generateClassReport(classId);
    ref.invalidate(classReportProvider(classId));
    return report;
  }
}

final teacherActionsProvider = Provider(TeacherActions.new);

// ===========================================================================
// Parent
// ===========================================================================

final childrenProvider = FutureProvider<List<Child>>((ref) async {
  return _list(await _api.get('/parent/children')).map(Child.fromJson).toList();
});

final childProgressProvider =
    FutureProvider.family<ChildProgress, String>((ref, studentId) async {
  return ChildProgress.fromJson(
      _map(await _api.get('/parent/children/$studentId/progress')));
});

/// Gemma's last summary for this child. Null when none exists yet.
final parentSummaryProvider =
    FutureProvider.family<ParentSummary?, ({String studentId, String period})>(
        (ref, args) {
  return ai.latestParentSummary(args.studentId, period: args.period);
});

class ParentActions {
  const ParentActions(this.ref);
  final Ref ref;

  Future<Child> linkChild(String email, {String relationship = 'parent'}) async {
    final json = await _api.post('/parent/children', body: {
      'student_email': email.trim(),
      'relationship': relationship,
    });
    ref.invalidate(childrenProvider);
    return Child.fromJson(_map(json));
  }

  Future<void> unlink(String studentId) async {
    await _api.delete('/parent/children/$studentId');
    ref.invalidate(childrenProvider);
  }

  /// Gemma turns the child's performance into plain language and one thing to
  /// do at home this week.
  Future<ParentSummary> generateSummary(
    String studentId, {
    String period = 'week',
  }) async {
    final summary = await ai.generateParentSummary(studentId, period: period);
    ref.invalidate(parentSummaryProvider((studentId: studentId, period: period)));
    return summary;
  }
}

final parentActionsProvider = Provider(ParentActions.new);
