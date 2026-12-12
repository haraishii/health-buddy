import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_buddy/data/api/api_client.dart';
import 'package:health_buddy/data/api/api_models.dart';
import 'package:health_buddy/data/api/health_buddy_api.dart';
import 'package:health_buddy/data/api/session.dart';
import 'package:health_buddy/features/leaderboard/data/leaderboard_models.dart';
import 'package:health_buddy/widgets/api_builder.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// Same shape as the Go response (backend/internal/api/leaderboard.go), with fake players.
const _normal = '''
{
  "date": "2026-12-11",
  "resets_at": "2026-12-12T00:00:00+07:00",
  "me": {
    "rank": 2, "points": 90, "health_score": 78,
    "breakdown": [
      {"key": "exercise", "earned": 17, "max": 25}, {"key": "protein", "earned": 20, "max": 20},
      {"key": "steps", "earned": 15, "max": 15}, {"key": "water", "earned": 13, "max": 15},
      {"key": "sleep", "earned": 15, "max": 15}, {"key": "stress", "earned": 10, "max": 10}
    ]
  },
  "entries": [
    {"rank": 1, "display_name": "Bima", "avatar_seed": "ued8abca8", "points": 100, "health_score": 86,
     "is_me": false, "is_sample": false},
    {"rank": 2, "display_name": "Annida", "avatar_seed": "uf08ac161", "points": 90, "health_score": 78,
     "is_me": true, "is_sample": false},
    {"rank": 3, "display_name": "Raka P.", "avatar_seed": "sample-01", "points": 70, "health_score": null,
     "is_me": false, "is_sample": true}
  ],
  "total_players": 22,
  "yesterday": {"rank": 10, "total_players": 22}
}
''';

const _optedOut = '''
{
  "date": "2026-12-11",
  "resets_at": "2026-12-12T00:00:00+07:00",
  "me": {"rank": null, "points": 10, "health_score": null,
         "breakdown": [{"key": "stress", "earned": 10, "max": 10}]},
  "entries": [],
  "total_players": 21,
  "yesterday": null
}
''';

Leaderboard _parse(String json) => Leaderboard.fromJson(jsonDecode(json) as Map<String, dynamic>);

const _meal = {
  'id': 1,
  'logged_on': '2026-12-10',
  'meal_time': 'lunch',
  'name': 'Nasi goreng',
  'category': 'mixed dish',
  'servings': 1,
  'calories_kcal': 520,
  'protein_g': 15,
  'carbs_g': 70,
  'fat_g': 18,
  'labels': <String>[],
};

/// What each save endpoint answers, without the leaderboard field (an older server).
Map<String, dynamic> _saveResponse(String path) {
  if (path.endsWith('/meals/batch')) {
    return {
      'items': [_meal],
    };
  }
  if (path.endsWith('/meals')) return {..._meal};
  if (path.endsWith('/exercises')) {
    return {
      'id': 1,
      'logged_on': '2026-12-10',
      'activity_id': 'OR001',
      'activity_name': 'Walking',
      'intensity': 'Low',
      'minutes': 20,
      'met': 3,
      'weight_kg': 52,
      'calories_kcal': 52,
      'note': null,
      'created_at': '2026-12-10T10:00:00Z',
    };
  }
  if (path.endsWith('/stress')) {
    return {
      'id': 1,
      'logged_on': '2026-12-10',
      'level': 8,
      'category': 'High',
      'factor_ids': <String>[],
      'note': null,
      'created_at': '2026-12-10T10:00:00Z',
    };
  }
  if (path.endsWith('/water')) return {'date': '2026-12-10', 'total_ml': 750};
  return {'date': '2026-12-10'}; // sleep and steps
}

Session _session(MockClientHandler handler) => Session(
  store: MemorySessionStore({
    'auth_token': 't',
    'auth_user': jsonEncode({
      'id': 1,
      'email': 'a@example.com',
      'name': 'A',
      'status': 'Student',
      'life_stage': 'general',
    }),
  }),
  client: ApiClient(baseUrl: 'http://test', httpClient: MockClient(handler)),
);

Session _saveSession({required bool withPoints}) => _session((r) async {
  final body = _saveResponse(r.url.path);
  if (withPoints) body['leaderboard'] = {'points_before': 57, 'points_after': 60};
  return http.Response(jsonEncode(body), r.method == 'PUT' ? 200 : 201);
});

final _day = DateTime(2026, 12, 10);

/// Every way the app saves a log.
final Map<String, Future<Object?> Function(HealthBuddyApi api)> _saves = {
  'meal': (api) => api.addMeal(mealTime: 'lunch', foodId: 'MK007', date: _day),
  'custom meal': (api) => api.addCustomMeal(mealTime: 'lunch', name: 'Soup', caloriesKcal: 100, date: _day),
  'photo meal batch': (api) => api.addMealsBatch(mealTime: 'lunch', items: const [], date: _day),
  'exercise': (api) => api.addExercise(activityId: 'OR001', minutes: 20, date: _day),
  'stress': (api) => api.addStress(level: 8, date: _day),
  'water': (api) => api.addWater(date: _day),
  'sleep': (api) async => api.setSleep(hours: 8, date: _day),
  'steps': (api) async => api.setSteps(steps: 9000, date: _day),
};

