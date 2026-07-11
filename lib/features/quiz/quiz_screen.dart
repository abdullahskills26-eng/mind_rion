import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';
import '../../app/app_theme.dart';
import '../../models/quiz_models.dart';
import '../../services/api_service.dart';
import '../home/home_screen.dart';

class QuizScreen extends ConsumerStatefulWidget {
  const QuizScreen({super.key});

  @override
  ConsumerState<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends ConsumerState<QuizScreen> {
  Quiz? _quiz;
  List<int> _selectedAnswers = [];
  int _currentQuestion = 0;
  bool _isLoading = true;
  bool _submitted = false;
  int? _score;

  @override
  void initState() {
    super.initState();
    _loadQuiz();
  }

  Future<void> _loadQuiz() async {
    setState(() => _isLoading = true);
    try {
      final quiz = await ApiService.getBaselineQuiz();
      setState(() {
        _quiz = quiz;
        _selectedAnswers = List.filled(quiz.questions.length, -1);
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  void _submitQuiz() {
    if (_selectedAnswers.contains(-1)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please answer all questions')),
      );
      return;
    }

    final quiz = _quiz!;
    int correct = 0;
    final analysis = <String, dynamic>{};

    for (int i = 0; i < quiz.questions.length; i++) {
      final q = quiz.questions[i];
      final isCorrect = _selectedAnswers[i] == q.correctIndex;
      if (isCorrect) correct++;
      analysis[q.id] = {
        'selected': _selectedAnswers[i],
        'correct': q.correctIndex,
        'is_correct': isCorrect,
        'topic': q.topic,
        'difficulty': q.difficulty,
      };
    }

    final result = QuizResult(
      quizId: quiz.id,
      userId: 'temp-user',
      selectedAnswers: _selectedAnswers,
      score: correct,
      totalQuestions: quiz.questions.length,
      questionAnalysis: analysis,
    );

    setState(() {
      _submitted = true;
      _score = correct;
    });

    // Submit to backend
    ApiService.submitQuizResult(result).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Baseline Quiz')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_quiz == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Baseline Quiz')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Could not load quiz'),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadQuiz,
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

    final quiz = _quiz!;
    final question = quiz.questions[_currentQuestion];

    return Scaffold(
      appBar: AppBar(
        title: Text('Question ${_currentQuestion + 1}/${quiz.questions.length}'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Progress bar
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: (_currentQuestion + 1) / quiz.questions.length,
                backgroundColor: Colors.grey.shade200,
                valueColor:
                    const AlwaysStoppedAnimation(AppTheme.primaryColor),
                minHeight: 6,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              question.topic.isNotEmpty ? question.topic : 'General',
              style: GoogleFonts.inter(
                color: AppTheme.primaryColor,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 12),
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
                              ? AppTheme.primaryColor.withOpacity(0.1)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected
                                ? AppTheme.primaryColor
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
                                    ? AppTheme.primaryColor
                                    : Colors.transparent,
                                border: Border.all(
                                  color: selected
                                      ? AppTheme.primaryColor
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
            // Navigation buttons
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
                    onPressed: _currentQuestion < quiz.questions.length - 1
                        ? () => setState(() => _currentQuestion++)
                        : _submitQuiz,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: Text(_currentQuestion < quiz.questions.length - 1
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
    final total = _quiz!.questions.length;
    final pct = (_score! / total * 100).round();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Quiz Results'),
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
                  color: pct >= 70
                      ? AppTheme.successColor.withOpacity(0.1)
                      : pct >= 40
                          ? AppTheme.warningColor.withOpacity(0.1)
                          : AppTheme.errorColor.withOpacity(0.1),
                ),
                child: Center(
                  child: Text(
                    '$pct%',
                    style: GoogleFonts.poppins(
                      fontSize: 36,
                      fontWeight: FontWeight.bold,
                      color: pct >= 70
                          ? AppTheme.successColor
                          : pct >= 40
                              ? AppTheme.warningColor
                              : AppTheme.errorColor,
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
                pct >= 70
                    ? 'Great job! Your foundation is strong.'
                    : pct >= 40
                        ? 'Good effort! Keep practicing to improve.'
                        : 'Need more practice. Let\'s work on it!',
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
                  onPressed: () {
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(
                          builder: (_) => const HomeScreen()),
                      (route) => false,
                    );
                  },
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