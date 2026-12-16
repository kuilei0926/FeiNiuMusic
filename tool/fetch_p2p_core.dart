import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

const _repository = 'kuilei0926/FeiNiuMusicP2PCore';

class _Artifact {
  const _Artifact(this.assetName, this.outputPath, {this.archive = false});

  final String assetName;
  final String outputPath;
  final bool archive;
}

Future<void> main(List<String> arguments) async {
  final options = _parseArguments(arguments);
  final target = options['target'];
  if (target == null) {
    stderr.writeln(
      'Usage: dart run tool/fetch_p2p_core.dart --target android|windows|linux|macos|ios [--arch amd64|arm64]',
    );
    exitCode = 64;
    return;
  }
  final artifact = _resolveArtifact(target, options['arch']);
  final root = Directory.current;
  final output = File('${root.path}/${artifact.outputPath}');
  final cacheDirectory = Directory('${root.path}/native/p2p/.cache');
  await cacheDirectory.create(recursive: true);
  final cacheFile = File(
    '${cacheDirectory.path}/${target}_${options['arch'] ?? 'default'}.json',
  );
  final cached = await _readCache(cacheFile);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final release = await _getJson(
      client,
      Uri.parse('https://api.github.com/repos/$_repository/releases/latest'),
    );
    final tag = release['tag_name'] as String?;
    if (tag == null || tag.isEmpty) {
      throw const FormatException('Latest release has no tag');
    }
    final assets = (release['assets'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
    final selected = assets
        .where((item) => item['name'] == artifact.assetName)
        .firstOrNull;
    if (selected == null) {
      throw StateError('Release $tag does not contain ${artifact.assetName}');
    }
    final checksumAsset = assets
        .where((item) => item['name'] == 'SHA256SUMS')
        .firstOrNull;
    if (checksumAsset == null) {
      throw StateError('Release $tag does not contain SHA256SUMS');
    }
    final checksums = utf8.decode(
      await _download(
        client,
        Uri.parse(checksumAsset['browser_download_url'] as String),
      ),
    );
    final expectedHash = _hashFor(checksums, artifact.assetName);
    final ready = artifact.archive
        ? Directory('${root.path}/native/p2p/Fnp2p.xcframework').existsSync()
        : output.existsSync() && _fileHash(output) == expectedHash;
    final cacheMatches =
        cached['tag'] == tag && cached['sha256'] == expectedHash && ready;
    final identicalBinary =
        ready && !artifact.archive && _fileHash(output) == expectedHash;
    if (cacheMatches || identicalBinary) {
      if (!cacheMatches) {
        await cacheFile.writeAsString(
          jsonEncode({
            'tag': tag,
            'asset': artifact.assetName,
            'sha256': expectedHash,
            'fetched_at': DateTime.now().toUtc().toIso8601String(),
          }),
          flush: true,
        );
      }
      stdout.writeln('$artifact.assetName $tag is already current.');
      return;
    }

    stdout.writeln('Downloading ${artifact.assetName} from $tag...');
    final bytes = await _download(
      client,
      Uri.parse(selected['browser_download_url'] as String),
    );
    final actualHash = sha256.convert(bytes).toString();
    if (actualHash != expectedHash) {
      throw StateError('SHA-256 mismatch for ${artifact.assetName}');
    }

    if (artifact.archive) {
      final archive = File('${cacheDirectory.path}/${artifact.assetName}');
      await archive.writeAsBytes(bytes, flush: true);
      final p2pDir = Directory('${root.path}/native/p2p');
      await p2pDir.create(recursive: true);
      final framework = Directory('${p2pDir.path}/Fnp2p.xcframework');
      if (await framework.exists()) await framework.delete(recursive: true);
      final unzip = await Process.run('unzip', [
        '-q',
        '-o',
        archive.path,
        '-d',
        p2pDir.path,
      ]);
      await archive.delete();
      if (unzip.exitCode != 0 || !await framework.exists()) {
        throw ProcessException('unzip', const [], '${unzip.stderr}');
      }
    } else {
      await output.parent.create(recursive: true);
      final temporary = File('${output.path}.download');
      await temporary.writeAsBytes(bytes, flush: true);
      if (await output.exists()) await output.delete();
      await temporary.rename(output.path);
      if (target == 'android') {
        final sources = File('${cacheDirectory.path}/fnp2p-sources.jar');
        if (await sources.exists()) await sources.delete();
      }
    }
    await cacheFile.writeAsString(
      jsonEncode({
        'tag': tag,
        'asset': artifact.assetName,
        'sha256': expectedHash,
        'fetched_at': DateTime.now().toUtc().toIso8601String(),
      }),
      flush: true,
    );
    stdout.writeln('P2P core $tag installed at ${artifact.outputPath}');
  } catch (error) {
    final cachedReady = artifact.archive
        ? Directory('${root.path}/native/p2p/Fnp2p.xcframework').existsSync()
        : output.existsSync();
    if (!cachedReady) rethrow;
    stderr.writeln(
      'Could not update P2P core from GitHub ($error); using the existing local artifact.',
    );
  } finally {
    client.close(force: true);
  }
}

Map<String, String?> _parseArguments(List<String> arguments) {
  final result = <String, String?>{};
  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    if (argument.startsWith('--') && i + 1 < arguments.length) {
      result[argument.substring(2)] = arguments[++i];
    }
  }
  return result;
}

