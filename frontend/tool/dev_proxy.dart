// Local CORS proxy for running the web app against the production API.
//
// The production backend only allows https://cloudgroups.in as a CORS origin,
// so `flutter run -d chrome` (served from http://localhost:<random port>) is
// blocked. This forwards every request to the real API server-to-server and
// adds CORS headers for localhost origins. Development only.
//
//   dart run tool/dev_proxy.dart            # listens on http://localhost:8080
//   flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8080/
//
// Options: --port=8080  --target=https://cloudgroups.in/backend/public

import 'dart:io';

Future<void> main(List<String> args) async {
  String option(String name, String fallback) {
    for (final a in args) {
      if (a.startsWith('--$name=')) return a.substring(name.length + 3);
    }
    return fallback;
  }

  final port = int.parse(option('port', '8080'));
  final target = Uri.parse(
    option('target', 'https://cloudgroups.in/backend/public')
        .replaceAll(RegExp(r'/+$'), ''),
  );
  final localOrigin = RegExp(r'^https?://(localhost|127\.0\.0\.1)(:\d+)?$');

  final client = HttpClient();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln('Proxying http://localhost:$port -> $target');

  await for (final req in server) {
    final res = req.response;
    final origin = req.headers.value('origin');
    if (origin != null && localOrigin.hasMatch(origin)) {
      res.headers
        ..set('Access-Control-Allow-Origin', origin)
        ..set('Access-Control-Allow-Credentials', 'true')
        ..set('Access-Control-Allow-Headers',
            'Content-Type, Authorization, X-CSRF-Token, X-Session-Token, '
                'X-HTTP-Method-Override')
        ..set('Access-Control-Allow-Methods',
            'GET, POST, PUT, PATCH, DELETE, OPTIONS')
        ..set('Vary', 'Origin');
    }

    if (req.method == 'OPTIONS') {
      res.statusCode = HttpStatus.noContent;
      await res.close();
      continue;
    }

    try {
      final uri = target.replace(
        path: '${target.path}${req.uri.path}',
        query: req.uri.hasQuery ? req.uri.query : null,
      );
      final upstream = await client.openUrl(req.method, uri);
      req.headers.forEach((name, values) {
        // Host/Origin/Referer belong to the browser's localhost page.
        // Accept-Encoding is left to HttpClient: it asks for gzip and
        // unpacks it, but would pass a browser-requested `br` body through
        // still compressed.
        if (const {
          'host',
          'origin',
          'referer',
          'content-length',
          'accept-encoding',
        }.contains(name)) {
          return;
        }
        for (final v in values) {
          upstream.headers.add(name, v);
        }
      });
      await upstream.addStream(req);
      final answer = await upstream.close();

      res.statusCode = answer.statusCode;
      answer.headers.forEach((name, values) {
        if (name.startsWith('access-control-') ||
            const {'content-length', 'transfer-encoding', 'content-encoding'}
                .contains(name)) {
          return;
        }
        for (final v in values) {
          res.headers.add(name, v);
        }
      });
      await res.addStream(answer);
      stdout.writeln('${req.method} ${req.uri} -> ${answer.statusCode}');
    } catch (e) {
      res.statusCode = HttpStatus.badGateway;
      res.write('{"success":false,"message":"Dev proxy could not reach the API: $e"}');
      stderr.writeln('${req.method} ${req.uri} failed: $e');
    }
    await res.close();
  }
}
