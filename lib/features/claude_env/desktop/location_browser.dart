import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'browser_pipe.dart';
import 'geo_target.dart';
import 'virtual_position.dart';

class WebRtcCheckFailure implements Exception {}

class LocationBrowser {
  LocationBrowser._(this._pipe, this.target);

  final BrowserPipe _pipe;
  final GeoTarget target;
  late final String locale;
  late final int offsetMinutes;
  final _first = Completer<String>();
  final _sessions = <String>{};
  Completer<String>? _testTab;
  bool _stopped = false;
  bool failed = false;
  bool get cleanupFailed => _pipe.cleanupFailed;
  Future<void> get exited => _pipe.exited;

  static Future<LocationBrowser> launch(
    String executable,
    GeoTarget target,
    int port, {
    bool localTest = false,
    Future<void> Function()? beforeOpen,
  }) async {
    final pipe = await BrowserPipe.start(executable, port, headless: localTest);
    final browser = LocationBrowser._(pipe, target);
    try {
      await browser._start();
      if (localTest) {
        await browser._verifySecondTab();
      } else {
        await beforeOpen?.call();
        await browser._open();
      }
      return browser;
    } catch (_) {
      await browser.close();
      rethrow;
    }
  }

  Future<void> _verifySecondTab() async {
    final tab = _testTab = Completer<String>();
    await _pipe.call('Target.createTarget', params: {'url': 'about:blank'});
    final session = await tab.future.timeout(const Duration(seconds: 10));
    if (await _verify(session) != offsetMinutes) {
      throw StateError('New tab offset mismatch');
    }
  }

  Future<void> _start() async {
    await _pipe.call(
      'Browser.setPermission',
      params: {
        'permission': {'name': 'geolocation'},
        'setting': 'denied',
      },
    );
    _pipe.onEvent = (event) {
      final params = event['params'] as BrowserMessage;
      final session = params['sessionId'];
      if (session is! String) return;
      if (event['method'] == 'Target.detachedFromTarget') {
        _sessions.remove(session);
      } else if (event['method'] == 'Target.attachedToTarget') {
        _sessions.add(session);
        unawaited(_configure(session));
      }
    };
    await _pipe.call(
      'Target.setAutoAttach',
      params: {
        'autoAttach': true,
        'flatten': true,
        'waitForDebuggerOnStart': true,
        'filter': [
          {'type': 'page'},
          {'exclude': true},
        ],
      },
    );
    final session = await Future.any([
      _first.future,
      _pipe.exited.then<String>((_) => throw StateError('Window closed')),
    ]).timeout(const Duration(seconds: 10));
    offsetMinutes = await _verify(session);
    if (_stopped) throw StateError('Session closed during setup');
  }

  Future<void> _open() async {
    final session = await _first.future;
    final page = await _pipe.call(
      'Page.navigate',
      session: session,
      params: {'url': 'https://claude.ai/'},
    );
    if (page['errorText'] != null) throw StateError('Navigation failed');
  }

  Future<void> _configure(String session) async {
    try {
      await _pipe.call('Page.enable', session: session);
      await _pipe.call(
        'Emulation.setGeolocationOverride',
        session: session,
        params: {
          'latitude': target.latitude,
          'longitude': target.longitude,
          'accuracy': 10000,
        },
      );
      await _pipe.call(
        'Emulation.setTimezoneOverride',
        session: session,
        params: {'timezoneId': target.zone},
      );
      final language = _first.isCompleted
          ? locale.split('-').first
          : await _eval(
              session,
              "new Intl.Locale('und-${target.country}').maximize().language",
            );
      if (language is! String || !RegExp(r'^[a-z]{2,3}$').hasMatch(language)) {
        throw StateError('Invalid regional language');
      }
      final regionalLocale = '$language-${target.country}';
      await _pipe.call(
        'Emulation.setLocaleOverride',
        session: session,
        params: {'locale': regionalLocale.replaceFirst('-', '_')},
      );
      await _pipe.call(
        'Page.addScriptToEvaluateOnNewDocument',
        session: session,
        params: {
          'source': virtualPositionScript(target),
          'runImmediately': true,
        },
      );
      if (_stopped) return;
      await _pipe.call('Runtime.runIfWaitingForDebugger', session: session);
      if (!_first.isCompleted) {
        locale = regionalLocale;
        _first.complete(session);
      } else if (_testTab case final test? when !test.isCompleted) {
        test.complete(session);
      }
    } catch (_) {
      if (!_sessions.contains(session) || _stopped) return;
      failed = true;
      unawaited(close());
    }
  }

