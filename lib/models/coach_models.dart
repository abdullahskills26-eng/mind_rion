/// Coach Module models — the wire contract mirrored from backend models/schemas.py.
///
/// Every model parses defensively: missing fields render as empty states,
/// never as crashes.
library;

double _d(dynamic v, [double fallback = 0]) =>
    v is num ? v.toDouble() : double.tryParse('$v') ?? fallback;

int _i(dynamic v, [int fallback = 0]) =>
    v is num ? v.toInt() : int.tryParse('$v') ?? fallback;

String _s(dynamic v, [String fallback = '']) => v?.toString() ?? fallback;

// Same helpers as models.dart
Map<String, dynamic> _map(dynamic v) =>
    Map<String, dynamic>.from(v as Map);

List<Map<String, dynamic>> _maps(dynamic v) => v is List
    ? v.map((e) => Map<String, dynamic>.from(e)).toList()
    : [];

// ===========================================================================
// Coach Dashboard
// ===========================================================================

class CoachMemoryPrediction {
  final int current;
  final int afterSession;

  const CoachMemoryPrediction({this.current = 0, this.afterSession = 0});

  factory CoachMemoryPrediction.fromJson(Map<String, dynamic> json) =>
      CoachMemoryPrediction(
        current: _i(json['current']),
        afterSession: _i(json['after_session']),
      );
}

class CoachActionItem {
  final String label;
  final String icon;
  final String description;

  const CoachActionItem({
    required this.label,
    this.icon = '',
    this.description = '',
  });

  factory CoachActionItem.fromJson(Map<String, dynamic> json) =>
      CoachActionItem(
        label: _s(json['label']),
        icon: _s(json['icon']),
        description: _s(json['description']),
      );
}

class CoachDashboardData {
  final String coachMessage;
  final String reasoning;
  final String recommendedTopic;
  final int estimatedTime;
  final String difficulty;
  final int confidenceChange;
  final CoachMemoryPrediction? memoryPrediction;
  final List<CoachActionItem> actions;
  final Map<String, dynamic> digitalTwinUpdates;
  final String generatedBy;
  final String note;

  const CoachDashboardData({
    this.coachMessage = '',
    this.reasoning = '',
    this.recommendedTopic = '',
    this.estimatedTime = 0,
    this.difficulty = 'Medium',
    this.confidenceChange = 0,
    this.memoryPrediction,
    this.actions = const [],
    this.digitalTwinUpdates = const {},
    this.generatedBy = 'engine',
    this.note = '',
  });

  bool get byGemma => generatedBy == 'gemma';

  factory CoachDashboardData.fromJson(Map<String, dynamic> json) =>
      CoachDashboardData(
        coachMessage: _s(json['coach_message']),
        reasoning: _s(json['reasoning']),
        recommendedTopic: _s(json['recommended_topic']),
        estimatedTime: _i(json['estimated_time']),
        difficulty: _s(json['difficulty'], 'Medium'),
        confidenceChange: _i(json['confidence_change']),
        memoryPrediction: json['memory_prediction'] is Map
            ? CoachMemoryPrediction.fromJson(
                Map<String, dynamic>.from(json['memory_prediction'] as Map))
            : null,
        actions: (json['actions'] as List? ?? [])
            .cast<Map<String, dynamic>>()
            .map((a) => CoachActionItem.fromJson(_map(a)))
            .toList(),
        digitalTwinUpdates:
            Map<String, dynamic>.from(json['digital_twin_updates'] as Map? ?? {}),
        generatedBy: _s(json['generated_by'], 'engine'),
        note: _s(json['note']),
      );
}

// ===========================================================================
// Coach Chat
// ===========================================================================

class CoachChatData {
  final String coachMessage;
  final String reasoning;
  final String insight;
  final List<CoachActionItem> actions;
  final String? concept;
  final String difficultyAdjustment;
  final Map<String, dynamic> digitalTwinUpdates;
  final String generatedBy;
  final String note;

  const CoachChatData({
    this.coachMessage = '',
    this.reasoning = '',
    this.insight = '',
    this.actions = const [],
    this.concept,
    this.difficultyAdjustment = 'same',
    this.digitalTwinUpdates = const {},
    this.generatedBy = 'engine',
    this.note = '',
  });

  bool get byGemma => generatedBy == 'gemma';

