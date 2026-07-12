import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../providers/data_providers.dart';
import '../../widgets/kit.dart';
import 'student_widgets.dart';

/// The AI Whiteboard.
///
/// Photograph your handwritten notes and get back: what you actually wrote, what
/// is WRONG in it, a corrected version, and flashcards. When no vision model is
/// connected the backend says so — and this screen says so too. A plausible
/// transcription of a page nobody read would be the single most damaging thing
/// this product could do.
const _noteSubjects = [
  'General',
  'Mathematics',
  'Physics',
  'Chemistry',
  'Biology',
  'English',
  'History',
];

class NotesScreen extends ConsumerStatefulWidget {
  const NotesScreen({super.key});

  @override
  ConsumerState<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends ConsumerState<NotesScreen> {
  final _picker = ImagePicker();

  String _subject = 'General';
  File? _image;
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _result;

  Future<void> _pick(ImageSource source) async {
    setState(() => _error = null);

    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 88,
        maxWidth: 2000,
      );
      if (picked == null || !mounted) return;
      setState(() {
        _image = File(picked.path);
        _result = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not open the camera or gallery: $error');
    }
  }

  Future<void> _upload() async {
    final image = _image;
    if (image == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final result = await ref
          .read(studentActionsProvider)
          .uploadNote(image, subject: _subject);
      if (!mounted) return;
      setState(() {
        _result = result;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final past = ref.watch(notesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('AI Whiteboard')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
          children: [
            Text('Photograph your notes', style: text.headlineSmall),
            Gap.s,
            Text(
              'It reads your handwriting, finds what is actually wrong in it, '
              'rewrites it properly, and turns it into flashcards.',
              style: text.bodyMedium,
            ),
            Gap.l,
            _Picker(
              image: _image,
              onCamera: () => _pick(ImageSource.camera),
              onGallery: () => _pick(ImageSource.gallery),
              onClear: () => setState(() {
                _image = null;
                _result = null;
              }),
            ),
            Gap.l,
            Text('Subject', style: text.titleMedium),
            Gap.m,
            ChoiceChips<String>(
              values: _noteSubjects,
              selected: _subject,
              onChanged: (v) => setState(() => _subject = v),
              label: (v) => v,
            ),
            Gap.xl,
            BusyButton(
              label: 'Analyse my notes',
              busyLabel: 'Reading your handwriting…',
              icon: Icons.auto_fix_high_rounded,
              busy: _busy,
              onPressed: _image == null ? null : _upload,
            ),
            if (_error != null) ...[
              Gap.l,
              InlineError(_error!, onRetry: _upload),
            ],
            if (_result != null) ...[
              Gap.xl,
              _Analysis(_result!),
            ],
            Gap.xxl,
            const SectionHeader('Your past notes'),
            past.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Loading(),
              ),
              error: (error, _) => ErrorState(
                error: error,
                onRetry: () => ref.invalidate(notesProvider),
              ),
              data: (notes) => notes.isEmpty
                  ? const EmptyState(
                      icon: Icons.photo_library_outlined,
                      title: 'No notes yet',
                      message:
                          'Every page you upload is kept here with its errors '
                          'and flashcards, so you can come back to it.',
                    )
                  : Column(
                      children: [
                        for (final note in notes) ...[
                          _PastNote(note),
                          Gap.m,
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _Picker extends StatelessWidget {
  const _Picker({
    required this.image,
    required this.onCamera,
    required this.onGallery,
    required this.onClear,
  });

  final File? image;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    if (image != null) {
      return Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Image.file(
              image!,
              width: double.infinity,
              height: 240,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                height: 240,
                color: AppTheme.surface,
                alignment: Alignment.center,
                child: const Text('Could not preview that image'),
              ),
            ),
          ),
          Positioned(
            top: 10,
            right: 10,
            child: Material(
              color: AppTheme.ink.withValues(alpha: 0.65),
              shape: const CircleBorder(),
              child: IconButton(
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded,
                    size: 18, color: Colors.white),
              ),
            ),
          ),
        ],
      );
    }

    return Row(
      children: [
        Expanded(
          child: QuickAction(
            icon: Icons.photo_camera_rounded,
            label: 'Take a photo',
            onTap: onCamera,
          ),
        ),
        Gap.m,
        Expanded(
          child: QuickAction(
            icon: Icons.photo_library_rounded,
            label: 'From gallery',
            color: AppTheme.info,
            onTap: onGallery,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _Analysis extends StatelessWidget {
  const _Analysis(this.result);

  final Map<String, dynamic> result;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    final status = pickString(result, ['status']);
    final note = pickString(result, ['note']);

    final transcription =
        pickString(result, ['transcription', 'transcript', 'text']);

    // No vision model connected. Say exactly that — a fabricated transcription
    // would be worse than no feature at all.
    if (status == 'failed' || transcription == null) {
      return HonestNote(
        note ??
            'The server could not analyse this image and did not say why. '
                'Nothing has been transcribed.',
        title: 'Not analysed',
      );
    }


    final errors = _list(result['errors_found']);
    final improved = result['improved_notes'];
    final flashcards = _list(result['flashcards']);
    final source = pickString(result, ['analysed_by', 'generated_by']);

    return Reveal(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('What we read', style: text.titleLarge),
              ),
              if (source != null) SourceBadge(source),
            ],
          ),
          Gap.m,
          Panel(
            child: Text(
              transcription,
              style: text.bodyLarge?.copyWith(height: 1.6),
            ),
          ),
          if (errors.isNotEmpty) ...[
            Gap.xl,
            const SectionHeader(
              'What is wrong in your notes',
              subtitle: 'Revising from a wrong note is worse than not revising.',
            ),
            for (final error in errors) ...[
              _ErrorCard(error),
              Gap.m,
            ],
          ],
          if (improved != null) ...[
            Gap.l,
            const SectionHeader('Your notes, corrected'),
            Panel(
              tinted: true,
              accent: AppTheme.good,
              child: _Improved(improved),
            ),
          ],
          if (flashcards.isNotEmpty) ...[
            Gap.xl,
            SectionHeader(
              'Flashcards',
              subtitle: '${flashcards.length} from this page',
            ),
            for (final card in flashcards) ...[
              _Flashcard(card),
              Gap.m,
            ],
          ],
        ],
      ),
    );
  }

  static List<Map<String, dynamic>> _list(dynamic value) => value is List
      ? value
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList()
      : const [];
}

class _Improved extends StatelessWidget {
  const _Improved(this.improved);

  final dynamic improved;

  @override
  Widget build(BuildContext context) {
    final style =
        Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.6);

    if (improved is List) {
      final lines = (improved as List)
          .map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 7),
                    child: Icon(Icons.circle, size: 5, color: AppTheme.good),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(line, style: style)),
                ],
              ),
            ),
        ],
      );
    }

    return Text('$improved'.trim(), style: style);
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard(this.error);

  final Map<String, dynamic> error;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    final wrote = pickString(
        error, ['what_you_wrote', 'wrote', 'written', 'original', 'text']);
    final why = pickString(
        error, ['why_wrong', 'why', 'reason', 'explanation', 'issue']);
    final correction =
        pickString(error, ['correction', 'correct', 'should_be', 'fix']);

    if (wrote == null && why == null && correction == null) {
      final rows = remainingEntries(error, const {});
      if (rows.isEmpty) return const SizedBox.shrink();
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final row in rows) FactRow(row.key, row.value)],
        ),
      );
    }

    return Panel(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (wrote != null) ...[
            Text('YOU WROTE', style: text.labelSmall),
            Gap.xs,
            Text(
              wrote,
              style: text.bodyLarge?.copyWith(
                color: AppTheme.ink,
                decoration: TextDecoration.lineThrough,
                decorationColor: AppTheme.critical,
              ),
            ),
            Gap.m,
          ],
          if (why != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.close_rounded,
                    size: 16, color: AppTheme.critical),
                const SizedBox(width: 8),
                Expanded(child: Text(why, style: text.bodyMedium)),
              ],
            ),
            Gap.m,
          ],
          if (correction != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.good.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.check_rounded,
                      size: 16, color: AppTheme.good),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      correction,
                      style: text.bodyMedium
                          ?.copyWith(color: const Color(0xFF0F6E4E)),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Flashcard extends StatefulWidget {
  const _Flashcard(this.card);

  final Map<String, dynamic> card;

  @override
  State<_Flashcard> createState() => _FlashcardState();
}

