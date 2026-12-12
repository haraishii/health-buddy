import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_buddy/data/api/api_client.dart';
import 'package:health_buddy/data/api/session.dart';
import 'package:health_buddy/features/home/presentation/pages/home_screen.dart';
import 'package:health_buddy/features/leaderboard/presentation/leaderboard_bar.dart';
import 'package:health_buddy/features/leaderboard/presentation/leaderboard_builder.dart';
import 'package:health_buddy/features/leaderboard/presentation/pages/leaderboard_screen.dart';
import 'package:health_buddy/theme.dart';
import 'package:health_buddy/widgets/api_builder.dart';
import 'package:health_buddy/widgets/common.dart';
import 'package:health_buddy/widgets/skeleton.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _user = {'id': 1, 'email': 'a@example.com', 'name': 'Annida', 'status': 'Student', 'life_stage': 'general'};

Map<String, dynamic> _summary({bool profileComplete = true}) => {
  'date': '2026-12-12',
  'user': _user,
  'totals': {
    'date': '2026-12-12',
    'calories_in': 1500,
    'protein_g': 42,
    'carbs_g': 200,
    'fat_g': 40,
    'fiber_g': 12,
    'sugar_g': 20,
    'sodium_mg': 1500,
    'water_ml': 1250,
    'steps': 6240,
    'sleep_hours': 6.5,
    'stress_avg': 4,
    'exercise_minutes': 20,
    'calories_burned': 120,
  },
  'goals': [
    {'key': 'steps', 'current': 6240, 'target': 8000, 'unit': 'steps'},
  ],
  'targets': null,
  'targets_error': profileComplete ? null : 'Fill in your birth date, height and weight.',
  'latest_stress': null,
  'stress_level': null,
  'activity_level': null,
  'health_score': {
    'latest': 78,
    'latest_date': '2026-12-12',
    'average': 78,
    'change_percent': null,
    'balance': {'nutrition': 70, 'sleep': 80, 'stress': 60, 'exercise': 55},
  },
  'week_averages': <String, dynamic>{},
  'tip': null,
};

Map<String, dynamic> _board({int? rank = 4, int points = 82, int total = 20}) => {
  'date': '2026-12-12',
  // Half a minute extra, so a slow test still reads 6h 12m.
  'resets_at': DateTime.now().toUtc().add(const Duration(hours: 6, minutes: 12, seconds: 30)).toIso8601String(),
  'me': {'rank': rank, 'points': points, 'health_score': 78, 'breakdown': <Object>[]},
  'entries': <Object>[],
  'total_players': total,
  'yesterday': null,
};

http.Response _json(Object body) =>
    http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});

/// Pumps Home with [leaderboard] answering the ranking request. Never waits for it to finish.
Future<Session> _pumpHome(
  WidgetTester tester,
  FutureOr<http.Response> Function() leaderboard, {
  bool profileComplete = true,
  double width = 390,
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 900);
  addTearDown(tester.view.reset);
  final session = Session(
    store: MemorySessionStore({'auth_token': 't', 'auth_user': jsonEncode(_user)}),
    client: ApiClient(
      baseUrl: 'http://test',
      httpClient: MockClient((r) async {
        if (r.url.path.endsWith('/me/leaderboard')) return leaderboard();
        return _json(_summary(profileComplete: profileComplete));
      }),
    ),
  );
  await session.restore();
  await tester.pumpWidget(
    SessionScope(
      session: session,
      child: MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: reduceMotion),
          child: child!,
        ),
        home: const Scaffold(body: SafeArea(child: HomeScreen())),
      ),
    ),
  );
  await _settle(tester);
  return session;
}

/// pumpAndSettle would never end: the loading shimmer repeats.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// Lets the API client's 20 s timeout fire: a request left waiting would fail the test.
Future<void> _timeOut(WidgetTester tester) => tester.pump(const Duration(seconds: 21));

double _barHeight(WidgetTester tester) => tester.getSize(find.byType(LeaderboardBar)).height;

/// Each state of the bar: the server's answer and whether the profile is complete.
final Map<String, (FutureOr<http.Response> Function(), bool)> _states = {
  'loaded': (() => _json(_board()), true),
  'full points': (() => _json(_board(rank: 20, points: 100, total: 22)), true),
  'loading': (() => Completer<http.Response>().future, true),
  'error': (() => http.Response('404 page not found', 404), true),
  'zero points': (() => _json(_board(rank: 20, points: 0)), true),
  'incomplete profile': (() => _json(_board()), false),
  'opted out': (() => _json(_board(rank: null)), true),
};

