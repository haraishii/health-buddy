import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_buddy/data/api/api_client.dart';
import 'package:health_buddy/data/api/session.dart';
import 'package:health_buddy/features/leaderboard/presentation/pages/leaderboard_screen.dart';
import 'package:health_buddy/features/leaderboard/presentation/points_sheet.dart';
import 'package:health_buddy/theme.dart';
import 'package:health_buddy/widgets/common.dart';
import 'package:health_buddy/widgets/skeleton.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _user = {'id': 1, 'email': 'a@example.com', 'name': 'Annida', 'status': 'Student', 'life_stage': 'general'};

const _breakdown = [
  {'key': 'exercise', 'earned': 25, 'max': 25},
  {'key': 'protein', 'earned': 15, 'max': 20},
  {'key': 'steps', 'earned': 12, 'max': 15},
  {'key': 'water', 'earned': 10, 'max': 15},
  {'key': 'sleep', 'earned': 14, 'max': 15},
  {'key': 'stress', 'earned': 6, 'max': 10},
];

/// A board of [total] fake players with the user at [rank] (null: opted out). Like the server, it sends the
/// first 20 rows at most.
Map<String, dynamic> _board({int? rank = 4, int points = 82, int total = 20, bool samples = true}) => {
  'date': '2026-12-12',
  // Half a minute extra, so a slow test still reads 6h 12m.
  'resets_at': DateTime.now().toUtc().add(const Duration(hours: 6, minutes: 12, seconds: 30)).toIso8601String(),
  'me': {'rank': rank, 'points': points, 'health_score': 78, 'breakdown': _breakdown},
  'entries': [
    if (rank != null)
      for (var i = 1; i <= total && i <= 20; i++)
        {
          'rank': i,
          'display_name': i == rank ? 'Annida S.' : 'Player$i P.',
          'avatar_seed': 'sample-$i',
          'points': i == rank ? points : 100 - i,
          'health_score': i == 3 ? null : (i == rank ? 78 : 90 - i),
          'is_me': i == rank,
          'is_sample': samples && i != rank,
        },
  ],
  'total_players': total,
  'yesterday': rank == null ? null : {'rank': 6, 'total_players': 20},
};

http.Response _json(Object body) =>
    http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});

Future<Session> _pumpScreen(
  WidgetTester tester,
  FutureOr<http.Response> Function() answer, {
  bool profileComplete = true,
  Size size = const Size(390, 900),
  double textScale = 1,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  final session = Session(
    store: MemorySessionStore({'auth_token': 't', 'auth_user': jsonEncode(_user)}),
    client: ApiClient(baseUrl: 'http://test', httpClient: MockClient((_) async => answer())),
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
        home: LeaderboardScreen(profileComplete: profileComplete),
      ),
    ),
  );
  await _settle(tester);
  return session;
}

