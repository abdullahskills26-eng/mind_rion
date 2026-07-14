import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/models.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'student_widgets.dart';

/// The AI tutor.
///
/// The tutor is given what the platform already knows about this student, so it
/// does not explain loops from scratch to someone who has been graded well on
/// loops three times. Every word on the assistant side of this screen came from
/// Gemma; when Gemma fails, the student is told, and the bubble never appears.
class TutorScreen extends ConsumerStatefulWidget {
  const TutorScreen({super.key});

  @override
  ConsumerState<TutorScreen> createState() => _TutorScreenState();
}

class _TutorScreenState extends ConsumerState<TutorScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  /// Messages added since the history loaded. Kept locally so the reply lands
  /// instantly instead of after a refetch.
  final List<ChatMessage> _added = [];
  bool _waiting = false;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty || _waiting) return;

    setState(() {
      _added.add(ChatMessage(role: 'user', content: text, pending: true));
      _input.clear();
      _waiting = true;
    });
    _scrollToEnd();

    try {
      final reply = await ai.ask(text);
      if (!mounted) return;
      setState(() {
        final i = _added.lastIndexWhere((m) => m.isUser && m.pending);
        if (i >= 0) {
          _added[i] = ChatMessage(role: 'user', content: _added[i].content);
        }
        _added.add(reply);
        _waiting = false;
      });
      _scrollToEnd();
    } catch (error) {
      if (!mounted) return;
      // No reply means no reply. Take the optimistic message back out, hand the
      // student their words back, and say what went wrong.
      setState(() {
        final i = _added.lastIndexWhere((m) => m.isUser && m.pending);
        if (i >= 0) _added.removeAt(i);
        _waiting = false;
        _input.text = text;
      });
      showError(context, error);
    }
  }

  Future<void> _clear() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear this chat?'),
        content: const Text(
          'Every message in this conversation is deleted. The tutor still knows '
          'your work and your assessments — only the chat goes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      await ai.clearChat();
      if (!mounted) return;
      setState(_added.clear);
      ref.invalidate(chatHistoryProvider);
      if (mounted) showDone(context, 'Chat cleared');
    } catch (error) {
      if (!mounted) return;
      showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(chatHistoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Tutor'),
        actions: [
          IconButton(
            tooltip: 'Clear chat',
            onPressed: _clear,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
          const ProfileAction(),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: history.when(
              loading: () => const Loading(message: 'Loading your chat…'),
              error: (error, _) => ErrorView(
                error: error,
                onRetry: () => ref.invalidate(chatHistoryProvider),
              ),
              data: (loaded) {
                final messages = [...loaded, ..._added];
                if (messages.isEmpty && !_waiting) {
                  return _TutorIntro(onPick: _send);
                }

                return ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                  itemCount: messages.length + (_waiting ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (i >= messages.length) return const _TypingBubble();
                    return _Bubble(message: messages[i]);
                  },
                );
              },
            ),
          ),
          _Composer(
            controller: _input,
            busy: _waiting,
            onSend: () => _send(),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Empty state
// ---------------------------------------------------------------------------

class _TutorIntro extends StatelessWidget {
  const _TutorIntro({required this.onPick});

  final Future<void> Function(String) onPick;

  static const _suggestions = [
    'Explain recursion',
    'Help me prepare for my exam',
    'Explain this in Urdu',
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
      children: [
        Gap.xxl,
        Center(
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.auto_awesome_rounded,
                size: 30, color: scheme.onPrimaryContainer),
          ),
        ),
        Gap.l,
        Text('Ask your tutor anything',
            textAlign: TextAlign.center, style: t.textTheme.titleLarge),
        Gap.s,
        Text(
          'It knows your classes, your marked work and your learning profile — '
          'so it starts from where you actually are, not from chapter one.',
          textAlign: TextAlign.center,
          style: t.textTheme.bodyMedium
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
        Gap.xl,
        for (final s in _suggestions)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              onTap: () => onPick(s),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(Icons.chat_bubble_outline_rounded,
                      size: 17, color: scheme.primary),
                  Gap.m,
                  Expanded(child: Text(s, style: t.textTheme.bodyLarge)),
                  Icon(Icons.north_east_rounded,
                      size: 15, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Bubbles
// ---------------------------------------------------------------------------

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final isUser = message.isUser;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment:
            isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isUser) ...[
            Container(
              width: 30,
              height: 30,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.auto_awesome_rounded,
                  size: 15, color: scheme.onPrimaryContainer),
            ),
          ],
          Flexible(
            child: Opacity(
              opacity: message.pending ? 0.65 : 1,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: isUser
                      ? scheme.primary
                      : (scheme.brightness == Brightness.dark
                          ? scheme.surfaceContainerHigh
                          : scheme.surfaceContainerLow),
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18),
                    topRight: const Radius.circular(18),
                    bottomLeft: Radius.circular(isUser ? 18 : 4),
                    bottomRight: Radius.circular(isUser ? 4 : 18),
                  ),
                  border: isUser
                      ? null
                      : Border.all(color: scheme.outlineVariant),
                ),
                child: _RichContent(
                  content: message.content,
                  color: isUser ? scheme.onPrimary : scheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Splits on ``` fences and renders the code parts in monospace on their own
/// surface. Not a markdown engine — just enough that a code answer is readable.
class _RichContent extends StatelessWidget {
  const _RichContent({required this.content, required this.color});

  final String content;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final parts = content.split('```');

    if (parts.length == 1) {
      return SelectableText(
        content,
        style: t.textTheme.bodyMedium?.copyWith(color: color, height: 1.5),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < parts.length; i++)
          if (parts[i].trim().isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: i == parts.length - 1 ? 0 : 10),
              child: i.isEven
                  ? SelectableText(
                      parts[i].trim(),
                      style: t.textTheme.bodyMedium
                          ?.copyWith(color: color, height: 1.5),
                    )
                  : _CodeBlock(raw: parts[i]),
            ),
      ],
    );
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.raw});

  final String raw;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    // The first line of a fence is usually the language.
    final lines = raw.split('\n');
    final first = lines.isEmpty ? '' : lines.first.trim();
    final hasLanguage =
        first.isNotEmpty && !first.contains(' ') && lines.length > 1;
    final language = hasLanguage ? first : '';
    final code = (hasLanguage ? lines.skip(1).join('\n') : raw).trim();

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 0),
            child: Row(
              children: [
                Text(
                  language.isEmpty ? 'code' : language,
                  style: t.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Copy',
                  visualDensity: VisualDensity.compact,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (context.mounted) showDone(context, 'Code copied');
                  },
                  icon: Icon(Icons.copy_rounded,
                      size: 15, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectableText(
                code,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13,
                  height: 1.5,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.auto_awesome_rounded,
                size: 15, color: scheme.onPrimaryContainer),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: scheme.brightness == Brightness.dark
                  ? scheme.surfaceContainerHigh
                  : scheme.surfaceContainerLow,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(4),
                bottomRight: Radius.circular(18),
              ),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: _Dot(delay: i * 180),
                  ),
                Text(
                  'Gemma is typing',
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatefulWidget {
  const _Dot({required this.delay});

  final int delay;

  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) _c.repeat(reverse: true);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FadeTransition(
      opacity: Tween<double>(begin: 0.25, end: 1).animate(_c),
      child: Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Composer
// ---------------------------------------------------------------------------

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.busy,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool busy;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(
          color: scheme.brightness == Brightness.dark
              ? scheme.surfaceContainer
              : scheme.surface,
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 5,
                enabled: !busy,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: InputDecoration(
                  hintText: busy ? 'Gemma is replying…' : 'Ask anything…',
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 14),
                ),
              ),
            ),
            Gap.s,
            SizedBox(
              width: 52,
              height: 52,
              child: FilledButton(
                onPressed: busy ? null : onSend,
                style: FilledButton.styleFrom(
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.arrow_upward_rounded, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
