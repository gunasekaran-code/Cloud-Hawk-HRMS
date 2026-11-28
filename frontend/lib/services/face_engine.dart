import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'face_engine_io.dart' if (dart.library.js_interop) 'face_engine_web.dart';

/// Turns a photo into the 128-number face descriptor the backend stores
/// (`POST /profile/face`) and compares two of them.
///
/// The backend expects descriptors from face-api.js, so the app runs that
/// same library: inside the page on web, and in a hidden web view on
/// Android, iOS and macOS. The library and its models (about 12 MB, cached
/// after the first use) come from jsDelivr, so this needs a connection.
abstract class FaceEngine {
  static FaceEngine instance = createFaceEngine();

  /// The descriptor of the clearest face in [image] (JPEG or PNG), or null
  /// when there's no face in it. Throws [FaceEngineException] when the
  /// engine can't run on this device or couldn't load.
  Future<List<double>?> describe(Uint8List image);

  /// face-api.js's usual cut-off is 0.6; a little stricter here since a
  /// false "verified" is worse than a retake.
  static const double matchThreshold = 0.55;

  /// Euclidean distance; under [matchThreshold] is the same person.
  static double distance(List<double> a, List<double> b) {
    final n = math.min(a.length, b.length);
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      final d = a[i] - b[i];
      sum += d * d;
    }
    return math.sqrt(sum);
  }

  static String dataUri(Uint8List bytes) {
    final isPng = bytes.length > 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    return 'data:image/${isPng ? 'png' : 'jpeg'};base64,${base64Encode(bytes)}';
  }
}

class FaceEngineException implements Exception {
  final String message;
  const FaceEngineException(this.message);

  @override
  String toString() => message;
}

/// face-api.js build and the models it loads.
const String faceApiScriptUrl =
    'https://cdn.jsdelivr.net/npm/@vladmandic/face-api@1.7.15/dist/face-api.js';

/// Defines `window.cloudhawkFace.describe(dataUri)`, which resolves to the
/// descriptor as a plain array, or null when no face is found. Shared by the
/// web and web-view engines; needs `faceapi` loaded first.
const String faceEngineScript = r'''
window.cloudhawkFace = (function () {
  var MODELS = 'https://cdn.jsdelivr.net/npm/@vladmandic/face-api@1.7.15/model/';
  var ready = null;
  var backend = null;
  var live = null;

  // The bundle would pick its wasm backend, which needs extra files; use
  // WebGL, or the CPU where a web view has no WebGL.
  function useBackend() {
    if (!backend) {
      backend = (async function () {
        var gl = false;
        try { gl = await faceapi.tf.setBackend('webgl'); } catch (e) {}
        if (!gl) await faceapi.tf.setBackend('cpu');
        await faceapi.tf.ready();
      })();
    }
    return backend;
  }

  function loadNets(nets) {
    return Promise.all(nets.filter(function (net) { return !net.isLoaded; })
      .map(function (net) { return net.loadFromUri(MODELS); }));
  }

  function load() {
    if (!ready) {
      ready = (async function () {
        await useBackend();
        await loadNets([
          faceapi.nets.ssdMobilenetv1,
          faceapi.nets.faceLandmark68Net,
          faceapi.nets.faceRecognitionNet,
        ]);
      })();
      // Let a later call retry after a network failure.
      ready.catch(function () { ready = null; });
    }
    return ready;
  }

  function detect(input) {
    return faceapi
      .detectSingleFace(input, new faceapi.SsdMobilenetv1Options({ minConfidence: 0.5 }))
      .withFaceLandmarks()
      .withFaceDescriptor();
  }

  // The detector misses a face that fills the whole photo; centre the photo
  // on a larger plain canvas for a second try.
  function padded(img) {
    var size = Math.round(Math.max(img.width, img.height) * 1.8);
    var canvas = document.createElement('canvas');
    canvas.width = size;
    canvas.height = size;
    var ctx = canvas.getContext('2d');
    ctx.fillStyle = '#777';
    ctx.fillRect(0, 0, size, size);
    ctx.drawImage(img, (size - img.width) / 2, (size - img.height) / 2);
    return canvas;
  }

  // Detector and landmarks for the live camera checks; the same models
  // describe() uses, so they're fetched once. (The tiny detector proved too
  // unreliable, missing clear faces at some sizes.)
  function loadLive() {
    if (!live) {
      live = (async function () {
        await useBackend();
        await loadNets([faceapi.nets.ssdMobilenetv1, faceapi.nets.faceLandmark68Net]);
      })();
      live.catch(function () { live = null; });
    }
    return live;
  }

  // The camera preview's <video>, wherever the page put it.
  var video = null;
  function findVideo(root) {
    var found = null;
    root.querySelectorAll('video').forEach(function (v) {
      if (!found && v.srcObject && v.readyState >= 2 && v.videoWidth) found = v;
    });
    if (found) return found;
    var all = root.querySelectorAll('*');
    for (var i = 0; i < all.length && !found; i++) {
      if (all[i].shadowRoot) found = findVideo(all[i].shadowRoot);
    }
    return found;
  }

  function mean(points) {
    var x = 0, y = 0;
    points.forEach(function (p) { x += p.x; y += p.y; });
    return { x: x / points.length, y: y / points.length };
  }

  var lightCanvas = null;

  // One look at the live camera: face box (as fractions of the video),
  // head roll and turn in degrees, and mean brightness 0-255. Null while
  // the video isn't playing.
  async function analyze() {
    await loadLive();
    if (!video || !video.isConnected || !video.srcObject) video = findVideo(document);
    if (!video) return null;
    var w = video.videoWidth, h = video.videoHeight;

    lightCanvas = lightCanvas || document.createElement('canvas');
    lightCanvas.width = 32;
    lightCanvas.height = 32;
    var ctx = lightCanvas.getContext('2d', { willReadFrequently: true });
    ctx.drawImage(video, 0, 0, 32, 32);
    var px = ctx.getImageData(0, 0, 32, 32).data, sum = 0;
    for (var i = 0; i < px.length; i += 4) {
      sum += 0.299 * px[i] + 0.587 * px[i + 1] + 0.114 * px[i + 2];
    }

    var faces = await faceapi
      .detectAllFaces(video, new faceapi.SsdMobilenetv1Options({ minConfidence: 0.5 }))
      .withFaceLandmarks();
    var out = { width: w, height: h, light: sum / (px.length / 4), faces: faces.length };
    if (faces.length) {
      var best = faces.reduce(function (a, b) {
        return a.detection.box.area >= b.detection.box.area ? a : b;
      });
      var box = best.detection.box;
      out.x = box.x / w; out.y = box.y / h; out.w = box.width / w; out.h = box.height / h;
      var lm = best.landmarks;
      var left = mean(lm.getLeftEye()), right = mean(lm.getRightEye());
      var nose = lm.getNose()[3];
      var eyes = Math.hypot(right.x - left.x, right.y - left.y) || 1;
      out.roll = Math.atan2(right.y - left.y, right.x - left.x) * 180 / Math.PI;
      // Nose tip off the eyes' midpoint, scaled to rough degrees of turn.
      out.yaw = ((nose.x - (left.x + right.x) / 2) / eyes) * 60;
    }
    return out;
  }

  async function describe(dataUri) {
    await load();
    var img = new Image();
    img.src = dataUri;
    await img.decode();
    var result = (await detect(img)) || (await detect(padded(img)));
    return result ? Array.from(result.descriptor) : null;
  }

  return { load: load, loadLive: loadLive, describe: describe, analyze: analyze };
})();
''';
