import '../models/models.dart';
import 'api_client.dart';

/// AIService — the single gateway to Gemma 4 from the app.
///
/// Every AI feature in Mindrion goes through this class. Screens never call an
/// endpoint themselves, which means:
///
///   * "is the AI available?" is answered in one place
///   * a model failure produces one consistent, honest error everywhere
///   * nothing in the UI can quietly invent an AI response
///
/// [AIException] is thrown when Gemma is unreachable or not configured. Screens
/// catch it and say so. They must never substitute placeholder content — a
/// student being shown fabricated feedback on their own work is the single worst
/// thing this app could do.
class AIException implements Exception {
  AIException(this.message, {this.isConfigError = false});

  final String message;

  /// True when the cause is a missing OPENROUTER_API_KEY rather than a transient
  /// failure. The UI shows a setup hint instead of a "try again" button.
  final bool isConfigError;

  @override
  String toString() => message;
}

class AIService {
  AIService._();

  static final AIService instance = AIService._();

  final _api = ApiClient.instance;

  /// Anything the backend reports as 503 is Gemma being unavailable. Everything
  /// else is a normal API problem and is rethrown untouched.
  Never _rethrow(ApiException e) {
    if (e.statusCode == 503) {
      throw AIException(
        e.message,
        isConfigError: e.message.toLowerCase().contains('openrouter_api_key'),
      );
    }
    throw e;
  }

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on ApiException catch (e) {
      _rethrow(e);
    }
  }

  Map<String, dynamic> _map(dynamic v) => Map<String, dynamic>.from(v as Map);

  // =========================================================================
  // Student — assignment feedback
  // =========================================================================

  /// Submit an answer. Gemma reads it and grades it before this returns.
  ///
  /// Synchronous by design: a student told "come back later for your feedback"
  /// mostly never comes back.
  Future<Submission> submitAssignment(String assignmentId, String answer) =>
      _guard(() async {
        final json = await _api.post(
          '/student/assignments/$assignmentId/submit',
          body: {'content': answer},
        );
        return Submission.fromJson(_map(json));
      });

  // =========================================================================
  // Student — adaptive assessment
  // =========================================================================

  /// Begin an assessment. Gemma writes the first question.
  Future<AssessmentQuestion> startAssessment({
    String subject = 'General',
    int questionCount = 8,
  }) =>
      _guard(() async {
        final json = await _api.post('/student/assessment/start', body: {
          'subject': subject,
          'question_count': questionCount,
        });
        return AssessmentQuestion.fromJson(_map(json));
      });

  /// Answer a question. Gemma sees the result and writes the next one — which is
  /// what makes the assessment adaptive rather than a fixed paper.
  Future<AnswerResult> answerQuestion({
    required String assessmentId,
    required String itemId,
    required int answerIndex,
  }) =>
      _guard(() async {
        final json = await _api.post(
          '/student/assessment/$assessmentId/answer',
          body: {'item_id': itemId, 'answer_index': answerIndex},
        );
        return AnswerResult.fromJson(_map(json));
      });

  /// Gemma reads the whole run and writes the learning profile.
  Future<AssessmentResult> finishAssessment(String assessmentId) =>
      _guard(() async {
        final json =
            await _api.post('/student/assessment/$assessmentId/finish');
        return AssessmentResult.fromJson(_map(json));
      });

  Future<void> abandonAssessment(String assessmentId) =>
      _guard(() => _api.delete('/student/assessment/$assessmentId'));

  Future<List<AssessmentSummary>> assessmentHistory() => _guard(() async {
        final json = await _api.get('/student/assessment/history');
        return (json as List)
            .map((e) => AssessmentSummary.fromJson(_map(e)))
            .toList();
      });

  // =========================================================================
  // Student — study planner
  // =========================================================================

  Future<StudyPlan> createStudyPlan({
    required List<String> subjects,
    List<String> weakSubjects = const [],
    double dailyHours = 2,
    DateTime? examDate,
    String? goals,
  }) =>
      _guard(() async {
        final json = await _api.post('/student/study-plan', body: {
          'subjects': subjects,
          'weak_subjects': weakSubjects,
          'daily_hours': dailyHours,
          if (examDate != null)
            'exam_date':
                examDate.toIso8601String().split('T').first, // date, not datetime
          if (goals != null && goals.trim().isNotEmpty) 'goals': goals.trim(),
        });
        return StudyPlan.fromJson(_map(json));
      });

  /// The last plan generated. Does not call the model — free and instant.
  Future<StudyPlan?> latestStudyPlan() async {
    try {
      final json = await _api.get('/student/study-plan');
      return StudyPlan.fromJson(_map(json));
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null; // no plan yet, not an error
      _rethrow(e);
    }
  }

  Future<List<StudyPlan>> planHistory() => _guard(() async {
        final json = await _api.get('/student/study-plan/history');
        return (json as List).map((e) => StudyPlan.fromJson(_map(e))).toList();
      });

  // =========================================================================
  // Student — AI tutor
  // =========================================================================

  Future<List<ChatMessage>> chatHistory() => _guard(() async {
        final json = await _api.get('/student/chat');
        return (json as List).map((e) => ChatMessage.fromJson(_map(e))).toList();
      });

  /// Ask the tutor anything. It is given what the platform knows about the
  /// student, so it does not explain loops from scratch to someone who has been
  /// graded well on loops three times.
  Future<ChatMessage> ask(String message) => _guard(() async {
        final json = await _api.post('/student/chat', body: {'message': message});
        return ChatMessage.fromJson(_map(_map(json)['reply']));
      });

  Future<void> clearChat() => _guard(() => _api.delete('/student/chat'));

  // =========================================================================
  // Teacher — the class report
  // =========================================================================

  /// The last report generated. Does not call the model.
  Future<ClassReport?> latestClassReport(String classId) async {
    try {
      final json = await _api.get('/teacher/classes/$classId/report');
      return ClassReport.fromJson(_map(json));
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null; // never generated one, not an error
      _rethrow(e);
    }
  }

  /// Ask Gemma to read every submission in the class and brief the teacher:
  /// who is weak, in what, WHY, and what to do about it.
  Future<ClassReport> generateClassReport(String classId) => _guard(() async {
        final json = await _api.post('/teacher/classes/$classId/report');
        return ClassReport.fromJson(_map(json));
      });

  // =========================================================================
  // Parent — the plain-language summary
  // =========================================================================

  Future<ParentSummary?> latestParentSummary(
    String studentId, {
    String period = 'week',
  }) async {
    try {
      final json = await _api.get(
        '/parent/children/$studentId/summary',
        query: {'period': period},
      );
      return ParentSummary.fromJson(_map(json));
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      _rethrow(e);
    }
  }

  /// Gemma turns the child's performance into something a parent can act on.
  Future<ParentSummary> generateParentSummary(
    String studentId, {
    String period = 'week',
  }) =>
      _guard(() async {
        final json = await _api.post(
          '/parent/children/$studentId/summary',
          body: {'period': period},
        );
        return ParentSummary.fromJson(_map(json));
      });
}
