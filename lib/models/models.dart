/// The wire contract, mirrored from backend/models/schemas.py.
///
/// Every model parses defensively: a field the backend has not populated yet
/// (a brand-new student has no mastery, no forecasts, no misconceptions) must
/// render as an honest empty state, never as a crash.
library;

double _d(dynamic v, [double fallback = 0]) =>
    v is num ? v.toDouble() : double.tryParse('$v') ?? fallback;

int _i(dynamic v, [int fallback = 0]) =>
    v is num ? v.toInt() : int.tryParse('$v') ?? fallback;

String _s(dynamic v, [String fallback = '']) => v?.toString() ?? fallback;

List<Map<String, dynamic>> _maps(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const [];

// ---------------------------------------------------------------------------
// Identity
// ---------------------------------------------------------------------------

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
  String get home => switch (this) {
        Role.student => '/student',
        Role.teacher => '/teacher',
        Role.parent => '/parent',
      };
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
    this.onboarded = false,
  });

  final String id;
  final String name;
  final String email;
  final Role role;
  final String? avatarUrl;
  final String? gradeLevel;
  final String? school;
  final bool onboarded;

  String get firstName => name.trim().split(' ').first;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: _s(json['id']),
        name: _s(json['name']),
        email: _s(json['email']),
        role: Role.parse(json['role'] as String?),
        avatarUrl: json['avatar_url'] as String?,
        gradeLevel: json['grade_level'] as String?,
        school: json['school'] as String?,
        onboarded: json['onboarded'] == true,
      );
}

// ---------------------------------------------------------------------------
// The twin
// ---------------------------------------------------------------------------

class LearningDNA {
  const LearningDNA({
    this.learningSpeed = 0.5,
    this.confidence = 0.5,
    this.memoryRetention = 0.5,
    this.attentionSpan = 0.5,
    this.revisionQuality = 0.5,
    this.motivation = 0.5,
    this.criticalThinking = 0.5,
    this.consistency = 0.5,
    this.examReadiness = 0.5,
    this.resilience = 0.5,
    this.learningStyle = 'unknown',
    this.peakHour,
    this.dataPoints = 0,
    this.modelConfidence = 0,
  });

  final double learningSpeed;
  final double confidence;
  final double memoryRetention;
  final double attentionSpan;
  final double revisionQuality;
  final double motivation;
  final double criticalThinking;
  final double consistency;
  final double examReadiness;
  final double resilience;

  final String learningStyle;
  final int? peakHour;

  /// How much evidence sits behind the ten numbers above. Surfaced in the UI so
  /// a twin built on one quiz is never mistaken for a measured one.
  final int dataPoints;
  final double modelConfidence;

  bool get isMeasured => modelConfidence > 0.25;

  /// Ordered for the radar chart — adjacent axes are conceptually related, so
  /// the shape means something rather than being an arbitrary polygon.
  List<(String, double)> get axes => [
        ('Learning\nSpeed', learningSpeed),
        ('Critical\nThinking', criticalThinking),
        ('Memory', memoryRetention),
        ('Revision', revisionQuality),
        ('Focus', attentionSpan),
        ('Consistency', consistency),
        ('Motivation', motivation),
        ('Confidence', confidence),
        ('Resilience', resilience),
        ('Exam\nReadiness', examReadiness),
      ];

  factory LearningDNA.fromJson(Map<String, dynamic> json) => LearningDNA(
        learningSpeed: _d(json['learning_speed'], 0.5),
        confidence: _d(json['confidence'], 0.5),
        memoryRetention: _d(json['memory_retention'], 0.5),
        attentionSpan: _d(json['attention_span'], 0.5),
        revisionQuality: _d(json['revision_quality'], 0.5),
        motivation: _d(json['motivation'], 0.5),
        criticalThinking: _d(json['critical_thinking'], 0.5),
        consistency: _d(json['consistency'], 0.5),
        examReadiness: _d(json['exam_readiness'], 0.5),
        resilience: _d(json['resilience'], 0.5),
        learningStyle: _s(json['learning_style'], 'unknown'),
        peakHour: json['peak_hour'] == null ? null : _i(json['peak_hour']),
        dataPoints: _i(json['data_points']),
        modelConfidence: _d(json['confidence_in_model']),
      );
}