class _FlashcardState extends State<_Flashcard> {
  bool _flipped = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final front =
        pickString(widget.card, ['front', 'question', 'q', 'prompt', 'term']);
    final back =
        pickString(widget.card, ['back', 'answer', 'a', 'definition']);

    if (front == null && back == null) return const SizedBox.shrink();

    return Panel(
      onTap: back == null ? null : () => setState(() => _flipped = !_flipped),
      padding: const EdgeInsets.all(18),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 180),
        alignment: Alignment.topLeft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(_flipped ? 'BACK' : 'FRONT', style: text.labelSmall),
                const Spacer(),
                if (back != null)
                  Icon(
                    _flipped
                        ? Icons.flip_to_front_rounded
                        : Icons.flip_to_back_rounded,
                    size: 15,
                    color: AppTheme.inkFaint,
                  ),
              ],
            ),
            Gap.s,
            Text(
              (_flipped ? back : front) ?? '',
              style: text.bodyLarge?.copyWith(
                color: AppTheme.ink,
                fontWeight: _flipped ? FontWeight.w500 : FontWeight.w700,
                height: 1.5,
              ),
            ),
            if (back != null && !_flipped) ...[
              Gap.s,
              Text('Tap to reveal', style: text.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _PastNote extends StatelessWidget {
  const _PastNote(this.note);

  final Map<String, dynamic> note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    final subject = pickString(note, ['subject']) ?? 'General';
    final status = pickString(note, ['status']);
    final raw = pickString(note, ['created_at', 'uploaded_at', 'date']);
    final when = raw == null ? null : DateTime.tryParse(raw);
    final transcription =
        pickString(note, ['transcription', 'transcript', 'text']);
    final failed = status == 'failed';

    return Panel(
      padding: const EdgeInsets.all(16),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppTheme.card,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          maxChildSize: 0.95,
          builder: (_, controller) => ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
            children: [_Analysis(note)],
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: (failed ? AppTheme.inkFaint : AppTheme.teacher)
                  .withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              failed ? Icons.image_not_supported_rounded : Icons.description_rounded,
              size: 18,
              color: failed ? AppTheme.inkFaint : AppTheme.teacher,
            ),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(subject, style: text.titleMedium)),
                    if (when != null)
                      Text(DateFormat('d MMM').format(when),
                          style: text.bodySmall),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  failed
                      ? 'Not analysed — no vision model was connected'
                      : (transcription ?? 'Tap to open'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded,
              size: 20, color: AppTheme.inkFaint),
        ],
      ),
    );
  }
}
