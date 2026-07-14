import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../models/coach_models.dart';
import '../models/models.dart';

/// Every server call the three products make, in one place.
///
/// Screens depend on the providers below, never on ApiClient directly — which is
/// what keeps a teacher screen from being able to call a parent endpoint by
/// accident, and makes every list refreshable with `ref.invalidate`.
final _api = ApiClient.instance;

Map<String, dynamic> _map(dynamic v) => Map<String, dynamic>.from(v as Map);
List<Map<String, dynamic>> _list(dynamic v) => (v as List? ?? [])
    .whereType<Map>()
    .map((e) => Map<String, dynamic>.from(e))
    .toList();

// ===========================================================================
// Student
// ===========================================================================

class StudentDashboard {
  const StudentDashboard({
    required this.dna,
    required this.forecasts,
    required this.misconceptions,
    required this.wellbeing,
    required this.snapshot,
    this.motivation = '',
    this.activePaperId,
  });

  final LearningDNA dna;
  final List<Forecast> forecasts;
  final List<Misconception> misconceptions;
  final Wellbeing wellbeing;
  final Map<String, dynamic> snapshot;
  final String motivation;
  final String? activePaperId;

  int get conceptsTracked => (snapshot['concepts_tracked'] as num?)?.toInt() ?? 0;
  int get conceptsMastered => (snapshot['concepts_mastered'] as num?)?.toInt() ?? 0;
  int get attempts => (snapshot['attempts_total'] as num?)?.toInt() ?? 0;
  int get minutesThisWeek =>
      (snapshot['minutes_last_7_days'] as num?)?.toInt() ?? 0;
  int get streak => (snapshot['study_streak_days'] as num?)?.toInt() ?? 0;
  double get averageAccuracy =>
      (snapshot['average_accuracy'] as num?)?.toDouble() ?? 0;

  List<Map<String, dynamic>> get weakConcepts => _list(snapshot['weak_concepts']);
  List<Map<String, dynamic>> get strongConcepts =>
      _list(snapshot['strong_concepts']);
  List<Map<String, dynamic>> get recentScores => _list(snapshot['recent_scores']);

  /// A brand-new student. The UI must say "we don't know you yet" rather than
  /// showing ten neutral 50% bars as if they were measurements.
  bool get isEmpty => attempts == 0 && conceptsTracked == 0;

  /// The single most urgent thing, or null if nothing is urgent.
  Forecast? get mostUrgent =>
      forecasts.where((f) => f.needsAttention).firstOrNull;

  factory StudentDashboard.fromJson(Map<String, dynamic> json) => StudentDashboard(
        dna: LearningDNA.fromJson(_map(json['dna'])),
        forecasts: _list(json['forecasts']).map(Forecast.fromJson).toList(),
        misconceptions:
            _list(json['misconceptions']).map(Misconception.fromJson).toList(),
        wellbeing: Wellbeing.fromJson(_map(json['wellbeing'])),
        snapshot: _map(json['snapshot']),
        motivation: json['motivation'] as String? ?? '',
        activePaperId: json['active_paper_id'] as String?,
      );
}

final studentDashboardProvider = FutureProvider<StudentDashboard>((ref) async {
  final json = await _api.get('/student/dashboard');
  return StudentDashboard.fromJson(_map(json));
});

final studentDnaProvider = FutureProvider<LearningDNA>((ref) async {
  final json = await _api.get('/student/dna');
  return LearningDNA.fromJson(_map(json));
});

final forecastsProvider = FutureProvider<List<Forecast>>((ref) async {
  final json = await _api.get('/student/forecasts');
  return _list(json).map(Forecast.fromJson).toList();
});

/// The Memory Timeline: learned → forgot → revised → mastered, with real dates.
final timelineProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  return _map(await _api.get('/student/timeline'));
});

final classesProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  return _list(await _api.get('/student/classes'));
});

/// Teacher-assigned assessments, discovered through the student's enrolments.
final assignedPapersProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  return _list(await _api.get('/student/papers/assigned'));
});

final notesProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  return _list(await _api.get('/student/notes'));
});

/// Actions a student takes. Not a provider — these mutate, then invalidate.
class StudentActions {
  const StudentActions(this.ref);
  final Ref ref;

