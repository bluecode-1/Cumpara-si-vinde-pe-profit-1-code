// Copies or generates the artefacts shared by the three ProfitNet clients:
//
//  * ../api/fixtures/*.json   -> lib/core/network/fake_api_fixtures.g.dart
//                                (generated; served by the debug-only fake API)
//  * ../design/fonts/*        -> assets/fonts/
//  * ../design/tokens.json    -> lib/core/design/livada_tokens.dart (generated)
//
// Run from the package root:
//
//   dart run tool/sync_shared_assets.dart           write the copies
//   dart run tool/sync_shared_assets.dart --check   exit 1 if any is stale
//
// `test/tool/shared_assets_sync_test.dart` and `tools/sync-shared.sh --check`
// fail when the copies drift.
//
// The fixtures are compiled into Dart instead of being bundled as assets
// (F-5): only the fake API imports them, and it is unreachable in release
// builds, so tree shaking leaves them out of the release binary. Assets
// would ship in every build.
import 'dart:convert';
import 'dart:io';

const String fixturesSource = '../api/fixtures';
const String fixturesTarget = 'lib/core/network/fake_api_fixtures.g.dart';
const String fontsSource = '../design/fonts';
const String fontsTarget = 'assets/fonts';
const String tokensSource = '../design/tokens.json';
const String tokensTarget = 'lib/core/design/livada_tokens.dart';

void main(List<String> arguments) {
  final bool check = arguments.contains('--check');
  if (arguments.any((String a) => a != '--check')) {
    stderr.writeln('Usage: dart run tool/sync_shared_assets.dart [--check]');
    exit(64);
  }
  final Map<String, String> generated = <String, String>{
    fixturesTarget: generateFixturesDart(fixturesSource),
    tokensTarget: generateTokensDart(File(tokensSource).readAsStringSync()),
  };
  if (check) {
    final List<String> stale = <String>[
      for (final MapEntry<String, String> file in generated.entries)
        if (!File(file.key).existsSync() ||
            File(file.key).readAsStringSync() != file.value)
          file.key,
      ...staleMirrorFiles(fontsSource, fontsTarget),
    ];
    if (stale.isNotEmpty) {
      stderr
        ..writeln('Out of date: ${stale.join(', ')}')
        ..writeln('Run: dart run tool/sync_shared_assets.dart');
      exit(1);
    }
    stdout.writeln('Flutter copies of the shared files are up to date.');
    return;
  }
  final int fonts = mirrorDirectory(fontsSource, fontsTarget);
  for (final MapEntry<String, String> file in generated.entries) {
    File(file.key)
      ..createSync(recursive: true)
      ..writeAsStringSync(file.value);
  }
  stdout.writeln(
    'Synced $fonts font files, $fixturesTarget and $tokensTarget.',
  );
}

/// Makes [target] an exact copy of the files directly inside [source].
/// Returns the number of files copied.
int mirrorDirectory(String source, String target) {
  final Directory targetDir = Directory(target)..createSync(recursive: true);
  for (final File stale in targetDir.listSync().whereType<File>()) {
    stale.deleteSync();
  }
  final List<File> files = Directory(source)
      .listSync()
      .whereType<File>()
      .toList();
  for (final File file in files) {
    file.copySync('$target/${file.uri.pathSegments.last}');
  }
  return files.length;
}

