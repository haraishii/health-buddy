import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_buddy/data/api/api_client.dart';
import 'package:health_buddy/data/api/api_models.dart';
import 'package:health_buddy/data/api/session.dart';
import 'package:health_buddy/features/food/presentation/pages/photo_result_screen.dart';
import 'package:health_buddy/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

const _rice = PhotoItem(
  name: 'Nasi putih',
  grams: 100,
  caloriesKcal: 200,
  proteinG: 4,
  carbsG: 40,
  fatG: 1,
  fiberG: 1,
  source: 'database',
  foodId: 'MK011',
  servingGrams: 100,
  box: PhotoBox(xMin: 100, yMin: 100, xMax: 300, yMax: 300),
);

const _sambal = PhotoItem(
  name: 'sambal ijo',
  grams: 50,
  caloriesKcal: 50,
  proteinG: 1,
  carbsG: 3,
  fatG: 4,
  fiberG: 1,
  confidence: 0.9,
  source: 'ai',
  box: PhotoBox(xMin: 600, yMin: 500, xMax: 900, yMax: 800),
);

const _tea = PhotoItem(
  name: 'Es teh manis',
  grams: 250,
  unit: 'ml',
  caloriesKcal: 90,
  proteinG: 0,
  carbsG: 22,
  fatG: 0,
  fiberG: 0,
  source: 'ai',
  box: PhotoBox(xMin: 700, yMin: 100, xMax: 900, yMax: 300),
);

PhotoResultScreen _screen(List<PhotoItem> items, {List<String> unrecognized = const [], DateTime? takenAt}) {
  final now = DateTime.now();
  return PhotoResultScreen(
    image: _png,
    analysis: PhotoAnalysis(model: 'gemma4:31b', items: items, unrecognized: unrecognized),
    takenAt: takenAt ?? DateTime(now.year, now.month, now.day, 12),
  );
}

Future<void> _pump(
  WidgetTester tester,
  List<PhotoItem> items, {
  List<String> unrecognized = const [],
  DateTime? takenAt,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: _screen(items, unrecognized: unrecognized, takenAt: takenAt),
    ),
  );
  await tester.pumpAndSettle();
}

/// A signed-in session whose backend is [backend].
Future<Session> _session(MockClientHandler backend) async {
  final session = Session(
    store: MemorySessionStore({
      'auth_token': 't',
      'auth_user': jsonEncode({
        'id': 1,
        'email': 'a@example.com',
        'name': 'A',
        'status': 'Student',
        'life_stage': 'general',
        'created_at': '2026-05-01T08:00:00Z',
      }),
    }),
    client: ApiClient(baseUrl: 'http://test', httpClient: MockClient(backend)),
  );
  await session.restore();
  return session;
}

