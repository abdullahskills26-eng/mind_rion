import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'parent_widgets.dart';

/// The parent's front door: who you are linked to, and nothing else.
///
/// No aggregate score across children, no "your best performer" — the moment an
/// app puts two siblings on the same axis it has become a scoreboard, which is
/// the one thing this product promises never to be.
class ParentHome extends ConsumerWidget {
  const ParentHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final user = ref.watch(currentUserProvider);
    final children = ref.watch(childrenProvider);

    Future<void> refresh() async {
      ref.invalidate(childrenProvider);
      await ref.read(childrenProvider.future);
    }

    return Scaffold(
      body: SafeArea(
        child: children.when(
          loading: () => const Loading(message: 'Fetching your family…'),
          error: (error, _) => ErrorView(error: error, onRetry: refresh),
          data: (list) => RefreshIndicator(
            onRefresh: refresh,
            child: list.isEmpty
                ? _NoChildren(onLink: () => context.push('/parent/link'))
                : ListView(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 48),
                    children: [
                      Reveal(
                        child: Text(
                          _greeting(user?.firstName),
                          style: t.textTheme.headlineMedium,
                        ),
                      ),
                      Gap.s,
                      Reveal(
                        child: Text(
                          list.length == 1
                              ? 'Here is how ${list.first.firstName} is getting on.'
                              : 'Here is how your children are getting on.',
                          style: t.textTheme.bodyLarge?.copyWith(
                            color: t.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Gap.xxl,
                      for (final (i, child) in list.indexed) ...[
                        Reveal(
                          index: i + 1,
                          child: _ChildCard(
                            child: child,
                            onOpen: () =>
                                context.push('/parent/children/${child.id}'),
                            onUnlink: () => _unlink(context, ref, child),
                          ),
                        ),
                        Gap.l,
                      ],
                      Gap.s,
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => context.push('/parent/link'),
                          icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                          label: const Text('Link another child'),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  static String _greeting(String? firstName) {
    final hour = DateTime.now().hour;
    final part = hour < 12
        ? 'Good morning'
        : hour < 18
            ? 'Good afternoon'
            : 'Good evening';
    return firstName == null || firstName.isEmpty ? part : '$part, $firstName';
  }

  Future<void> _unlink(BuildContext context, WidgetRef ref, Child child) async {
    final ok = await confirmDialog(
      context,
      title: 'Unlink ${child.firstName}?',
      message:
          'You will stop seeing ${child.firstName}\'s progress and summaries. '
          'Nothing is deleted from their account, and you can link them again '
          'with their email at any time.',
      confirmLabel: 'Unlink',
    );
    if (!ok || !context.mounted) return;

    try {
      await ref.read(parentActionsProvider).unlink(child.id);
      if (context.mounted) showDone(context, '${child.firstName} was unlinked.');
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }
}

// ---------------------------------------------------------------------------

class _ChildCard extends StatelessWidget {
  const _ChildCard({
    required this.child,
    required this.onOpen,
    required this.onUnlink,
  });

  final Child child;
  final VoidCallback onOpen;
  final VoidCallback onUnlink;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    final subtitle = [
      if (child.gradeLevel?.isNotEmpty == true) child.gradeLevel!,
      if (child.school?.isNotEmpty == true) child.school!,
    ].join(' · ');

    return GestureDetector(
      onLongPress: onUnlink,
      child: Panel(
        onTap: onOpen,
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            ChildAvatar(child.initials, size: 56),
            Gap.l,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    child.name.isEmpty ? child.email : child.name,
                    style: t.textTheme.titleLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle.isEmpty ? child.email : subtitle,
                    style: t.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_horiz_rounded, color: scheme.onSurfaceVariant),
              tooltip: 'Options',
              onSelected: (value) {
                if (value == 'open') onOpen();
                if (value == 'unlink') onUnlink();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'open',
                  child: Text('See how they are doing'),
                ),
                PopupMenuItem(
                  value: 'unlink',
                  child: Text(
                    'Unlink ${child.firstName}',
                    style: TextStyle(color: scheme.error),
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

/// The common demo case: a brand-new parent account. This has to read as a
/// beginning, not as a broken screen.
class _NoChildren extends StatelessWidget {
  const _NoChildren({required this.onLink});

  final VoidCallback onLink;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: EmptyState(
            icon: Icons.family_restroom_rounded,
            title: 'Link your first child',
            message:
                'You link a child using the email address on their Mindrion '
                'account — so they need to sign up as a student first.\n\n'
                'Once they are linked, Gemma will read their work and tell you, '
                'in plain language, how they are getting on and one thing you can '
                'do to help.',
            action: FilledButton.icon(
              onPressed: onLink,
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: const Text('Link a child'),
            ),
          ),
        ),
      ),
    );
  }
}
