import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../app/app_theme.dart';
import '../../services/api_service.dart';

class CoachScreen extends ConsumerStatefulWidget {
  const CoachScreen({super.key});

  @override
  ConsumerState<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends ConsumerState<CoachScreen> {
  String? _plan;
  bool _isLoading = false;
  final _minutesController = TextEditingController(text: '45');

  @override
  void dispose() {
    _minutesController.dispose();
    super.dispose();
  }

  Future<void> _generatePlan() async {
    final minutes = int.tryParse(_minutesController.text) ?? 45;
    setState(() {
      _isLoading = true;
      _plan = null;
    });

    try {
      final plan = await ApiService.getCoachPlan(minutes);
      setState(() {
        _plan = plan;
        _isLoading = false;
      });
    } catch (e) {
      // Fallback plan
      setState(() {
        _plan = '''🎯 Personalized Study Plan ($minutes min)

📐 Mathematics (15 min)
- Solve 5 Algebra linear equations
- Review Quadratic formula derivation
- Practice 2 word problems

⚡ Physics (12 min)
- Electrostatics: Coulomb's law review
- Watch 3-min visual on electric fields
- Solve 2 numerical problems

🧪 Chemistry (10 min)
- Periodic trends quick review
- Balance 3 chemical equations

📝 Quick Recap (8 min)
- Mental flashcards on key formulas
- One-sentence summaries per topic''';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Study Coach'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Time input card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppTheme.accentColor,
                    AppTheme.accentColor.withOpacity(0.8),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.timer_outlined,
                          color: Colors.white, size: 24),
                      const SizedBox(width: 8),
                      Text(
                        'Time Available',
                        style: GoogleFonts.poppins(
                          color: Colors.white70,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      SizedBox(
                        width: 80,
                        child: TextField(
                          controller: _minutesController,
                          keyboardType: TextInputType.number,
                          style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintText: '45',
                            hintStyle: GoogleFonts.poppins(
                              color: Colors.white54,
                              fontSize: 32,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      Text(
                        'minutes',
                        style: GoogleFonts.poppins(
                          color: Colors.white70,
                          fontSize: 18,
                        ),
                      ),
                      const Spacer(),
                      ElevatedButton(
                        onPressed: _isLoading ? null : _generatePlan,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: AppTheme.accentColor,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 12),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppTheme.accentColor,
                                ),
                              )
                            : const Text('Generate Plan'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Agent architecture info
            if (_plan == null && !_isLoading) ...[
              Text(
                'How AI Agents Work Together',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              _AgentCard(
                icon: Icons.auto_awesome,
                title: 'Mentor Agent',
                desc: 'Simplifies complex theories into digestible concepts.',
                color: AppTheme.primaryColor,
              ),
              _AgentCard(
                icon: Icons.quiz_outlined,
                title: 'Examiner Agent',
                desc: 'Architects modular tests to validate understanding.',
                color: AppTheme.secondaryColor,
              ),
              _AgentCard(
                icon: Icons.psychology_outlined,
                title: 'Psychologist Agent',
                desc: 'Evaluates and mitigates burn-out indicators.',
                color: AppTheme.accentColor,
              ),
              _AgentCard(
                icon: Icons.schedule_outlined,
                title: 'Planner Agent',
                desc: 'Schedules real-time cognitive goals optimized for your time.',
                color: AppTheme.warningColor,
              ),
            ],

            // Generated plan
            if (_plan != null) ...[
              Row(
                children: [
                  const Icon(Icons.auto_awesome,
                      color: AppTheme.accentColor, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Your Personalized Plan',
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _plan!
                      .split('\n')
                      .map((line) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              line,
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                height: 1.6,
                                color: line.startsWith('🎯') ||
                                        line.startsWith('📐') ||
                                        line.startsWith('⚡') ||
                                        line.startsWith('🧪') ||
                                        line.startsWith('📝')
                                    ? AppTheme.textPrimary
                                    : AppTheme.textSecondary,
                                fontWeight: line.startsWith('🎯')
                                    ? FontWeight.w600
                                    : line.startsWith('📐') ||
                                            line.startsWith('⚡') ||
                                            line.startsWith('🧪') ||
                                            line.startsWith('📝')
                                        ? FontWeight.w500
                                        : FontWeight.normal,
                              ),
                            ),
                          ))
                      .toList(),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _generatePlan,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accentColor,
                  ),
                  child: const Text('Regenerate Plan'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AgentCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String desc;
  final Color color;

  const _AgentCard({
    required this.icon,
    required this.title,
    required this.desc,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  desc,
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
    );
  }
}