import 'package:cloudhawk_hrms/screens/Productivity/NoticeBoard_screen.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/notice_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers `/announcements` like the backend's `data` field.
class _FakeApi implements ApiClient {
  _FakeApi([this.error]);

  final ApiException? error;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    expect(path, '/announcements');
    if (error != null) throw error!;
    // Shaped like Announcement::feed.
    return [
      {
        'id': 4,
        'title': ' Diwali Holiday ',
        'body': 'Office closed Nov 1.',
        'pinned': 1,
        'created_by': 5,
        'created_at': '2026-10-24 10:00:00',
        'author': 'GURU MANOJ R',
      },
      {
        'id': 2,
        'title': 'Townhall',
        'body': 'Friday 4 PM.',
        'pinned': '0',
        'created_by': null,
        'created_at': '2026-10-20 14:30:00',
        'author': null,
      },
      {'id': 1, 'title': 'Broken', 'body': '', 'created_at': null},
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('reads the notice board feed', () async {
    final notices = await ApiNoticeService(api: _FakeApi()).load();

    final [diwali, townhall] = notices;
    expect(diwali.id, '4');
    expect(diwali.title, 'Diwali Holiday');
    expect(diwali.content, 'Office closed Nov 1.');
    expect(diwali.isPinned, isTrue);
    expect(diwali.author, 'GURU MANOJ R');
    expect(diwali.date, DateTime(2026, 10, 24, 10));

    expect(townhall.isPinned, isFalse);
    expect(townhall.author, isNull);
  });

  testWidgets('shows notices, pinned first', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: NoticeBoardScreen(service: DemoNoticeService()),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('Diwali Holiday', findRichText: true), findsOneWidget);
    expect(find.text('Shunmuga Eswari M'), findsOneWidget);
    expect(find.text('24/06/2026'), findsOneWidget);
    expect(
      tester.getTopLeft(find.textContaining('Diwali Holiday', findRichText: true)).dy,
      lessThan(tester.getTopLeft(find.textContaining('Q3 Townhall Meeting', findRichText: true)).dy),
    );
  });

  testWidgets('shows the error with a retry', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: NoticeBoardScreen(
        service: ApiNoticeService(
            api: _FakeApi(const ApiException('Session expired.', statusCode: 401))),
      ),
    ));
    await tester.pump();

    expect(find.text("Couldn't load announcements"), findsOneWidget);
    expect(find.text('Session expired.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });
}