  Future<Paper> generatePaper({
    String subject = 'Mixed',
    int questionCount = 8,
    String paperType = 'dream_exam',
  }) async {
    final json = await _api.post('/student/papers/generate', body: {
      'subject': subject,
      'question_count': questionCount,
      'paper_type': paperType,
    });
    return Paper.fromJson(_map(json));
  }

  Future<Paper> loadPaper(String paperId) async {
    return Paper.fromJson(_map(await _api.get('/student/papers/$paperId')));
  }

  /// The call that rebuilds the twin. Everything downstream is invalidated.
  Future<AttemptResult> submit(
    String paperId,
    List<int> answers, {
    int durationSeconds = 0,
  }) async {
    final json = await _api.post('/student/papers/$paperId/submit', body: {
      'answers': answers,
      'duration_seconds': durationSeconds,
    });

    ref
      ..invalidate(studentDashboardProvider)
      ..invalidate(studentDnaProvider)
      ..invalidate(forecastsProvider)
      ..invalidate(timelineProvider)
      ..invalidate(assignedPapersProvider);

    return AttemptResult.fromJson(_map(json));
  }

  Future<StudyPlan> plan(int availableMinutes) async {
    final json = await _api.post('/student/plan', body: {
      'available_minutes': availableMinutes,
    });
    return StudyPlan.fromJson(_map(json));
  }

  Future<void> logSession({
    required int actualMinutes,
    String? planId,
    String? subject,
    String? concept,
    String activity = 'study',
    int plannedMinutes = 0,
    int? selfRating,
  }) async {
    await _api.post('/student/sessions', body: {
      'actual_minutes': actualMinutes,
      'planned_minutes': plannedMinutes,
      'activity': activity,
      if (planId != null) 'plan_id': planId,
      if (subject != null) 'subject': subject,
      if (concept != null) 'concept': concept,
      if (selfRating != null) 'self_rating': selfRating,
    });
    ref.invalidate(studentDashboardProvider);
  }

  Future<Map<String, dynamic>> explain(String concept, {String subject = ''}) async {
    return _map(await _api.post('/student/explain',
        body: {'concept': concept, 'subject': subject}));
  }

  Future<Map<String, dynamic>> classroom(String topic, {int minutes = 10}) async {
    return _map(await _api.post('/student/classroom',
        body: {'topic': topic, 'minutes': minutes}));
  }

  Future<GradePrediction> predict({
    int daysUntilExam = 30,
    int dailyMinutes = 30,
  }) async {
    final json = await _api.post('/student/prediction', body: {
      'days_until_exam': daysUntilExam,
      'daily_minutes': dailyMinutes,
    });
    return GradePrediction.fromJson(_map(json));
  }

  Future<Map<String, dynamic>> uploadNote(File image, {String subject = 'General'}) async {
    final json = await _api.uploadImage(
      '/student/notes/upload',
      image,
      fields: {'subject': subject},
    );
    ref.invalidate(notesProvider);
    ref.invalidate(studentDashboardProvider);
    return _map(json);
  }

  Future<Map<String, dynamic>> joinClass(String code) async {
    final json = await _api.post('/student/classes/join', body: {'join_code': code});
    ref
      ..invalidate(classesProvider)
      ..invalidate(studentDashboardProvider)
      ..invalidate(assignedPapersProvider);
    return _map(json);
  }

  Future<void> leaveClass(String classId) async {
    await _api.delete('/student/classes/$classId');
    ref
      ..invalidate(classesProvider)
      ..invalidate(studentDashboardProvider)
      ..invalidate(assignedPapersProvider);
  }
}

final studentActionsProvider = Provider(StudentActions.new);

// ===========================================================================
// Teacher
// ===========================================================================

class TeacherDashboard {
  const TeacherDashboard({
    required this.classes,
    required this.totalStudents,
    required this.insights,
  });

  final List<SchoolClass> classes;
  final int totalStudents;

  /// The one or two things that change what the teacher does tomorrow.
  final Map<String, dynamic> insights;

  String get headline => insights['headline'] as String? ?? '';
  List<Map<String, dynamic>> get reteach => _list(insights['reteach']);
  List<Map<String, dynamic>> get groups => _list(insights['intervention_groups']);
  List<String> get doingWell =>
      (insights['doing_well'] as List?)?.map((e) => '$e').toList() ?? const [];

  bool get isEmpty => classes.isEmpty;

