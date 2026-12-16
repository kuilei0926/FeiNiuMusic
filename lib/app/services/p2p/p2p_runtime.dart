import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

abstract class P2pRuntime {
  Future<bool> isSupported();
  Future<String> start(String fnId, {bool allowLanAccess = false});
  Future<P2pRuntimeStatus?> status();
  Future<void> stop();

  static P2pRuntime create() =>
      !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)
      ? MobileP2pRuntime()
      : DesktopP2pRuntime();
}

class MobileP2pRuntime implements P2pRuntime {
  static const _channel = MethodChannel('com.feiniu.music/p2p');

  @override
  Future<bool> isSupported() async {
    try {
      return await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<String> start(String fnId, {bool allowLanAccess = false}) async {
    final raw = await _channel.invokeMethod<String>('start', {
      'fnId': fnId,
      'allowLanAccess': allowLanAccess,
    });
    return decodeP2pStart(raw ?? '{}');
  }

  @override
  Future<P2pRuntimeStatus?> status() async {
    final raw = await _channel.invokeMethod<String>('status');
    return raw == null ? null : P2pRuntimeStatus.fromJson(raw);
  }

  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');
}

@immutable
class P2pRuntimeStatus {
  const P2pRuntimeStatus({
    this.connected = false,
    this.stage = 'stopped',
    this.url,
    this.remote,
    this.error,
    this.events = const [],
  });

  final bool connected;
  final String stage;
  final String? url;
  final String? remote;
  final String? error;
  final List<P2pRuntimeEvent> events;

  factory P2pRuntimeStatus.fromJson(String value) =>
      P2pRuntimeStatus.fromMap(jsonDecode(value) as Map<String, dynamic>);

  factory P2pRuntimeStatus.fromMap(Map<String, dynamic> data) {
    final rawEvents = data['events'];
    return P2pRuntimeStatus(
      connected: data['connected'] == true,
      stage: data['stage'] as String? ?? 'unknown',
      url: data['url'] as String?,
      remote: data['remote'] as String?,
      error: data['error'] as String?,
      events: rawEvents is List
          ? rawEvents
                .whereType<Map>()
                .map(
                  (event) => P2pRuntimeEvent(
                    at: event['at']?.toString() ?? '',
                    stage: event['stage']?.toString() ?? '',
                    message: event['message']?.toString() ?? '',
                  ),
                )
                .toList(growable: false)
          : const [],
    );
  }

  P2pRuntimeStatus copyWith({
    bool? connected,
    String? stage,
    String? url,
    String? remote,
    String? error,
    List<P2pRuntimeEvent>? events,
  }) => P2pRuntimeStatus(
    connected: connected ?? this.connected,
    stage: stage ?? this.stage,
    url: url ?? this.url,
    remote: remote ?? this.remote,
    error: error ?? this.error,
    events: events ?? this.events,
  );
}

class P2pStartException implements Exception {
  const P2pStartException(this.message, {this.status});

  final String message;
  final P2pRuntimeStatus? status;

  @override
  String toString() => message;
}

@immutable
class P2pRuntimeEvent {
  const P2pRuntimeEvent({
    required this.at,
    required this.stage,
    required this.message,
  });

  final String at;
  final String stage;
  final String message;

  String get localTimeText {
    final localTime = DateTime.tryParse(at)?.toLocal();
    return localTime == null ? at : localTime.toString().split('.').first;
  }
}

@visibleForTesting
String decodeP2pStart(String value) {
  final data = jsonDecode(value) as Map<String, dynamic>;
  if (data['error'] != null) {
    final rawStatus = data['status'];
    final status = rawStatus is Map<String, dynamic>
        ? P2pRuntimeStatus.fromMap(rawStatus)
        : null;
    throw P2pStartException(data['error'].toString(), status: status);
  }
  final url = data['url'] as String?;
  final uri = url == null ? null : Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'http' ||
      uri.host != '127.0.0.1' ||
      !uri.hasPort ||
      uri.port < 1 ||
      uri.port > 65535 ||
      uri.userInfo.isNotEmpty ||
      uri.path.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException('P2P 返回了无效的本地代理地址');
  }
  return url!;
}

class DesktopP2pRuntime implements P2pRuntime {
  Process? _process;
  StreamSubscription<String>? _output;
  StreamSubscription<String>? _errors;
  Completer<P2pRuntimeStatus>? _statusRequest;

