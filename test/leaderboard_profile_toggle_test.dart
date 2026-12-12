import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_buddy/data/api/api_client.dart';
import 'package:health_buddy/data/api/api_models.dart';
import 'package:health_buddy/data/api/session.dart';
import 'package:health_buddy/features/leaderboard/presentation/leaderboard_bar.dart';
import 'package:health_buddy/features/profile/presentation/pages/profile_screen.dart';
import 'package:health_buddy/theme.dart';
import 'package:health_buddy/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _label = 'Show me on the leaderboard';
const _helper = "Others see your first name, last initial, points and today's Health Score.";
const _hidden = 'You are hidden from the ranking. Your own points still count.';

/// A server that keeps the setting, like the real one.
class _Server {
  /// Null: an older server that does not send the field.
  bool? optIn = true;

  /// When set, answers a PATCH once it completes.
  Completer<void>? hold;
  bool failSaves = false;

  /// How long the server takes to send the profile data.
  Duration readTime = Duration.zero;
  final saved = <Map<String, dynamic>>[];

  Map<String, dynamic> get user => {
    'id': 1,
    'email': 'a@example.com',
    'name': 'Annida',
    'status': 'Student',
    'life_stage': 'general',
    'leaderboard_opt_in': ?optIn,
  };

  Future<http.Response> answer(http.Request r) async {
    if (r.method == 'PATCH') {
      saved.add(jsonDecode(r.body) as Map<String, dynamic>);
      await hold?.future;
      if (failSaves) return _json({'error': 'Could not save the setting.'}, 500);
      optIn = saved.last['leaderboard_opt_in'] as bool? ?? optIn;
      return _json(user);
    }
    if (r.url.path.endsWith('/me/leaderboard')) {
      return _json({
        'date': '2026-12-12',
        'me': {'rank': optIn == false ? null : 4, 'points': 82},
        'total_players': 20,
      });
    }
    await Future<void>.delayed(readTime);
    return _json({
      'date': '2026-12-12',
      'user': user,
      'totals': {
        'date': '2026-12-12',
        for (final key in ['calories_in', 'protein_g', 'carbs_g', 'fat_g', 'fiber_g', 'water_ml']) key: 0,
        'exercise_minutes': 0,
        'calories_burned': 0,
      },
      'goals': <Object>[],
      'targets_error': 'Fill in your profile.',
      'health_score': {'latest': null, 'average': null, 'balance': <String, dynamic>{}},
      'week_averages': <String, dynamic>{},
    });
  }

  static http.Response _json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});
}

Future<Session> _pumpProfile(WidgetTester tester, _Server server, {double width = 390, double textScale = 1}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 1600);
  addTearDown(tester.view.reset);
  final session = Session(
    store: MemorySessionStore({'auth_token': 't', 'auth_user': jsonEncode(server.user)}),
    client: ApiClient(baseUrl: 'http://test', httpClient: MockClient(server.answer)),
  );
  await session.restore();
  await tester.pumpWidget(
    SessionScope(
      session: session,
      child: MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(
          body: Column(
            children: [
              LeaderboardBar(profileComplete: true),
              Expanded(child: ProfileScreen()),
            ],
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return session;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

final _switch = find.byWidgetPredicate((w) => w is ToggleSwitch && w.label == _label);
bool _on(WidgetTester tester) => tester.widget<ToggleSwitch>(_switch).value;

void main() {
  // The default test font is much wider than Figtree, so line breaks would not match the app.
  setUpAll(() async {
    final font = FontLoader('Figtree');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      font.addFont(rootBundle.load('assets/fonts/Figtree-$weight.ttf'));
    }
    await font.load();
  });

  testWidgets('shows the saved value with its helper text', (tester) async {
    await _pumpProfile(tester, _Server());
    expect(_on(tester), isTrue);
    expect(find.text(_helper), findsOneWidget);
    expect(find.textContaining(_hidden), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await _pumpProfile(tester, _Server()..optIn = false);
    expect(_on(tester), isFalse);
    expect(find.text('$_helper\n$_hidden'), findsOneWidget);
  });

  testWidgets('an older server without the field: on', (tester) async {
    await _pumpProfile(tester, _Server()..optIn = null);
    expect(_on(tester), isTrue);
  });

  testWidgets('turning it off saves only that field, never jumps back, and reloads the bar', (tester) async {
    final server = _Server();
    final session = await _pumpProfile(tester, server);
    expect(find.textContaining('#4 of 20'), findsOneWidget);

    server.readTime = const Duration(milliseconds: 800); // the old value is on screen until the reload is done
    await tester.tap(_switch);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(_on(tester), isFalse, reason: 'frame $i');
    }
    await _settle(tester);
    expect(server.saved, [
      {'leaderboard_opt_in': false},
    ]);
    expect(session.user!.leaderboardOptIn, isFalse);
    expect(find.textContaining(_hidden), findsOneWidget);
    expect(find.text('82 pts today · hidden from the ranking'), findsOneWidget);

    await tester.tap(_switch);
    await _settle(tester);
    expect(server.saved.last, {'leaderboard_opt_in': true});
    expect(_on(tester), isTrue);
    expect(find.textContaining('#4 of 20'), findsOneWidget);
  });

  testWidgets('a failed save puts the switch back and shows the error', (tester) async {
    final server = _Server()
      ..failSaves = true
      ..hold = Completer<void>();
    final session = await _pumpProfile(tester, server);
    await tester.tap(_switch);
    await tester.pump();
    expect(_on(tester), isFalse, reason: 'moves at once');
    await tester.tap(_switch); // ignored while the first save is running
    await tester.pump();

    server.hold!.complete();
    await _settle(tester);
    expect(server.saved, hasLength(1));
    expect(_on(tester), isTrue);
    expect(find.text('Could not save the setting.'), findsOneWidget);
    expect(find.textContaining(_hidden), findsNothing);
    expect(session.user!.leaderboardOptIn, isTrue);
    expect(find.textContaining('#4 of 20'), findsOneWidget);
  });

  testWidgets('every switch on Profile has a label and a 44 px target, all of it tappable', (tester) async {
    final semantics = tester.ensureSemantics();
    final server = _Server();
    await _pumpProfile(tester, server);
    for (final label in [_label, 'Daily check-in reminder', 'Bedtime reminder', 'Weekly AI summary']) {
      final toggle = find.byWidgetPredicate((w) => w is ToggleSwitch && w.label == label);
      final size = tester.getSize(toggle);
      expect(size.height, greaterThanOrEqualTo(44), reason: label);
      expect(size.width, greaterThanOrEqualTo(44), reason: label);
    }
    expect(
      tester.getSemantics(_switch),
      matchesSemantics(label: _label, hasToggledState: true, isToggled: true, hasTapAction: true),
    );
    await tester.tapAt(tester.getRect(_switch).topCenter + const Offset(0, 2)); // above the visible track
    await _settle(tester);
    expect(server.saved, hasLength(1));
    semantics.dispose();
  });

  testWidgets('360 px, text scale 1.3: no overflow while off', (tester) async {
    await _pumpProfile(tester, _Server()..optIn = false, width: 360, textScale: 1.3);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.textContaining(_hidden)).right, lessThan(tester.getRect(_switch).left));
  });

  test('ApiUser keeps the setting when the signed-in user is stored on the phone', () {
    final off = ApiUser.fromJson((_Server()..optIn = false).user);
    expect(off.leaderboardOptIn, isFalse);
    expect(ApiUser.fromJson(off.toJson()).leaderboardOptIn, isFalse);
  });
}
