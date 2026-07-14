import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../core/ai_service.dart';

/// The shared widget kit.
///
/// Three dashboards, one visual language. Every card, stat, meter, empty state
/// and error state comes from here — which is what makes the student, teacher
/// and parent products feel like one app, and what makes dark mode work without
/// a single brightness check in a feature file.
///
/// Everything below takes its colours from `Theme.of(context).colorScheme`.
/// Nothing is hardcoded.

// ---------------------------------------------------------------------------
// Containers
// ---------------------------------------------------------------------------

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.onTap,
    this.tint,
    this.filled = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  /// Overrides the accent. Defaults to the role's primary.
  final Color? tint;

  /// A filled panel is how the app says "this one matters" without shouting.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = tint ?? scheme.primary;
    final isDark = scheme.brightness == Brightness.dark;

    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: padding,
      decoration: BoxDecoration(
        color: filled
            ? accent.withValues(alpha: isDark ? 0.16 : 0.07)
            : (isDark ? scheme.surfaceContainer : scheme.surface),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: filled
              ? accent.withValues(alpha: isDark ? 0.35 : 0.25)
              : scheme.outlineVariant,
        ),
      ),
      child: child,
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: content,
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.subtitle, this.action});

  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.textTheme.titleLarge),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(subtitle!,
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ],
              ],
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Data display
// ---------------------------------------------------------------------------

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.value,
    required this.label,
    this.icon,
    this.color,
  });

  final String value;
  final String label;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tint = color ?? t.colorScheme.primary;

    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 19, color: tint),
            const SizedBox(height: 10),
          ],
          Text(
            value,
            style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: t.textTheme.bodySmall
                ?.copyWith(color: t.colorScheme.onSurfaceVariant),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// A 0–100 measure as a labelled bar. The colour comes from
/// `ColorScheme.forScore`, so the same score reads the same everywhere.
class Meter extends StatelessWidget {
  const Meter({
    super.key,
    required this.label,
    required this.value,
    this.trailing,
    this.color,
  });

  final String label;

  /// 0–100.
  final double value;
  final String? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tint = color ?? t.colorScheme.forScore(value);
    final fraction = (value / 100).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: t.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: t.colorScheme.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              trailing ?? '${value.round()}',
              style: t.textTheme.labelLarge
                  ?.copyWith(color: tint, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: fraction),
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => LinearProgressIndicator(
              value: v,
              minHeight: 7,
              backgroundColor: tint.withValues(alpha: 0.15),
              valueColor: AlwaysStoppedAnimation(tint),
            ),
          ),
        ),
      ],
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color, this.icon, this.filled = false});

  final String text;
  final Color? color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = color ?? scheme.onSurfaceVariant;
    final fg = filled ? scheme.surface : tint;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: icon == null ? 10 : 8, vertical: 5),
      decoration: BoxDecoration(
        color: filled ? tint : tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: filled ? null : Border.all(color: tint.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12.5, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

/// A score, big and colour-coded. Used on submissions and assessments.
class ScoreBadge extends StatelessWidget {
  const ScoreBadge(this.score, {super.key, this.size = 64, this.label});

  /// 0–100.
  final double score;
  final double size;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tint = t.colorScheme.forScore(score);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        shape: BoxShape.circle,
        border: Border.all(color: tint.withValues(alpha: 0.4), width: 2),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${score.round()}',
            style: t.textTheme.titleLarge?.copyWith(
              color: tint,
              fontWeight: FontWeight.w800,
              fontSize: size * 0.32,
            ),
          ),
          if (label != null)
            Text(
              label!,
              style: TextStyle(
                fontSize: size * 0.14,
                fontWeight: FontWeight.w700,
                color: tint.withValues(alpha: 0.8),
              ),
            ),
        ],
      ),
    );
  }
}

/// Marks content that Gemma wrote. The app never blurs the line between what a
/// model generated and what a person or the database supplied.
class AIBadge extends StatelessWidget {
  const AIBadge({super.key, this.model = '', this.compact = false});

