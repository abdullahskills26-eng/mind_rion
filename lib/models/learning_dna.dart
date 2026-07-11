class LearningDNA {
  final double learningSpeed;
  final double confidenceLevel;
  final double memoryRetention;
  final double attentionSpan;
  final double revisionQuality;
  final double criticalThinking;
  final List<Misconception> misconceptions;
  final List<ForgettingCurvePoint> forgettingCurve;
  final DateTime lastUpdated;

  LearningDNA({
    this.learningSpeed = 0.5,
    this.confidenceLevel = 0.5,
    this.memoryRetention = 0.5,
    this.attentionSpan = 0.5,
    this.revisionQuality = 0.5,
    this.criticalThinking = 0.5,
    this.misconceptions = const [],
    this.forgettingCurve = const [],
    DateTime? lastUpdated,
  }) : lastUpdated = lastUpdated ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'learning_speed': learningSpeed,
        'confidence_level': confidenceLevel,
        'memory_retention': memoryRetention,
        'attention_span': attentionSpan,
        'revision_quality': revisionQuality,
        'critical_thinking': criticalThinking,
        'misconceptions': misconceptions.map((m) => m.toJson()).toList(),
        'forgetting_curve': forgettingCurve.map((f) => f.toJson()).toList(),
        'last_updated': lastUpdated.toIso8601String(),
      };

  factory LearningDNA.fromJson(Map<String, dynamic> json) => LearningDNA(
        learningSpeed: (json['learning_speed'] as num?)?.toDouble() ?? 0.5,
        confidenceLevel: (json['confidence_level'] as num?)?.toDouble() ?? 0.5,
        memoryRetention: (json['memory_retention'] as num?)?.toDouble() ?? 0.5,
        attentionSpan: (json['attention_span'] as num?)?.toDouble() ?? 0.5,
        revisionQuality: (json['revision_quality'] as num?)?.toDouble() ?? 0.5,
        criticalThinking: (json['critical_thinking'] as num?)?.toDouble() ?? 0.5,
        misconceptions: (json['misconceptions'] as List?)
                ?.map((m) => Misconception.fromJson(m as Map<String, dynamic>))
                .toList() ??
            [],
        forgettingCurve: (json['forgetting_curve'] as List?)
                ?.map((f) => ForgettingCurvePoint.fromJson(f as Map<String, dynamic>))
                .toList() ??
            [],
        lastUpdated: json['last_updated'] != null
            ? DateTime.parse(json['last_updated'] as String)
            : null,
      );
}

class Misconception {
  final String id;
  final String concept;
  final String description;
  final String severity; // 'low', 'medium', 'high'
  final DateTime detectedAt;
  final bool resolved;

  Misconception({
    required this.id,
    required this.concept,
    required this.description,
    this.severity = 'medium',
    DateTime? detectedAt,
    this.resolved = false,
  }) : detectedAt = detectedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'concept': concept,
        'description': description,
        'severity': severity,
        'detected_at': detectedAt.toIso8601String(),
        'resolved': resolved,
      };

  factory Misconception.fromJson(Map<String, dynamic> json) => Misconception(
        id: json['id'] as String,
        concept: json['concept'] as String,
        description: json['description'] as String,
        severity: json['severity'] as String? ?? 'medium',
        detectedAt: json['detected_at'] != null
            ? DateTime.parse(json['detected_at'] as String)
            : null,
        resolved: json['resolved'] as bool? ?? false,
      );
}

class ForgettingCurvePoint {
  final String concept;
  final double retentionProbability;
  final DateTime predictedDate;
  final String alertMessage;

  ForgettingCurvePoint({
    required this.concept,
    required this.retentionProbability,
    required this.predictedDate,
    required this.alertMessage,
  });

  Map<String, dynamic> toJson() => {
        'concept': concept,
        'retention_probability': retentionProbability,
        'predicted_date': predictedDate.toIso8601String(),
        'alert_message': alertMessage,
      };

  factory ForgettingCurvePoint.fromJson(Map<String, dynamic> json) =>
      ForgettingCurvePoint(
        concept: json['concept'] as String,
        retentionProbability:
            (json['retention_probability'] as num).toDouble(),
        predictedDate: DateTime.parse(json['predicted_date'] as String),
        alertMessage: json['alert_message'] as String,
      );
}