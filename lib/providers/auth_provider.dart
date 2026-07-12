import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../models/models.dart';

/// Session state. The router watches this and decides which of the three
/// products the user is allowed into.
sealed class AuthState {
  const AuthState();
}

/// Deciding whether a stored token is still good. The app shows a splash here
/// rather than flashing the sign-in screen at a user who is already logged in.
class AuthRestoring extends AuthState {
  const AuthRestoring();
}

class SignedOut extends AuthState {
  const SignedOut({this.error, this.notice});

  final String? error;

  /// Not a failure: e.g. "account created, confirm your email".
  final String? notice;
}

class SignedIn extends AuthState {
  const SignedIn(this.user);
  final UserProfile user;
}

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier() : super(const AuthRestoring()) {
    _restore();
  }

  final _api = ApiClient.instance;
  bool _busy = false;

  /// A stored token may have expired. Ask the server who we are rather than
  /// trusting whatever was cached on disk.
  Future<void> _restore() async {
    if (!await _api.hasSession) {
      state = const SignedOut();
      return;
    }
    try {
      final json = await _api.get('/auth/me');
      state = SignedIn(UserProfile.fromJson(Map<String, dynamic>.from(json as Map)));
    } on ApiException {
      await _api.clearSession();
      state = const SignedOut();
    }
  }

  Future<void> signIn(String email, String password) async {
    if (_busy) return;
    _busy = true;
    state = const AuthRestoring();

    try {
      final data = Map<String, dynamic>.from(
        await _api.post('/auth/signin',
            body: {'email': email.trim(), 'password': password}) as Map,
      );

      await _api.saveSession(
        data['access_token'] as String? ?? '',
        data['refresh_token'] as String? ?? '',
      );
      state = SignedIn(
        UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map)),
      );
    } on ApiException catch (error) {
      state = SignedOut(error: error.message);
    } finally {
      _busy = false;
    }
  }

  /// The role chosen here decides the entire product the user gets.
  Future<void> signUp({
    required String name,
    required String email,
    required String password,
    required Role role,
    String? gradeLevel,
    String? school,
  }) async {
    if (_busy) return;
    _busy = true;
    state = const AuthRestoring();

    try {
      final data = Map<String, dynamic>.from(
        await _api.post('/auth/signup', body: {
          'name': name.trim(),
          'email': email.trim(),
          'password': password,
          'role': role.wire,
          if (gradeLevel != null && gradeLevel.isNotEmpty) 'grade_level': gradeLevel,
          if (school != null && school.isNotEmpty) 'school': school,
        }) as Map,
      );

      await _api.saveSession(
        data['access_token'] as String? ?? '',
        data['refresh_token'] as String? ?? '',
      );
      state = SignedIn(
        UserProfile.fromJson(Map<String, dynamic>.from(data['user'] as Map)),
      );
    } on ApiException catch (error) {
      // 202 is not a failure: the project has email confirmation switched on, so
      // the account exists but there is no session yet.
      if (error.statusCode == 202) {
        state = SignedOut(notice: error.message);
      } else {
        state = SignedOut(error: error.message);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> signOut() async {
    try {
      await _api.post('/auth/signout');
    } on ApiException {
      // Signing out locally must work even when the server is unreachable.
    }
    await _api.clearSession();
    state = const SignedOut();
  }

  void clearMessages() {
    if (state is SignedOut) state = const SignedOut();
  }
}

final authProvider =
    StateNotifierProvider<AuthNotifier, AuthState>((ref) => AuthNotifier());

final currentUserProvider = Provider<UserProfile?>((ref) {
  final state = ref.watch(authProvider);
  return state is SignedIn ? state.user : null;
});

final currentRoleProvider = Provider<Role>(
  (ref) => ref.watch(currentUserProvider)?.role ?? Role.student,
);
