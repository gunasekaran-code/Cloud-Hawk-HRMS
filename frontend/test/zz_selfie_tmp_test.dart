import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cloudhawk_hrms/screens/Attendance/selfie_capture_screen.dart';

final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

class _NoCamera extends CameraPlatform {
  @override
  Future<List<CameraDescription>> availableCameras() async =>
      throw CameraException('CameraAccessDenied', 'denied');
}

class _FakeCamera extends CameraPlatform {
  final _init = StreamController<CameraInitializedEvent>.broadcast();
  @override
  Future<List<CameraDescription>> availableCameras() async => const [
        CameraDescription(name: 'front', lensDirection: CameraLensDirection.front, sensorOrientation: 270),
      ];
  @override
  Future<int> createCameraWithSettings(CameraDescription d, MediaSettings s) async => 1;
  @override
  Future<int> createCamera(CameraDescription d, ResolutionPreset? r, {bool enableAudio = false}) async => 1;
  @override
  Future<void> initializeCamera(int id, {ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown}) async {
    scheduleMicrotask(() => _init.add(const CameraInitializedEvent(1, 640, 480, ExposureMode.auto, true, FocusMode.auto, true)));
  }
  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int id) => _init.stream;
  @override
  Stream<CameraErrorEvent> onCameraError(int id) => const Stream.empty();
  @override
  Stream<CameraClosingEvent> onCameraClosing(int id) => const Stream.empty();
  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() => const Stream.empty();
  @override
  Widget buildPreview(int id) => const ColoredBox(color: Colors.teal);
  @override
  Future<XFile> takePicture(int id) async => XFile.fromData(Uint8List.fromList(_png));
  @override
  Future<void> dispose(int id) async {}
}

Future<Completer<Object?>> _open(WidgetTester tester, Size size, {bool verified = true}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final result = Completer<Object?>();
  await tester.pumpWidget(MaterialApp(
    home: Builder(builder: (context) => Scaffold(
      body: Center(child: ElevatedButton(
        onPressed: () async => result.complete(await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => SelfieCaptureScreen(locationVerified: verified))))),
        child: const Text('open'),
      )),
    )),
  ));
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return result;
}

const _t = Timeout(Duration(seconds: 30));

void main() {
  const sizes = {
    'phone-small': Size(320, 640),
    'phone': Size(390, 844),
    'phone-landscape': Size(844, 390),
    'tablet': Size(820, 1180),
    'tablet-land': Size(1180, 820),
    'desktop': Size(1440, 900),
    'laptop-short': Size(1280, 700),
  };

  group('no camera', () {
    setUp(() => CameraPlatform.instance = _NoCamera());
    for (final e in sizes.entries) {
      for (final verified in [true, false]) {
        testWidgets('${e.key} verified=$verified', timeout: _t, (tester) async {
          final result = await _open(tester, e.value, verified: verified);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Selfie Verification'), findsOneWidget);
          expect(find.text('Gallery'), findsNothing);
          expect(find.text('Try again'), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(result.isCompleted, isTrue);
          expect(await result.future, isNull);
        });
      }
    }
  });

  group('with camera', () {
    setUp(() => CameraPlatform.instance = _FakeCamera());
    for (final e in sizes.entries) {
      testWidgets('capture, retake, confirm @ ${e.key}', timeout: _t, (tester) async {
        final result = await _open(tester, e.value);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Align your face within the frame'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Take photo'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Tap the tick'), findsOneWidget);
        await tester.tap(find.byTooltip('Retake'));
        await tester.pumpAndSettle();
        expect(find.text('Align your face within the frame'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Take photo'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Use this photo'));
        await tester.pumpAndSettle();
        expect(result.isCompleted, isTrue);
        expect(await result.future, isA<Uint8List>());
      });
    }
  });
}
