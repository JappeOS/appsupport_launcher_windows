import 'dart:io';

import 'package:appsupport_launcher_windows/src/application_identity.dart';
import 'package:appsupport_launcher_windows/src/prefix/prefix_identity.dart';
import 'package:appsupport_launcher_windows/src/process_runner.dart';
import 'package:appsupport_launcher_windows/src/runtime/application_runtime_identity.dart';
import 'package:appsupport_launcher_windows/src/runtime/runtime.dart';
import 'package:test/test.dart';

class _ShellRuntime implements Runtime {
  @override
  RuntimePathResolver get pathResolver => WineAndProtonRuntimePathResolver();

  @override
  Future<RuntimeLaunchInfo> getLaunchCommand(
    String appPath,
    PrefixIdentity prefixIdentity,
  ) async => RuntimeLaunchInfo(
    command: ['/bin/sh', '-c', appPath],
    environment: const {},
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory directory;
  late PrefixIdentity prefix;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('runner-test-');
    prefix = PrefixIdentity(
      prefixPath: directory.path,
      identity: const ApplicationIdentity(
        name: 'Test',
        altName: 'test.exe',
        version: '1',
        publisher: 'Test',
        legalTrademarks: '',
      ),
      runtimeIdentity: const ApplicationRuntimeIdentity(
        name: 'Shell',
        version: '1',
        type: 'test',
      ),
    );
  });

  tearDown(() => directory.delete(recursive: true));

  Future<ProcessRunner> launch(String script) =>
      ProcessRunner.launch(_ShellRuntime(), script, prefix);

  test(
    'accepts a successful wrapper exit while a child holds the pipes',
    () async {
      final runner = await launch(
        'echo starting; echo diagnostic >&2; sleep 2 & exit 0',
      ).timeout(const Duration(seconds: 1));
      expect(runner.launchSuccess, isTrue);
      expect(await runner.future, 0);
    },
  );

  test('detects a compatibility error split across stderr writes', () async {
    final runner = await launch(
      'printf "Compatibility " >&2; sleep 1.1; echo "tool failed" >&2; exit 1',
    );
    await runner.future;
    expect(runner.launchSuccess, isFalse);
  });

  test('preserves a nonzero application exit after startup', () async {
    final runner = await launch('sleep 1.1; exit 3');
    expect(runner.launchSuccess, isTrue);
    expect(await runner.future, 3);
  });
}