/// When a concept will be forgotten. Computed from the Ebbinghaus curve over the
/// student's own recall history — not a guess.
class Forecast {
  const Forecast({
    required this.concept,
    required this.subject,
    required this.retention,
    required this.daysUntilForgotten,
    required this.urgency,
    required this.alert,
  });

  final String concept;
  final String subject;
  final double retention;
  final double daysUntilForgotten;
  final String urgency; // critical | soon | stable
  final String alert;

  bool get isCritical => urgency == 'critical';
  bool get needsAttention => urgency != 'stable';

  factory Forecast.fromJson(Map<String, dynamic> json) => Forecast(
        concept: _s(json['concept']),
        subject: _s(json['subject']),
        retention: _d(json['retention_now']),
        daysUntilForgotten: _d(json['days_until_forgotten']),
        urgency: _s(json['urgency'], 'stable'),
        alert: _s(json['alert']),
      );
}

/// Not a wrong answer — a wrong RULE the student keeps applying.
class Misconception {
  const Misconception({
    required this.id,
    required this.concept,
    required this.wrongRule,
    required this.correction,
    required this.severity,
    this.evidence = '',
    this.subject = '',
  });

  final String id;
  final String concept;
  final String wrongRule;
  final String correction;
  final String severity; // low | medium | high
  final String evidence;
  final String subject;

  bool get isHigh => severity == 'high';

  factory Misconception.fromJson(Map<String, dynamic> json) => Misconception(
        id: _s(json['id']),
        concept: _s(json['concept']),
        wrongRule: _s(json['wrong_rule']),
        correction: _s(json['correction']),
        severity: _s(json['severity'], 'medium'),
        evidence: _s(json['evidence']),
        subject: _s(json['subject']),
      );
}

class Wellbeing {
  const Wellbeing({
    this.status = 'healthy',
    this.signals = const [],
    this.message = '',
    this.action = '',
    this.metrics = const {},
  });

  final String status; // healthy | watch | at_risk
  final List<String> signals;
  final String message;
  final String action;
  final Map<String, dynamic> metrics;

  bool get isHealthy => status == 'healthy';
  bool get isAtRisk => status == 'at_risk';

  factory Wellbeing.fromJson(Map<String, dynamic> json) => Wellbeing(
        status: _s(json['status'], 'healthy'),
        signals: (json['signals'] as List?)?.map((e) => '$e').toList() ?? const [],
        message: _s(json['message']),
        action: _s(json['recommended_action']),
        metrics: Map<String, dynamic>.from(json['metrics'] as Map? ?? {}),
      );
}

// ---------------------------------------------------------------------------
// Assessment
// ---------------------------------------------------------------------------

class Question {
  const Question({
    required this.text,
    required this.options,
    this.id,
    this.topic = 'General',
    this.difficulty = 'medium',
    this.subject,
  });

  final String? id;
  final String text;
  final List<String> options;
  final String topic;
  final String difficulty;
  final String? subject;

  factory Question.fromJson(Map<String, dynamic> json) => Question(
        id: json['id'] as String?,
        text: _s(json['text']),
        options:
            (json['options'] as List?)?.map((e) => '$e').toList() ?? const [],
        topic: _s(json['topic'], 'General'),
        difficulty: _s(json['difficulty'], 'medium'),
        subject: json['subject'] as String?,
      );
}

class Paper {
  const Paper({
    required this.id,
    required this.title,
    required this.subject,
    required this.questions,
    required this.timeLimitMinutes,
    required this.generatedBy,
    this.badge = 'engine',
    this.paperType = 'practice',
    this.rationale = '',
  });

  final String id;
  final String title;
  final String subject;
  final String paperType;
  final List<Question> questions;
  final int timeLimitMinutes;

