// Responses of GET /api/v1/me/leaderboard and the optional "leaderboard" field on log saves
// (see "Daily Leaderboard" in backend/README.md). Every field may be missing, so an older server never breaks the app.

int _int(Object? v) => v is num ? v.toInt() : 0;
int? _intOrNull(Object? v) => v is num ? v.toInt() : null;
double? _doubleOrNull(Object? v) => v is num ? v.toDouble() : null;
String _string(Object? v) => v is String ? v : '';
Map<String, dynamic>? _map(Object? v) => v is Map<String, dynamic> ? v : null;
List<Map<String, dynamic>> _maps(Object? v) => v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

/// One day's ranking as the signed-in user sees it.
class Leaderboard {
  const Leaderboard({
    this.date = '',
    this.resetsAt,
    this.me = const LeaderboardMe(),
    this.entries = const [],
    this.totalPlayers = 0,
    this.yesterday,
  });

  factory Leaderboard.fromJson(Map<String, dynamic> j) {
    final me = _map(j['me']);
    final yesterday = _map(j['yesterday']);
    return Leaderboard(
      date: _string(j['date']),
      resetsAt: DateTime.tryParse(_string(j['resets_at'])),
      me: me == null ? const LeaderboardMe() : LeaderboardMe.fromJson(me),
      entries: _maps(j['entries']).map(LeaderboardEntry.fromJson).toList(),
      totalPlayers: _int(j['total_players']),
      yesterday: yesterday == null ? null : LeaderboardYesterday.fromJson(yesterday),
    );
  }

  /// The ranked day, YYYY-MM-DD.
  final String date;

  /// When the ranked day ends (00:00 in Asia/Jakarta), as a UTC instant.
  final DateTime? resetsAt;

  final LeaderboardMe me;

  /// Best first. Empty when the user opted out; the user's own row is missing when they are below the limit.
  final List<LeaderboardEntry> entries;

  final int totalPlayers;

  /// Null when the user opted out or had no account yesterday.
  final LeaderboardYesterday? yesterday;
}

class LeaderboardMe {
  const LeaderboardMe({this.rank, this.points = 0, this.healthScore, this.breakdown = const []});

  factory LeaderboardMe.fromJson(Map<String, dynamic> j) => LeaderboardMe(
    rank: _intOrNull(j['rank']),
    points: _int(j['points']),
    healthScore: _doubleOrNull(j['health_score']),
    breakdown: _maps(j['breakdown']).map(GoalPoints.fromJson).toList(),
  );

  /// Null when the user opted out of the leaderboard.
  final int? rank;

  /// Daily Points, 0-100.
  final int points;

  /// The score for the ranked day, not Home's latest score: label it "Today's Health Score".
  /// Null when nothing that counts was logged that day.
  final double? healthScore;

  final List<GoalPoints> breakdown;
}

/// Points earned for one goal.
class GoalPoints {
  const GoalPoints({required this.key, required this.earned, required this.max});

  factory GoalPoints.fromJson(Map<String, dynamic> j) =>
      GoalPoints(key: _string(j['key']), earned: _int(j['earned']), max: _int(j['max']));

  /// exercise, protein, steps, water, sleep or stress.
  final String key;
  final int earned;
  final int max;
}

/// One row of the ranking.
class LeaderboardEntry {
  const LeaderboardEntry({
    required this.rank,
    required this.displayName,
    required this.avatarSeed,
    required this.points,
    this.healthScore,
    this.isMe = false,
    this.isSample = false,
  });

  factory LeaderboardEntry.fromJson(Map<String, dynamic> j) => LeaderboardEntry(
    rank: _int(j['rank']),
    displayName: _string(j['display_name']),
    avatarSeed: _string(j['avatar_seed']),
    points: _int(j['points']),
    healthScore: _doubleOrNull(j['health_score']),
    isMe: j['is_me'] == true,
    isSample: j['is_sample'] == true,
  );

  final int rank;
  final String displayName;
  final String avatarSeed;
  final int points;

  /// The score for the ranked day: label it "Today's Health Score".
  final double? healthScore;

  final bool isMe;

  /// A made-up player: always show the "Sample" label.
  final bool isSample;
}

class LeaderboardYesterday {
  const LeaderboardYesterday({required this.rank, required this.totalPlayers});

  factory LeaderboardYesterday.fromJson(Map<String, dynamic> j) =>
      LeaderboardYesterday(rank: _int(j['rank']), totalPlayers: _int(j['total_players']));

  final int rank;
  final int totalPlayers;
}

/// The user's Daily Points before and after one log save.
class PointsDelta {
  const PointsDelta({required this.date, required this.before, required this.after});

  /// Reads the optional "leaderboard" field of a save [response]. Null when it is missing or incomplete
  /// (an older server, or the server could not compute it), so a save never fails because of it.
  static PointsDelta? fromSave(Object? response, {required String date}) {
    final points = _map(_map(response)?['leaderboard']);
    final before = _intOrNull(points?['points_before']);
    final after = _intOrNull(points?['points_after']);
    if (before == null || after == null) return null;
    return PointsDelta(date: date, before: before, after: after);
  }

  /// The day that was logged, YYYY-MM-DD. It can be another day than today, e.g. for an older photo.
  final String date;
  final int before;
  final int after;

  int get gained => after - before;
}