  factory TeacherDashboard.fromJson(Map<String, dynamic> json) => TeacherDashboard(
        classes: _list(json['classes']).map(SchoolClass.fromJson).toList(),
        totalStudents: (json['total_students'] as num?)?.toInt() ?? 0,
        insights: _map(json['insights']),
      );
}

class ClassDetail {
  const ClassDetail({
    required this.schoolClass,
    required this.heatmap,
    required this.roster,
    required this.insights,
  });

  final SchoolClass schoolClass;

  /// Sorted worst-first by the database, because the worst concept IS the news.
  final List<HeatmapRow> heatmap;
  final List<RosterEntry> roster;
  final Map<String, dynamic> insights;

  String get headline => insights['headline'] as String? ?? '';
  List<Map<String, dynamic>> get reteach => _list(insights['reteach']);
  List<Map<String, dynamic>> get groups => _list(insights['intervention_groups']);

  factory ClassDetail.fromJson(Map<String, dynamic> json) => ClassDetail(
        schoolClass: SchoolClass.fromJson(_map(json['class_info'])),
        heatmap: _list(json['heatmap']).map(HeatmapRow.fromJson).toList(),
        roster: _list(json['roster']).map(RosterEntry.fromJson).toList(),
        insights: _map(json['insights']),
      );
}

final teacherDashboardProvider = FutureProvider<TeacherDashboard>((ref) async {
  return TeacherDashboard.fromJson(_map(await _api.get('/teacher/dashboard')));
});

final classDetailProvider =
    FutureProvider.family<ClassDetail, String>((ref, classId) async {
  return ClassDetail.fromJson(_map(await _api.get('/teacher/classes/$classId')));
});

final studentDetailProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, studentId) async {
  return _map(await _api.get('/teacher/students/$studentId'));
});

final lessonPlansProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  return _list(await _api.get('/teacher/lesson-plans'));
});

class TeacherActions {
  const TeacherActions(this.ref);
  final Ref ref;

  Future<SchoolClass> createClass({
    required String name,
    required String subject,
    String? gradeLevel,
  }) async {
    final json = await _api.post('/teacher/classes', body: {
      'name': name,
      'subject': subject,
      if (gradeLevel != null && gradeLevel.isNotEmpty) 'grade_level': gradeLevel,
    });
    ref.invalidate(teacherDashboardProvider);
    return SchoolClass.fromJson(_map(json));
  }

  Future<void> archiveClass(String classId) async {
    await _api.delete('/teacher/classes/$classId');
    ref.invalidate(teacherDashboardProvider);
  }

  Future<Map<String, dynamic>> lessonPlan({
    required String topic,
    String? classId,
    int minutes = 40,
    String classLevel = 'secondary',
  }) async {
    final json = await _api.post('/teacher/lesson-plan', body: {
      'topic': topic,
      'minutes': minutes,
      'class_level': classLevel,
      if (classId != null) 'class_id': classId,
    });
    ref.invalidate(lessonPlansProvider);
    return _map(json);
  }

  Future<void> deleteLessonPlan(String planId) async {
    await _api.delete('/teacher/lesson-plans/$planId');
    ref.invalidate(lessonPlansProvider);
  }

  /// Generate a paper aimed at the CLASS's measured gaps, not the syllabus order.
  Future<Map<String, dynamic>> assignPaper({
    required String classId,
    String subject = 'Mixed',
    int questionCount = 10,
    String? title,
  }) async {
    final json = await _api.post('/teacher/papers/assign', body: {
      'class_id': classId,
      'subject': subject,
      'question_count': questionCount,
      'target_class_weaknesses': true,
      if (title != null && title.isNotEmpty) 'title': title,
    });
    ref.invalidate(classDetailProvider(classId));
    return _map(json);
  }

  /// Upload a teacher-authored assessment to a class.
  /// Questions contain text, options, correct_index, and optional topic/difficulty.
  Future<Map<String, dynamic>> uploadAssessment({
    required String classId,
    required String title,
    required String subject,
    required List<Map<String, dynamic>> questions,
    int timeLimitMinutes = 30,
    String? rationale,
  }) async {
    final json = await _api.post('/teacher/papers/upload', body: {
      'class_id': classId,
      'title': title,
      'subject': subject,
      'questions': questions,
      'time_limit_minutes': timeLimitMinutes,
      if (rationale != null && rationale.isNotEmpty) 'rationale': rationale,
    });
    ref.invalidate(classDetailProvider(classId));
    return _map(json);
  }
}