/// The names of the files in which [target] differs from [source] (missing,
/// extra or different content).
List<String> staleMirrorFiles(String source, String target) {
  Map<String, List<int>> filesIn(String directory) {
    final Directory dir = Directory(directory);
    return <String, List<int>>{
      if (dir.existsSync())
        for (final File file in dir.listSync().whereType<File>())
          file.uri.pathSegments.last: file.readAsBytesSync(),
    };
  }

  final Map<String, List<int>> expected = filesIn(source);
  final Map<String, List<int>> actual = filesIn(target);
  bool same(List<int> a, List<int> b) {
    if (a.length != b.length) {
      return false;
    }
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  return <String>[
    for (final String name in <String>{...expected.keys, ...actual.keys})
      if (expected[name] == null ||
          actual[name] == null ||
          !same(expected[name]!, actual[name]!))
        '$target/$name',
  ];
}

/// Renders every `*.json` file in [source] as one Dart map, file name ->
/// file content, sorted by name. `tools/sync-shared.sh` produces the same
/// bytes; keep the two in step.
String generateFixturesDart(String source) {
  final List<File> files =
      Directory(source)
          .listSync()
          .whereType<File>()
          .where((File f) => f.path.endsWith('.json'))
          .toList()
        ..sort(
          (File a, File b) =>
              a.uri.pathSegments.last.compareTo(b.uri.pathSegments.last),
        );
  final StringBuffer out = StringBuffer()
    ..writeln('// GENERATED FILE - DO NOT EDIT.')
    ..writeln('// Source: api/fixtures/*.json')
    ..writeln('// Regenerate with: dart run tool/sync_shared_assets.dart')
    ..writeln('//')
    ..writeln('// Imported only by the fake API, which release builds never')
    ..writeln('// construct, so this map is tree-shaken out of them (F-5).')
    ..writeln()
    ..writeln('/// The shared reference responses, by file name.')
    ..writeln('const Map<String, String> fakeApiFixtures = <String, String>{');
  for (final File file in files) {
    final String name = file.uri.pathSegments.last;
    final String content = file.readAsStringSync();
    if (content.contains("'''") || name.contains("'")) {
      throw FormatException('Cannot embed as a raw string', name);
    }
    out
      ..writeln("  '$name': r'''")
      ..write(content)
      ..writeln("''',");
  }
  out.writeln('};');
  return out.toString();
}

/// Renders `design/tokens.json` as Dart constants.
String generateTokensDart(String tokensJson) {
  final Map<String, Object?> tokens =
      jsonDecode(tokensJson) as Map<String, Object?>;
  final Map<String, Object?> color = tokens['color']! as Map<String, Object?>;
  final Map<String, Object?> light = color['light']! as Map<String, Object?>;
  final Map<String, Object?> dark = color['dark']! as Map<String, Object?>;
  if (!_sameKeys(light, dark)) {
    throw const FormatException(
      'Light and dark palettes define different keys',
    );
  }
  final Map<String, Object?> typography =
      tokens['typography']! as Map<String, Object?>;
  final Map<String, Object?> weights =
      typography['weights']! as Map<String, Object?>;
  final Map<String, Object?> scale =
      typography['scaleSp']! as Map<String, Object?>;

  final StringBuffer out = StringBuffer()
    ..writeln('// GENERATED FILE - DO NOT EDIT.')
    ..writeln(
      '// Source: design/tokens.json ("${tokens['name']}" v${tokens['version']}).',
    )
    ..writeln('// Regenerate with: dart run tool/sync_shared_assets.dart')
    ..writeln("import 'dart:ui';")
    ..writeln()
    ..writeln('/// Colour roles of the Livada theme.')
    ..writeln('final class LivadaColors {')
    ..writeln('  const LivadaColors({');
  for (final String key in light.keys) {
    out.writeln('    required this.$key,');
  }
  out
    ..writeln('  });')
    ..writeln();
  for (final String key in light.keys) {
    out.writeln('  final Color $key;');
  }
  for (final MapEntry<String, Map<String, Object?>> palette
      in <String, Map<String, Object?>>{'light': light, 'dark': dark}.entries) {
    out
      ..writeln()
      ..writeln('  static const LivadaColors ${palette.key} = LivadaColors(');
    for (final MapEntry<String, Object?> entry in palette.value.entries) {
      out.writeln('    ${entry.key}: Color(${_argb(entry.value! as String)}),');
    }
    out.writeln('  );');
  }
  out
    ..writeln('}')
    ..writeln()
    ..writeln('/// One entry of the type scale (sizes in logical pixels).')
    ..writeln('final class LivadaTextToken {')
    ..writeln('  const LivadaTextToken({')
    ..writeln('    required this.size,')
    ..writeln('    required this.lineHeight,')
    ..writeln('    required this.weight,')
    ..writeln('  });')
    ..writeln()
    ..writeln('  final double size;')
    ..writeln('  final double lineHeight;')
    ..writeln('  final int weight;')
    ..writeln('}')
    ..writeln()
    ..writeln('abstract final class LivadaTypography {')
    ..writeln(
      "  static const String fontFamily = '${typography['fontFamily']}';",
    );
  for (final MapEntry<String, Object?> entry in scale.entries) {
    final Map<String, Object?> style = entry.value! as Map<String, Object?>;
    out
      ..writeln()
      ..writeln(
        '  static const LivadaTextToken ${entry.key} = LivadaTextToken(',
      )
      ..writeln('    size: ${style['size']},')
      ..writeln('    lineHeight: ${style['lineHeight']},')
      ..writeln('    weight: ${weights[style['weight']]},')
      ..writeln('  );');
  }
  out.writeln('}');
  _writeDoubles(
    out,
    'LivadaRadius',
    tokens['radiusDp']! as Map<String, Object?>,
  );
  _writeDoubles(
    out,
    'LivadaSpacing',
    tokens['spacingDp']! as Map<String, Object?>,
  );
  _writeDoubles(out, 'LivadaSizes', <String, Object?>{
    'minTouchTarget': tokens['minTouchTargetDp'],
  });
  return out.toString();
}

void _writeDoubles(StringBuffer out, String name, Map<String, Object?> values) {
  out
    ..writeln()
    ..writeln('abstract final class $name {');
  for (final MapEntry<String, Object?> entry in values.entries) {
    out.writeln('  static const double ${entry.key} = ${entry.value};');
  }
  out.writeln('}');
}

bool _sameKeys(Map<String, Object?> a, Map<String, Object?> b) =>
    a.length == b.length && a.keys.every(b.containsKey);

String _argb(String hex) {
  if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) {
    throw FormatException('Unsupported colour value', hex);
  }
  return '0xFF${hex.substring(1).toUpperCase()}';
}
