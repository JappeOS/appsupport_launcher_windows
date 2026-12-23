import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'prefix/prefix_identity.dart';
import 'prefix/prefix_manager.dart';
import 'prefix/prefix_shortcut_watcher.dart';
import 'runtime/runtime.dart';

/// Handles the lifecycle of a running compatibility-tool hosted process.
class ProcessRunner {
  static const _kTimeout = Duration(seconds: 4);

  /// Performs the launch operation of an app. [runtime] is the runtime used
  /// to launch the app. [appPath] is the path to the executable to be launched
  /// with a compatibility tool. [prefixIdentity] is the prefix to launch this
  /// application in.
  static Future<ProcessRunner> launch(
    Runtime runtime,
    String appPath,
    PrefixIdentity prefixIdentity,
  ) async {
    if (!p.isAbsolute(appPath)) {
      throw ArgumentError("Provided app path must be absolute.");
    }

    final launchInfo = await runtime.getLaunchCommand(appPath, prefixIdentity);
    final stopwatch = Stopwatch();

    print('Launching app with command ${launchInfo.command}.');

    ProcessRunner ret(bool success, Process? process)
        => ProcessRunner._(success, process, runtime, prefixIdentity);

    Process? process;
    try {
      process = await Process.start(
        launchInfo.command.first,
        launchInfo.command.skip(1).toList(),
        environment: launchInfo.environment,
        workingDirectory: launchInfo.workingDirectory,
        mode: ProcessStartMode.normal,
      );

      stopwatch.start();
      var toolFailed = false;
      Future<void> forward(Stream<List<int>> stream, IOSink sink) async {
        const marker = 'compatibility tool failed';
        var tail = '';
        const decoder = Utf8Decoder(allowMalformed: true);
        await for (final chunk in stream.transform(decoder)) {
          sink.write(chunk);
          if (!stopwatch.isRunning || toolFailed) continue;

          // The failure message can span two or more output chunks.
          final text = tail + chunk.toLowerCase();
          toolFailed = text.contains(marker);
          tail = text.length < marker.length
              ? text
              : text.substring(text.length - marker.length + 1);
        }
      }

      final output = Future.wait([
        forward(process.stdout, stdout),
        forward(process.stderr, stderr),
      ]).then<void>((_) {}, onError: (Object error) {
        print('Failed to forward application output: $error');
      });

      try {
        final exitCode = await process.exitCode.timeout(_kTimeout);
        if (exitCode != 0) {
          final elapsed = stopwatch.elapsed;
          if (elapsed < const Duration(seconds: 1)) {
            return ret(false, process);
          }

          // A child may inherit the pipes and keep them open after the
          // runtime exits. Never wait beyond the startup window for EOF.
          await output.timeout(_kTimeout - elapsed, onTimeout: () {});
          if (toolFailed) return ret(false, process);
        }
      } on TimeoutException {
        // A process still running after the startup window counts as launched.
      } finally {
        stopwatch.stop();
      }
    } on ProcessException catch (e) {
      print('Failed to launch app with command ${launchInfo.command}: Invalid runtime executable: $e');
      return ret(false, null);
    } catch (e) {
      print('Failed to launch app with command ${launchInfo.command}: $e');
      return ret(false, null);
    }

    return ret(true, process);
  }

  final bool launchSuccess;
  final Process? _process;
  final Runtime _runtime;
  final PrefixIdentity _prefix;
  late final Future<int?> _future;
  late final Future<void> _initializationFuture;

  PrefixShortcutWatcher? _prefixWatcher;

  Future<int?> get future => _future;

  ProcessRunner._(
    this.launchSuccess,
    this._process,
    this._runtime,
    this._prefix,
  ) : assert(!launchSuccess || _process != null) {
    _future = _exitCode();
    _initializationFuture = _onInitialize().onError((e, st) {
      print("Failed to initialize process runner (continuing anyway): $e");
    });
  }

  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    if (_process == null) {
      return false;
    }
    return _process.kill(signal);
  }

  Future<int?> _exitCode() async {
    int? res;
    try {
      res = await _process?.exitCode;
    } catch (e) {
      print('Failed to get process exit code while disposing process runner (continuing anyway): $e');
    }
    await _initializationFuture;
    try {
      await _onDispose();
    } catch (e) {
      print("Failed to dispose process runner (continuing anyway): $e");
    }
    return res;
  }

  Future<void> _onInitialize() async {
    await _startPrefixWatcher();
  }

  Future<bool> _createDesktopEntry() async {
    if (await PrefixManager.getDesktopEntry(_prefix) != null) {
      return true;
    }

    try {
      await PrefixManager.findAndCreateOrUpdateDesktopEntry(
        _prefix,
        _runtime.pathResolver,
        false,
      );
    } catch (e) {
      print("Desktop file creation watcher: Failed to create desktop entry for prefix: $e");
      return false;
    }

    return true;
  }

  Future<void> _onDispose() async {
    await _stopPrefixWatcher();
  }

  Future<void> _startPrefixWatcher() async {
    if (_prefixWatcher != null) {
      return;
    }

    final directory = Directory(_prefix.prefixPath);
    if (!await directory.exists()) {
      throw StateError('Prefix directory does not exist at ${_prefix.prefixPath}.');
    }

    final watcher = PrefixShortcutWatcher(
      directory.path,
      scan: _createDesktopEntry,
      onError: (error) => print('Prefix watcher error: $error'),
    );
    _prefixWatcher = watcher;
    await watcher.start();
    print('Prefix watcher started for ${_prefix.prefixPath}.');
  }

  Future<void> _stopPrefixWatcher() async {
    await _prefixWatcher?.stop();
    _prefixWatcher = null;
    print('Prefix watcher stopped for ${_prefix.prefixPath}.');
  }
}