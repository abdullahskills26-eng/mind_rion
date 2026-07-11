import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import '../app/app_theme.dart';

class CognitiveRadar extends StatelessWidget {
  final double learningSpeed;
  final double confidenceLevel;
  final double memoryRetention;
  final double attentionSpan;
  final double revisionQuality;
  final double criticalThinking;

  const CognitiveRadar({
    super.key,
    required this.learningSpeed,
    required this.confidenceLevel,
    required this.memoryRetention,
    required this.attentionSpan,
    required this.revisionQuality,
    required this.criticalThinking,
  });

  @override
  Widget build(BuildContext context) {
    return RadarChart(
      RadarChartData(
        radarTouchData: RadarTouchData(enabled: false),
        dataSets: [
          RadarDataSet(
            fillColor: AppTheme.primaryColor.withOpacity(0.2),
            borderColor: AppTheme.primaryColor,
            borderWidth: 2,
            entryRadius: 3,
            dataEntries: [
              RadarEntry(value: learningSpeed * 100),
              RadarEntry(value: confidenceLevel * 100),
              RadarEntry(value: memoryRetention * 100),
              RadarEntry(value: attentionSpan * 100),
              RadarEntry(value: revisionQuality * 100),
              RadarEntry(value: criticalThinking * 100),
            ],
          ),
        ],
        radarBackgroundColor: Colors.transparent,
        borderData: FlBorderData(show: false),
        radarBorderData: BorderSide(color: Colors.grey.shade300),
        titlePositionPercentageOffset: 0.2,
        titleTextStyle: TextStyle(
          color: AppTheme.textSecondary,
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
        getTitle: (index, angle) {
          switch (index) {
            case 0:
              return RadarChartTitle(text: 'Learning\nSpeed');
            case 1:
              return RadarChartTitle(text: 'Confidence');
            case 2:
              return RadarChartTitle(text: 'Memory\nRetention');
            case 3:
              return RadarChartTitle(text: 'Attention\nSpan');
            case 4:
              return RadarChartTitle(text: 'Revision\nQuality');
            case 5:
              return RadarChartTitle(text: 'Critical\nThinking');
            default:
              return const RadarChartTitle(text: '');
          }
        },
        tickCount: 4,
        ticksTextStyle: TextStyle(
          color: Colors.grey.shade400,
          fontSize: 8,
        ),
        tickBorderData: BorderSide(color: Colors.grey.shade200),
      ),
    );
  }
}