  final String model;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Pill(
      compact ? 'AI' : 'Gemma 4',
      icon: Icons.auto_awesome_rounded,
      color: scheme.primary,
    );
  }
}

// ---------------------------------------------------------------------------
// States
// ---------------------------------------------------------------------------

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: t.colorScheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(icon,
                  size: 30, color: t.colorScheme.onPrimaryContainer),
            ),
            Gap.l,
            Text(title,
                textAlign: TextAlign.center, style: t.textTheme.titleLarge),
            Gap.s,
            Text(
              message,
              textAlign: TextAlign.center,
              style: t.textTheme.bodyMedium
                  ?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
            if (action != null) ...[Gap.xl, action!],
          ],
        ),
      ),
    );
  }
}

/// The error state.
///
/// [AIException] is handled specially: when Gemma is not configured, retrying
/// is pointless, so the user gets a setup instruction rather than a button that
/// will fail again.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final isAI = error is AIException;
    final isConfig = isAI && (error as AIException).isConfigError;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isConfig
                  ? Icons.key_off_rounded
                  : isAI
                      ? Icons.auto_awesome_outlined
                      : Icons.cloud_off_rounded,
              size: 40,
              color: t.colorScheme.onSurfaceVariant,
            ),
            Gap.l,
            Text(
              isConfig
                  ? 'The AI is not connected'
                  : isAI
                      ? 'Gemma could not answer'
                      : 'Something went wrong',
              style: t.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            Gap.s,
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: t.textTheme.bodySmall
                  ?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
            // Retrying a missing API key just fails again. Don't offer it.
            if (onRetry != null && !isConfig) ...[
              Gap.l,
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class Loading extends StatelessWidget {
  const Loading({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 2.6),
          ),
          if (message != null) ...[
            Gap.l,
            Text(message!,
                textAlign: TextAlign.center,
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}

/// Shown while Gemma is thinking. A model call takes seconds, not milliseconds,
/// so a plain spinner reads as a hang — this says what is happening.
class AIThinking extends StatelessWidget {
  const AIThinking({super.key, this.message = 'Gemma is thinking…'});

  final String message;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Pulse(color: t.colorScheme.primary),
          Gap.l,
          Text(message, style: t.textTheme.titleMedium),
          Gap.xs,
          Text(
            'This takes a few seconds.',
            style: t.textTheme.bodySmall
                ?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _Pulse extends StatefulWidget {
  const _Pulse({required this.color});
  final Color color;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: Tween(begin: 0.85, end: 1.12)
          .animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
      child: FadeTransition(
        opacity: Tween(begin: 0.6, end: 1.0)
            .animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.auto_awesome_rounded,
              color: widget.color, size: 26),
        ),
      ),
    );
  }
}

/// Staggered entry. Cheap polish that makes a list feel considered rather than
/// dumped on the screen.
class Reveal extends StatelessWidget {
  const Reveal({super.key, required this.child, this.index = 0});

  final Widget child;
  final int index;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 320 + (index.clamp(0, 8) * 55)),
      curve: Curves.easeOutCubic,
      builder: (_, v, child) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, (1 - v) * 14), child: child),
      ),
      child: child,
    );
  }
}

/// A button that shows its own spinner while its action is in flight, and
/// cannot be double-tapped.
class BusyButton extends StatefulWidget {
  const BusyButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.expand = true,
  });

  final Future<void> Function() onPressed;
  final String label;
  final IconData? icon;
  final bool expand;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final button = FilledButton.icon(
      onPressed: _busy ? null : _run,
      icon: _busy
          ? const SizedBox(
              width: 17,
              height: 17,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : Icon(widget.icon ?? Icons.arrow_forward_rounded, size: 18),
      label: Text(_busy ? 'Working…' : widget.label),
    );

    return widget.expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// Show an error as a snack bar, with the AI case worded correctly.
void showError(BuildContext context, Object error) {
  final scheme = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('$error'),
        backgroundColor: scheme.errorContainer,
        showCloseIcon: true,
        duration: const Duration(seconds: 6),
      ),
    );
}

void showDone(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