void main() {
  group('Leaderboard.fromJson', () {
    test('normal response', () {
      final b = _parse(_normal);
      expect(b.date, '2026-12-11');
      expect(b.resetsAt, DateTime.utc(2026, 12, 11, 17)); // 00:00 in Jakarta
      expect((b.me.rank, b.me.points, b.me.healthScore), (2, 90, 78.0));
      expect(
        [for (final g in b.me.breakdown) (g.key, g.earned, g.max)],
        [
          ('exercise', 17, 25),
          ('protein', 20, 20),
          ('steps', 15, 15),
          ('water', 13, 15),
          ('sleep', 15, 15),
          ('stress', 10, 10),
        ],
      );
      expect([for (final e in b.entries) e.rank], [1, 2, 3]);
      expect([for (final e in b.entries) e.isMe], [false, true, false]);
      final sample = b.entries.last;
      expect((sample.displayName, sample.avatarSeed, sample.points), ('Raka P.', 'sample-01', 70));
      expect(sample.isSample, isTrue);
      expect(sample.healthScore, isNull);
      expect(b.totalPlayers, 22);
      expect((b.yesterday!.rank, b.yesterday!.totalPlayers), (10, 22));
    });

    test('opted-out user: own points, no rank, no entries, no yesterday', () {
      final b = _parse(_optedOut);
      expect(b.me.rank, isNull);
      expect(b.me.points, 10);
      expect(b.me.healthScore, isNull);
      expect(b.me.breakdown.single.key, 'stress');
      expect(b.entries, isEmpty);
      expect(b.totalPlayers, 21);
      expect(b.yesterday, isNull);
    });

    test('missing optional fields get safe defaults', () {
      final empty = _parse('{}');
      expect((empty.date, empty.resetsAt, empty.totalPlayers), ('', null, 0));
      expect((empty.me.rank, empty.me.points, empty.me.healthScore), (null, 0, null));
      expect(empty.me.breakdown, isEmpty);
      expect(empty.entries, isEmpty);
      expect(empty.yesterday, isNull);

      final partial = _parse('{"me": {"points": 5}, "entries": [{"rank": 1}, null]}');
      expect((partial.me.points, partial.me.rank), (5, null));
      final row = partial.entries.single;
      expect((row.displayName, row.points, row.isMe, row.isSample), ('', 0, false, false));
    });
  });

  test("GET leaderboard sends the phone's local date, the limit and the token", () async {
    late http.Request sent;
    final session = _session((r) async {
      sent = r;
      return http.Response(_normal, 200);
    });
    session.api.client.token = 'test-token';
    final before = apiDate(DateTime.now());
    final board = await session.api.leaderboard();
    final after = apiDate(DateTime.now()); // differs only when the test runs across midnight

    expect(board.me.rank, 2);
    expect((sent.method, sent.url.path), ('GET', '/api/v1/me/leaderboard'));
    expect(sent.url.queryParameters['date'], anyOf(before, after));
    expect(sent.url.queryParameters['limit'], '20');
    expect(sent.headers['Authorization'], 'Bearer test-token');

    await session.api.leaderboard(date: _day, limit: 5);
    expect(sent.url.queryParameters, {'date': '2026-12-10', 'limit': '5'});
  });

  test('a server without the endpoint gives the usual ApiException', () {
    final session = _session((r) async => http.Response('404 page not found', 404));
    expect(session.api.leaderboard(), throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 404)));
  });

  group('points on log saves', () {
    for (final MapEntry(key: name, value: save) in _saves.entries) {
      test('$name: passed to the session', () async {
        final session = _saveSession(withPoints: true);
        await save(session.api);
        final points = session.lastSavePoints.value!;
        expect((points.date, points.before, points.after, points.gained), ('2026-12-10', 57, 60, 3));
      });

      test('$name: an old server without the field still saves and clears the last points', () async {
        final session = _saveSession(withPoints: false);
        session.lastSavePoints.value = const PointsDelta(date: '2026-12-09', before: 1, after: 2);
        await save(session.api);
        expect(session.lastSavePoints.value, isNull);
      });
    }

    test('addWater still returns the day total', () async {
      expect(await _saveSession(withPoints: true).api.addWater(), 750);
    });

    test('two saves with equal points both notify', () async {
      final session = _saveSession(withPoints: true);
      var notified = 0;
      session.lastSavePoints.addListener(() => notified++);
      await session.api.addWater();
      await session.api.addWater();
      expect(notified, 2);
    });

    test('a failed save reports nothing', () async {
      final session = _session((r) async => http.Response('{"error": "internal error"}', 500));
      const last = PointsDelta(date: '2026-12-09', before: 1, after: 2);
      session.lastSavePoints.value = last;
      await expectLater(session.api.addWater(), throwsA(isA<ApiException>()));
      expect(session.lastSavePoints.value, same(last));
    });

    test('an incomplete or wrong field is ignored', () {
      PointsDelta? parse(Object? response) => PointsDelta.fromSave(response, date: '2026-12-10');
      expect(parse(null), isNull);
      expect(parse({'leaderboard': null}), isNull);
      expect(parse({'leaderboard': 'x'}), isNull);
      expect(
        parse({
          'leaderboard': {'points_before': 5},
        }),
        isNull,
      );
    });

    test('signing out clears the points', () async {
      final session = _saveSession(withPoints: true);
      await session.restore();
      expect(session.status, SessionStatus.signedIn);
      await session.api.addWater();
      expect(session.lastSavePoints.value, isNotNull);
      await session.signOut();
      expect(session.lastSavePoints.value, isNull);
    });
  });

  testWidgets('saveWithFeedback: the points are set before the screens reload', (tester) async {
    final session = _saveSession(withPoints: true);
    late BuildContext context;
    await tester.pumpWidget(
      SessionScope(
        session: session,
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    PointsDelta? seenOnReload;
    session.dataVersion.addListener(() => seenOnReload = session.lastSavePoints.value);

    expect(await saveWithFeedback(context, (api) => api.setSleep(hours: 8)), isTrue);
    expect(seenOnReload?.gained, 3);
  });
}