final teacherActionsProvider = Provider(TeacherActions.new);

// ===========================================================================
// Parent
// ===========================================================================

final childrenProvider = FutureProvider<List<Child>>((ref) async {
  return _list(await _api.get('/parent/children')).map(Child.fromJson).toList();
});

final childReportProvider =
    FutureProvider.family<ChildReport, String>((ref, studentId) async {
  return ChildReport.fromJson(_map(await _api.get('/parent/children/$studentId')));
});

final childGrowthProvider =
    FutureProvider.family<List<Map<String, dynamic>>, String>((ref, studentId) async {
  final json = _map(await _api.get('/parent/children/$studentId/growth'));
  return _list(json['history']);
});

final childWellbeingProvider =
    FutureProvider.family<Wellbeing, String>((ref, studentId) async {
  return Wellbeing.fromJson(
      _map(await _api.get('/parent/children/$studentId/wellbeing')));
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

  Future<ChildReport> generateReport(String studentId, {String period = 'week'}) async {
    final json = await _api.post('/parent/children/$studentId/report',
        body: {'period': period});
    ref.invalidate(childReportProvider(studentId));
    return ChildReport.fromJson(_map(json));
  }
}

final parentActionsProvider = Provider(ParentActions.new);

// ===========================================================================
// System — is Gemma actually up?
// ===========================================================================

// ===========================================================================
// Coach Module
// ===========================================================================

class CoachActions {
  const CoachActions(this.ref);
  final Ref ref;

  Future<CoachDashboardData> getDashboard() async {
    final json = await _api.get('/coach/dashboard');
    return CoachDashboardData.fromJson(_map(json));
  }

  Future<CoachChatData> chat(String message, {String? concept}) async {
    final json = await _api.post('/coach/chat', body: {
      'message': message,
      if (concept != null) 'concept': concept,
    });
    return CoachChatData.fromJson(_map(json));
  }

  Future<CoachLessonData> startLesson(String topic, {int minutes = 15}) async {
    final json = await _api.post('/coach/start-lesson', body: {
      'topic': topic,
      'minutes': minutes,
    });
    return CoachLessonData.fromJson(_map(json));
  }

  Future<CoachPracticeData> generatePractice(String concept, {String difficulty = 'auto', int count = 5}) async {
    final json = await _api.post('/coach/practice', body: {
      'concept': concept,
      'difficulty': difficulty,
      'count': count,
    });
    return CoachPracticeData.fromJson(_map(json));
  }

  Future<CoachFlashcardData> generateFlashcards(String concept, {int count = 5}) async {
    final json = await _api.post('/coach/flashcards', body: {
      'concept': concept,
      'count': count,
    });
    return CoachFlashcardData.fromJson(_map(json));
  }

  Future<CoachStudyPlanData> createStudyPlan({int days = 7, int minutesPerDay = 30}) async {
    final json = await _api.post('/coach/study-plan', body: {
      'days': days,
      'minutes_per_day': minutesPerDay,
    });
    return CoachStudyPlanData.fromJson(_map(json));
  }

  Future<CoachWhiteboardData> generateWhiteboard(String concept, {int steps = 5}) async {
    final json = await _api.post('/coach/whiteboard', body: {
      'concept': concept,
      'steps': steps,
    });
    return CoachWhiteboardData.fromJson(_map(json));
  }

  Future<Map<String, dynamic>> createDreamExam(List<String> concepts, {int count = 10, int minutes = 20}) async {
    return _map(await _api.post('/coach/dream-exam', body: {
      'concepts': concepts,
      'question_count': count,
      'minutes': minutes,
    }));
  }

  Future<List<CoachHistoryEntry>> getHistory({int limit = 20}) async {
    final json = await _api.get('/coach/history', query: {'limit': '$limit'});
    return (json as List).map((e) => CoachHistoryEntry.fromJson(_map(e))).toList();
  }
}

final coachActionsProvider = Provider(CoachActions.new);

final coachDashboardProvider = FutureProvider<CoachDashboardData>((ref) async {
  return ref.read(coachActionsProvider).getDashboard();
});

final modelHealthProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  return _map(await _api.get('/health/model'));
});
