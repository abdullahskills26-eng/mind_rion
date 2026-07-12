import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';

/// Sign in, or sign up as one of three people.
///
/// The role picker is the most consequential control in the app: it decides
/// which of the three products the account gets, permanently. So it is not a
/// dropdown buried in a form — it is the first thing you choose, it explains
/// what each role actually gets, and the whole screen re-tints to that role's
/// colour as you pick, so the choice is felt before it is confirmed.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _grade = TextEditingController();
  final _school = TextEditingController();

  bool _isSignUp = false;
  bool _obscure = true;
  Role _role = Role.student;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _grade.dispose();
    _school.dispose();
    super.dispose();
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    final auth = ref.read(authProvider.notifier);

    if (_isSignUp) {
      auth.signUp(
        name: _name.text,
        email: _email.text,
        password: _password.text,
        role: _role,
        gradeLevel: _role == Role.student ? _grade.text : null,
        school: _role != Role.parent ? _school.text : null,
      );
    } else {
      auth.signIn(_email.text, _password.text);
    }
  }

  void _toggleMode() {
    ref.read(authProvider.notifier).clearMessages();
    setState(() => _isSignUp = !_isSignUp);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authProvider);
    final busy = state is AuthRestoring;

    // The accent follows the role being chosen, so signing up as a teacher
    // *looks* like the teacher product before you have even submitted.
    final accent = _isSignUp ? AppTheme.accentFor(_role.wire) : AppTheme.student;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Header(accent: accent),
                    const SizedBox(height: 32),

                    if (_isSignUp) ...[
                      Text(
                        'I am a...',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'This decides what Mindrion becomes for you.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      _RolePicker(
                        selected: _role,
                        onChanged: (role) => setState(() => _role = role),
                      ),
                      const SizedBox(height: 26),
                    ],

                    if (_isSignUp) ...[
                      TextFormField(
                        controller: _name,
                        textInputAction: TextInputAction.next,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Full name',
                          prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'What should we call you?'
                            : null,
                      ),
                      const SizedBox(height: 14),
                    ],

                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.alternate_email_rounded, size: 20),
                      ),
                      validator: (v) {
                        final value = v?.trim() ?? '';
                        if (value.isEmpty) return 'Email is required';
                        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) {
                          return 'That does not look like an email address';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),

                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => busy ? null : _submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 19,
                            color: AppTheme.inkFaint,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => (v?.length ?? 0) < 6
                          ? 'At least 6 characters'
                          : null,
                    ),

                    // Role-specific extras. A parent needs neither.
                    if (_isSignUp && _role == Role.student) ...[
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _grade,
                        decoration: const InputDecoration(
                          labelText: 'Year or grade (optional)',
                          prefixIcon: Icon(Icons.school_outlined, size: 20),
                        ),
                      ),
                    ],
                    if (_isSignUp && _role != Role.parent) ...[
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _school,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'School or institution (optional)',
                          prefixIcon: Icon(Icons.apartment_rounded, size: 20),
                        ),
                      ),
                    ],

                    if (state is SignedOut && state.error != null) ...[
                      const SizedBox(height: 16),
                      _Banner(
                        message: state.error!,
                        color: AppTheme.critical,
                        icon: Icons.error_outline_rounded,
                      ),
                    ],
                    if (state is SignedOut && state.notice != null) ...[
                      const SizedBox(height: 16),
                      _Banner(
                        message: state.notice!,
                        color: AppTheme.good,
                        icon: Icons.mark_email_read_outlined,
                      ),
                    ],

                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: busy ? null : _submit,
                      style: ElevatedButton.styleFrom(backgroundColor: accent),
                      child: busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              _isSignUp
                                  ? 'Create ${_role.label.toLowerCase()} account'
                                  : 'Sign in',
                            ),
                    ),

                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: busy ? null : _toggleMode,
                      style: TextButton.styleFrom(foregroundColor: accent),
                      child: Text(
                        _isSignUp
                            ? 'Already have an account?  Sign in'
                            : "New here?  Create an account",
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          width: 62,
          height: 62,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(19),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.30),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: const Icon(Icons.psychology_rounded, color: Colors.white, size: 32),
        ),
        const SizedBox(height: 18),
        Text('Mindrion', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 6),
        Text(
          'A teacher who understands exactly how you think.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    );
  }
}

/// Three cards, not a dropdown. Each says what that role actually gets, because
/// "Student / Teacher / Parent" alone does not tell a first-time user which one
/// they are.
class _RolePicker extends StatelessWidget {
  const _RolePicker({required this.selected, required this.onChanged});

  final Role selected;
  final ValueChanged<Role> onChanged;

  static const _options = [
    (
      Role.student,
      Icons.auto_awesome_rounded,
      'Build a digital twin of how you learn — and get exams that hunt your gaps.',
    ),
    (
      Role.teacher,
      Icons.groups_2_rounded,
      'See exactly which concept your class is failing, and why.',
    ),
    (
      Role.parent,
      Icons.favorite_rounded,
      'Follow your child\'s growth and wellbeing. No marks, no rankings.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final (role, icon, description) in _options) ...[
          _RoleCard(
            role: role,
            icon: icon,
            description: description,
            isSelected: selected == role,
            onTap: () => onChanged(role),
          ),
          if (role != _options.last.$1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.role,
    required this.icon,
    required this.description,
    required this.isSelected,
    required this.onTap,
  });

  final Role role;
  final IconData icon;
  final String description;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.accentFor(role.wire);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected ? accent.withValues(alpha: 0.07) : AppTheme.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? accent : AppTheme.hairline,
            width: isSelected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: isSelected ? accent : accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                icon,
                size: 21,
                color: isSelected ? Colors.white : accent,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    role.label,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: isSelected ? accent : AppTheme.ink,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          height: 1.35,
                        ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AnimatedScale(
              duration: const Duration(milliseconds: 200),
              scale: isSelected ? 1 : 0,
              child: Icon(Icons.check_circle_rounded, color: accent, size: 21),
            ),
          ],
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.message,
    required this.color,
    required this.icon,
  });

  final String message;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
