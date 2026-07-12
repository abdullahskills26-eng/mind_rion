import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'parent_widgets.dart';

/// The parent's front door.
///
/// One card per child. No marks, no averages, no league table — just who they
/// are and whether they are okay. If a child is burning out, that fact is on
/// this screen without a single tap, because it is the only thing here a parent
/// can act on today.
class ParentHome extends ConsumerWidget {
  const ParentHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final children = ref.watch(childrenProvider);

    Future<void> refresh() async => ref.invalidate(childrenProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mindrion'),
        actions: [
          IconButton(
            tooltip: 'Link a child',
            onPressed: () => context.push('/parent/link'),
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: children.when(
        loading: () => const Loading(message: 'Fetching your children…'),
        error: (error, _) => PullToRefresh(
          onRefresh: refresh,
          child: ErrorState(error: error, onRetry: refresh),
        ),
        data: (list) => PullToRefresh(
          onRefresh: refresh,
          child: list.isEmpty
              ? _NoChildren(onLink: () => context.push('/parent/link'))
              : _Children(list: list, firstName: user?.firstName),
        ),
      ),
    );
  }
}

class _Children extends StatelessWidget {
  const _Children({required this.list, this.firstName});

  final List<Child> list;
  final String? firstName;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final greeting =
        firstName == null ? parentGreeting() : '${parentGreeting()}, $firstName';

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(greeting, style: text.displaySmall),
          Gap.s,
          Text(
            list.length == 1
                ? 'Here is how ${list.first.firstName} is growing.'
                : 'Here is how your children are growing.',
            style: text.bodyLarge?.copyWith(color: AppTheme.inkSoft),
          ),
          Gap.xl,
          for (final child in list) ...[
            _ChildCard(child: child),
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
    );
  }
}

/// Each card fetches its own child's wellbeing. One slow or failing check never
/// takes the whole list down with it — the card simply stays quiet.
class _ChildCard extends ConsumerWidget {
  const _ChildCard({required this.child});

  final Child child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final wellbeing = ref.watch(childWellbeingProvider(child.id));
    final status = wellbeing.valueOrNull?.status ?? 'healthy';
    final tone = WellbeingTone.of(status);
    final atRisk = wellbeing.valueOrNull?.isAtRisk ?? false;

    final subtitle = [
      if (child.gradeLevel != null && child.gradeLevel!.isNotEmpty)
        child.gradeLevel!,
      if (child.school != null && child.school!.isNotEmpty) child.school!,
    ].join(' · ');

    return Panel(
      onTap: () => context.push('/parent/children/${child.id}'),
      tinted: atRisk,
      accent: AppTheme.critical,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ChildAvatar(child.initials),
              Gap.l,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(child.name, style: text.titleLarge),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(subtitle, style: text.bodySmall),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.inkFaint),
            ],
          ),
          Gap.l,
          wellbeing.when(
            // A wellbeing check is a nicety on this screen, not the point of it.
            // Neither a spinner nor a failure should shout.
            loading: () => Text('Checking in…', style: text.bodySmall),
            error: (_, __) => const SizedBox.shrink(),
            data: (data) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    WellbeingBadge(data.status),
                    if (!atRisk && data.status != 'watch') ...[
                      Gap.s,
                      Expanded(
                        child: Text(
                          'Studying at a healthy pace',
                          style: text.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
                if (data.message.isNotEmpty && !data.isHealthy) ...[
                  Gap.m,
                  Text(
                    data.message,
                    style: text.bodyMedium?.copyWith(
                      color: atRisk ? AppTheme.ink : AppTheme.inkSoft,
                      fontWeight: atRisk ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ],
                if (atRisk && data.action.isNotEmpty) ...[
                  Gap.m,
                  Row(
                    children: [
                      Icon(Icons.arrow_forward_rounded, size: 14, color: tone.color),
                      Gap.s,
                      Expanded(
                        child: Text(
                          data.action,
                          style: text.bodySmall?.copyWith(
                            color: tone.color,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NoChildren extends StatelessWidget {
  const _NoChildren({required this.onLink});

  final VoidCallback onLink;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.family_restroom_rounded,
      title: 'No children linked yet',
      message:
          'Link a child using the email address on their Mindrion account. '
          'They need to sign up as a student first — once they have, their '
          'growth and wellbeing show up here.',
      action: ElevatedButton.icon(
        onPressed: onLink,
        icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
        label: const Text('Link a child'),
      ),
    );
  }
}
