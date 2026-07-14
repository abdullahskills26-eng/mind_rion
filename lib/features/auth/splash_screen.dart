import 'package:flutter/material.dart';

import '../../app/theme.dart';

/// Shown while we ask the server whether the stored token is still valid.
///
/// It exists so a returning user never sees the sign-in screen flash before
/// being bounced to their dashboard.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);

    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppTheme.studentSeed,
                    Color.lerp(AppTheme.studentSeed, Colors.white, 0.28)!,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(22),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.studentSeed.withValues(alpha: 0.3),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(Icons.school_rounded,
                  color: Colors.white, size: 38),
            ),
            Gap.xl,
            Text('Mindrion', style: t.textTheme.headlineSmall),
            Gap.xs,
            Text(
              'Powered by Gemma 4',
              style: t.textTheme.bodySmall
                  ?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
            Gap.xxl,
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
          ],
        ),
      ),
    );
  }
}