_Artifact _resolveArtifact(String target, String? requestedArch) {
  final arch =
      requestedArch ??
      (Platform.version.toLowerCase().contains('arm64') ? 'arm64' : 'amd64');
  switch (target) {
    case 'android':
      final androidAbi = switch (arch) {
        'arm64' => 'arm64-v8a',
        'arm' => 'armeabi-v7a',
        'amd64' => 'x86_64',
        _ => throw ArgumentError.value(arch, 'arch'),
      };
      return _Artifact(
        'fnp2p-android-$androidAbi.aar',
        'native/p2p/fnp2p-android-$androidAbi.aar',
      );
    case 'windows':
      _requireDesktopArch(arch);
      return _Artifact(
        'fnp2p-windows-$arch.exe',
        'native/p2p/fnp2p-windows-$arch.exe',
      );
    case 'linux':
      _requireDesktopArch(arch);
      return _Artifact('fnp2p-linux-$arch', 'native/p2p/fnp2p-linux-$arch');
    case 'macos':
      _requireDesktopArch(arch);
      return _Artifact('fnp2p-darwin-$arch', 'native/p2p/fnp2p-darwin-$arch');
    case 'ios':
      return const _Artifact(
        'fnp2p-ios.xcframework.zip',
        'native/p2p/Fnp2p.xcframework',
        archive: true,
      );
    default:
      throw ArgumentError.value(target, 'target', 'Unknown P2P target');
  }
}

void _requireDesktopArch(String arch) {
  if (arch != 'amd64' && arch != 'arm64') {
    throw ArgumentError.value(arch, 'arch', 'Expected amd64 or arm64');
  }
}

Future<Map<String, dynamic>> _getJson(HttpClient client, Uri uri) async {
  final bytes = await _download(client, uri);
  return Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
}

Future<List<int>> _download(HttpClient client, Uri uri) async {
  final request = await client.getUrl(uri);
  request.headers.set(HttpHeaders.userAgentHeader, 'FeiNiuMusic-P2P-Bootstrap');
  request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
  final token = Platform.environment['GITHUB_TOKEN'];
  if (token != null && token.isNotEmpty) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  final response = await request.close();
  if (response.statusCode != HttpStatus.ok) {
    await response.drain<void>();
    throw HttpException('HTTP ${response.statusCode}', uri: uri);
  }
  final builder = BytesBuilder(copy: false);
  await for (final chunk in response) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

String _fileHash(File file) =>
    sha256.convert(file.readAsBytesSync()).toString();

String _hashFor(String checksums, String assetName) {
  for (final line in const LineSplitter().convert(checksums)) {
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length == 2 &&
        parts.last.replaceFirst(RegExp(r'^\*'), '') == assetName) {
      return parts.first.toLowerCase();
    }
  }
  throw StateError('SHA256SUMS has no entry for $assetName');
}

Future<Map<String, dynamic>> _readCache(File file) async {
  if (!await file.exists()) return const {};
  try {
    return Map<String, dynamic>.from(
      jsonDecode(await file.readAsString()) as Map,
    );
  } catch (_) {
    return const {};
  }
}