  /// 'engine' or e.g. 'ollama:gemma4:12b'. Shown in the UI — the student should
  /// always be able to see what produced their paper.
  final String generatedBy;
  final String badge;

  /// Why THESE questions. Personalisation the student can audit.
  final String rationale;

  bool get byGemma => badge == 'gemma';

  factory Paper.fromJson(Map<String, dynamic> json) => Paper(
        id: _s(json['id']),
        title: _s(json['title']),
        subject: _s(json['subject'], 'Mixed'),
        paperType: _s(json['paper_type'], 'practice'),
        questions: (json['questions'] as List? ?? [])
            .whereType<Map>()
            .map((q) => Question.fromJson(Map<String, dynamic>.from(q)))
            .toList(),
        timeLimitMinutes: _i(json['time_limit_minutes'], 10),
        generatedBy: _s(json['generated_by'], 'engine'),
        badge: _s(json['badge'], _s(json['generated_by'], 'engine') == 'engine' ? 'engine' : 'gemma'),
        rationale: _s(json['rationale']),
      );
}

/// A marked question — including what the chosen wrong option reveals.
class GradedQuestion {
  const GradedQuestion({
    required this.text,
    required this.options,
    required this.correctIndex,
    required this.chosenIndex,
    required this.isCorrect,
    required this.topic,
    this.diagnosis = '',
    this.explanation = '',
    this.chosenOption = '',
    this.correctOption = '',
  });

  final String text;
  final List<String> options;
  final int correctIndex;
  final int chosenIndex;
  final bool isCorrect;
  final String topic;

  /// The whole point: not "you were wrong" but "picking that means you think X".
  final String diagnosis;
  final String explanation;
  final String chosenOption;
  final String correctOption;

  factory GradedQuestion.fromJson(Map<String, dynamic> json) => GradedQuestion(
        text: _s(json['text']),
        options:
            (json['options'] as List?)?.map((e) => '$e').toList() ?? const [],
        correctIndex: _i(json['correct_index'], -1),
        chosenIndex: _i(json['chosen_index'], -1),
        isCorrect: json['is_correct'] == true,
        topic: _s(json['topic'], 'General'),
        diagnosis: _s(json['diagnosis']),
        explanation: _s(json['explanation']),
        chosenOption: _s(json['chosen_option']),
        correctOption: _s(json['correct_option']),
      );
}

class AttemptResult {
  const AttemptResult({
    required this.score,
    required this.total,
    required this.accuracy,
    required this.graded,
    required this.summary,
    this.newMisconceptions = const [],
    this.events = const [],
    this.dna,
  });

  final int score;
  final int total;
  final double accuracy;
  final List<GradedQuestion> graded;
  final String summary;
  final List<Misconception> newMisconceptions;

  /// 'mastered', 'forgot', 'revised' — the moments worth telling them about.
  final List<Map<String, dynamic>> events;
  final LearningDNA? dna;

  factory AttemptResult.fromJson(Map<String, dynamic> json) {
    final diagnosis = Map<String, dynamic>.from(json['diagnosis'] as Map? ?? {});
    return AttemptResult(
      score: _i(json['score']),
      total: _i(json['total']),
      accuracy: _d(json['accuracy']),
      graded: (json['per_question'] as List? ?? [])
          .whereType<Map>()
          .map((q) => GradedQuestion.fromJson(Map<String, dynamic>.from(q)))
          .toList(),
      summary: _s(diagnosis['summary']),
      newMisconceptions: _maps(diagnosis['misconceptions'])
          .map(Misconception.fromJson)
          .toList(),
      events: _maps(json['events']),
      dna: json['dna'] is Map
          ? LearningDNA.fromJson(Map<String, dynamic>.from(json['dna'] as Map))
          : null,
    );
  }
}

// ---------------------------------------------------------------------------
// Coach
// ---------------------------------------------------------------------------

class PlanBlock {
  const PlanBlock({
    required this.minutes,
    required this.activity,
    required this.kind,
    this.concept,
    this.why = '',
  });

  final int minutes;
  final String activity;
  final String kind; // practice | review | learn | break
  final String? concept;
  final String why;