http.Response _savedRice() => http.Response(
  jsonEncode({
    'items': [
      {
        'id': 7,
        'logged_on': '2026-11-06',
        'meal_time': 'lunch',
        'name': 'Nasi putih',
        'category': 'staple',
        'servings': 1,
        'grams': 100,
        'unit': 'g',
        'calories_kcal': 200,
        'protein_g': 4,
        'carbs_g': 40,
        'fat_g': 1,
        'labels': <String>[],
      },
    ],
  }),
  201,
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _deleteFirst(WidgetTester tester) async {
  await _tap(tester, find.byKey(const ValueKey('photo-item-edit-0')));
  await _tap(tester, find.text('Delete'));
}

void main() {
  testWidgets('shows totals and updates them', (tester) async {
    await _pump(tester, [_rice, _sambal]);
    expect(find.text('250 kcal'), findsOneWidget);

    await _tap(tester, find.byKey(const ValueKey('photo-item-plus-0')));
    expect(find.text('110 g'), findsOneWidget);
    expect(find.text('270 kcal'), findsOneWidget);
  });

  testWidgets('delete via sheet removes the item', (tester) async {
    await _pump(tester, [_rice, _sambal]);
    await _deleteFirst(tester);

    expect(find.text('Nasi putih'), findsNothing);
    expect(find.text('sambal ijo'), findsOneWidget);
    expect(find.text('50 kcal'), findsOneWidget);
  });

  testWidgets('save is disabled with no items', (tester) async {
    await _pump(tester, [_rice, _sambal]);
    await _deleteFirst(tester);
    await _deleteFirst(tester);

    final save = tester.widget<PrimaryButton>(find.widgetWithText(PrimaryButton, 'Save to log'));
    expect(save.onTap, isNull);
  });

  testWidgets('shows empty state when nothing was found', (tester) async {
    await _pump(tester, const []);
    expect(find.text('No food found in this photo'), findsOneWidget);
    expect(find.text('Add manually'), findsOneWidget);
    expect(find.text('Retake'), findsOneWidget);
  });

  testWidgets('Add manually puts a database food in the list at its serving weight', (tester) async {
    final session = Session(
      store: MemorySessionStore({
        'auth_token': 't',
        'auth_user': jsonEncode({
          'id': 1,
          'email': 'a@example.com',
          'name': 'A',
          'status': 'Student',
          'life_stage': 'general',
          'created_at': '2026-05-01T08:00:00Z',
        }),
      }),
      client: ApiClient(
        baseUrl: 'http://test',
        httpClient: MockClient(
          (r) async => http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'MK021',
                  'name': 'Tempe goreng',
                  'category': 'plant-based side dish',
                  'serving': '1 potong (50 g)',
                  'serving_grams': 50,
                  'calories_kcal': 118,
                  'protein_g': 9,
                  'carbs_g': 4,
                  'fat_g': 8,
                  'fiber_g': 1,
                  'labels': <String>[],
                },
              ],
              'limit': 30,
              'offset': 0,
            }),
            200,
          ),
        ),
      ),
    );
    await session.restore();
    final now = DateTime.now();
    await tester.pumpWidget(
      SessionScope(
        session: session,
        child: MaterialApp(
          home: PhotoResultScreen(
            image: _png,
            analysis: const PhotoAnalysis(model: 'gemma4:31b', items: [_rice], unrecognized: []),
            takenAt: DateTime(now.year, now.month, now.day, 12),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Add manually'));
    await _tap(tester, find.text('Tempe goreng'));

    expect(find.text('Tempe goreng'), findsOneWidget);
    expect(find.text('50 g'), findsOneWidget);
    expect(find.text('318 kcal'), findsOneWidget); // 200 + 118
  });

  testWidgets('preselects lunch from takenAt', (tester) async {
    await _pump(tester, [_rice]);
    expect(tester.widget<Segmented>(find.byType(Segmented)).index, 1);
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets('drinks show ml and totals split units', (tester) async {
    await _pump(tester, [_rice, _tea]);
    expect(find.text('250 ml'), findsOneWidget);
    expect(find.text('Total · 100 g · 250 ml'), findsOneWidget);
  });

  testWidgets('shows what the AI could not name', (tester) async {
    await _pump(tester, [_rice], unrecognized: ['blue bowl', 'lemon slice']);
    expect(find.text('AI also saw: blue bowl, lemon slice'), findsOneWidget);
  });

  testWidgets('old photo date shows the year', (tester) async {
    final lastYear = DateTime.now().year - 1;
    await _pump(tester, [_rice], takenAt: DateTime(lastYear, 3, 14, 12));
    expect(find.text('Mar 14 $lastYear'), findsOneWidget);
  });

  testWidgets('nothing found hides Save', (tester) async {
    await _pump(tester, const []);
    expect(find.text('Save to log'), findsNothing);
    expect(find.text('Add the food yourself'), findsOneWidget);
  });

  testWidgets('minus is disabled at 5 g', (tester) async {
    await _pump(tester, [_sambal.withGrams(5)]);
    expect(tester.widget<PressScale>(find.byKey(const ValueKey('photo-item-minus-0'))).onTap, isNull);
    expect(tester.widget<PressScale>(find.byKey(const ValueKey('photo-item-plus-0'))).onTap, isNotNull);
  });

  testWidgets('double tap on Save sends one batch', (tester) async {
    var batches = 0;
    final release = Completer<void>();
    final session = await _session((r) async {
      batches++;
      await release.future;
      return _savedRice();
    });
    await tester.pumpWidget(
      SessionScope(
        session: session,
        child: MaterialApp(home: _screen([_rice])),
      ),
    );
    await tester.pumpAndSettle();

    final save = find.text('Save to log');
    await tester.tap(save);
    await tester.tap(save, warnIfMissed: false);
    release.complete();
    await tester.pumpAndSettle();
    expect(batches, 1);
  });

  testWidgets('a retried save reuses the batch id', (tester) async {
    final ids = <Object?>[];
    final session = await _session((r) async {
      ids.add((jsonDecode(r.body) as Map<String, dynamic>)['batch_id']);
      return ids.length == 1 ? http.Response(jsonEncode({'error': 'Timeout.'}), 504) : _savedRice();
    });
    await tester.pumpWidget(
      SessionScope(
        session: session,
        child: MaterialApp(home: _screen([_rice])),
      ),
    );
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Save to log'));
    await tester.pump(const Duration(seconds: 4)); // let the error toast go
    await _tap(tester, find.text('Save to log'));
    expect(ids, hasLength(2));
    expect(ids.first, isA<String>());
    expect(ids.last, ids.first);
  });

  testWidgets('leaving while saving still shows the toast', (tester) async {
    final release = Completer<void>();
    final session = await _session((r) async {
      await release.future;
      return _savedRice();
    });
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      SessionScope(
        session: session,
        child: MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(body: Text('home')),
        ),
      ),
    );
    navigator.currentState!.push(MaterialPageRoute<Object?>(builder: (_) => _screen([_rice])));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save to log'));
    await tester.pump();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    release.complete();
    await tester.pumpAndSettle();
    expect(find.text('Added to Lunch · 200 kcal'), findsOneWidget);
  });
}
