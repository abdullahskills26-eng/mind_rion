import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../app/app_theme.dart';
import '../../services/api_service.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  Map<String, dynamic>? _analytics;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadAnalytics();
  }

  Future<void> _loadAnalytics() async {
    setState(() => _isLoading = true);
    try {
      final analytics = await ApiService.getClassAnalytics();
      setState(() {
        _analytics = analytics;
        _isLoading = false;
      });
    } catch (e) {
      // Fallback mock data
      setState(() {
        _analytics = {
          'total_students': 24,
          'average_score': 0.68,
          'struggling_students': 7,
          'top_performers': 5,
          'subject_breakdown': {
            'Mathematics': 0.72,
            'Physics': 0.65,
            'Chemistry': 0.58,
            'Biology': 0.81,
          },
          'class_heatmap': [
            {'student': 'Alice', 'chapter': 'Algebra', 'score': 0.45},
            {'student': 'Bob', 'chapter': 'Algebra', 'score': 0.82},
            {'student': 'Charlie', 'chapter': 'Algebra', 'score': 0.33},
            {'student': 'Alice', 'chapter': 'Calculus', 'score': 0.78},
            {'student': 'Bob', 'chapter': 'Calculus', 'score': 0.55},
            {'student': 'Charlie', 'chapter': 'Calculus', 'score': 0.90},
            {'student': 'Alice', 'chapter': 'Vectors', 'score': 0.62},
            {'student': 'Bob', 'chapter': 'Vectors', 'score': 0.41},
            {'student': 'Charlie', 'chapter': 'Vectors', 'score': 0.70},
            {'student': 'Alice', 'chapter': 'Kinematics', 'score': 0.35},
            {'student': 'Bob', 'chapter': 'Kinematics', 'score': 0.75},
            {'student': 'Charlie', 'chapter': 'Kinematics', 'score': 0.60},
          ],
        };
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Teacher Dashboard'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _analytics == null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text('No analytics data'),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _loadAnalytics,
                        child: const Text('Load Data'),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Stats row
                      Row(
                        children: [
                          _StatTile(
                            icon: Icons.people_outline,
                            label: 'Students',
                            value: '${_analytics!['total_students']}',
                            color: AppTheme.primaryColor,
                          ),
                          const SizedBox(width: 12),
                          _StatTile(
                            icon: Icons.trending_up,
                            label: 'Avg Score',
                            value:
                                '${((_analytics!['average_score'] as num) * 100).round()}%',
                            color: AppTheme.secondaryColor,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _StatTile(
                            icon: Icons.warning_amber_rounded,
                            label: 'Struggling',
                            value: '${_analytics!['struggling_students']}',
                            color: AppTheme.accentColor,
                          ),
                          const SizedBox(width: 12),
                          _StatTile(
                            icon: Icons.star_outline,
                            label: 'Top Performers',
                            value: '${_analytics!['top_performers']}',
                            color: AppTheme.warningColor,
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),

                      // Subject breakdown
                      Text(
                        'Subject Performance',
                        style: GoogleFonts.poppins(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        height: 220,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: BarChart(
                          BarChartData(
                            alignment: BarChartAlignment.spaceAround,
                            maxY: 1.0,
                            barTouchData: BarTouchData(enabled: false),
                            titlesData: FlTitlesData(
                              show: true,
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  getTitlesWidget: (value, meta) {
                                    final subjects = [
                                      'Math',
                                      'Physics',
                                      'Chem',
                                      'Bio'
                                    ];
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(
                                        subjects[value.toInt()],
                                        style: GoogleFonts.inter(
                                          fontSize: 10,
                                          color: AppTheme.textSecondary,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              leftTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  reservedSize: 40,
                                  getTitlesWidget: (value, meta) => Text(
                                    '${(value * 100).round()}%',
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                              topTitles: AxisTitles(
                                  sideTitles: SideTitles(showTitles: false)),
                              rightTitles: AxisTitles(
                                  sideTitles: SideTitles(showTitles: false)),
                            ),
                            gridData: FlGridData(
                              show: true,
                              horizontalInterval: 0.25,
                              getDrawingHorizontalLine: (value) => FlLine(
                                color: Colors.grey.shade200,
                                strokeWidth: 1,
                              ),
                            ),
                            borderData: FlBorderData(show: false),
                            barGroups: [
                              _makeBarGroup(0, (_analytics!['subject_breakdown']
                                      as Map)['Mathematics'] as double),
                              _makeBarGroup(1, (_analytics!['subject_breakdown']
                                      as Map)['Physics'] as double),
                              _makeBarGroup(2, (_analytics!['subject_breakdown']
                                      as Map)['Chemistry'] as double),
                              _makeBarGroup(3, (_analytics!['subject_breakdown']
                                      as Map)['Biology'] as double),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Class heatmap
                      Text(
                        'Class Understanding Heatmap',
                        style: GoogleFonts.poppins(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          children: [
                            // Header
                            Row(
                              children: [
                                const SizedBox(width: 60),
                                ...['Algebra', 'Calculus', 'Vectors', 'Kinematics']
                                    .map((c) => Expanded(
                                          child: Text(
                                            c,
                                            textAlign: TextAlign.center,
                                            style: GoogleFonts.inter(
                                              fontSize: 9,
                                              fontWeight: FontWeight.w600,
                                              color: AppTheme.textSecondary,
                                            ),
                                          ),
                                        )),
                              ],
                            ),
                            const SizedBox(height: 8),
                            // Rows
                            ...(_analytics!['class_heatmap'] as List)
                                .cast<Map<String, dynamic>>()
                                .fold<Map<String, List<Map<String, dynamic>>>>(
                                    {},
                                    (map, item) {
                                      map.putIfAbsent(
                                          item['student'] as String, () => []);
                                      map[item['student'] as String]!.add(item);
                                      return map;
                                    })
                                .entries
                                .map((entry) => Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 6),
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 60,
                                            child: Text(
                                              entry.key,
                                              style: GoogleFonts.inter(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w500,
                                                color: AppTheme.textPrimary,
                                              ),
                                            ),
                                          ),
                                          ...entry.value.map((item) {
                                            final score =
                                                (item['score'] as num).toDouble();
                                            return Expanded(
                                              child: Container(
                                                height: 28,
                                                margin: const EdgeInsets
                                                    .symmetric(horizontal: 2),
                                                decoration: BoxDecoration(
                                                  color: score >= 0.7
                                                      ? AppTheme.successColor
                                                          .withOpacity(0.7)
                                                      : score >= 0.4
                                                          ? AppTheme.warningColor
                                                              .withOpacity(0.7)
                                                          : AppTheme.accentColor
                                                              .withOpacity(0.7),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Center(
                                                  child: Text(
                                                    '${(score * 100).round()}%',
                                                    style: GoogleFonts.inter(
                                                      fontSize: 9,
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            );
                                          }),
                                        ],
                                      ),
                                    )),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  BarChartGroupData _makeBarGroup(int x, double y) {
    return BarChartGroupData(
      x: x,
      barRods: [
        BarChartRodData(
          toY: y,
          color: AppTheme.primaryColor,
          width: 24,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(6),
            topRight: Radius.circular(6),
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}