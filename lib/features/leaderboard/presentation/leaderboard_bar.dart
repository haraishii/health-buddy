import 'package:flutter/material.dart';

import '../../../theme.dart';
import '../../../widgets/common.dart';
import '../../../widgets/skeleton.dart';
import '../data/leaderboard_models.dart';
import 'leaderboard_builder.dart';
import 'pages/leaderboard_screen.dart';

/// Slim bar on Home with the user's place in today's ranking; a tap opens the full ranking.
///
/// It loads apart from the rest of Home, so a slow or failing leaderboard only shows inside the bar.
class LeaderboardBar extends StatelessWidget {
  const LeaderboardBar({super.key, required this.profileComplete});

  /// False when the server could not compute targets: protein, water and sleep then earn no points.
  final bool profileComplete;

  @override
  Widget build(BuildContext context) {
    return LeaderboardBuilder(
      loading: const _LoadingBar(),
      // The free Render server can take longer than one request's timeout to wake up.
      retryAfter: const Duration(seconds: 5),
      errorBuilder: (context, retry) => _ErrorBar(onRetry: retry),
      builder: (context, board) => _LoadedBar(board: board, profileComplete: profileComplete),
    );
  }
}

const _title = 15.0;
const _subtitle = 12.0;
const _lineHeight = 1.2;
const _paddingY = 6.0;
const _border = 2.0;

/// The shape every state shares. The height always fits a title and two lines below it (63 px at the normal
/// text size, more with large text), so Home does not jump when the state changes.
class _BarShape extends StatelessWidget {
  const _BarShape({
    required this.children,
    this.color = AppColors.card,
    this.borderColor = AppColors.borderStrong,
    this.paddingRight = 12,
  });

  final List<Widget> children;
  final Color color;
  final Color borderColor;
  final double paddingRight;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final text = (scaler.scale(_title) + 2 * scaler.scale(_subtitle)) * _lineHeight;
    return Container(
      constraints: BoxConstraints(minHeight: (text + 2 * (_paddingY + _border)).ceilToDouble()),
      padding: EdgeInsets.fromLTRB(12, _paddingY, paddingRight, _paddingY),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: _border),
      ),
      child: Row(spacing: 12, children: children),
    );
  }
}

class _LoadedBar extends StatelessWidget {
  const _LoadedBar({required this.board, required this.profileComplete});

  final Leaderboard board;
  final bool profileComplete;

  @override
  Widget build(BuildContext context) {
    final LeaderboardMe(:rank, :points) = board.me;
    final String title;
    final String? subtitle;
    final String label;
    if (rank == null) {
      title = '$points pts today · hidden from the ranking';
      subtitle = null;
      label = 'Daily leaderboard, $points points, hidden from the ranking. Open full ranking';
    } else {
      final hint = leaderboardHint(points: points, profileComplete: profileComplete);
      final countdown = resetCountdown(board.resetsAt, DateTime.now());
      title = '#$rank of ${board.totalPlayers} today · $points pts';
      subtitle = hint ?? (countdown == null ? 'Daily ranking' : 'Daily ranking · resets in $countdown');
      label =
          'Daily leaderboard, rank $rank of ${board.totalPlayers}, $points points. '
          '${hint == null ? '' : '$hint. '}Open full ranking';
    }

    final zero = points == 0;
    final strong = zero ? AppColors.text : AppColors.greenDeep;
    final soft = zero ? AppColors.muted : AppColors.greenDeep;
    return PressScale(
      label: label,
      onTap: () => Navigator.of(context).push(slideRoute<void>(LeaderboardScreen(profileComplete: profileComplete))),
      child: ExcludeSemantics(
        child: _BarShape(
          color: zero ? AppColors.card : AppColors.greenTint,
          borderColor: AppColors.green,
          children: [
            Icon(Icons.emoji_events_outlined, size: 24, color: soft),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: ts(_title, FontWeight.w800, strong).copyWith(height: _lineHeight)),
                  if (subtitle != null)
                    Text(subtitle, style: ts(_subtitle, FontWeight.w500, soft).copyWith(height: _lineHeight)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 22, color: soft),
          ],
        ),
      ),
    );
  }
}

class _LoadingBar extends StatelessWidget {
  const _LoadingBar();

  @override
  Widget build(BuildContext context) {
    return const _BarShape(
      children: [
        Expanded(
          child: Shimmer(
            child: Row(
              spacing: 12,
              children: [
                SkeletonBox(width: 24, height: 24, radius: 6),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [SkeletonBox(width: 190), SkeletonBox(width: 130, height: 10)],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ErrorBar extends StatelessWidget {
  const _ErrorBar({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return _BarShape(
      paddingRight: 6,
      children: [
        const Icon(Icons.emoji_events_outlined, size: 24, color: AppColors.muted),
        Expanded(
          child: Text('Could not load the ranking', style: ts(14).copyWith(height: _lineHeight)),
        ),
        OutlineChipButton(label: 'Try again', onTap: onRetry),
      ],
    );
  }
}
