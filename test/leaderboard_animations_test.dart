import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_buddy/data/api/api_client.dart';
import 'package:health_buddy/data/api/api_models.dart';
import 'package:health_buddy/data/api/session.dart';
import 'package:health_buddy/features/home/presentation/pages/home_screen.dart';
import 'package:health_buddy/features/leaderboard/data/leaderboard_models.dart';
import 'package:health_buddy/features/leaderboard/presentation/leaderboard_bar.dart';
import 'package:health_buddy/features/leaderboard/presentation/pages/leaderboard_screen.dart';
import 'package:health_buddy/theme.dart';
import 'package:health_buddy/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _user = {'id': 1, 'email': 'a@example.com', 'name': 'Annida', 'status': 'Student', 'life_stage': 'general'};

final _summary = {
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
  'targets_error': null,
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

/// A server whose board the test can change, and how long it takes to answer a water save.
class _Server {
  int? rank = 5;
  int points = 57;
  int total = 20;
  Duration saveTime = Duration.zero;

  Future<http.Response> answer(http.Request r) async {
    final Object body;
    if (r.url.path.endsWith('/me/leaderboard')) {
      body = {
        'date': '2026-12-12',
        'resets_at': DateTime.now().toUtc().add(const Duration(hours: 6)).toIso8601String(),
        'me': {'rank': rank, 'points': points, 'health_score': 78, 'breakdown': <Object>[]},
        'entries': <Object>[],
        'total_players': total,
        'yesterday': null,
      };
    } else if (r.url.path.endsWith('/me/water')) {
      await Future<void>.delayed(saveTime);
      body = {
        'date': '2026-12-12',
        'total_ml': 1500,
        'leaderboard': {'points_before': points, 'points_after': points += 3},
      };
    } else {
      body = _summary;
    }
    return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  }
}

Future<Session> _pumpHome(
  WidgetTester tester,
  _Server server, {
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
    client: ApiClient(baseUrl: 'http://test', httpClient: MockClient(server.answer)),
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
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
  return session;
}

PointsDelta _delta(int before, int after, {DateTime? day}) =>
    PointsDelta(date: apiDate(day ?? DateTime.now()), before: before, after: after);

final _chip = find.textContaining(RegExp(r'^\+\d+ pts$'));

/// Where the chip is and how opaque it is.
(double, double) _chipLook(WidgetTester tester) => (
  tester.getTopLeft(_chip).dy,
  tester
      .widgetList<Opacity>(
        find.ancestor(
          of: _chip,
          matching: find.descendant(of: find.byType(LeaderboardBar), matching: find.byType(Opacity)),
        ),
      )
      .fold(1.0, (o, w) => o * w.opacity),
);

Future<void> _ms(WidgetTester tester, int ms) => tester.pump(Duration(milliseconds: ms));

/// Reloads the board and waits until the answer is on screen, but for no animation.
Future<void> _reload(WidgetTester tester, Session session) async {
  session.dataChanged();
  await tester.pump();
  await tester.pump();
}

int _shownPoints(WidgetTester tester) {
  final title = tester.widget<Text>(find.textContaining(' today · ')).data!;
  return int.parse(RegExp(r'(\d+) pts').firstMatch(title)![1]!);
}

void main() {
  // The default test font is much wider than Figtree, so line breaks would not match the app.
  setUpAll(() async {
    final font = FontLoader('Figtree');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      font.addFont(rootBundle.load('assets/fonts/Figtree-$weight.ttf'));
    }
    await font.load();
  });

  group('points chip', () {
    testWidgets('rises and fades in 1.2 s when points rise today, once', (tester) async {
      final session = await _pumpHome(tester, _Server());
      session.lastSavePoints.value = _delta(57, 60);
      await tester.pump();
      expect(session.lastSavePoints.value, isNull);
      await _ms(tester, 10); // the animation starts on the next frame
      await _ms(tester, 300);
      expect(find.text('+3 pts'), findsOneWidget);
      final (early, full) = _chipLook(tester);
      expect(full, 1);
      await _ms(tester, 700);
      final (late, faded) = _chipLook(tester);
      expect(late, lessThan(early - 5));
      expect(faded, lessThan(0.6));
      await _ms(tester, 200);
      expect(_chip, findsNothing);

      // Reloading or reopening Home does not show it again.
      await _reload(tester, session);
      await _ms(tester, 300);
      expect(_chip, findsNothing);
    });

    testWidgets('shows nothing when points are equal, lower, missing or from another day', (tester) async {
      final session = await _pumpHome(tester, _Server());
      for (final (name, points) in [
        ('equal', _delta(57, 57)),
        ('lower', _delta(60, 57)),
        ('missing', null),
        ('yesterday', _delta(57, 60, day: DateTime.now().subtract(const Duration(days: 1)))),
      ]) {
        session.lastSavePoints.value = points;
        session.dataChanged();
        for (var i = 0; i < 4; i++) {
          await _ms(tester, 200);
          expect(_chip, findsNothing, reason: name);
        }
      }
    });

    testWidgets('logging water on Home: chip at once, then the new points', (tester) async {
      await _pumpHome(tester, _Server());
      await tester.tap(find.textContaining('250 ml'));
      await tester.pump();
      await _ms(tester, 300);
      expect(find.text('+3 pts'), findsOneWidget);
      await _ms(tester, 600);
      await _ms(tester, 600);
      expect(_chip, findsNothing);
      expect(find.text('#5 of 20 today · 60 pts'), findsOneWidget);
      await _ms(tester, 5000); // the toast
    });

    testWidgets('a save that takes longer than 3 s: no chip, but the new points appear', (tester) async {
      await _pumpHome(tester, _Server()..saveTime = const Duration(milliseconds: 3200));
      await tester.tap(find.textContaining('250 ml'));
      await _ms(tester, 3300);
      for (var i = 0; i < 4; i++) {
        await _ms(tester, 300);
        expect(_chip, findsNothing);
      }
      expect(find.text('#5 of 20 today · 60 pts'), findsOneWidget);
      await _ms(tester, 5000); // the toast
    });

    testWidgets('a save on another screen: everything waits until Home is visible again', (tester) async {
      final server = _Server();
      final session = await _pumpHome(tester, server);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(slideRoute<void>(const Scaffold(body: Text('Stress check'))));
      await _ms(tester, 400);
      await _ms(tester, 400);

      server
        ..points = 67
        ..rank = 4;
      session.lastSavePoints.value = _delta(57, 67);
      await _reload(tester, session);
      await _ms(tester, 3000);
      expect(session.lastSavePoints.value, isNotNull, reason: 'not used up while nobody sees it');

      navigator.pop();
      await tester.pump();
      await _ms(tester, 310); // the page slides away first
      await _ms(tester, 250);
      expect(find.text('+10 pts'), findsOneWidget);
      expect(find.text('#5 to #4'), findsOneWidget);
      expect(_shownPoints(tester), inExclusiveRange(57, 67));
      await _ms(tester, 1000);
      expect(_chip, findsNothing);
      expect(find.text('#4 of 20 today · 67 pts'), findsOneWidget);
      await _ms(tester, 2000);
    });

    testWidgets('a save on another tab: the chip shows when Home opens again', (tester) async {
      final server = _Server();
      final session = await _pumpHome(tester, server);
      Widget app(Widget home) => SessionScope(
        session: session,
        child: MaterialApp(
          theme: buildTheme(),
          home: Scaffold(body: home),
        ),
      );
      await tester.pumpWidget(app(const SizedBox()));
      session.lastSavePoints.value = _delta(57, 60);
      await tester.pumpWidget(app(const HomeScreen()));
      await _ms(tester, 100);
      await _ms(tester, 300);
      expect(find.text('+3 pts'), findsOneWidget);
      await _ms(tester, 1200);
    });

    testWidgets('a second save during the chip shows its own points for the full time', (tester) async {
      final session = await _pumpHome(tester, _Server());
      session.lastSavePoints.value = _delta(57, 60);
      await _ms(tester, 0);
      await _ms(tester, 900);
      session.lastSavePoints.value = _delta(60, 65);
      await _ms(tester, 0);
      await _ms(tester, 600);
      expect(find.text('+3 pts'), findsNothing);
      expect(find.text('+5 pts'), findsOneWidget);
      await _ms(tester, 700);
      expect(_chip, findsNothing);
    });
  });

  testWidgets('points count up to the new value in 600 ms; a lower value shows at once', (tester) async {
    final server = _Server();
    final session = await _pumpHome(tester, server);
    server.points = 82;
    await _reload(tester, session);
    await _ms(tester, 200);
    expect(_shownPoints(tester), inExclusiveRange(57, 82));
    await _ms(tester, 450);
    expect(_shownPoints(tester), 82);

    server.points = 70; // e.g. a deleted meal
    await _reload(tester, session);
    await _ms(tester, 10);
    expect(_shownPoints(tester), 70);
  });

  testWidgets('a better rank is highlighted for a moment; a worse, equal or hidden one is not', (tester) async {
    final server = _Server();
    final session = await _pumpHome(tester, server);
    server.rank = 4;
    await _reload(tester, session);
    await _ms(tester, 400);
    expect(find.text('#5 to #4'), findsOneWidget);
    expect(find.textContaining('#4 of 20'), findsOneWidget);
    await _ms(tester, 2000);
    expect(find.text('#5 to #4'), findsNothing);
    expect(find.textContaining('resets in'), findsOneWidget);

    for (final rank in [7, 7, null, 3]) {
      server.rank = rank;
      await _reload(tester, session);
      await _ms(tester, 400);
      expect(find.textContaining(RegExp(r'^#\d+ to #')), findsNothing, reason: '$rank');
    }
    expect(find.textContaining('#3 of 20'), findsOneWidget);
  });

  testWidgets('reduce motion: the chip stands still for 1.2 s, points and rank change at once', (tester) async {
    final server = _Server();
    final session = await _pumpHome(tester, server, reduceMotion: true);
    server
      ..points = 60
      ..rank = 4;
    session.lastSavePoints.value = _delta(57, 60);
    await _reload(tester, session);
    await _ms(tester, 1);
    expect(_shownPoints(tester), 60);
    expect(find.text('#5 to #4'), findsOneWidget);
    final look = _chipLook(tester);
    expect(look.$2, 1);
    await _ms(tester, 1100);
    expect(_chipLook(tester), look);
    expect(tester.hasRunningAnimations, isFalse);
    await _ms(tester, 150);
    expect(_chip, findsNothing);
    await _ms(tester, 2000);
  });

  for (final still in [false, true]) {
    testWidgets('opening the ranking ${still ? 'with reduce motion: a short fade, no movement' : 'slides and fades'}', (
      tester,
    ) async {
      await _pumpHome(tester, _Server(), reduceMotion: still);
      await tester.tap(find.byType(LeaderboardBar));
      await tester.pump();
      await _ms(tester, 50);
      final screen = find.byType(LeaderboardScreen);
      expect(tester.getTopLeft(screen).dx, still ? 0 : greaterThan(10));
      final fade = tester.widget<FadeTransition>(
        find.ancestor(of: screen, matching: find.byType(FadeTransition)).first,
      );
      expect(fade.opacity.value, inExclusiveRange(0, 1));
      await _ms(tester, still ? 60 : 260);
      expect(tester.getTopLeft(screen).dx, 0);
      expect(fade.opacity.value, 1);
    });
  }

  for (final (scale, height) in [(1.0, 63.0), (1.3, 77.0)]) {
    testWidgets('360 px, text scale $scale: chip and rank change keep the height and do not overflow', (tester) async {
      final server = _Server();
      final session = await _pumpHome(tester, server, width: 360, textScale: scale);
      final bar = find.byType(LeaderboardBar);
      expect(tester.getSize(bar).height, height);
      server
        ..points = 82
        ..rank = 4;
      session.lastSavePoints.value = _delta(57, 82);
      await _reload(tester, session);
      for (var i = 0; i < 10; i++) {
        await _ms(tester, 120);
        expect(tester.takeException(), isNull);
        expect(tester.getSize(bar).height, height);
        if (i == 2) {
          expect(_chip, findsOneWidget);
          expect(find.text('#5 to #4'), findsOneWidget);
          expect(tester.getRect(_chip).right, lessThan(tester.getRect(bar).right));
          expect(tester.getRect(_chip).bottom, lessThan(tester.getRect(find.textContaining(' today · ')).top));
        }
      }
      await _ms(tester, 2000);
    });
  }
}
