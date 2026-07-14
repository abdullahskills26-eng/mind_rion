/// The wire contract, mirrored from backend/models/schemas.py.
///
/// Every model parses defensively. A brand-new account has no classes, no
/// submissions and no profile — that must render as an honest empty state, never
/// as a crash and never as an invented zero.
library;

double _d(dynamic v, [double f = 0]) =>
    v is num ? v.toDouble() : double.tryParse('$v') ?? f;
int _i(dynamic v, [int f = 0]) => v is num ? v.toInt() : int.tryParse('$v') ?? f;
String _s(dynamic v, [String f = '']) => v == null ? f : '$v';
bool _b(dynamic v, [bool f = false]) => v is bool ? v : f;

List<String> _strings(dynamic v) =>
    v is List ? v.map((e) => '$e').where((e) => e.isNotEmpty).toList() : const [];

List<Map<String, dynamic>> _maps(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const [];

DateTime? _date(dynamic v) {
  if (v == null || '$v'.isEmpty) return null;
  return DateTime.tryParse('$v')?.toLocal();
}

// ===========================================================================
// Identity
// ===========================================================================

enum Role {
  student,
  teacher,
  parent;

  static Role parse(String? raw) => switch (raw) {
        'teacher' => Role.teacher,
        'parent' => Role.parent,
        _ => Role.student,
      };

  String get wire => name;

  String get label => switch (this) {
        Role.student => 'Student',
        Role.teacher => 'Teacher',
        Role.parent => 'Parent',
      };

  /// Where this role lands after signing in. The router enforces it.
  String get home => '/$name';
}

class UserProfile {
  const UserProfile({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.avatarUrl,
    this.gradeLevel,
    this.school,
  });

  final String id;
  final String name;
  final String email;
  final Role role;
  final String? avatarUrl;
  final String? gradeLevel;
  final String? school;

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  String get initials {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  factory UserProfile.fromJson(Map<String, dynamic> j) => UserProfile(
        id: _s(j['id']),
        name: _s(j['name']),
        email: _s(j['email']),
        role: Role.parse(j['role'] as String?),
        avatarUrl: j['avatar_url'] as String?,
        gradeLevel: j['grade_level'] as String?,
        school: j['school'] as String?,
      );
}

// ===========================================================================
// Classes
// ===========================================================================

class SchoolClass {
  const SchoolClass({
    required this.id,
    required this.name,
    required this.subject,
    required this.joinCode,
    this.description,
    this.gradeLevel,
    this.studentCount = 0,
    this.topicCount = 0,
    this.assignmentCount = 0,
    this.submissionCount = 0,
    this.gradedCount = 0,
  });

  final String id;
  final String name;
  final String subject;
  final String? description;
  final String? gradeLevel;

  /// What a student types to enrol.
  final String joinCode;

  final int studentCount;
  final int topicCount;
  final int assignmentCount;
  final int submissionCount;
  final int gradedCount;

  bool get hasStudents => studentCount > 0;
  bool get hasSubmissions => submissionCount > 0;

  factory SchoolClass.fromJson(Map<String, dynamic> j) => SchoolClass(
        id: _s(j['id']),
        name: _s(j['name']),
        subject: _s(j['subject']),
        description: j['description'] as String?,
        gradeLevel: j['grade_level'] as String?,
        joinCode: _s(j['join_code']),
        studentCount: _i(j['student_count']),
        topicCount: _i(j['topic_count']),
        assignmentCount: _i(j['assignment_count']),
        submissionCount: _i(j['submission_count']),
        gradedCount: _i(j['graded_count']),
      );
}

class StudentClass {
  const StudentClass({
    required this.id,
    required this.name,
    required this.subject,
    this.description,
    this.teacherName = '',
  });

  final String id;
  final String name;
  final String subject;
  final String? description;
  final String teacherName;

  factory StudentClass.fromJson(Map<String, dynamic> j) => StudentClass(
        id: _s(j['id']),
        name: _s(j['name']),
        subject: _s(j['subject']),
        description: j['description'] as String?,
        teacherName: _s(j['teacher_name']),
      );
}

class ClassMember {
  const ClassMember({
    required this.id,
    required this.name,
    required this.email,
    this.submissionCount = 0,
    this.averageScore,
  });

  final String id;
  final String name;
  final String email;
  final int submissionCount;
  final double? averageScore;

  String get initials {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  factory ClassMember.fromJson(Map<String, dynamic> j) => ClassMember(
        id: _s(j['id']),
        name: _s(j['name']),
        email: _s(j['email']),
        submissionCount: _i(j['submission_count']),
        averageScore:
            j['average_score'] == null ? null : _d(j['average_score']),
      );
}

// ===========================================================================
// Topics
// ===========================================================================

class Topic {
  const Topic({
    required this.id,
    required this.classId,
    required this.title,
    this.content = '',
    this.resourceUrl,
    this.position = 0,
  });

  final String id;
  final String classId;
  final String title;
  final String content;
  final String? resourceUrl;
  final int position;

  factory Topic.fromJson(Map<String, dynamic> j) => Topic(
        id: _s(j['id']),
        classId: _s(j['class_id']),
        title: _s(j['title']),
        content: _s(j['content']),
        resourceUrl: j['resource_url'] as String?,
        position: _i(j['position']),
      );
}

// ===========================================================================
// Assignments
// ===========================================================================

class Assignment {
  const Assignment({
    required this.id,
    required this.classId,
    required this.title,
    this.className = '',
    this.subject = '',
    this.instructions = '',
    this.topicId,
    this.dueAt,
    this.maxPoints = 100,
    this.submissionId,
    this.submissionStatus,
    this.aiScore,
    this.submissionCount = 0,
  });

  final String id;
  final String classId;
  final String className;
  final String subject;
  final String? topicId;
  final String title;
  final String instructions;
  final DateTime? dueAt;
  final int maxPoints;

  /// Student-facing: have I handed this in, and what did Gemma say?
  final String? submissionId;
  final String? submissionStatus;
  final double? aiScore;

  /// Teacher-facing.
  final int submissionCount;

  bool get isSubmitted => submissionId != null;
  bool get isGraded => submissionStatus == 'graded';
  bool get gradingFailed => submissionStatus == 'failed';

  bool get isOverdue =>
      !isSubmitted && dueAt != null && dueAt!.isBefore(DateTime.now());

  /// Null when there is no deadline. Negative when it has passed.
  int? get daysLeft => dueAt == null
      ? null
      : dueAt!.difference(DateTime.now()).inHours ~/ 24;

  factory Assignment.fromJson(Map<String, dynamic> j) => Assignment(
        id: _s(j['id']),
        classId: _s(j['class_id']),
        className: _s(j['class_name']),
        subject: _s(j['subject']),
        topicId: j['topic_id'] as String?,
        title: _s(j['title']),
        instructions: _s(j['instructions']),
        dueAt: _date(j['due_at']),
        maxPoints: _i(j['max_points'], 100),
        submissionId: j['submission_id'] as String?,
        submissionStatus: j['submission_status'] as String?,
        aiScore: j['ai_score'] == null ? null : _d(j['ai_score']),
        submissionCount: _i(j['submission_count']),
      );
}

// ===========================================================================
// Submissions + Gemma's feedback
// ===========================================================================

class WeakConcept {
  const WeakConcept({required this.concept, this.why = ''});

  final String concept;

  /// Not "you are weak" — the wrong idea the student appears to be holding.
  final String why;

  factory WeakConcept.fromJson(Map<String, dynamic> j) =>
      WeakConcept(concept: _s(j['concept']), why: _s(j['why']));
}

class Mistake {
  const Mistake({required this.what, this.whyWrong = '', this.correction = ''});

  final String what;
  final String whyWrong;
  final String correction;

  factory Mistake.fromJson(Map<String, dynamic> j) => Mistake(
        what: _s(j['what']),
        whyWrong: _s(j['why_wrong']),
        correction: _s(j['correction']),
      );
}

/// Gemma's evaluation of one submission. Never written by a human.
class AIFeedback {
  const AIFeedback({
    this.score = 0,
    this.verdict = '',
    this.accuracy = '',
    this.understanding = '',
    this.strengths = const [],
    this.weakConcepts = const [],
    this.mistakes = const [],
    this.suggestions = const [],
    this.nextStep = '',
    this.generatedBy = '',
  });

  final double score;
  final String verdict;
  final String accuracy;
  final String understanding;
  final List<String> strengths;
  final List<WeakConcept> weakConcepts;
  final List<Mistake> mistakes;
  final List<String> suggestions;
  final String nextStep;
  final String generatedBy;

  factory AIFeedback.fromJson(Map<String, dynamic> j) => AIFeedback(
        score: _d(j['score']),
        verdict: _s(j['verdict']),
        accuracy: _s(j['accuracy']),
        understanding: _s(j['understanding']),
        strengths: _strings(j['strengths']),
        weakConcepts: _maps(j['weak_concepts']).map(WeakConcept.fromJson).toList(),
        mistakes: _maps(j['mistakes']).map(Mistake.fromJson).toList(),
        suggestions: _strings(j['suggestions']),
        nextStep: _s(j['next_step']),
        generatedBy: _s(j['generated_by']),
      );
}

class Submission {
  const Submission({
    required this.id,
    required this.assignmentId,
    required this.studentId,
    required this.content,
    this.assignmentTitle = '',
    this.studentName = '',
    this.status = 'submitted',
    this.aiScore,
    this.feedback,
    this.submittedAt,
  });

  final String id;
  final String assignmentId;
  final String assignmentTitle;
  final String studentId;
  final String studentName;
  final String content;
  final String status;
  final double? aiScore;
  final AIFeedback? feedback;
  final DateTime? submittedAt;

  bool get isGraded => status == 'graded' && feedback != null;
  bool get failed => status == 'failed';

  factory Submission.fromJson(Map<String, dynamic> j) => Submission(
        id: _s(j['id']),
        assignmentId: _s(j['assignment_id']),
        assignmentTitle: _s(j['assignment_title']),
        studentId: _s(j['student_id']),
        studentName: _s(j['student_name']),
        content: _s(j['content']),
        status: _s(j['status'], 'submitted'),
        aiScore: j['ai_score'] == null ? null : _d(j['ai_score']),
        feedback: j['ai_feedback'] is Map
            ? AIFeedback.fromJson(Map<String, dynamic>.from(j['ai_feedback'] as Map))
            : null,
        submittedAt: _date(j['submitted_at']),
      );
}

// ===========================================================================
// Teacher's Gemma report
// ===========================================================================

class StudentInsight {
  const StudentInsight({
    required this.studentName,
    required this.weakIn,
    required this.reason,
    required this.recommendation,
    this.studentId = '',
  });

  final String studentId;
  final String studentName;
  final String weakIn;

  /// The wrong idea they are holding — WHY they are weak, not that they are.
  final String reason;
  final String recommendation;

  factory StudentInsight.fromJson(Map<String, dynamic> j) => StudentInsight(
        studentId: _s(j['student_id']),
        studentName: _s(j['student_name']),
        weakIn: _s(j['weak_in']),
        reason: _s(j['reason']),
        recommendation: _s(j['recommendation']),
      );
}

class CommonMistake {
  const CommonMistake({
    required this.mistake,
    this.studentsAffected = 0,
    this.teachingNote = '',
  });

  final String mistake;
  final int studentsAffected;
  final String teachingNote;

  factory CommonMistake.fromJson(Map<String, dynamic> j) => CommonMistake(
        mistake: _s(j['mistake']),
        studentsAffected: _i(j['students_affected']),
        teachingNote: _s(j['teaching_note']),
      );
}

class ClassReport {
  const ClassReport({
    this.headline = '',
    this.students = const [],
    this.commonMistakes = const [],
    this.classRecommendations = const [],
    this.doingWell = const [],
    this.generatedBy = '',
    this.createdAt,
  });

  final String headline;
  final List<StudentInsight> students;
  final List<CommonMistake> commonMistakes;
  final List<String> classRecommendations;
  final List<String> doingWell;
  final String generatedBy;
  final DateTime? createdAt;

  bool get isEmpty => headline.isEmpty && students.isEmpty;

  factory ClassReport.fromJson(Map<String, dynamic> j) => ClassReport(
        headline: _s(j['headline']),
        students: _maps(j['students']).map(StudentInsight.fromJson).toList(),
        commonMistakes:
            _maps(j['common_mistakes']).map(CommonMistake.fromJson).toList(),
        classRecommendations: _strings(j['class_recommendations']),
        doingWell: _strings(j['doing_well']),
        generatedBy: _s(j['generated_by']),
        createdAt: _date(j['created_at']),
      );
}

// ===========================================================================
// Adaptive assessment
// ===========================================================================

class AssessmentQuestion {
  const AssessmentQuestion({
    required this.assessmentId,
    required this.itemId,
    required this.position,
    required this.total,
    required this.question,
    required this.options,
    this.difficulty = 'medium',
    this.concept = '',
  });

  final String assessmentId;
  final String itemId;
  final int position;
  final int total;
  final String question;
  final List<String> options;
  final String difficulty;
  final String concept;

  double get progress => total == 0 ? 0 : (position - 1) / total;

  factory AssessmentQuestion.fromJson(Map<String, dynamic> j) =>
      AssessmentQuestion(
        assessmentId: _s(j['assessment_id']),
        itemId: _s(j['item_id']),
        position: _i(j['position'], 1),
        total: _i(j['total'], 1),
        question: _s(j['question']),
        options: _strings(j['options']),
        difficulty: _s(j['difficulty'], 'medium'),
        concept: _s(j['concept']),
      );
}

class AnswerResult {
  const AnswerResult({
    required this.isCorrect,
    required this.correctIndex,
    required this.asked,
    required this.correct,
    required this.total,
    this.explanation = '',
    this.finished = false,
    this.nextQuestion,
  });

  final bool isCorrect;
  final int correctIndex;
  final String explanation;
  final int asked;
  final int correct;
  final int total;
  final bool finished;
  final AssessmentQuestion? nextQuestion;

  factory AnswerResult.fromJson(Map<String, dynamic> j) => AnswerResult(
        isCorrect: _b(j['is_correct']),
        correctIndex: _i(j['correct_index'], -1),
        explanation: _s(j['explanation']),
        asked: _i(j['asked']),
        correct: _i(j['correct']),
        total: _i(j['total']),
        finished: _b(j['finished']),
        nextQuestion: j['next_question'] is Map
            ? AssessmentQuestion.fromJson(
                Map<String, dynamic>.from(j['next_question'] as Map))
            : null,
      );
}

/// Gemma's read of how this student learns. Every number comes from the model.
class LearningProfile {
  const LearningProfile({
    this.learningSpeed = 0,
    this.confidence = 0,
    this.criticalThinking = 0,
    this.problemSolving = 0,
    this.conceptUnderstanding = 0,
    this.examReadiness = 0,
    this.focusLevel = 0,
    this.consistency = 0,
    this.strongSubjects = const [],
    this.weakSubjects = const [],
    this.recommendations = const [],
    this.summary = '',
    this.accuracy = 0,
    this.questionsAnswered = 0,
    this.generatedBy = '',
  });

  final double learningSpeed;
  final double confidence;
  final double criticalThinking;
  final double problemSolving;
  final double conceptUnderstanding;
  final double examReadiness;
  final double focusLevel;
  final double consistency;

  final List<String> strongSubjects;
  final List<String> weakSubjects;
  final List<String> recommendations;
  final String summary;
  final double accuracy;
  final int questionsAnswered;
  final String generatedBy;

  /// The eight measures, labelled for display. 0–100.
  List<(String, double)> get metrics => [
        ('Learning Speed', learningSpeed),
        ('Confidence', confidence),
        ('Critical Thinking', criticalThinking),
        ('Problem Solving', problemSolving),
        ('Concept Understanding', conceptUnderstanding),
        ('Exam Readiness', examReadiness),
        ('Focus Level', focusLevel),
        ('Consistency', consistency),
      ];

  factory LearningProfile.fromJson(Map<String, dynamic> j) => LearningProfile(
        learningSpeed: _d(j['learning_speed']),
        confidence: _d(j['confidence']),
        criticalThinking: _d(j['critical_thinking']),
        problemSolving: _d(j['problem_solving']),
        conceptUnderstanding: _d(j['concept_understanding']),
        examReadiness: _d(j['exam_readiness']),
        focusLevel: _d(j['focus_level']),
        consistency: _d(j['consistency']),
        strongSubjects: _strings(j['strong_subjects']),
        weakSubjects: _strings(j['weak_subjects']),
        recommendations: _strings(j['recommendations']),
        summary: _s(j['summary']),
        accuracy: _d(j['accuracy']),
        questionsAnswered: _i(j['questions_answered']),
        generatedBy: _s(j['generated_by']),
      );
}

class AssessmentResult {
  const AssessmentResult({
    required this.id,
    required this.subject,
    required this.asked,
    required this.correct,
    required this.profile,
    this.items = const [],
  });

  final String id;
  final String subject;
  final int asked;
  final int correct;
  final LearningProfile profile;
  final List<Map<String, dynamic>> items;

  factory AssessmentResult.fromJson(Map<String, dynamic> j) => AssessmentResult(
        id: _s(j['id']),
        subject: _s(j['subject']),
        asked: _i(j['asked']),
        correct: _i(j['correct']),
        profile: LearningProfile.fromJson(
            Map<String, dynamic>.from(j['profile'] as Map? ?? {})),
        items: _maps(j['items']),
      );
}

class AssessmentSummary {
  const AssessmentSummary({
    required this.id,
    required this.subject,
    required this.asked,
    required this.correct,
    required this.status,
    this.profile,
    this.summary = '',
    this.completedAt,
  });

  final String id;
  final String subject;
  final int asked;
  final int correct;
  final String status;
  final LearningProfile? profile;
  final String summary;
  final DateTime? completedAt;

  double get accuracy => asked == 0 ? 0 : correct / asked * 100;

  factory AssessmentSummary.fromJson(Map<String, dynamic> j) => AssessmentSummary(
        id: _s(j['id']),
        subject: _s(j['subject']),
        asked: _i(j['asked']),
        correct: _i(j['correct']),
        status: _s(j['status']),
        profile: j['profile'] is Map
            ? LearningProfile.fromJson(
                Map<String, dynamic>.from(j['profile'] as Map))
            : null,
        summary: _s(j['summary']),
        completedAt: _date(j['completed_at']),
      );
}

// ===========================================================================
// Study plan
// ===========================================================================

class PlanBlock {
  const PlanBlock({
    required this.activity,
    this.time = '',
    this.subject = '',
    this.type = 'learn',
  });

  final String time;
  final String activity;
  final String subject;
  final String type; // learn | practice | revise | break

  bool get isBreak => type == 'break';

  factory PlanBlock.fromJson(Map<String, dynamic> j) => PlanBlock(
        time: _s(j['time']),
        activity: _s(j['activity']),
        subject: _s(j['subject']),
        type: _s(j['type'], 'learn'),
      );
}

class PlanDay {
  const PlanDay({this.day = '', this.focus = '', this.blocks = const []});

  final String day;
  final String focus;
  final List<PlanBlock> blocks;

  factory PlanDay.fromJson(Map<String, dynamic> j) => PlanDay(
        day: _s(j['day']),
        focus: _s(j['focus']),
        blocks: _maps(j['blocks']).map(PlanBlock.fromJson).toList(),
      );
}

class StudyPlan {
  const StudyPlan({
    this.id = '',
    this.overview = '',
    this.prioritySubjects = const [],
    this.dailySchedule = const [],
    this.revisionPlan = const [],
    this.practiceSessions = const [],
    this.weeklyGoals = const [],
    this.breakAdvice = '',
    this.motivation = '',
    this.daysUntilExam,
    this.examDate,
    this.dailyHours = 0,
    this.generatedBy = '',
    this.createdAt,
  });

  final String id;
  final String overview;
  final List<String> prioritySubjects;
  final List<PlanDay> dailySchedule;
  final List<String> revisionPlan;
  final List<String> practiceSessions;
  final List<String> weeklyGoals;
  final String breakAdvice;
  final String motivation;
  final int? daysUntilExam;
  final String? examDate;
  final double dailyHours;
  final String generatedBy;
  final DateTime? createdAt;

  bool get isEmpty => dailySchedule.isEmpty && overview.isEmpty;

  factory StudyPlan.fromJson(Map<String, dynamic> j) => StudyPlan(
        id: _s(j['id']),
        overview: _s(j['overview']),
        prioritySubjects: _strings(j['priority_subjects']),
        dailySchedule: _maps(j['daily_schedule']).map(PlanDay.fromJson).toList(),
        revisionPlan: _strings(j['revision_plan']),
        practiceSessions: _strings(j['practice_sessions']),
        weeklyGoals: _strings(j['weekly_goals']),
        breakAdvice: _s(j['break_advice']),
        motivation: _s(j['motivation']),
        daysUntilExam: j['days_until_exam'] == null ? null : _i(j['days_until_exam']),
        examDate: j['exam_date'] as String?,
        dailyHours: _d(j['daily_hours']),
        generatedBy: _s(j['generated_by']),
        createdAt: _date(j['created_at']),
      );
}

// ===========================================================================
// AI tutor
// ===========================================================================

class ChatMessage {
  const ChatMessage({
    required this.role,
    required this.content,
    this.id = '',
    this.createdAt,
    this.pending = false,
  });

  final String id;
  final String role; // user | assistant
  final String content;
  final DateTime? createdAt;

  /// True while the message is optimistically in the list, awaiting the server.
  final bool pending;

  bool get isUser => role == 'user';

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: _s(j['id']),
        role: _s(j['role'], 'assistant'),
        content: _s(j['content']),
        createdAt: _date(j['created_at']),
      );
}

// ===========================================================================
// Parent
// ===========================================================================

class Child {
  const Child({
    required this.id,
    required this.name,
    required this.email,
    this.gradeLevel,
    this.school,
    this.relationship = 'parent',
  });

  final String id;
  final String name;
  final String email;
  final String? gradeLevel;
  final String? school;
  final String relationship;

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  String get initials {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  factory Child.fromJson(Map<String, dynamic> j) => Child(
        id: _s(j['id']),
        name: _s(j['name']),
        email: _s(j['email']),
        gradeLevel: j['grade_level'] as String?,
        school: j['school'] as String?,
        relationship: _s(j['relationship'], 'parent'),
      );
}

/// Gemma's plain-language read for a parent. No marks as a verdict, no ranking.
class ParentSummary {
  const ParentSummary({
    this.headline = '',
    this.doingWell = const [],
    this.needsWork = const [],
    this.explanation = '',
    this.howYouCanHelp = '',
    this.focusAreas = const [],
    this.summary = '',
    this.period = 'week',
    this.generatedBy = '',
    this.createdAt,
  });

  final String headline;
  final List<String> doingWell;
  final List<String> needsWork;
  final String explanation;

  /// The single most valuable line on the parent's screen.
  final String howYouCanHelp;
  final List<String> focusAreas;
  final String summary;
  final String period;
  final String generatedBy;
  final DateTime? createdAt;

  factory ParentSummary.fromJson(Map<String, dynamic> j) => ParentSummary(
        headline: _s(j['headline']),
        doingWell: _strings(j['doing_well']),
        needsWork: _strings(j['needs_work']),
        explanation: _s(j['explanation']),
        howYouCanHelp: _s(j['how_you_can_help']),
        focusAreas: _strings(j['focus_areas']),
        summary: _s(j['summary']),
        period: _s(j['period'], 'week'),
        generatedBy: _s(j['generated_by']),
        createdAt: _date(j['created_at']),
      );
}

class ChildProgress {
  const ChildProgress({
    required this.child,
    this.classes = const [],
    this.assignmentsTotal = 0,
    this.submittedCount = 0,
    this.averageScore = 0,
    this.recentSubmissions = const [],
    this.assessments = const [],
    this.latestProfile,
  });

  final Child child;
  final List<Map<String, dynamic>> classes;
  final int assignmentsTotal;
  final int submittedCount;
  final double averageScore;
  final List<Map<String, dynamic>> recentSubmissions;
  final List<AssessmentSummary> assessments;
  final LearningProfile? latestProfile;

  /// Nothing to report on yet — the UI must say so rather than show zeros.
  bool get isEmpty => submittedCount == 0 && assessments.isEmpty;

  factory ChildProgress.fromJson(Map<String, dynamic> j) => ChildProgress(
        child: Child.fromJson(Map<String, dynamic>.from(j['child'] as Map? ?? {})),
        classes: _maps(j['classes']),
        assignmentsTotal: _i(j['assignments_total']),
        submittedCount: _i(j['submitted_count']),
        averageScore: _d(j['average_score']),
        recentSubmissions: _maps(j['recent_submissions']),
        assessments:
            _maps(j['assessments']).map(AssessmentSummary.fromJson).toList(),
        latestProfile: j['latest_profile'] is Map
            ? LearningProfile.fromJson(
                Map<String, dynamic>.from(j['latest_profile'] as Map))
            : null,
      );
}

// ===========================================================================
// Dashboards
// ===========================================================================

class StudentDashboard {
  const StudentDashboard({
    required this.user,
    this.classes = const [],
    this.upcoming = const [],
    this.recentSubmissions = const [],
    this.latestProfile,
    this.assignmentsTotal = 0,
    this.submittedCount = 0,
    this.averageScore = 0,
    this.hasActiveAssessment = false,
  });

  final UserProfile user;
  final List<StudentClass> classes;
  final List<Assignment> upcoming;
  final List<Submission> recentSubmissions;
  final LearningProfile? latestProfile;
  final int assignmentsTotal;
  final int submittedCount;
  final double averageScore;
  final bool hasActiveAssessment;

  /// Not in any class yet — the one thing they need to do first.
  bool get needsClass => classes.isEmpty;

  factory StudentDashboard.fromJson(Map<String, dynamic> j) => StudentDashboard(
        user: UserProfile.fromJson(Map<String, dynamic>.from(j['user'] as Map)),
        classes: _maps(j['classes']).map(StudentClass.fromJson).toList(),
        upcoming: _maps(j['upcoming']).map(Assignment.fromJson).toList(),
        recentSubmissions:
            _maps(j['recent_submissions']).map(Submission.fromJson).toList(),
        latestProfile: j['latest_profile'] is Map
            ? LearningProfile.fromJson(
                Map<String, dynamic>.from(j['latest_profile'] as Map))
            : null,
        assignmentsTotal: _i(j['assignments_total']),
        submittedCount: _i(j['submitted_count']),
        averageScore: _d(j['average_score']),
        hasActiveAssessment: _b(j['has_active_assessment']),
      );
}

class TeacherDashboard {
  const TeacherDashboard({
    required this.user,
    this.classes = const [],
    this.totalStudents = 0,
    this.ungradedCount = 0,
  });

  final UserProfile user;
  final List<SchoolClass> classes;
  final int totalStudents;
  final int ungradedCount;

  bool get isEmpty => classes.isEmpty;

  factory TeacherDashboard.fromJson(Map<String, dynamic> j) => TeacherDashboard(
        user: UserProfile.fromJson(Map<String, dynamic>.from(j['user'] as Map)),
        classes: _maps(j['classes']).map(SchoolClass.fromJson).toList(),
        totalStudents: _i(j['total_students']),
        ungradedCount: _i(j['ungraded_count']),
      );
}
