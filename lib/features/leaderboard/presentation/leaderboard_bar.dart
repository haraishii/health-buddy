import 'dart:async';

import 'package:flutter/material.dart';

import '../../../data/api/api_models.dart';
import '../../../data/api/session.dart';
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

class _LoadedBar extends StatefulWidget {
  const _LoadedBar({required this.board, required this.profileComplete});

  final Leaderboard board;
  final bool profileComplete;

  @override
  State<_LoadedBar> createState() => _LoadedBarState();
}

/// Shows what changed since the user last looked at the bar: a "+N pts" chip after a save, the points counting up
/// and a better rank. While another page covers Home the old numbers stay, so the changes play once Home is back.
class _LoadedBarState extends State<_LoadedBar> {
  static const _chipTime = Duration(milliseconds: 1200);
  static const _rankUpTime = Duration(seconds: 2);

  Session? _session;
  late Leaderboard _board = widget.board;
  bool? _visible;
  Timer? _uncovering;

  int? _gained;
  int _chips = 0;
  Timer? _chipTimer;

  int? _rankBefore;
  Timer? _rankTimer;

  @override
  void initState() {
    super.initState();
    // Points saved on another tab are waiting when Home opens again.
    WidgetsBinding.instance.addPostFrameCallback((_) => _catchUp());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = SessionScope.of(context);
    if (session != _session) {
      _session?.lastSavePoints.removeListener(_onPoints);
      _session = session..lastSavePoints.addListener(_onPoints);
    }
    final visible = ModalRoute.isCurrentOf(context) ?? true;
    if (visible == _visible) return;
    _uncovering?.cancel();
    // Let the page on top slide away first.
    if (visible && _visible != null) _uncovering = Timer(Motion.push, _catchUp);
    _visible = visible;
  }

  @override
  void didUpdateWidget(_LoadedBar old) {
    super.didUpdateWidget(old);
    if (_canShow) _takeBoard();
  }

  @override
  void dispose() {
    _session?.lastSavePoints.removeListener(_onPoints);
    _uncovering?.cancel();
    _chipTimer?.cancel();
    _rankTimer?.cancel();
    super.dispose();
  }

  bool get _canShow => _visible == true && !(_uncovering?.isActive ?? false);

  void _onPoints() {
    if (_session!.lastSavePoints.value != null) _catchUp();
  }

  void _catchUp() {
    if (!mounted || !_canShow) return;
    setState(_takeBoard);
    final points = _session!.lastSavePoints.value;
    if (points == null) return;
    _session!.lastSavePoints.value = null; // shown at most once
    if (points.gained <= 0 || points.date != apiDate(DateTime.now())) return;
    _chipTimer?.cancel();
    _chipTimer = Timer(_chipTime, () => setState(() => _gained = null));
    setState(() {
      _gained = points.gained;
      _chips++;
    });
  }

  void _takeBoard() {
    final before = _board, now = widget.board;
    if (identical(before, now)) return;
    _board = now;
    final from = before.me.rank, to = now.me.rank;
    if (from == to && before.date == now.date) return;
    _rankTimer?.cancel();
    _rankBefore = null;
    if (from != null && to != null && to < from && before.date == now.date) {
      _rankBefore = from;
      _rankTimer = Timer(_rankUpTime, () => setState(() => _rankBefore = null));
    }
  }

  @override
  Widget build(BuildContext context) {
    final LeaderboardMe(:rank, :points) = _board.me;
    final total = _board.totalPlayers;
    final String? subtitle;
    final String label;
    if (rank == null) {
      subtitle = null;
      label = 'Daily leaderboard, $points points, hidden from the ranking. Open full ranking';
    } else {
      final hint = leaderboardHint(points: points, profileComplete: widget.profileComplete);
      final countdown = resetCountdown(_board.resetsAt, DateTime.now());
      subtitle = hint ?? (countdown == null ? 'Daily ranking' : 'Daily ranking · resets in $countdown');
      label =
          'Daily leaderboard, rank $rank of $total, $points points. '
          '${hint == null ? '' : '$hint. '}Open full ranking';
    }

    final zero = points == 0;
    final strong = zero ? AppColors.text : AppColors.greenDeep;
    final soft = zero ? AppColors.muted : AppColors.greenDeep;
    final bar = PressScale(
      label: label,
      onTap: () =>
          Navigator.of(context)
              .push(fadeSlideRoute<void>(context, LeaderboardScreen(profileComplete: widget.profileComplete))),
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
                  _CountUp(
                    value: points,
                    builder: (shown) => Text(
                      rank == null
                          ? '$shown pts today · hidden from the ranking'
                          : '#$rank of $total today · $shown pts',
                      style: ts(_title, FontWeight.w800, strong).copyWith(height: _lineHeight),
                    ),
                  ),
                  if (_rankBefore case final before?)
                    _RankUp(from: before, to: rank!)
                  else if (subtitle != null)
                    Text(subtitle, style: ts(_subtitle, FontWeight.w500, soft).copyWith(height: _lineHeight)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 22, color: soft),
          ],
        ),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        bar,
        // On the top edge, over the gap above the bar, so it never changes the bar's height or hides the points.
        if (_gained case final gained?)
          Positioned(
            top: 0,
            right: 12,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: _PointsChip(gained, key: ValueKey(_chips), time: _chipTime),
              ),
            ),
          ),
      ],
    );
  }
}

/// Counts up to a higher [value] in 600 ms. A lower value, or "reduce motion", changes at once.
class _CountUp extends StatefulWidget {
  const _CountUp({required this.value, required this.builder});

  final int value;
  final Widget Function(int shown) builder;

  @override
  State<_CountUp> createState() => _CountUpState();
}

class _CountUpState extends State<_CountUp> {
  bool _up = false;

  @override
  void didUpdateWidget(_CountUp old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value) _up = widget.value > old.value;
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<int>(
      tween: IntTween(begin: widget.value, end: widget.value),
      duration: _up && !reduceMotion(context) ? const Duration(milliseconds: 600) : Duration.zero,
      curve: Curves.easeOut,
      builder: (context, shown, _) => widget.builder(shown),
    );
  }
}

/// "#5 to #4", in place of the second line for a moment.
class _RankUp extends StatelessWidget {
  const _RankUp({required this.from, required this.to});

  final int from;
  final int to;

  @override
  Widget build(BuildContext context) {
    return FadeUp(
      offset: const Offset(0, 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(color: AppColors.greenDark, borderRadius: BorderRadius.circular(6)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            const Icon(Icons.arrow_upward_rounded, size: 12, color: Colors.white),
            Text('#$from to #$to', style: ts(_subtitle, FontWeight.w700, Colors.white).copyWith(height: _lineHeight)),
          ],
        ),
      ),
    );
  }
}

/// Rises and fades out over [time]; stands still under "reduce motion". The bar removes it after [time].
class _PointsChip extends StatelessWidget {
  const _PointsChip(this.gained, {super.key, required this.time});

  final int gained;
  final Duration time;

  @override
  Widget build(BuildContext context) {
    final chip = Pill('+$gained pts', color: Colors.white, bg: AppColors.greenDark);
    // Positions are in chip heights above the bar's top edge.
    if (reduceMotion(context)) return FractionalTranslation(translation: const Offset(0, -0.7), child: chip);
    return Reveal(
      duration: time,
      curve: Curves.linear,
      builder: (context, t) => Opacity(
        opacity: t < 0.15 ? t / 0.15 : (t < 0.6 ? 1 : (1 - t) / 0.4),
        child: FractionalTranslation(translation: Offset(0, -0.6 - 0.8 * Curves.easeOut.transform(t)), child: chip),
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
