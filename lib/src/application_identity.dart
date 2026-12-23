import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Contains all necessary information to identify an application.
class ApplicationIdentity {
  /// Reads the application identity from the provided appPath.
  /// The appPath is expected to point to an *.exe file.
  static Future<ApplicationIdentity> readFromExe(String appPath) async {
    const resultTimeout = Duration(minutes: 1);
    final result = await Process.run('exiftool', ['-j', appPath])
        .timeout(resultTimeout, onTimeout: () {
          throw TimeoutException('Failed to read application identity from $appPath: exiftool timed out.', resultTimeout);
        });

    if (result.exitCode != 0) {
      throw Exception('Failed to read application identity from $appPath: ${result.stderr}');
    }

    final json = jsonDecode(result.stdout as String) as List;
    final jsonMap = json.first as Map<String, dynamic>;

    String? readField(String key) {
      final value = jsonMap[key]?.toString().trim();
      return value == null || value.isEmpty ? null : value;
    }

    final name = readField('ProductName')
        ?? readField('FileDescription')
        ?? readField('InternalName')
        ?? readField('OriginalFileName')
        ?? p.basename(appPath);

    return ApplicationIdentity(
      name: name.replaceFirst(RegExp(r'\.exe$', caseSensitive: false), ''),
      altName: p.basename(appPath),
      version: readField('ProductVersion')
          ?? readField('FileVersion')
          ?? '',
      publisher: readField('CompanyName') ?? '',
      legalTrademarks: readField('LegalTrademarks') ?? '',
    );
  }

  /// Decodes the application identity from the provided JSON map.
  static ApplicationIdentity decode(Map<String, dynamic> jsonMap) {
    return ApplicationIdentity(
      name: jsonMap['name'] as String,
      altName: jsonMap['altName'] as String,
      version: jsonMap['version'] as String,
      publisher: jsonMap['publisher'] as String,
      legalTrademarks: jsonMap["legalTrademarks"] as String,
    );
  }

  /// Encodes the application identity to a JSON map.
  static Map<String, dynamic> encode(ApplicationIdentity applicationIdentity) {
    return {
      'name': applicationIdentity.name,
      'altName': applicationIdentity.altName,
      'version': applicationIdentity.version,
      'publisher': applicationIdentity.publisher,
      'legalTrademarks': applicationIdentity.legalTrademarks,
    };
  }

  final String name;
  final String altName;
  final String version;
  final String publisher;
  final String legalTrademarks;

  const ApplicationIdentity({
    required this.name,
    required this.altName,
    required this.version,
    required this.publisher,
    required this.legalTrademarks,
  });

  @override
  String toString() {
    return 'ApplicationIdentity(name: $name, altName: $altName, version: $version, publisher: $publisher, legalTrademarks: $legalTrademarks)';
  }
}