  String? _executable() {
    if (kIsWeb ||
        !(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      return null;
    }
    final name = Platform.isWindows ? 'fn-p2p.exe' : 'fn-p2p';
    final desktopArch = Platform.version.toLowerCase().contains('arm64')
        ? 'arm64'
        : 'amd64';
    final desktopOs = Platform.isWindows
        ? 'windows'
        : Platform.isMacOS
        ? 'darwin'
        : 'linux';
    final paths = [
      p.join(File(Platform.resolvedExecutable).parent.path, name),
      if (kDebugMode)
        p.join(
          Directory.current.path,
          'native',
          'p2p',
          'fnp2p-$desktopOs-$desktopArch${Platform.isWindows ? '.exe' : ''}',
        ),
    ];
    return paths.where((path) => File(path).existsSync()).firstOrNull;
  }

  @override
  Future<bool> isSupported() async => _executable() != null;

  @override
  Future<String> start(String fnId, {bool allowLanAccess = false}) async {
    await stop();
    final executable = _executable();
    if (executable == null) throw UnsupportedError('当前构建未包含 P2P 核心');
    final ready = Completer<String>();
    final process = await Process.start(executable, [
      '-fnid', fnId,
      '-listen', allowLanAccess ? '0.0.0.0' : '127.0.0.1',
    ]);
    _process = process;
    _output = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            final decoded = jsonDecode(line);
            if (decoded is Map<String, dynamic> &&
                decoded['type'] == 'status') {
              final request = _statusRequest;
              final rawStatus = decoded['status'];
              if (request != null && !request.isCompleted && rawStatus is Map) {
                request.complete(
                  P2pRuntimeStatus.fromMap(
                    Map<String, dynamic>.from(rawStatus),
                  ),
                );
              }
              return;
            }
            if (!ready.isCompleted) {
              try {
                ready.complete(decodeP2pStart(line));
              } catch (e, st) {
                ready.completeError(e, st);
              }
              return;
            }
            final request = _statusRequest;
            if (request != null && !request.isCompleted) {
              try {
                request.complete(P2pRuntimeStatus.fromJson(line));
              } catch (e, st) {
                request.completeError(e, st);
              }
            }
          },
          onError: (Object e, StackTrace st) {
            if (!ready.isCompleted) ready.completeError(e, st);
            final request = _statusRequest;
            if (request != null && !request.isCompleted) {
              request.completeError(e, st);
            }
          },
        );
    _errors = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (kDebugMode) debugPrint('[P2P] $line');
        });
    unawaited(
      process.exitCode.then((code) {
        if (!ready.isCompleted) {
          ready.completeError(StateError('P2P 核心退出 ($code)'));
        }
        final request = _statusRequest;
        if (request != null && !request.isCompleted) {
          request.completeError(StateError('P2P 核心退出 ($code)'));
        }
      }),
    );
    try {
      return await ready.future.timeout(const Duration(seconds: 65));
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  @override
  Future<P2pRuntimeStatus?> status() async {
    final process = _process;
    if (process == null) return null;
    final activeRequest = _statusRequest;
    if (activeRequest != null) return activeRequest.future;

    final request = Completer<P2pRuntimeStatus>();
    _statusRequest = request;
    try {
      process.stdin.writeln('status');
      return await request.future.timeout(const Duration(seconds: 3));
    } finally {
      if (identical(_statusRequest, request)) _statusRequest = null;
    }
  }

  @override
  Future<void> stop() async {
    final process = _process;
    _process = null;
    if (process != null) {
      try {
        process.stdin.writeln('stop');
        await process.stdin.close();
        await process.exitCode.timeout(const Duration(seconds: 3));
      } catch (_) {
        process.kill();
      }
    }
    await _output?.cancel();
    await _errors?.cancel();
    _output = null;
    _errors = null;
    final statusRequest = _statusRequest;
    _statusRequest = null;
    if (statusRequest != null && !statusRequest.isCompleted) {
      statusRequest.complete(const P2pRuntimeStatus());
    }
  }
}
