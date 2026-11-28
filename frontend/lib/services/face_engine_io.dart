import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'face_engine.dart';

FaceEngine createFaceEngine() => _WebViewFaceEngine();

/// Runs face-api.js in a hidden web view (Android, iOS, macOS). The web view
/// is started on first use and kept for the rest of the session.
class _WebViewFaceEngine implements FaceEngine {
  HeadlessInAppWebView? _webView;
  Completer<InAppWebViewController>? _ready;

  static const Duration _loadTimeout = Duration(seconds: 60);
  static const Duration _describeTimeout = Duration(seconds: 90);

  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  Future<InAppWebViewController> _controller() {
    final ready = _ready;
    if (ready != null) return ready.future;

    final completer = _ready = Completer<InAppWebViewController>();
    // Kept in a field so it lives as long as the engine.
    final webView = _webView = HeadlessInAppWebView(
      initialData: InAppWebViewInitialData(
        data: '''
<!doctype html>
<html><head><meta charset="utf-8">
<script src="$faceApiScriptUrl"></script>
<script>$faceEngineScript</script>
</head><body></body></html>''',
        // An https origin so the page may fetch the models from the CDN.
        baseUrl: WebUri('https://cdn.jsdelivr.net/'),
      ),
      initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
      onLoadStop: (controller, _) {
        if (!completer.isCompleted) completer.complete(controller);
      },
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame == true && !completer.isCompleted) {
          completer.completeError(FaceEngineException(error.description));
        }
      },
    );
    webView.run().catchError((Object e) {
      if (!completer.isCompleted) completer.completeError(e);
    });

    return completer.future.timeout(_loadTimeout).catchError((Object e) {
      // Start over next time.
      _ready = null;
      _webView?.dispose();
      _webView = null;
      throw e is FaceEngineException
          ? e
          : const FaceEngineException(
              "Couldn't start face verification. Check your connection.");
    });
  }

  @override
  Future<List<double>?> describe(Uint8List image) async {
    if (!_supported) {
      throw const FaceEngineException(
          'Face verification is not available on this device.');
    }
    final controller = await _controller();
    final result = await controller.callAsyncJavaScript(
      functionBody: '''
if (!window.faceapi || !window.cloudhawkFace) {
  throw new Error('Face verification could not load. Check your connection.');
}
return await window.cloudhawkFace.describe(uri);''',
      arguments: {'uri': FaceEngine.dataUri(image)},
    ).timeout(
      _describeTimeout,
      onTimeout: () => throw const FaceEngineException(
          'Face verification took too long. Please try again.'),
    );

    if (result == null) {
      throw const FaceEngineException('Face verification did not respond.');
    }
    if (result.error != null) {
      // A failed model download leaves the engine retryable.
      throw FaceEngineException(result.error!);
    }
    final value = result.value;
    if (value is! List) return null;
    return [for (final v in value) if (v is num) v.toDouble()];
  }
}
