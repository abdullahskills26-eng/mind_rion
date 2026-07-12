import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../providers/data_providers.dart';

/// Linking is by the child's own account email, on purpose.
///
/// There is no invite code and no way to link a child who has not signed up —
/// which means a parent can never create a shadow record of a student who never
/// agreed to be watched. The student's account exists first, always.
class LinkChildScreen extends ConsumerStatefulWidget {
  const LinkChildScreen({super.key});

  @override
  ConsumerState<LinkChildScreen> createState() => _LinkChildScreenState();
}

class _LinkChildScreenState extends ConsumerState<LinkChildScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();

  String _relationship = 'parent';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final child = await ref
          .read(parentActionsProvider)
          .linkChild(_email.text, relationship: _relationship);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${child.firstName} is linked to your account.')),
      );
      context.pop();
    } catch (error) {
      // The server is specific here — a 404 says, in words, that no student
      // account exists with that email. Show what it said rather than a generic
      // failure, because the fix ("they have to sign up first") is in the message.
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Link a child')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Which child?',
                style: text.headlineMedium?.copyWith(height: 1.3),
              ),
              Gap.m,
              Text(
                'Use the email address on their Mindrion account. They need to '
                'have signed up as a student first — we will not create an '
                'account on their behalf.',
                style: text.bodyLarge?.copyWith(color: AppTheme.inkSoft),
              ),
              Gap.xxl,
              TextFormField(
                controller: _email,
                enabled: !_busy,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: "Child's account email",
                  hintText: 'name@school.edu',
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
                onFieldSubmitted: (_) => _submit(),
                validator: (value) {
                  final email = (value ?? '').trim();
                  if (email.isEmpty) return 'Enter their email address';
                  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
                    return 'That does not look like an email address';
                  }
                  return null;
                },
              ),
              Gap.xl,
              Text('You are their…', style: text.labelSmall),
              Gap.s,
              Wrap(
                spacing: 8,
                children: [
                  for (final option in const {
                    'parent': 'Parent',
                    'guardian': 'Guardian',
                  }.entries)
                    ChoiceChip(
                      label: Text(option.value),
                      selected: _relationship == option.key,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _relationship = option.key),
                      selectedColor: AppTheme.parent.withValues(alpha: 0.14),
                      showCheckmark: false,
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _relationship == option.key
                            ? AppTheme.parent
                            : AppTheme.inkSoft,
                      ),
                      side: BorderSide(
                        color: _relationship == option.key
                            ? AppTheme.parent.withValues(alpha: 0.35)
                            : AppTheme.hairline,
                      ),
                    ),
                ],
              ),
              if (_error != null) ...[
                Gap.xl,
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.critical.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppTheme.critical.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.error_outline_rounded,
                          size: 17, color: AppTheme.critical),
                      Gap.m,
                      Expanded(
                        child: Text(
                          _error!,
                          style: text.bodyMedium?.copyWith(color: AppTheme.ink),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Gap.xxl,
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Link child'),
                ),
              ),
              Gap.l,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.lock_outline_rounded,
                      size: 15, color: AppTheme.inkFaint),
                  Gap.s,
                  Expanded(
                    child: Text(
                      'You will see their growth and wellbeing — never their marks, '
                      'their quiz answers, or how they compare to anyone else.',
                      style: text.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
