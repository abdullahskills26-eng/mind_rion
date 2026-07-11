import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../app/app_theme.dart';
import '../../models/learning_dna.dart';
import '../../providers/dna_provider.dart';
import '../../widgets/cognitive_radar.dart';

class DNAScreen extends ConsumerStatefulWidget {
  const DNAScreen({super.key});

  @override
  ConsumerState<DNAScreen> createState() => _DNAScreenState();
}

class _DNAScreenState extends ConsumerState<DNAScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(dnaProvider.notifier).fetchDNA());
  }

  @override
  Widget build(BuildContext context) {
    final dnaState = ref.watch(dnaProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Learning DNA Profile'),
      ),
      body: dnaState.isLoading
          ? const Center(child: CircularProgressIndicator())
          : dnaState.dna == null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text('No DNA profile yet'),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () =>
                            ref.read(dnaProvider.notifier).fetchDNA(),
                        child: const Text('Load Profile'),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Radar Chart
                      Text(
                        'Cognitive Dimensions',
                        style: GoogleFonts.poppins(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        height: 300,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: CognitiveRadar(
                          learningSpeed: dnaState.dna!.learningSpeed,
                          confidenceLevel: dnaState.dna!.confidenceLevel,
                          memoryRetention: dnaState.dna!.memoryRetention,
                          attentionSpan: dnaState.dna!.attentionSpan,
                          revisionQuality: dnaState.dna!.revisionQuality,
                          criticalThinking: dnaState.dna!.criticalThinking,
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Metric Bars
                      Text(
                        'Detailed Metrics',
                        style: GoogleFonts.poppins(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _MetricBar(
                        label: 'Learning Speed',
                        value: dnaState.dna!.learningSpeed,
                      ),
                      _MetricBar(
                        label: 'Confidence Level',
                        value: dnaState.dna!.confidenceLevel,
                      ),
                      _MetricBar(
                        label: 'Memory Retention',
                        value: dnaState.dna!.memoryRetention,
                      ),
                      _MetricBar(
                        label: 'Attention Span',
                        value: dnaState.dna!.attentionSpan,
                      ),
                      _MetricBar(
                        label: 'Revision Quality',
                        value: dnaState.dna!.revisionQuality,
                      ),
                      _MetricBar(
                        label: 'Critical Thinking',
                        value: dnaState.dna!.criticalThinking,
                      ),
                      const SizedBox(height: 24),

                      // Misconceptions
                      if (dnaState.dna!.misconceptions.isNotEmpty) ...[
                        Text(
                          'Deep Misconceptions Detected',
                          style: GoogleFonts.poppins(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ...dnaState.dna!.misconceptions
                            .where((m) => !m.resolved)
                            .map((m) => Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: m.severity == 'high'
                                          ? AppTheme.errorColor
                                          : m.severity == 'medium'
                                              ? AppTheme.warningColor
                                              : AppTheme.secondaryColor,
                                      width: 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.warning_amber_rounded,
                                        color: m.severity == 'high'
                                            ? AppTheme.errorColor
                                            : m.severity == 'medium'
                                                ? AppTheme.warningColor
                                                : AppTheme.secondaryColor,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              m.concept,
                                              style: GoogleFonts.inter(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              m.description,
                                              style: GoogleFonts.inter(
                                                fontSize: 12,
                                                color: AppTheme.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                )),
                      ],

                      // Forgetting Curve
                      if (dnaState.dna!.forgettingCurve.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        Text(
                          'Predictive Forgetting Curve',
                          style: GoogleFonts.poppins(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 200,
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: LineChart(
                              LineChartData(
                                gridData: FlGridData(
                                  show: true,
                                  horizontalInterval: 0.25,
                                  getDrawingHorizontalLine: (value) =>
                                      FlLine(
                                    color: Colors.grey.shade200,
                                    strokeWidth: 1,
                                  ),
                                ),
                                titlesData: FlTitlesData(show: false),
                                borderData: FlBorderData(show: false),
                                minY: 0,
                                maxY: 1,
                                lineBarsData: [
                                  LineChartBarData(
                                    spots: dnaState.dna!.forgettingCurve
                                        .asMap()
                                        .entries
                                        .map((e) => FlSpot(
                                              e.key.toDouble(),
                                              e.value.retentionProbability,
                                            ))
                                        .toList(),
                                    isCurved: true,
                                    color: AppTheme.accentColor,
                                    barWidth: 3,
                                    dotData: const FlDotData(show: false),
                                    belowBarData: BarAreaData(
                                      show: true,
                                      color:
                                          AppTheme.accentColor.withOpacity(0.1),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        ...dnaState.dna!.forgettingCurve.map((f) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.grey.shade200,
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.schedule_send,
                                      size: 18, color: AppTheme.primaryColor),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          f.concept,
                                          style: GoogleFonts.inter(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                          ),
                                        ),
                                        Text(
                                          f.alertMessage,
                                          style: GoogleFonts.inter(
                                            fontSize: 11,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            )),
                      ],
                    ],
                  ),
                ),
    );
  }
}

class _MetricBar extends StatelessWidget {
  final String label;
  final double value;

  const _MetricBar({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: value,
                backgroundColor: Colors.grey.shade200,
                valueColor: AlwaysStoppedAnimation<Color>(
                  value >= 0.7
                      ? AppTheme.successColor
                      : value >= 0.4
                          ? AppTheme.warningColor
                          : AppTheme.accentColor,
                ),
                minHeight: 10,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 36,
            child: Text(
              '${(value * 100).round()}%',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}