  factory CoachChatData.fromJson(Map<String, dynamic> json) => CoachChatData(
        coachMessage: _s(json['coach_message']),
        reasoning: _s(json['reasoning']),
        insight: _s(json['insight']),
        actions: (json['actions'] as List? ?? [])
            .map((a) => CoachActionItem.fromJson(_map(a)))
            .toList(),
        concept: json['concept'] as String?,
        difficultyAdjustment: _s(json['difficulty_adjustment'], 'same'),
        digitalTwinUpdates:
            Map<String, dynamic>.from(json['digital_twin_updates'] as Map? ?? {}),
        generatedBy: _s(json['generated_by'], 'engine'),
        note: _s(json['note']),
      );
}

// ===========================================================================
// Coach Lesson
// ===========================================================================

class CoachLessonTurn {
  final String speaker;
  final String text;
  final String visual;

  const CoachLessonTurn({
    this.speaker = 'teacher',
    this.text = '',
    this.visual = '',
  });

  bool get isTeacher => speaker == 'teacher';

  factory CoachLessonTurn.fromJson(Map<String, dynamic> json) =>
      CoachLessonTurn(
        speaker: _s(json['speaker'], 'teacher'),
        text: _s(json['text']),
        visual: _s(json['visual']),
      );
}

class CoachLessonQuestion {
  final String text;
  final List<String> options;
  final int correctIndex;
  final String feedback;

  const CoachLessonQuestion({
    this.text = '',
    this.options = const [],
    this.correctIndex = 0,
    this.feedback = '',
  });

  factory CoachLessonQuestion.fromJson(Map<String, dynamic> json) =>
      CoachLessonQuestion(
        text: _s(json['text']),
        options: (json['options'] as List? ?? []).map((e) => '$e').toList(),
        correctIndex: _i(json['correct_index']),
        feedback: _s(json['feedback']),
      );
}

class CoachLessonData {
  final String topic;
  final String introduction;
  final String realWorldExample;
  final String visualExplanation;
  final List<CoachLessonTurn> turns;
  final List<CoachLessonQuestion> questions;
  final String summary;
  final List<Map<String, String>> flashcards;
  final String dreamExamRecommendation;
  final Map<String, dynamic> digitalTwinUpdates;
  final String generatedBy;
  final String note;

  const CoachLessonData({
    this.topic = '',
    this.introduction = '',
    this.realWorldExample = '',
    this.visualExplanation = '',
    this.turns = const [],
    this.questions = const [],
    this.summary = '',
    this.flashcards = const [],
    this.dreamExamRecommendation = '',
    this.digitalTwinUpdates = const {},
    this.generatedBy = 'engine',
    this.note = '',
  });

  bool get byGemma => generatedBy == 'gemma';

  factory CoachLessonData.fromJson(Map<String, dynamic> json) =>
      CoachLessonData(
        topic: _s(json['topic']),
        introduction: _s(json['introduction']),
        realWorldExample: _s(json['real_world_example']),
        visualExplanation: _s(json['visual_explanation']),
        turns: (json['turns'] as List? ?? [])
            .map((t) => CoachLessonTurn.fromJson(_map(t)))
            .toList(),
        questions: (json['questions'] as List? ?? [])
            .map((q) => CoachLessonQuestion.fromJson(_map(q)))
            .toList(),
        summary: _s(json['summary']),
        flashcards: (json['flashcards'] as List? ?? [])
            .map((f) => Map<String, String>.from(f))
            .toList(),
        dreamExamRecommendation: _s(json['dream_exam_recommendation']),
        digitalTwinUpdates:
            Map<String, dynamic>.from(json['digital_twin_updates'] as Map? ?? {}),
        generatedBy: _s(json['generated_by'], 'engine'),
        note: _s(json['note']),
      );
}

// ===========================================================================
// Coach Practice
// ===========================================================================

class CoachPracticeData {
  final String concept;
  final List<CoachLessonQuestion> questions;
  final String difficulty;
  final String generatedBy;
  final String note;

  const CoachPracticeData({
    this.concept = '',
    this.questions = const [],
    this.difficulty = 'medium',
    this.generatedBy = 'engine',
    this.note = '',
  });

  factory CoachPracticeData.fromJson(Map<String, dynamic> json) =>
      CoachPracticeData(
        concept: _s(json['concept']),
        questions: (json['questions'] as List? ?? [])
            .map((q) => CoachLessonQuestion.fromJson(_map(q)))
            .toList(),
        difficulty: _s(json['difficulty'], 'medium'),
        generatedBy: _s(json['generated_by'], 'engine'),
        note: _s(json['note']),
      );
}

// ===========================================================================
// Coach Flashcards
// ===========================================================================

