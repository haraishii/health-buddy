import 'dart:async';

import 'package:flutter/material.dart';

import '../../../data/api/api_models.dart';
import '../../../widgets/api_builder.dart';
import '../data/leaderboard_models.dart';

/// "6h 12m", or "12m" in the last hour. Null when the time is unknown or has passed.
String? resetCountdown(DateTime? resetsAt, DateTime now) {
  final left = resetsAt?.difference(now);
  if (left == null || left <= Duration.zero) return null;
  final hours = left.inHours;
  final minutes = left.inMinutes % 60;
  if (hours > 0) return '${hours}h ${minutes}m';
  return minutes > 0 ? '${minutes}m' : '1m';
}

/// What to do next when points are missing. Null when there is nothing to point out.
String? leaderboardHint({required int points, required bool profileComplete}) {
  if (!profileComplete) return 'Finish your profile to earn protein, water and sleep points';
  return points == 0 ? 'Log water, steps or a stress check to start climbing' : null;
}

/// Loads today's ranking for the Home bar and the full screen. Both share one cache entry, so the screen opens
/// with the data the bar already has.
class LeaderboardBuilder extends StatefulWidget {
  const LeaderboardBuilder({
    super.key,
    required this.builder,
    required this.loading,
    required this.errorBuilder,
    this.retryAfter,
  });

  final Widget Function(BuildContext context, Leaderboard board) builder;
  final Widget loading;
  final Widget Function(BuildContext context, VoidCallback retry) errorBuilder;

  /// See [ApiBuilder.retryAfter].
  final Duration? retryAfter;

  @override
  State<LeaderboardBuilder> createState() => _LeaderboardBuilderState();
}

class _LeaderboardBuilderState extends State<LeaderboardBuilder> {
  late final Timer _minute;

  @override
  void initState() {
    super.initState();
    // Keeps the countdown right while the page stays open, and loads the new day's ranking after midnight.
    _minute = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _minute.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ApiBuilder<Leaderboard>(
      cacheKey: 'leaderboard:${apiDate(DateTime.now())}',
      load: (api) => api.leaderboard(),
      loading: widget.loading,
      errorBuilder: widget.errorBuilder,
      retryAfter: widget.retryAfter,
      builder: widget.builder,
    );
  }
}
