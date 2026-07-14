import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';

/// Sign in, or sign up as one of three people.
///
/// The role picker is the most consequential control in the app: it decides
/// which of the three products the account gets, permanently. So it is not a
/// dropdown buried in a form — it is the first thing you choose, each option
/// says what it actually gets you, and the whole screen re-tints to that role's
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
    for (final c in [_name, _email, _password, _grade, _school]) {
      c.dispose();
    }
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
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final state = ref.watch(authProvider);
    final busy = state is AuthRestoring;

    // The accent follows the role being chosen, so signing up as a teacher
    // already *looks* like the teacher product before you have submitted.
    final accent =
        _isSignUp ? AppTheme.seedFor(_role.wire) : AppTheme.studentSeed;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Header(accent: accent),
                    Gap.xxl,

                    if (_isSignUp) ...[
                      Text('I am a…', style: t.textTheme.titleMedium),
                      Gap.xs,
                      Text(
                        'This decides what Mindrion becomes for you.',
                        style: t.textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      Gap.m,
                      for (final option in _RoleOption.all) ...[
                        _RoleCard(
                          option: option,
                          isSelected: _role == option.role,
                          onTap: () => setState(() => _role = option.role),
                        ),
                        if (option != _RoleOption.all.last) Gap.s,
                      ],
                      Gap.xl,
                    ],

                    if (_isSignUp) ...[
                      TextFormField(
                        controller: _name,
                        textInputAction: TextInputAction.next,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Full name',
                          prefixIcon:
                              Icon(Icons.person_outline_rounded, size: 20),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'What should we call you?'
                            : null,
                      ),
                      Gap.m,
                    ],

                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon:
                            Icon(Icons.alternate_email_rounded, size: 20),
                      ),
                      validator: (v) {
                        final value = v?.trim() ?? '';
                        if (value.isEmpty) return 'Email is required';
                        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                            .hasMatch(value)) {
                          return 'That does not look like an email address';
                        }
                        return null;
                      },
                    ),
                    Gap.m,

                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => busy ? null : _submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon:
                            const Icon(Icons.lock_outline_rounded, size: 20),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 19,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) =>
                          (v?.length ?? 0) < 6 ? 'At least 6 characters' : null,
                    ),

                    // Role-specific extras. A parent needs neither.
                    if (_isSignUp && _role == Role.student) ...[
                      Gap.m,
                      TextFormField(
                        controller: _grade,
                        decoration: const InputDecoration(
                          labelText: 'Year or grade (optional)',
                          prefixIcon: Icon(Icons.school_outlined, size: 20),
                        ),
                      ),
                    ],
                    if (_isSignUp && _role != Role.parent) ...[
                      Gap.m,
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
                      Gap.l,
                      _Banner(
                        message: state.error!,
                        color: scheme.error,
                        icon: Icons.error_outline_rounded,
                      ),
                    ],
                    if (state is SignedOut && state.notice != null) ...[
                      Gap.l,
                      _Banner(
                        message: state.notice!,
                        color: scheme.success,
                        icon: Icons.mark_email_read_outlined,
                      ),
                    ],

                    Gap.xl,
                    FilledButton(
                      onPressed: busy ? null : _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.white,
                      ),
                      child: busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : Text(_isSignUp
                              ? 'Create ${_role.label.toLowerCase()} account'
                              : 'Sign in'),
                    ),
                    Gap.s,
                    TextButton(
                      onPressed: busy ? null : _toggleMode,
                      style: TextButton.styleFrom(foregroundColor: accent),
                      child: Text(
                        _isSignUp
                            ? 'Already have an account?  Sign in'
                            : 'New here?  Create an account',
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
    final t = Theme.of(context);

    return Column(
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(19),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.32),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: const Icon(Icons.school_rounded, color: Colors.white, size: 32),
        ),
        Gap.l,
        Text('Mindrion', style: t.textTheme.headlineMedium),
        Gap.xs,
        Text(
          'An AI teacher that understands how you learn.',
          textAlign: TextAlign.center,
          style: t.textTheme.bodyMedium
              ?.copyWith(color: t.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// The three products, described by what they actually give you. "Student /
/// Teacher / Parent" alone does not tell a first-time user which one they are.
class _RoleOption {
  const _RoleOption(this.role, this.icon, this.description);

  final Role role;
  final IconData icon;
  final String description;

  static const all = [
    _RoleOption(
      Role.student,
      Icons.auto_awesome_rounded,
      'Get your work marked, take AI assessments, plan your study, ask the tutor anything.',
    ),
    _RoleOption(
      Role.teacher,
      Icons.groups_2_rounded,
      'Run classes, set assignments, and see exactly which students are weak and why.',
    ),
    _RoleOption(
      Role.parent,
      Icons.favorite_rounded,
      "Follow your child's progress in plain language. No marks, no rankings.",
    ),
  ];
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.option,
    required this.isSelected,
    required this.onTap,
  });

  final _RoleOption option;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final accent = AppTheme.seedFor(option.role.wire);
    final isDark = scheme.brightness == Brightness.dark;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected
              ? accent.withValues(alpha: isDark ? 0.16 : 0.08)
              : (isDark ? scheme.surfaceContainer : scheme.surface),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? accent : scheme.outlineVariant,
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
                color: isSelected ? accent : accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                option.icon,
                size: 21,
                color: isSelected ? Colors.white : accent,
              ),
            ),
            Gap.m,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    option.role.label,
                    style: t.textTheme.titleMedium?.copyWith(
                      color: isSelected ? accent : scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    option.description,
                    style: t.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            Gap.s,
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
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          Gap.s,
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
