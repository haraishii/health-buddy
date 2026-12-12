import 'package:flutter/material.dart';

import '../../../../theme.dart';
import '../../../../widgets/api_builder.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/format.dart';
import '../../../../widgets/skeleton.dart';
import '../../data/leaderboard_models.dart';
import '../leaderboard_builder.dart';
import '../points_sheet.dart';

/// How many rows the ranking shows; a user below them gets the pinned "Your position" bar.
const _visibleRows = 10;

/// Today's ranking: the top 10, the user's own place and how the points are earned.
class LeaderboardScreen extends StatelessWidget {
  const LeaderboardScreen({super.key, required this.profileComplete});

  /// False when the server could not compute targets: protein, water and sleep then earn no points.
  final bool profileComplete;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(padding: EdgeInsets.fromLTRB(16, 20, 16, 14), child: BackHeader('Daily Leaderboard')),
            Expanded(
              child: LeaderboardBuilder(
                loading: const _LoadingRows(),
                errorBuilder: (context, retry) => ErrorState(
                  message: 'The ranking could not be loaded. Check your connection and try again.',
                  onRetry: retry,
                ),
                builder: (context, board) => _Board(board: board, profileComplete: profileComplete),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Board extends StatelessWidget {
  const _Board({required this.board, required this.profileComplete});

  final Leaderboard board;
  final bool profileComplete;

  @override
  Widget build(BuildContext context) {
    final me = board.me;
    final rank = me.rank;
    final rows = board.entries.take(_visibleRows).toList();
    final pinned = rank != null && !rows.any((e) => e.isMe);
    final hint = leaderboardHint(points: me.points, profileComplete: profileComplete);
    final countdown = resetCountdown(board.resetsAt, DateTime.now());
    final date = DateTime.tryParse(board.date) ?? DateTime.now();
    final note = ts(12, FontWeight.w400, AppColors.muted);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          // The list ends above the system navigation bar; the pinned bar leaves room for it itself.
          child: SafeArea(
            top: false,
            bottom: !pinned,
            child: AppRefresh(
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${fmtWeekdayShort(date)}, ${fmtShortDate(date)}', style: ts(14, FontWeight.w600)),
                            if (countdown != null)
                              Text('Resets in $countdown', style: ts(13, FontWeight.w400, AppColors.muted)),
                          ],
                        ),
                      ),
                      OutlineChipButton(
                        label: 'How points work',
                        icon: Icons.help_outline_rounded,
                        onTap: () => showPointsSheet(context, me),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (board.yesterday case final yesterday?)
                    _Note(
                      Icons.history_rounded,
                      'Yesterday you finished #${yesterday.rank} of ${yesterday.totalPlayers}',
                    ),
                  if (rank == null)
                    const _Note(
                      Icons.visibility_off_outlined,
                      'You are hidden from the ranking. Your points still count for you.',
                    ),
                  // "Start climbing" makes no sense without a rank.
                  if (hint != null && (rank != null || !profileComplete)) _Note(Icons.lightbulb_outline_rounded, hint),
                  if (rank == null)
                    AppCard(child: PointsBreakdown(me: me))
                  else ...[
                    for (final entry in rows)
                      Padding(padding: const EdgeInsets.only(bottom: 6), child: _PlayerRow(entry)),
                    const SizedBox(height: 6),
                    if (board.entries.any((e) => e.isSample))
                      Text('Sample players are demo data, not real people.', style: note),
                  ],
                  if (rank == null) const SizedBox(height: 12),
                  Text('Health Buddy gives lifestyle tips, not medical advice.', style: note),
                ],
              ),
            ),
          ),
        ),
        if (pinned) _PositionBar(rank: rank, total: board.totalPlayers, points: me.points),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          spacing: 10,
          children: [
            Icon(icon, size: 20, color: AppColors.muted),
            Expanded(child: Text(text, style: ts(13, FontWeight.w500))),
          ],
        ),
      ),
    );
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow(this.entry);

  final LeaderboardEntry entry;

  @override
  Widget build(BuildContext context) {
    final LeaderboardEntry(:rank, :displayName, :points, :healthScore, :isMe, :isSample) = entry;
    final score = healthScore?.round();
    final soft = isMe ? AppColors.greenDeep : AppColors.muted;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label:
          'Rank $rank, ${isMe ? 'you' : displayName}${isSample ? ', sample player' : ''}, $points points, '
          '${score == null ? 'no Health Score today' : "Today's Health Score $score"}',
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isMe ? AppColors.greenTint : AppColors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isMe ? AppColors.green : AppColors.border, width: isMe ? 2 : 1),
        ),
        child: Row(
          spacing: 10,
          children: [
            SizedBox(
              width: MediaQuery.textScalerOf(context).scale(22),
              child: Text(
                '$rank',
                textAlign: TextAlign.center,
                style: ts(15, FontWeight.w800, isMe ? AppColors.greenDeep : AppColors.text),
              ),
            ),
            _Avatar(entry),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        isMe ? 'You' : displayName,
                        style: ts(15, FontWeight.w700, isMe ? AppColors.greenDeep : AppColors.text),
                      ),
                      if (isSample) const Pill('Sample', color: AppColors.muted, bg: AppColors.track, size: 11),
                    ],
                  ),
                  Text("Today's Health Score ${score ?? '–'}", style: ts(12, FontWeight.w400, soft)),
                ],
              ),
            ),
            Text.rich(
              TextSpan(
                text: '$points',
                style: ts(17, FontWeight.w800, isMe ? AppColors.greenDeep : AppColors.greenDark),
                children: [TextSpan(text: ' pts', style: ts(11, FontWeight.w600, soft))],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The first letter of the name on a colour picked by the avatar seed, so a player looks the same every day.
class _Avatar extends StatelessWidget {
  const _Avatar(this.entry);

  final LeaderboardEntry entry;

  static const _colors = [
    (AppColors.purpleSoft, AppColors.purpleDark),
    (AppColors.blueSoft, AppColors.blueDark),
    (AppColors.orangeSoft, AppColors.orangeText),
    (AppColors.skySoft, AppColors.sky),
    (AppColors.greenSoft, AppColors.greenDeep),
  ];

  @override
  Widget build(BuildContext context) {
    final (bg, color) = entry.isMe
        ? (AppColors.greenDark, Colors.white)
        : _colors[entry.avatarSeed.codeUnits.fold(0, (sum, c) => sum + c) % _colors.length];
    final name = entry.displayName;
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        // The circle does not grow with the text size.
        textScaler: TextScaler.noScaling,
        style: ts(16, FontWeight.w700, color),
      ),
    );
  }
}

/// Pinned below the list when the user is not in the top rows.
class _PositionBar extends StatelessWidget {
  const _PositionBar({required this.rank, required this.total, required this.points});

  final int rank;
  final int total;
  final int points;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(16, 14, 16, 14 + MediaQuery.paddingOf(context).bottom),
      decoration: const BoxDecoration(
        color: AppColors.greenTint,
        border: Border(top: BorderSide(color: AppColors.green, width: 2)),
      ),
      child: Text(
        'Your position: #$rank of $total · $points pts',
        semanticsLabel: 'Your position: rank $rank of $total, $points points',
        style: ts(15, FontWeight.w800, AppColors.greenDeep),
      ),
    );
  }
}

class _LoadingRows extends StatelessWidget {
  const _LoadingRows();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          const Align(alignment: Alignment.centerLeft, child: SkeletonBox(width: 120, height: 44, radius: 12)),
          const SizedBox(height: 12),
          for (var i = 0; i < _visibleRows; i++)
            const Padding(padding: EdgeInsets.only(bottom: 6), child: SkeletonBox(height: 58, radius: 14)),
        ],
      ),
    );
  }
}
