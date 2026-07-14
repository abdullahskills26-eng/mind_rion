import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';

/// One topic — the teacher's lecture notes.
///
/// This is a reading screen and nothing else. Wide line height, a measured
/// column width, no cards fighting the text. The one action is the resource link
/// the teacher attached, if there is one.
class TopicScreen extends ConsumerWidget {
  const TopicScreen({
    super.key,
    required this.topicId,
    this.classId,
    this.topic,
  });

  final String topicId;

  /// Present when the topic was opened from a class list — lets a cold deep-link
  /// still find the topic.
  final String? classId;

  /// Handed over on push, so the notes render without a second round trip.
  final Topic? topic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final given = topic;
    if (given != null) return _TopicView(topic: given);

    final id = classId;
    if (id == null || id.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Topic')),
        body: const EmptyState(
          icon: Icons.article_outlined,
          title: 'Open this topic from your class',
          message:
              'Go to Classes, pick the class, and choose the topic from the '
              'list to read the notes.',
        ),
      );
    }

    final topics = ref.watch(classTopicsProvider(id));

    return topics.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('Topic')),
        body: const Loading(message: 'Loading the notes…'),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('Topic')),
        body: ErrorView(
          error: error,
          onRetry: () => ref.invalidate(classTopicsProvider(id)),
        ),
      ),
      data: (data) {
        final found = data.where((t) => t.id == topicId).toList();
        if (found.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('Topic')),
            body: const EmptyState(
              icon: Icons.search_off_rounded,
              title: 'That topic is gone',
              message:
                  'Your teacher may have removed it. Everything else in the '
                  'class is still there.',
            ),
          );
        }
        return _TopicView(topic: found.first);
      },
    );
  }
}

class _TopicView extends StatelessWidget {
  const _TopicView({required this.topic});

  final Topic topic;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final url = topic.resourceUrl;
    final paragraphs = topic.content
        .split(RegExp(r'\n{2,}'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(topic.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 56),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Reveal(
                  child: Text(
                    topic.title,
                    style: t.textTheme.headlineMedium?.copyWith(height: 1.2),
                  ),
                ),
                Gap.xl,
                if (paragraphs.isEmpty)
                  const EmptyState(
                    icon: Icons.notes_rounded,
                    title: 'No notes on this topic',
                    message:
                        'Your teacher created the topic but has not written the '
                        'lecture notes yet.',
                  )
                else
                  for (var i = 0; i < paragraphs.length; i++)
                    Reveal(
                      index: i,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 18),
                        child: SelectableText(
                          paragraphs[i],
                          style: t.textTheme.bodyLarge?.copyWith(
                            fontSize: 16.5,
                            height: 1.7,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                if (url != null && url.isNotEmpty) ...[
                  Gap.l,
                  Panel(
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: url));
                      if (context.mounted) {
                        showDone(context, 'Link copied');
                      }
                    },
                    child: Row(
                      children: [
                        Icon(Icons.link_rounded, color: scheme.primary),
                        Gap.m,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Extra resource',
                                  style: t.textTheme.titleMedium),
                              const SizedBox(height: 2),
                              Text(
                                url,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: t.textTheme.bodySmall
                                    ?.copyWith(color: scheme.primary),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.copy_rounded,
                            size: 18, color: scheme.onSurfaceVariant),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
