import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_profile.dart';
import '../models/learning_dna.dart';
import '../models/quiz_models.dart';

class ApiService {
  static const String _baseUrl = 'http://10.0.2.2:8000';
  static const String _tokenKey = 'auth_token';

  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_tokenKey);
  }

  static Future<void> setToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
  }

  static Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
  }

  static Map<String, String> _headers(String? token) => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  // Auth
  static Future<UserProfile> signUp(
      String name, String email, String password) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/auth/signup'),
      headers: _headers(null),
      body: jsonEncode({
        'name': name,
        'email': email,
        'password': password,
      }),
    );
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      await setToken(data['token'] as String);
      return UserProfile.fromJson(data['user'] as Map<String, dynamic>);
    }
    throw Exception(jsonDecode(res.body)['detail'] ?? 'Signup failed');
  }

  static Future<UserProfile> signIn(String email, String password) async {
    final res = await http.post(
      Uri.parse('$_baseUrl/auth/signin'),
      headers: _headers(null),
      body: jsonEncode({'email': email, 'password': password}),
    );
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      await setToken(data['token'] as String);
      return UserProfile.fromJson(data['user'] as Map<String, dynamic>);
    }
    throw Exception(jsonDecode(res.body)['detail'] ?? 'Sign in failed');
  }

  static Future<void> signOut() async {
    await clearToken();
  }

  // Quiz
  static Future<Quiz> getBaselineQuiz() async {
    final token = await getToken();
    final res = await http.get(
      Uri.parse('$_baseUrl/quiz/baseline'),
      headers: _headers(token),
    );
    if (res.statusCode == 200) {
      return Quiz.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to load baseline quiz');
  }

  static Future<QuizResult> submitQuizResult(QuizResult result) async {
    final token = await getToken();
    final res = await http.post(
      Uri.parse('$_baseUrl/quiz/submit'),
      headers: _headers(token),
      body: jsonEncode(result.toJson()),
    );
    if (res.statusCode == 200) {
      return QuizResult.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to submit quiz');
  }

  // Learning DNA
  static Future<LearningDNA> getLearningDNA() async {
    final token = await getToken();
    final res = await http.get(
      Uri.parse('$_baseUrl/dna/profile'),
      headers: _headers(token),
    );
    if (res.statusCode == 200) {
      return LearningDNA.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to load learning DNA');
  }

  // Dream Exam
  static Future<Quiz> getDreamExam() async {
    final token = await getToken();
    final res = await http.get(
      Uri.parse('$_baseUrl/dream-exam/generate'),
      headers: _headers(token),
    );
    if (res.statusCode == 200) {
      return Quiz.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw Exception('Failed to generate dream exam');
  }

  // Coach
  static Future<String> getCoachPlan(int availableMinutes) async {
    final token = await getToken();
    final res = await http.post(
      Uri.parse('$_baseUrl/coach/plan'),
      headers: _headers(token),
      body: jsonEncode({'available_minutes': availableMinutes}),
    );
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return data['plan'] as String;
    }
    throw Exception('Failed to get coach plan');
  }

  // Dashboard (Teacher)
  static Future<Map<String, dynamic>> getClassAnalytics() async {
    final token = await getToken();
    final res = await http.get(
      Uri.parse('$_baseUrl/dashboard/class-analytics'),
      headers: _headers(token),
    );
    if (res.statusCode == 200) {
      return jsonDecode(res.body) as Map<String, dynamic>;
    }
    throw Exception('Failed to load class analytics');
  }

  // Upload handwritten notes
  static Future<Map<String, dynamic>> uploadNotes(File imageFile) async {
    final token = await getToken();
    final req = http.MultipartRequest(
      'POST',
      Uri.parse('$_baseUrl/ingest/notes'),
    );
    req.headers['Authorization'] = 'Bearer $token';
    req.files.add(await http.MultipartFile.fromPath('file', imageFile.path));
    final streamedRes = await req.send();
    final res = await http.Response.fromStream(streamedRes);
    if (res.statusCode == 200) {
      return jsonDecode(res.body) as Map<String, dynamic>;
    }
    throw Exception('Failed to upload notes');
  }
}