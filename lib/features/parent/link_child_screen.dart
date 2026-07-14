import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'parent_widgets.dart';

/// Link a child by the email on their Mindrion account.
///
/// Two fields, because there is nothing else to ask. The one failure that
/// matters — "no student account with that email" — is answered by the server in
/// a sentence a parent can act on, so it is shown verbatim rather than being
/// replaced with a generic "something went wrong".
class LinkChildScreen extends ConsumerStatefulWidget {
  const LinkChildScreen({super.key});

  @override
  ConsumerState<LinkChildScreen> createState() => _LinkChildScreenState();
}

class _LinkChildScreenState extends ConsumerState<LinkChildScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();

  String _relationship = 'parent';
  String? _serverError;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _link() async {
    setState(() => _serverError = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    try {
      final child = await ref
          .read(parentActionsProvider)
          .linkChild(_email.text, relationship: _relationship);

      if (!mounted) return;
      showDone(context, '${child.firstName} is linked to your account.');
      // The children list refreshes itself — linkChild invalidates it.
      Navigator.of(context).pop();
    } on ApiException catch (error) {
      // The 404 and 422 messages from the backend are already clear and kind.
      // Putting them inline beats a snack bar that vanishes before it is read.
      if (mounted) setState(() => _serverError = error.message);
    } catch (error) {
      if (mounted) setState(() => _serverError = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Link a child')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            Reveal(
              child: Text('Which child?', style: t.textTheme.headlineSmall),
            ),
            Gap.s,
            Reveal(
              child: Text(
                'Use the email address they signed up with. They need a Mindrion '
                'student account before you can link to them.',
                style: t.textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant, height: 1.55),
              ),
            ),
            Gap.xl,
            Reveal(
              index: 1,
              child: TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _link(),
                decoration: const InputDecoration(
                  labelText: "Your child's account email",
                  hintText: 'name@school.edu',
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
                validator: (value) {
                  final email = value?.trim() ?? '';
                  if (email.isEmpty) return 'Enter their email address.';
                  if (!email.contains('@') || !email.contains('.')) {
                    return 'That does not look like an email address.';
                  }
                  return null;
                },
              ),
            ),
            Gap.l,
            Reveal(
              index: 2,
              child: DropdownButtonFormField<String>(
                initialValue: _relationship,
                decoration: const InputDecoration(
                  labelText: 'You are their…',
                  prefixIcon: Icon(Icons.family_restroom_rounded),
                ),
                items: const [
                  DropdownMenuItem(value: 'parent', child: Text('Parent')),
                  DropdownMenuItem(value: 'guardian', child: Text('Guardian')),
                ],
                onChanged: (value) =>
                    setState(() => _relationship = value ?? 'parent'),
              ),
            ),
            if (_serverError != null) ...[
              Gap.l,
              Reveal(
                child: SoftNote(
                  text: _serverError!,
                  icon: Icons.person_search_rounded,
                  color: scheme.warning,
                ),
              ),
            ],
            Gap.xl,
            Reveal(
              index: 3,
              child: BusyButton(
                onPressed: _link,
                icon: Icons.link_rounded,
                label: 'Link child',
              ),
            ),
            Gap.xl,
            const Reveal(
              index: 4,
              child: SoftNote(
                text: 'Linking lets you see how they are doing and what would help '
                    'at home. It does not let you read their conversations with '
                    'their tutor — a student has to be able to ask a question '
                    'without their parent reading it.',
                icon: Icons.lock_outline_rounded,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