void main() {
  // The default test font is much wider than Figtree, so line breaks would not match the app.
  setUpAll(() async {
    final font = FontLoader('Figtree');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      font.addFont(rootBundle.load('assets/fonts/Figtree-$weight.ttf'));
    }
    await font.load();
  });

  testWidgets('loaded: rank, points and countdown between the Health Score and the goals; opens the ranking', (
    tester,
  ) async {
    await _pumpHome(tester, () => _json(_board()));
    expect(find.text('#4 of 20 today · 82 pts'), findsOneWidget);
    expect(find.text('Daily ranking · resets in 6h 12m'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Daily leaderboard, rank 4 of 20, 82 points. Open full ranking'),
      findsOneWidget,
      reason: 'the whole label, without the visible text repeated',
    );

    final bar = tester.getRect(find.byType(LeaderboardBar));
    expect(bar.top, greaterThan(tester.getBottomLeft(find.textContaining('Health Score').first).dy));
    expect(bar.bottom, lessThan(tester.getTopLeft(find.textContaining("Today's goals")).dy));

    // The far left edge is part of the tap target too.
    await tester.tapAt(bar.centerLeft + const Offset(4, 0));
    await _settle(tester);
    expect(find.byType(LeaderboardScreen), findsOneWidget);
  });

  testWidgets('loading: skeleton in the bar while the rest of Home is usable', (tester) async {
    final answer = Completer<http.Response>();
    await _pumpHome(tester, () => answer.future);
    expect(find.textContaining("Today's goals"), findsOneWidget);
    final bar = find.byType(LeaderboardBar);
    expect(find.descendant(of: bar, matching: find.byType(Shimmer)), findsOneWidget);
    expect(find.descendant(of: bar, matching: find.byType(Text)), findsNothing);
    expect(tester.hasRunningAnimations, isTrue);

    answer.complete(_json(_board()));
    await _settle(tester);
    expect(find.text('#4 of 20 today · 82 pts'), findsOneWidget);
  });

  testWidgets('loading: no shimmer under reduce motion', (tester) async {
    await _pumpHome(tester, () => Completer<http.Response>().future, reduceMotion: true);
    expect(find.descendant(of: find.byType(LeaderboardBar), matching: find.byType(Shimmer)), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
    await _timeOut(tester);
  });

  testWidgets('error (404 from an older server): only the bar shows it, and Try again recovers', (tester) async {
    var ok = false;
    await _pumpHome(tester, () => ok ? _json(_board()) : http.Response('404 page not found', 404));
    expect(find.text('Could not load the ranking'), findsOneWidget);
    expect(find.textContaining('404'), findsNothing);
    expect(find.byType(ErrorState), findsNothing);
    expect(find.textContaining("Today's goals"), findsOneWidget);

    final retry = find.widgetWithText(OutlineChipButton, 'Try again');
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(44));
    ok = true;
    await tester.tap(retry);
    await _settle(tester);
    expect(find.text('#4 of 20 today · 82 pts'), findsOneWidget);
    expect(find.text('Could not load the ranking'), findsNothing);
  });

  testWidgets('a timeout or network error is retried once after 5 s, with the skeleton still showing', (tester) async {
    var calls = 0;
    await _pumpHome(tester, () {
      calls++;
      if (calls == 1) throw http.ClientException('asleep');
      return _json(_board());
    });
    final bar = find.byType(LeaderboardBar);
    expect(calls, 1);
    expect(find.descendant(of: bar, matching: find.byType(Shimmer)), findsOneWidget);
    expect(find.text('Could not load the ranking'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await _settle(tester);
    expect(calls, 2);
    expect(find.text('#4 of 20 today · 82 pts'), findsOneWidget);
  });

  testWidgets('after the one automatic retry the error shows, and nothing retries by itself', (tester) async {
    var calls = 0;
    await _pumpHome(tester, () {
      calls++;
      return Completer<http.Response>().future; // never answers: the client's 20 s timeout
    });
    await _timeOut(tester);
    expect(find.text('Could not load the ranking'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(calls, 2);
    await _timeOut(tester);
    await _settle(tester);
    expect(find.text('Could not load the ranking'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2));
    expect(calls, 2);
  });

  testWidgets('a server error is not retried automatically', (tester) async {
    var calls = 0;
    await _pumpHome(tester, () {
      calls++;
      return http.Response('{"error": "down"}', 500);
    });
    expect(find.text('Could not load the ranking'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    expect(calls, 1);
  });

  testWidgets('zero points: says how to start', (tester) async {
    await _pumpHome(tester, () => _json(_board(rank: 20, points: 0)));
    expect(find.text('#20 of 20 today · 0 pts'), findsOneWidget);
    expect(find.text('Log water, steps or a stress check to start climbing'), findsOneWidget);
  });

  testWidgets('incomplete profile: says which points are missing, also with zero points', (tester) async {
    await _pumpHome(tester, () => _json(_board(rank: 20, points: 0)), profileComplete: false);
    expect(find.text('#20 of 20 today · 0 pts'), findsOneWidget);
    expect(find.text('Finish your profile to earn protein, water and sleep points'), findsOneWidget);
    expect(find.textContaining('Log water'), findsNothing);
  });

  testWidgets('opted out: own points without a rank, still opens the ranking', (tester) async {
    await _pumpHome(tester, () => _json(_board(rank: null)));
    expect(find.text('82 pts today · hidden from the ranking'), findsOneWidget);
    expect(find.textContaining('#'), findsNothing);
    expect(
      find.bySemanticsLabel('Daily leaderboard, 82 points, hidden from the ranking. Open full ranking'),
      findsOneWidget,
    );
    await tester.tap(find.byType(LeaderboardBar));
    await _settle(tester);
    expect(find.byType(LeaderboardScreen), findsOneWidget);
  });

  testWidgets('reloads after a save and on pull-to-refresh, and keeps the ranking if a reload fails', (tester) async {
    var points = 10;
    final session = await _pumpHome(
      tester,
      () => points < 0 ? http.Response('{"error": "down"}', 500) : _json(_board(points: points)),
    );
    expect(find.text('#4 of 20 today · 10 pts'), findsOneWidget);

    points = 20;
    session.dataChanged();
    await _settle(tester);
    expect(find.text('#4 of 20 today · 20 pts'), findsOneWidget);

    points = 30;
    await tester.fling(find.textContaining('Health Score').first, const Offset(0, 400), 1000);
    await _settle(tester);
    expect(find.text('#4 of 20 today · 30 pts'), findsOneWidget);

    points = -1;
    session.dataChanged();
    await _settle(tester);
    expect(find.text('#4 of 20 today · 30 pts'), findsOneWidget);
  });

  testWidgets('every state has the same height, 56-64 px, on a 360 px wide phone', (tester) async {
    for (final MapEntry(key: name, value: (answer, complete)) in _states.entries) {
      await tester.pumpWidget(const SizedBox());
      await _pumpHome(tester, answer, profileComplete: complete, width: 360);
      expect(_barHeight(tester), 63, reason: name);
      await _timeOut(tester);
    }
  });

  testWidgets('large text (1.3) on a 360 px wide phone: nothing overflows or is cut off', (tester) async {
    for (final MapEntry(key: name, value: (answer, complete)) in _states.entries) {
      await tester.pumpWidget(const SizedBox());
      await _pumpHome(tester, answer, profileComplete: complete, width: 360, textScale: 1.3);
      // An overflow is reported as an exception; taking it here names the state.
      expect(tester.takeException(), isNull, reason: name);
      // 77 fits the usual text; a longer title ("#20 of 22 today · 100 pts") wraps and adds 4 px.
      expect(_barHeight(tester), name == 'full points' ? 81 : 77, reason: name);
      await _timeOut(tester);
    }
  });

  test('countdown text', () {
    final now = DateTime.utc(2026, 12, 12, 10);
    String? at(Duration left) => resetCountdown(now.add(left), now);
    expect(at(const Duration(hours: 6, minutes: 12, seconds: 59)), '6h 12m');
    expect(at(const Duration(hours: 2)), '2h 0m');
    expect(at(const Duration(minutes: 59)), '59m');
    expect(at(const Duration(seconds: 20)), '1m');
    expect(at(Duration.zero), isNull);
    expect(at(const Duration(minutes: -5)), isNull);
    expect(resetCountdown(null, now), isNull);
  });
}
