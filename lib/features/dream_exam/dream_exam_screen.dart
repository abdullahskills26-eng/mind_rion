import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../app/app_theme.dart';
import '../../models/quiz_models.dart';
import '../../services/api_service.dart';

class DreamExamScreen extends ConsumerStatefulWidget {
  const DreamExamScreen({super.key});

  @override
  ConsumerState<DreamExamScreen> createState() => _DreamExamScreenState();
}

class _DreamExamScreenState extends ConsumerState<DreamExamScreen> {
  Quiz? _exam;
  List<int> _selectedAnswers = [];
  int _currentQuestion = 0;
  bool _isLoading = false;
  bool _submitted = false;
  int? _score;

  @override
  void initState() {
    super.initState();
    _generateExam();
  }

  Future<void> _generateExam() async {
    setState(() => _isLoading = true);
    try {
      final exam = await ApiService.getDreamExam();
      setState(() {
        _exam = exam;
        _selectedAnswers = List.filled(exam.questions.length, -1);
        _isLoading = false;
      });
    } catch (e) {
      // Fallback: create a mock dream exam
      final mockExam = Quiz(
        id: 'dream-exam-mock',
        title: 'Dream Exam - Your Weak Areas',
        subject: 'Mixed',
        type: 'dream_exam',
        questions: [
          Question(
            id: 'd1',
            text: 'A car accelerates from rest at 2 m/s² for 5 seconds. What is its final velocity?',
            options: ['5 m/s', '10 m/s', '15 m/s', '20 m/s'],
            correctIndex: 1,
            subject: 'Physics',
            topic: 'Kinematics',
            difficulty: 'medium',
          ),
          Question(
            id: 'd2',
            text: 'What is the derivative of f(x) = 3x² + 2x + 1?',
            options: ['6x + 2', '3x + 2', '6x² + 2', '3x² + 2x'],
            correctIndex: 0,
            subject: 'Mathematics',
            topic: 'Calculus',
            difficulty: 'hard',
          ),
          Question(
            id: 'd3',
            text: 'In a chemical reaction, what are the substances that enter the reaction called?',
            options: ['Products', 'Catalysts', 'Reactants', 'Enzymes'],
            correctIndex: 2,
            subject: 'Chemistry',
            topic: 'Reactions',
            difficulty: 'easy',
          ),
          Question(
            id: 'd4',
            text: 'Which of the following is NOT a vector quantity?',
            options: ['Velocity', 'Force', 'Speed', 'Acceleration'],
            correctIndex: 2,
            subject: 'Physics',
            topic: 'Vectors',
            difficulty: 'medium',
          ),
          Question(
            id: 'd5',
            text: 'Solve for x: 2x + 5 = 13',
            options: ['3', '4', '5', '6'],
            correctIndex: 1,
            subject: 'Mathematics',
            topic: 'Algebra',
            difficulty: 'easy',
          ),
        ],
      );
      setState(() {
        _exam = mockExam;
        _selectedAnswers = List.filled(mockExam.questions.length, -1);
        _isLoading = false;
      });
    }
  }

  void _submitExam() {
    if (_selectedAnswers.contains(-1)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please answer all questions')),
      );
      return;
    }

    final exam = _exam!;
    int correct = 0;
    for (int i = 0; i < exam.questions.length; i++) {
      if (_selectedAnswers[i] == exam.questions[i].correctIndex) correct++;
    }

    setState(() {
      _submitted = true;
      _score = correct;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Dream Exam')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_exam == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Dream Exam')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Could not generate exam'),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _generateExam,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_submitted) {
      return _buildResults();
    }

    final exam = _exam!;
    final question = exam.questions[_currentQuestion];

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Dream Exam'),
            Text(
              'Targeting your weak areas',
              style: GoogleFonts.inter(fontSize: 12, color: AppTheme.textSecondary),
            ),
          ],
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: (_currentQuestion + 1) / exam.questions.length,
                backgroundColor: Colors.grey.shade200,
                valueColor:
                    const AlwaysStoppedAnimation(AppTheme.secondaryColor),
                minHeight: 6,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.secondaryColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    question.subject,
                    style: GoogleFonts.inter(
                      color: AppTheme.secondaryColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    question.topic,
                    style: GoogleFonts.inter(
                      color: AppTheme.primaryColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: question.difficulty == 'hard'
                        ? AppTheme.errorColor.withOpacity(0.1)
                        : question.difficulty == 'medium'
                            ? AppTheme.warningColor.withOpacity(0.1)
                            : AppTheme.successColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    question.difficulty.toUpperCase(),
                    style: GoogleFonts.inter(
                      color: question.difficulty == 'hard'
                          ? AppTheme.errorColor
                          : question.difficulty == 'medium'
                              ? AppTheme.warningColor
                              : AppTheme.successColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              question.text,
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: AppTheme.textPrimary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            Expanded(
              child: ListView.builder(
                itemCount: question.options.length,
                itemBuilder: (context, index) {
                  final selected = _selectedAnswers[_currentQuestion] == index;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          _selectedAnswers[_currentQuestion] = index;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: selected
                              ? AppTheme.secondaryColor.withOpacity(0.1)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected
                                ? AppTheme.secondaryColor
                                : Colors.grey.shade300,
                            width: selected ? 2 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: selected
                                    ? AppTheme.secondaryColor
                                    : Colors.transparent,
                                border: Border.all(
                                  color: selected
                                      ? AppTheme.secondaryColor
                                      : Colors.grey.shade400,
                                ),
                              ),
                              child: selected
                                  ? const Icon(Icons.check,
                                      color: Colors.white, size: 16)
                                  : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                question.options[index],
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Row(
              children: [
                if (_currentQuestion > 0)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          setState(() => _currentQuestion--),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Previous'),
                    ),
                  ),
                if (_currentQuestion > 0) const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _currentQuestion < exam.questions.length - 1
                        ? () => setState(() => _currentQuestion++)
                        : _submitExam,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.secondaryColor,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: Text(_currentQuestion < exam.questions.length - 1
                        ? 'Next'
                        : 'Submit'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResults() {
    final total = _exam!.questions.length;
    final pct = (_score! / total * 100).round();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dream Exam Results'),
        automaticallyImplyLeading: false,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.secondaryColor.withOpacity(0.1),
                ),
                child: Center(
                  child: Text(
                    '$pct%',
                    style: GoogleFonts.poppins(
                      fontSize: 36,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.secondaryColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                '$_score / $total Correct',
                style: GoogleFonts.poppins(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'This exam targeted your weakest areas.\nReview the topics you missed to strengthen your understanding.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.secondaryColor,
                  ),
                  child: const Text('Back to Home'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}