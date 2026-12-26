import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/video_consult/data/video_consult_repository.dart';
import 'package:clinic_solution/features/video_consult/presentation/video_buttons.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final start = DateTime(2026, 12, 20, 11);

AppointmentModel visit({String status = 'confirmed', bool video = true}) =>
    AppointmentModel(
      id: 'v1',
      patientName: 'Asha Patel',
      phone: '9800000000',
      scheduledAt: start,
      status: status,
      visitMode: video ? 'video' : 'in_person',
      videoReady: video,
    );

Widget app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  test('join window is 15 minutes early to 60 minutes after the end', () {
    expect(
      videoJoinOpen(start, 15, start.subtract(const Duration(minutes: 16))),
      isFalse,
    );
    expect(
      videoJoinOpen(start, 15, start.subtract(const Duration(minutes: 15))),
      isTrue,
    );
    expect(
      videoJoinOpen(start, 15, start.add(const Duration(minutes: 75))),
      isTrue,
    );
    expect(
      videoJoinOpen(start, 15, start.add(const Duration(minutes: 76))),
      isFalse,
    );
  });

  test('appointment reads visit mode from Firestore', () {
    final a = AppointmentModel.fromMap({
      'patient_name': 'A',
      'visit_mode': 'video',
      'video_ready': true,
      'status': 'booked',
    }, 'x');
    expect(a.isVideo, isTrue);
    expect(a.videoReady, isTrue);
    expect(
      AppointmentModel.fromMap({'patient_name': 'A'}, 'y').isVideo,
      isFalse,
    );
  });

  testWidgets('join is disabled before the window opens', (tester) async {
    final calls = <Map<String, Object?>>[];
    await tester.pumpWidget(
      app(
        VideoJoinButton(
          visit: visit(),
          clinicId: 'c1',
          now: start.subtract(const Duration(hours: 1)),
          repository: VideoConsultRepository((input) async {
            calls.add(input);
            return {};
          }),
        ),
      ),
    );
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('video-join')),
    );
    expect(button.onPressed, isNull);
    expect(find.text('Opens 15 minutes before the visit'), findsOneWidget);
    expect(calls, isEmpty);
  });

  testWidgets('patient must agree before joining', (tester) async {
    final calls = <Map<String, Object?>>[];
    await tester.pumpWidget(
      app(
        VideoJoinButton(
          visit: visit(),
          clinicId: 'c1',
          patient: true,
          now: start,
          repository: VideoConsultRepository((input) async {
            calls.add(input);
            return {'role': 'guest', 'authToken': 't'};
          }),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('video-join')));
    await tester.pumpAndSettle();
    expect(find.text('I agree to a video consultation'), findsOneWidget);
    final join = find.byKey(const ValueKey('video-consent-join'));
    expect(tester.widget<FilledButton>(join).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('video-consent')));
    await tester.pump();
    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(calls.single, {
      'action': 'join',
      'appointmentId': 'v1',
      'consent': true,
    });
  });

  testWidgets('cancelling consent sends nothing', (tester) async {
    final calls = <Map<String, Object?>>[];
    await tester.pumpWidget(
      app(
        VideoJoinButton(
          visit: visit(),
          clinicId: 'c1',
          patient: true,
          now: start,
          repository: VideoConsultRepository((input) async {
            calls.add(input);
            return {};
          }),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('video-join')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
  });

  testWidgets('ending for all asks first', (tester) async {
    final calls = <Map<String, Object?>>[];
    await tester.pumpWidget(
      app(
        VideoJoinButton(
          visit: visit(),
          clinicId: 'c1',
          now: start,
          repository: VideoConsultRepository((input) async {
            calls.add(input);
            return {};
          }),
        ),
      ),
    );
    final end = find.byKey(const ValueKey('video-end'));
    await tester.tap(end);
    await tester.pumpAndSettle();
    expect(find.text('End the visit for everyone?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);

    await tester.tap(end);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-end-confirm')));
    await tester.pumpAndSettle();
    expect(calls.single, {'action': 'end', 'appointmentId': 'v1'});
    // Native phones have no such button: the call screen asks there.
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('staff setup asks first, then enables', (tester) async {
    final calls = <Map<String, Object?>>[];
    await tester.pumpWidget(
      app(
        VideoSetupButton(
          visit: visit(status: 'booked', video: false),
          clinicId: 'c1',
          repository: VideoConsultRepository((input) async {
            calls.add(input);
            return {};
          }),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('video-setup')));
    await tester.pumpAndSettle();
    expect(find.text('Make this a video visit?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Make video visit'));
    await tester.pumpAndSettle();
    expect(calls.single, {'action': 'enable', 'appointmentId': 'v1'});
    expect(find.text('Video visit is ready.'), findsOneWidget);
  });

  test('buttons stay hidden unless the build turns video on', () {
    expect(VideoJoinButton.shows(visit()), clinicVideoEnabled);
  });
}