  bool get isBreak => kind == 'break';

  factory PlanBlock.fromJson(Map<String, dynamic> json) => PlanBlock(
        minutes: _i(json['minutes']),
        activity: _s(json['activity']),
        kind: _s(json['kind'], 'practice'),
        concept: json['concept'] as String?,
        why: _s(json['why']),
      );
}

class StudyPlan {
  const StudyPlan({
    required this.headline,
    required this.blocks,
    required this.totalMinutes,
    required this.generatedBy,
    this.badge = 'engine',
    this.skip = const [],
    this.id,
  });

  final String? id;
  final String headline;
  final List<PlanBlock> blocks;

  /// What NOT to revise, and why. The most valuable list in the product — and
  /// the one no other study planner shows you.
  final List<Map<String, dynamic>> skip;
  final int totalMinutes;
  final String generatedBy;
  final String badge;

  factory StudyPlan.fromJson(Map<String, dynamic> json) => StudyPlan(
        id: json['id'] as String?,
        headline: _s(json['headline']),
        blocks: (json['blocks'] as List? ?? [])
            .whereType<Map>()
            .map((b) => PlanBlock.fromJson(Map<String, dynamic>.from(b)))
            .toList(),
        skip: _maps(json['skip']),
        totalMinutes: _i(json['total_minutes']),
        generatedBy: _s(json['generated_by'], 'engine'),
        badge: _s(json['badge'], _s(json['generated_by'], 'engine') == 'engine' ? 'engine' : 'gemma'),
      );
}

class GradePrediction {
  const GradePrediction({
    required this.grade,
    required this.score,
    required this.confidence,
    required this.reasoning,
    required this.biggestLever,
    this.scenarios = const [],
  });

  final String grade;
  final double score;
  final double confidence;
  final String reasoning;
  final String biggestLever;
  final List<Map<String, dynamic>> scenarios;

  factory GradePrediction.fromJson(Map<String, dynamic> json) => GradePrediction(
        grade: _s(json['predicted_grade'], '—'),
        score: _d(json['predicted_score']),
        confidence: _d(json['confidence']),
        reasoning: _s(json['reasoning']),
        biggestLever: _s(json['biggest_lever']),
        scenarios: _maps(json['scenarios']),
      );
}

// ---------------------------------------------------------------------------
// Teacher
// ---------------------------------------------------------------------------

class SchoolClass {
  const SchoolClass({
    required this.id,
    required this.name,
    required this.subject,
    required this.joinCode,
    this.gradeLevel,
    this.studentCount = 0,
    this.averageMastery = 0,
    this.strugglingCount = 0,
    this.activeMisconceptions = 0,
  });

  final String id;
  final String name;
  final String subject;
  final String joinCode;
  final String? gradeLevel;
  final int studentCount;
  final double averageMastery;
  final int strugglingCount;
  final int activeMisconceptions;

  factory SchoolClass.fromJson(Map<String, dynamic> json) => SchoolClass(
        id: _s(json['id']),
        name: _s(json['name']),
        subject: _s(json['subject']),
        joinCode: _s(json['join_code']),
        gradeLevel: json['grade_level'] as String?,
        studentCount: _i(json['student_count']),
        averageMastery: _d(json['average_mastery']),
        strugglingCount: _i(json['struggling_count']),
        activeMisconceptions: _i(json['active_misconceptions']),
      );
}

/// One row of the class heatmap: how the whole class is doing on one concept.
class HeatmapRow {
  const HeatmapRow({
    required this.concept,
    required this.classMastery,
    required this.studentsAssessed,
    required this.studentsStruggling,
    this.subject = '',
    this.studentsMastered = 0,
    this.sharedMisconception,
  });

  final String concept;
  final String subject;
  final double classMastery;
  final int studentsAssessed;
  final int studentsStruggling;
  final int studentsMastered;

  /// When many students share ONE wrong rule, that is a teaching gap — not a
  /// class of weak students. This field is what makes the heatmap actionable.
  final String? sharedMisconception;

