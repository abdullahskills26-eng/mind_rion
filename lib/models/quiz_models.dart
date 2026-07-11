import 'dart:convert';

class Quiz {
  final String id;
  final String title;
  final String subject;
  final List<Question> questions;
  final int timeLimitMinutes;
  final DateTime createdAt;
  final String type; // 'baseline', 'dream_exam', 'practice'

  Quiz({
    required this.id,
    required this.title,
    required this.subject,
    required this.questions,
    this.timeLimitMinutes = 10,
    DateTime? createdAt,
    this.type = 'baseline',
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subject': subject,
        'questions': questions.map((q) => q.toJson()).toList(),
        'time_limit_minutes': timeLimitMinutes,
        'created_at': createdAt.toIso8601String(),
        'type': type,
      };

  factory Quiz.fromJson(Map<String, dynamic> json) => Quiz(
        id: json['id'] as String,
        title: json['title'] as String,
        subject: json['subject'] as String,
        questions: (json['questions'] as List)
            .map((q) => Question.fromJson(q as Map<String, dynamic>))
            .toList(),
        timeLimitMinutes: json['time_limit_minutes'] as int? ?? 10,
        createdAt: json['created_at'] != null
            ? DateTime.parse(json['created_at'] as String)
            : null,
        type: json['type'] as String? ?? 'baseline',
      );
}

class Question {
  final String id;
  final String text;
  final List<String> options;
  final int correctIndex;
  final String subject;
  final String topic;
  final String difficulty; // 'easy', 'medium', 'hard'

  Question({
    required this.id,
    required this.text,
    required this.options,
    required this.correctIndex,
    this.subject = '',
    this.topic = '',
    this.difficulty = 'medium',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'options': options,
        'correct_index': correctIndex,
        'subject': subject,
        'topic': topic,
        'difficulty': difficulty,
      };

  factory Question.fromJson(Map<String, dynamic> json) => Question(
        id: json['id'] as String,
        text: json['text'] as String,
        options: (json['options'] as List).cast<String>(),
        correctIndex: json['correct_index'] as int,
        subject: json['subject'] as String? ?? '',
        topic: json['topic'] as String? ?? '',
        difficulty: json['difficulty'] as String? ?? 'medium',
      );
}

class QuizResult {
  final String quizId;
  final String userId;
  final List<int> selectedAnswers;
  final int score;
  final int totalQuestions;
  final Map<String, dynamic> questionAnalysis;
  final DateTime completedAt;

  QuizResult({
    required this.quizId,
    required this.userId,
    required this.selectedAnswers,
    required this.score,
    required this.totalQuestions,
    this.questionAnalysis = const {},
    DateTime? completedAt,
  }) : completedAt = completedAt ?? DateTime.now();

  double get percentage => totalQuestions > 0 ? score / totalQuestions : 0.0;

  Map<String, dynamic> toJson() => {
        'quiz_id': quizId,
        'user_id': userId,
        'selected_answers': selectedAnswers,
        'score': score,
        'total_questions': totalQuestions,
        'question_analysis': questionAnalysis,
        'completed_at': completedAt.toIso8601String(),
      };

  factory QuizResult.fromJson(Map<String, dynamic> json) => QuizResult(
        quizId: json['quiz_id'] as String,
        userId: json['user_id'] as String,
        selectedAnswers: (json['selected_answers'] as List).cast<int>(),
        score: json['score'] as int,
        totalQuestions: json['total_questions'] as int,
        questionAnalysis: json['question_analysis'] as Map<String, dynamic>? ?? {},
        completedAt: json['completed_at'] != null
            ? DateTime.parse(json['completed_at'] as String)
            : null,
      );
}