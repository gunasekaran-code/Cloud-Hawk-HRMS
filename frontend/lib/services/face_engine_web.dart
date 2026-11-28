import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'face_engine.dart';

FaceEngine createFaceEngine() => _BrowserFaceEngine();

@JS('cloudhawkFace.describe')
external JSPromise<JSArray<JSNumber>?> _describe(JSString dataUri);

Future<void>? _loaded;

/// Adds face-api.js and the shared face script to the page, once. Also used
/// by the live checks on the selfie camera.
Future<void> ensureFaceScripts() => _loaded ??= _addScripts();

Future<void> _addScripts() async {
  try {
    await _addScript(src: faceApiScriptUrl);
    await _addScript(text: faceEngineScript);
  } catch (_) {
    _loaded = null; // Retry on the next call.
    throw const FaceEngineException(
        "Couldn't load face verification. Check your connection.");
  }
}

Future<void> _addScript({String? src, String? text}) {
  final script = web.HTMLScriptElement();
  if (text != null) {
    script.text = text;
    web.document.head!.append(script);
    return Future.value();
  }
  final done = Completer<void>();
  script
    ..src = src!
    ..onload = ((web.Event _) => done.complete()).toJS
    ..onerror = ((web.Event _) =>
            done.completeError(FaceEngineException('Failed to load $src')))
        .toJS;
  web.document.head!.append(script);
  return done.future;
}

/// Runs face-api.js in the page.
class _BrowserFaceEngine implements FaceEngine {
  @override
  Future<List<double>?> describe(Uint8List image) async {
    await ensureFaceScripts();
    try {
      final result = await _describe(FaceEngine.dataUri(image).toJS).toDart;
      return result?.toDart.map((n) => n.toDartDouble).toList();
    } catch (e) {
      throw FaceEngineException('Face verification failed: $e');
    }
  }
}
