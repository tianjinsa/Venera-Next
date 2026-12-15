import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

/// Flutter 3.47 exposes ScrollCacheExtent through rendering, but not widgets.
/// Keep the Pub checkout pristine. Only the project's private clone may have
/// this extra import in the two libraries that need it.
const prismRevision = 'be311026e8951345a39a9152559aa924fd9dc021';
const _sources = ['lib/prism_list.dart', 'lib/route_motion_hold.dart'];
const _import =
    "import 'package:flutter/rendering.dart' show ScrollCacheExtent;";

String _git(String directory, List<String> args) {
  final result = Process.runSync('git', [
    '-C',
    directory,
    ...args,
  ], stdoutEncoding: utf8);
  if (result.exitCode != 0) throw ProcessException('git', args, result.stderr);
  return result.stdout as String;
}

String _patchedSource(String root, String source) {
  final original = _git(root, ['show', 'HEAD:$source']);
  const anchor = "import 'package:flutter/widgets.dart';";
  if (!original.contains(anchor)) throw StateError('Unexpected Prism source');
  return original.replaceFirst(anchor, '$_import\n$anchor');
}

Directory _destination(File config) =>
    Directory(path.join(config.parent.path, 'prism_ui-$prismRevision'));

bool isPreparedPrism(File config, String root) {
  if (!path.equals(_destination(config).absolute.path, root) ||
      _git(root, ['rev-parse', 'HEAD']).trim() != prismRevision) {
    return false;
  }
  final status = _git(root, ['status', '--porcelain', '--untracked-files=all']);
  final expected = _sources.map((file) => ' M $file').join('\n');
  if (status.trimRight() != expected) return false;
  return _sources.every(
    (file) =>
        File(path.join(root, file)).readAsStringSync() ==
        _patchedSource(root, file),
  );
}

void main() => preparePrism(File('.dart_tool/package_config.json').absolute);

void preparePrism(File config) {
  final data = jsonDecode(config.readAsStringSync()) as Map;
  final prism = (data['packages'] as List).singleWhere(
    (entry) => entry['name'] == 'prism_ui',
  );
  final source = Directory.fromUri(config.uri.resolve(prism['rootUri']));
  final target = _destination(config);
  if (_git(source.path, ['rev-parse', 'HEAD']).trim() != prismRevision) {
    throw StateError(
      'Run flutter pub get --enforce-lockfile and check the Prism pin.',
    );
  }
  if (!path.equals(source.path, target.path) &&
      _git(source.path, ['diff', '--name-only', 'HEAD']).trim().isNotEmpty) {
    throw StateError('Prism Pub checkout has tracked changes.');
  }
  if (!target.existsSync()) {
    _git(config.parent.path, [
      'clone',
      '--quiet',
      '--no-hardlinks',
      '-c',
      'core.autocrlf=false',
      source.path,
      target.path,
    ]);
    for (final file in _sources) {
      final output = File(path.join(target.path, file));
      output.writeAsStringSync(_patchedSource(target.path, file));
    }
  }
  if (!isPreparedPrism(config, target.path)) {
    throw StateError('Unexpected Prism changes in ${target.path}');
  }
  prism['rootUri'] = target.uri.toString();
  data['generator'] = 'venera_next/prepare_prism';
  config.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data));
  stdout.writeln('Prepared Prism UI $prismRevision for Flutter 3.47.9');
}