class CoachFlashcardData {
  final String concept;
  final List<Map<String, String>> flashcards;
  final String generatedBy;
  final String note;

  const CoachFlashcardData({
    this.concept = '',
    this.flashcards = const [],
    this.generatedBy = 'engine',
    this.note = '',
  });

  factory CoachFlashcardData.fromJson(Map<String, dynamic> json) =>
      CoachFlashcardData(
        concept: _s(json['concept']),
        flashcards: (json['flashcards'] as List? ?? [])
            .map((f) => Map<String, String>.from(f))
            .toList(),
        generatedBy: _s(json['generated_by'], 'engine'),
        note: _s(json['note']),
      );
}

// ===========================================================================
// Coach Study Plan
// ===========================================================================

class CoachStudyPlanDay {
  final int day;
  final String focus;
  final List<String> activities;
  final int estimatedMinutes;

  const CoachStudyPlanDay({
    this.day = 1,
    this.focus = '',
    this.activities = const [],
    this.estimatedMinutes = 30,
  });

  factory CoachStudyPlanDay.fromJson(Map<String, dynamic> json) =>
      CoachStudyPlanDay(
        day: _i(json['day'], 1),
        focus: _s(json['focus']),
        activities: (json['activities'] as List? ?? []).map((e) => '$e').toList(),
        estimatedMinutes: _i(json['estimated_minutes'], 30),
      );
}

class CoachStudyPlanData {
  final String headline;
  final List<CoachStudyPlanDay> days;
  final int totalMinutes;
  final String generatedBy;
  final String note;

  const CoachStudyPlanData({
    this.headline = '',
    this.days = const [],
    this.totalMinutes = 0,
    this.generatedBy = 'engine',
    this.note = '',
  });

  factory CoachStudyPlanData.fromJson(Map<String, dynamic> json) =>
      CoachStudyPlanData(
        headline: _s(json['headline']),
        days: (json['days'] as List? ?? [])
            .map((d) => CoachStudyPlanDay.fromJson(_map(d)))
            .toList(),
        totalMinutes: _i(json['total_minutes']),
        generatedBy: _s(json['generated_by'], 'engine'),
        note: _s(json['note']),
      );
}

// ===========================================================================
// Coach Whiteboard
// ===========================================================================

class CoachWhiteboardStep {
  final int step;
  final String title;
  final String content;
  final String formula;
  final String visualHint;

  const CoachWhiteboardStep({
    this.step = 1,
    this.title = '',
    this.content = '',
    this.formula = '',
    this.visualHint = '',
  });

  factory CoachWhiteboardStep.fromJson(Map<String, dynamic> json) =>
      CoachWhiteboardStep(
        step: _i(json['step'], 1),
        title: _s(json['title']),
        content: _s(json['content']),
        formula: _s(json['formula']),
        visualHint: _s(json['visual_hint']),
      );
}

class CoachWhiteboardData {
  final String concept;
  final String title;
  final List<CoachWhiteboardStep> steps;
  final String summary;
  final String generatedBy;
  final String note;

  const CoachWhiteboardData({
    this.concept = '',
    this.title = '',
    this.steps = const [],
    this.summary = '',
    this.generatedBy = 'engine',
    this.note = '',
  });

  factory CoachWhiteboardData.fromJson(Map<String, dynamic> json) =>
      CoachWhiteboardData(
        concept: _s(json['concept']),
        title: _s(json['title']),
        steps: (json['steps'] as List? ?? [])
            .map((s) => CoachWhiteboardStep.fromJson(_map(s)))
            .toList(),
        summary: _s(json['summary']),
        generatedBy: _s(json['generated_by'], 'engine'),
        note: _s(json['note']),
      );
}

// ===========================================================================
// Coach History
// ===========================================================================

class CoachHistoryEntry {
  final String id;
  final String sessionType;
  final String concept;
  final String timestamp;
  final String summary;
  final String generatedBy;

  const CoachHistoryEntry({
    this.id = '',
    this.sessionType = 'chat',
    this.concept = '',
    this.timestamp = '',
    this.summary = '',
    this.generatedBy = 'engine',
  });

  factory CoachHistoryEntry.fromJson(Map<String, dynamic> json) =>
      CoachHistoryEntry(
        id: _s(json['id']),
        sessionType: _s(json['session_type'], 'chat'),
        concept: _s(json['concept']),
        timestamp: _s(json['timestamp']),
        summary: _s(json['summary']),
        generatedBy: _s(json['generated_by'], 'engine'),
      );
}