/// pumpAndSettle would never end while the loading shimmer repeats.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// Scrolls the page from top to bottom, so every part is laid out and an overflow anywhere is reported.
Future<void> _scrollThrough(WidgetTester tester, Finder scrollable) async {
  for (var i = 0; i < 6; i++) {
    await tester.drag(scrollable, const Offset(0, -300));
    await tester.pump();
  }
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

  testWidgets('loaded: date, countdown, yesterday, top 10 with sample tags and the own row highlighted', (
    tester,
  ) async {
    await _pumpScreen(tester, () => _json(_board()), size: const Size(390, 1100));
    expect(find.text('Sat, Dec 12'), findsOneWidget);
    expect(find.text('Resets in 6h 12m'), findsOneWidget);
    expect(find.text('Yesterday you finished #6 of 20'), findsOneWidget);
    expect(find.text('Player10 P.'), findsOneWidget);
    expect(find.text('Player11 P.'), findsNothing);
    expect(find.text('Sample'), findsNWidgets(9));
    expect(find.text('Sample players are demo data, not real people.'), findsOneWidget);
    expect(find.textContaining('Your position'), findsNothing);

    expect(find.text('You'), findsOneWidget);
    expect(find.text("Today's Health Score 78"), findsOneWidget);
    BoxDecoration row(String name) =>
        tester.widget<Container>(find.ancestor(of: find.text(name), matching: find.byType(Container)).first).decoration!
            as BoxDecoration;
    expect(row('You').color, isNot(row('Player5 P.').color));
    expect(row('You').border, isNot(row('Player5 P.').border));
  });

  testWidgets('screen readers hear one label per row', (tester) async {
    await _pumpScreen(tester, () => _json(_board()), size: const Size(390, 1100));
    for (final label in [
      "Rank 4, you, 82 points, Today's Health Score 78",
      "Rank 1, Player1 P., sample player, 99 points, Today's Health Score 89",
      'Rank 3, Player3 P., sample player, 97 points, no Health Score today',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    expect(tester.getSize(find.byType(SquareIconButton)).height, greaterThanOrEqualTo(44));
    expect(tester.getSize(find.widgetWithText(OutlineChipButton, 'How points work')).height, greaterThanOrEqualTo(44));
  });

  testWidgets('own row outside the top 10 is pinned at the bottom; rank 10 is not', (tester) async {
    await _pumpScreen(tester, () => _json(_board(rank: 11, points: 40, total: 22)));
    final bar = find.text('Your position: #11 of 22 · 40 pts');
    expect(tester.getBottomLeft(bar).dy, greaterThan(850));
    expect(find.text('You'), findsNothing);

    // Below the rows the server sends.
    await tester.pumpWidget(const SizedBox());
    await _pumpScreen(tester, () => _json(_board(rank: 25, points: 5, total: 30)));
    expect(find.text('Your position: #25 of 30 · 5 pts'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await _pumpScreen(tester, () => _json(_board(rank: 10)));
    expect(find.textContaining('Your position'), findsNothing);
  });

  testWidgets('real players only: no sample tag and no footnote about samples', (tester) async {
    await _pumpScreen(tester, () => _json(_board(samples: false)), size: const Size(390, 1100));
    expect(find.text('Player1 P.'), findsOneWidget);
    expect(find.textContaining('Sample'), findsNothing);
  });

  testWidgets('opted out: own points and breakdown, a note, and no list', (tester) async {
    await _pumpScreen(tester, () => _json(_board(rank: null, points: 0)));
    expect(find.text('You are hidden from the ranking. Your own points still count.'), findsOneWidget);
    expect(find.text('0 / 100 pts'), findsOneWidget);
    expect(find.text('15 / 20'), findsOneWidget);
    expect(find.text('Sample'), findsNothing);
    expect(find.textContaining('Yesterday'), findsNothing);
    expect(find.textContaining('Your position'), findsNothing);
    expect(find.textContaining('start climbing'), findsNothing);
  });

  testWidgets('zero points: the own row stays visible with a prompt', (tester) async {
    await _pumpScreen(tester, () => _json(_board(rank: 20, points: 0)));
    expect(find.text('Log water, steps or a stress check to start climbing'), findsOneWidget);
    expect(find.text('Your position: #20 of 20 · 0 pts'), findsOneWidget);
  });

  testWidgets('incomplete profile: says which points are missing', (tester) async {
    await _pumpScreen(tester, () => _json(_board()), profileComplete: false);
    expect(find.text('Finish your profile to earn protein, water and sleep points'), findsOneWidget);
  });

  testWidgets('loading: skeleton with a working header', (tester) async {
    final answer = Completer<http.Response>();
    await _pumpScreen(tester, () => answer.future);
    expect(find.byType(Shimmer), findsOneWidget);
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
    answer.complete(_json(_board()));
    await _settle(tester);
    expect(find.byType(Shimmer), findsNothing);
    expect(find.text('You'), findsOneWidget);
  });

  testWidgets('error: no raw text, and Try again recovers', (tester) async {
    var ok = false;
    await _pumpScreen(tester, () => ok ? _json(_board()) : http.Response('{"error": "pq: secret detail"}', 500));
    expect(find.textContaining('The ranking could not be loaded'), findsOneWidget);
    expect(find.textContaining('pq:'), findsNothing);
    ok = true;
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(find.text('You'), findsOneWidget);
  });

  testWidgets('reloads after a save and on pull-to-refresh', (tester) async {
    var points = 10;
    final session = await _pumpScreen(tester, () => _json(_board(points: points)));
    expect(find.textContaining('10 pts', findRichText: true), findsOneWidget);
    points = 20;
    session.dataChanged();
    await _settle(tester);
    expect(find.textContaining('20 pts', findRichText: true), findsOneWidget);
    points = 30;
    await tester.fling(find.text('You'), const Offset(0, 400), 1000);
    await _settle(tester);
    expect(find.textContaining('30 pts', findRichText: true), findsOneWidget);
  });

  testWidgets('How points work: total, six goals with earned / max, and the footer', (tester) async {
    await _pumpScreen(tester, () => _json(_board()));
    await tester.tap(find.text('How points work'));
    await _settle(tester);
    final sheet = find.byType(PointsSheet);
    Finder inSheet(String text) => find.descendant(of: sheet, matching: find.textContaining(text));
    expect(inSheet('82 / 100 pts'), findsOneWidget);
    for (final (label, value, fraction) in [
      ('Exercise', '25 / 25', 1.0),
      ('Protein', '15 / 20', 0.75),
      ('Steps', '12 / 15', 0.8),
      ('Water', '10 / 15', 10 / 15),
      ('Sleep', '14 / 15', 14 / 15),
      ('Stress check-in', '6 / 10', 0.6),
    ]) {
      final goal = find.ancestor(of: inSheet(value), matching: find.byType(Column)).first;
      expect(find.descendant(of: goal, matching: find.text(label)), findsOneWidget);
      final bar = tester.widget<ProgressBar>(find.descendant(of: goal, matching: find.byType(ProgressBar)));
      expect(bar.value, closeTo(fraction, 0.001), reason: label);
    }
    expect(inSheet('00:00 Jakarta time'), findsOneWidget);
    expect(inSheet('Ties are broken'), findsOneWidget);
    expect(inSheet('provisional'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Close'));
    await _settle(tester);
    expect(sheet, findsNothing);
  });

  group('with a 48 px Android navigation bar', () {
    const nav = FakeViewPadding(bottom: 48);
    const size = Size(390, 900);
    final footnote = find.textContaining('not medical advice');

    testWidgets('nothing in the list is drawn behind it', (tester) async {
      tester.view
        ..padding = nav
        ..viewPadding = nav;
      await _pumpScreen(tester, () => _json(_board()), size: size);
      expect(tester.getRect(find.byType(ListView)).bottom, lessThanOrEqualTo(size.height - 48));
      await _scrollThrough(tester, find.byType(ListView));
      await _settle(tester);
      expect(tester.getRect(footnote).bottom, lessThanOrEqualTo(size.height - 48));
    });

    testWidgets('the pinned bar covers no row: the last row and the footnote scroll above it', (tester) async {
      tester.view
        ..padding = nav
        ..viewPadding = nav;
      await _pumpScreen(tester, () => _json(_board(rank: 15)), size: size);
      await _scrollThrough(tester, find.byType(ListView));
      await _settle(tester);
      final position = tester.getRect(find.textContaining('Your position'));
      expect(position.bottom, lessThanOrEqualTo(size.height - 48));
      expect(tester.getRect(find.byType(ListView)).bottom, lessThan(position.top));
      expect(find.text('Player10 P.').hitTestable(), findsOneWidget);
      expect(tester.getRect(footnote).bottom, lessThan(tester.getRect(find.byType(ListView)).bottom));
    });

    testWidgets('the points sheet ends above it', (tester) async {
      tester.view
        ..padding = nav
        ..viewPadding = nav;
      await _pumpScreen(tester, () => _json(_board()), size: const Size(360, 640));
      await tester.tap(find.text('How points work'));
      await _settle(tester);
      final scroll = find.descendant(of: find.byType(PointsSheet), matching: find.byType(SingleChildScrollView));
      await _scrollThrough(tester, scroll);
      expect(tester.getRect(scroll).bottom, lessThanOrEqualTo(640 - 48));
      expect(tester.getRect(find.textContaining('Ties are broken')).bottom, lessThanOrEqualTo(640 - 48));
    });
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('360 x 640 phone, text scale $scale: no overflow in any state or in the sheet', (tester) async {
      final states = <String, (FutureOr<http.Response> Function(), bool)>{
        'loaded': (() => _json(_board()), true),
        'pinned, incomplete profile': (() => _json(_board(rank: 100, points: 100, total: 100)), false),
        'opted out': (() => _json(_board(rank: null)), false),
        'error': (() => http.Response('', 500), true),
      };
      for (final MapEntry(key: name, value: (answer, complete)) in states.entries) {
        await tester.pumpWidget(const SizedBox());
        await _pumpScreen(tester, answer, profileComplete: complete, size: const Size(360, 640), textScale: scale);
        expect(tester.takeException(), isNull, reason: name);
        if (name == 'error') continue;
        await _scrollThrough(tester, find.byType(ListView));
        expect(tester.takeException(), isNull, reason: '$name, scrolled');
      }

      await tester.pumpWidget(const SizedBox());
      await _pumpScreen(tester, () => _json(_board()), size: const Size(360, 640), textScale: scale);
      await tester.tap(find.text('How points work'));
      await _settle(tester);
      await _scrollThrough(
        tester,
        find.descendant(of: find.byType(PointsSheet), matching: find.byType(SingleChildScrollView)),
      );
      expect(tester.takeException(), isNull, reason: 'sheet');
      expect(find.textContaining('Ties are broken').hitTestable(), findsOneWidget);
    });
  }
}