  bool get isClassWideGap => classMastery < 0.55;

  factory HeatmapRow.fromJson(Map<String, dynamic> json) => HeatmapRow(
        concept: _s(json['concept']),
        subject: _s(json['subject']),
        classMastery: _d(json['class_mastery']),
        studentsAssessed: _i(json['students_assessed']),
        studentsStruggling: _i(json['students_struggling']),
        studentsMastered: _i(json['students_mastered']),
        sharedMisconception: json['shared_misconception'] as String?,
      );
}

class RosterEntry {
  const RosterEntry({
    required this.id,
    required this.name,
    required this.averageMastery,
    this.email = '',
    this.activeMisconceptions = 0,
    this.attempts = 0,
    this.examReadiness = 0.5,
    this.wellbeing = 'healthy',
  });

  final String id;
  final String name;
  final String email;
  final double averageMastery;
  final int activeMisconceptions;
  final int attempts;
  final double examReadiness;
  final String wellbeing;

  bool get isStruggling => averageMastery < 0.5;
  bool get isAtRisk => wellbeing == 'at_risk';

  factory RosterEntry.fromJson(Map<String, dynamic> json) => RosterEntry(
        id: _s(json['id']),
        name: _s(json['name']),
        email: _s(json['email']),
        averageMastery: _d(json['average_mastery']),
        activeMisconceptions: _i(json['active_misconceptions']),
        attempts: _i(json['attempts']),
        examReadiness: _d(json['exam_readiness'], 0.5),
        wellbeing: _s(json['wellbeing'], 'healthy'),
      );
}

// ---------------------------------------------------------------------------
// Parent
// ---------------------------------------------------------------------------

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

  String get firstName => name.trim().split(' ').first;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  factory Child.fromJson(Map<String, dynamic> json) => Child(
        id: _s(json['id']),
        name: _s(json['name']),
        email: _s(json['email']),
        gradeLevel: json['grade_level'] as String?,
        school: json['school'] as String?,
        relationship: _s(json['relationship'], 'parent'),
      );
}

/// Growth and wellbeing for one child. Deliberately contains no marks and no
/// ranking — handing a parent a scoreboard is how a learning tool becomes a
/// source of pressure.
class ChildReport {
  const ChildReport({
    required this.child,
    required this.headline,
    required this.progress,
    required this.focusArea,
    required this.howToHelp,
    required this.wellbeingNote,
    this.growth = const {},
    this.summary = const {},
    this.wellbeing,
    this.generatedBy = 'engine',
  });

  final Child child;
  final String headline;
  final List<String> progress;
  final String focusArea;
  final String howToHelp;
  final String wellbeingNote;

  /// Percentage-point movement per DNA metric, over the last month.
  final Map<String, double> growth;
  final Map<String, dynamic> summary;
  final Wellbeing? wellbeing;
  final String generatedBy;

  factory ChildReport.fromJson(Map<String, dynamic> json) {
    final report = Map<String, dynamic>.from(json['report'] as Map? ?? {});
    final rawGrowth = Map<String, dynamic>.from(json['growth'] as Map? ?? {});
    final wellbeingJson = json['wellbeing'];

    return ChildReport(
      child: Child.fromJson(Map<String, dynamic>.from(json['child'] as Map? ?? {})),
      headline: _s(report['headline']),
      progress:
          (report['progress'] as List?)?.map((e) => '$e').toList() ?? const [],
      focusArea: _s(report['focus_area']),
      howToHelp: _s(report['how_you_can_help']),
      wellbeingNote: _s(report['wellbeing_note']),
      growth: rawGrowth.map((k, v) => MapEntry(k, _d(v))),
      summary: Map<String, dynamic>.from(json['summary'] as Map? ?? {}),
      wellbeing: wellbeingJson is Map && wellbeingJson.isNotEmpty
          ? Wellbeing.fromJson(Map<String, dynamic>.from(wellbeingJson))
          : null,
      generatedBy: _s(report['generated_by'], 'engine'),
    );
  }
}