  Future<Object?> _eval(
    String session,
    String expression, {
    int? context,
  }) async {
    final reply = await _pipe.call(
      'Runtime.evaluate',
      session: session,
      params: {
        'expression': expression,
        'contextId': ?context,
        'returnByValue': true,
        'awaitPromise': true,
      },
    );
    if (reply['exceptionDetails'] != null) throw StateError('Self-test failed');
    return reply['result']['value'];
  }

  Future<int> _verify(String session) async {
    final local = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = 'http://127.0.0.1:${local.port}';
    local.listen((request) {
      request.response.headers.contentType = ContentType.html;
      request.response.headers.set(
        'Content-Security-Policy',
        "default-src 'none'",
      );
      request.response.write('<!doctype html><title>FlClash</title>');
      unawaited(request.response.close());
    });
    try {
      await _pipe.call(
        'Page.navigate',
        session: session,
        params: {'url': '$origin/'},
      );
      for (var i = 0; i < 20; i++) {
        if (await _eval(session, 'location.origin') == origin) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final tree = await _pipe.call('Page.getFrameTree', session: session);
      final isolated = await _pipe.call(
        'Page.createIsolatedWorld',
        session: session,
        params: {
          'frameId': tree['frameTree']['frame']['id'],
          'worldName': 'FlClash native location check',
        },
      );
      final denied = await _eval(session, '''
        (async () => {
          const permission = await navigator.permissions.query({name:'geolocation'});
          if (permission.state !== 'denied') return false;
          return new Promise(resolve => navigator.geolocation.getCurrentPosition(
            () => resolve(false), e => resolve(e.code === 1), {timeout:1500}));
        })()
      ''', context: isolated['executionContextId'] as int);
      if (denied != true) throw StateError('Native location was not denied');
      final udpBlocked = await _eval(session, '''
        (async () => {
          if (typeof RTCPeerConnection === 'undefined') return true;
          const peer = new RTCPeerConnection({iceServers: []});
          try {
            peer.createDataChannel('local-check');
            const result = new Promise(resolve => {
              const deadline = setTimeout(() => resolve(false), 4500);
              peer.onicecandidate = ({candidate}) => {
                if (candidate && candidate.protocol !== 'udp') return;
                clearTimeout(deadline);
                resolve(candidate === null);
              };
            });
            await peer.setLocalDescription(await peer.createOffer());
            return await result;
          } finally {
            peer.close();
          }
        })()
      ''');
      if (udpBlocked != true) throw WebRtcCheckFailure();
      final result = await _eval(session, '''
        (async () => {
          if(location.origin !== ${jsonEncode(origin)}) return null;
          const p = await new Promise((ok, err) =>
            navigator.geolocation.getCurrentPosition(ok, err, {maximumAge:0, timeout:3500}));
          const geo = navigator.geolocation;
          let canceledFired = false;
          const canceled = geo.watchPosition(() => {canceledFired = true;});
          geo.clearWatch(canceled);
          const watched = await new Promise((ok, err) => {
            const id = geo.watchPosition(pos => {geo.clearWatch(id); ok(pos);}, err);
          });
          if (canceledFired || watched.coords.latitude !== p.coords.latitude ||
              watched.coords.longitude !== p.coords.longitude) return null;
          const zone = ${jsonEncode(target.zone)};
          const fmt = new Intl.DateTimeFormat('en-US',{timeZone:zone});
          const now = new Date();
          const offset = now.getTimezoneOffset();
          const parts = new Intl.DateTimeFormat('en-GB', {timeZone:zone,
            hourCycle:'h23',year:'numeric',month:'numeric',day:'numeric',
            hour:'numeric',minute:'numeric',second:'numeric'}).formatToParts(now);
          const fields = Object.fromEntries(parts.map(x => [x.type, x.value]));
          const localAsUtc = Date.UTC(fields.year,fields.month-1,fields.day,fields.hour,
            fields.minute,fields.second,now.getUTCMilliseconds());
          return {lat:p.coords.latitude,lon:p.coords.longitude,
            zone:fmt.resolvedOptions().timeZone === Intl.DateTimeFormat().resolvedOptions().timeZone,
            dates:Intl.DateTimeFormat().resolvedOptions().locale,
            numbers:Intl.NumberFormat().resolvedOptions().locale,
            offset, minutes:(now.getTime()-localAsUtc)/60000};
        })()
      ''');
      if (result is! Map ||
          result['lat'] != target.latitude ||
          result['lon'] != target.longitude ||
          result['zone'] != true ||
          result['dates'] != locale ||
          result['numbers'] != locale ||
          result['offset'] is! int ||
          result['offset'] != result['minutes']) {
        throw StateError('Location or regional settings mismatch');
      }
      return -(result['offset'] as int);
    } finally {
      await local.close(force: true);
    }
  }

  Future<void> close() {
    _stopped = true;
    return _pipe.close();
  }
}
