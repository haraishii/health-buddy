import 'package:flutter/material.dart';

import '../../../../theme.dart';
import '../../../../widgets/common.dart';

/// Placeholder: the full ranking comes in the next leaderboard change.
class LeaderboardScreen extends StatelessWidget {
  const LeaderboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          children: [
            const BackHeader('Daily leaderboard'),
            const SizedBox(height: 14),
            AppCard(child: Text('The full ranking is coming soon.', style: ts(14, FontWeight.w400, AppColors.muted))),
          ],
        ),
      ),
    );
  }
}
