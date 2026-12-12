import 'package:flutter/material.dart';

import '../../../theme.dart';
import '../../../widgets/common.dart';
import '../data/leaderboard_models.dart';

Future<void> showPointsSheet(BuildContext context, LeaderboardMe me) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.white,
  builder: (_) => PointsSheet(me: me),
);

/// "How points work": the user's points per goal and the rule behind each one.
class PointsSheet extends StatelessWidget {
  const PointsSheet({super.key, required this.me});

  final LeaderboardMe me;

  @override
  Widget build(BuildContext context) {
    final small = ts(13, FontWeight.w400, AppColors.muted);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            Row(
              spacing: 10,
              children: [
                Expanded(child: Text('How points work', style: ts(20, FontWeight.w700))),
                SquareIconButton(
                  icon: Icons.close_rounded,
                  label: 'Close',
                  onTap: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
            Text('Reach your own goals to earn points. Going over a goal gives no extra points.', style: small),
            PointsBreakdown(me: me),
            Text(
              "Ties are broken by today's Health Score. The day resets at 00:00 Jakarta time. "
              'The points per goal are provisional weights and may change.',
              style: small,
            ),
          ],
        ),
      ),
    );
  }
}

/// PRD section 2. The server sends the points; these only explain them.
const _goals = {
  'exercise': ('Exercise', '30 active minutes earn full points.'),
  'protein': ('Protein', 'Counts toward your own daily protein target, based on your age and sex.'),
  'steps': ('Steps', 'Counts toward your steps target (8,000 unless you set your own).'),
  'water': ('Water', 'Counts toward your own daily water target.'),
  'sleep': ('Sleep', 'Full points inside the recommended range for your age, fewer outside it.'),
  'stress': ('Stress check-in', 'One check-in a day earns all points. Any rating counts.'),
};

/// Today's total and one progress bar per goal.
class PointsBreakdown extends StatelessWidget {
  const PointsBreakdown({super.key, required this.me});

  final LeaderboardMe me;

  @override
  Widget build(BuildContext context) {
    final total = ts(15, FontWeight.w800, AppColors.greenDeep);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: AppColors.greenTint, borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              Expanded(child: Text('Today', style: total)),
              Text('${me.points} / 100 pts', style: total),
            ],
          ),
        ),
        for (final goal in me.breakdown) _GoalRow(goal),
      ],
    );
  }
}

class _GoalRow extends StatelessWidget {
  const _GoalRow(this.goal);

  final GoalPoints goal;

  @override
  Widget build(BuildContext context) {
    final GoalPoints(:key, :earned, :max) = goal;
    // A goal added on the server later still shows its points.
    final (label, rule) = _goals[key] ?? (key, '');
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$label, $earned of $max points. $rule',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: ts(14, FontWeight.w700))),
              Text('$earned / $max', style: ts(14, FontWeight.w700)),
            ],
          ),
          ProgressBar(value: max > 0 ? earned / max : 0, color: AppColors.green),
          if (rule.isNotEmpty) Text(rule, style: ts(12, FontWeight.w400, AppColors.muted)),
        ],
      ),
    );
  }
}
