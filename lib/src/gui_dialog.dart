import 'dart:async';
import 'dart:convert';
import 'dart:io';

class GuiDialog {
  final GuiDialogType type;
  final String text;
  final bool progressIntermediate;

  late final Future<Process> _future;
  Future<void>? _closing;

  factory GuiDialog.progress(
    String text, {
    bool intermediate = true,
  }) => GuiDialog._(
    type: GuiDialogType.progress,
    text: text,
    progressIntermediate: intermediate,
  );

  factory GuiDialog.error(
    String error,
  ) => GuiDialog._(
    type: GuiDialogType.error,
    text: error,
  );

  GuiDialog._({
    required this.type,
    required this.text,
    this.progressIntermediate = true,
  }) {
    List<String> args;
    switch (type) {
      case GuiDialogType.progress:
        args = [
          '--progress',
          if (progressIntermediate)
            '--pulsate',
          '--no-cancel',
          '--auto-close',
          '--text=$text',
        ];
        break;
      case GuiDialogType.error:
        args = [
          '--error',
          '--no-markup',
          '--text=$text',
        ];
      // ignore: unreachable_switch_default
      default: throw Exception("Unknown dialog type.");
    }

    _future = Process.start('zenity', args).then((process) {
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      return process;
    });
  }

  Future<void> updateProgress({int? percentage, String? message}) async {
    assert(
      percentage != null || message != null,
      "Either percentage or message must contain a non-null value.",
    );

    final process = await _future;
    process.stdin.encoding = utf8;
    if (percentage != null) {
      process.stdin.writeln(percentage.toString());
    }
    if (message != null) {
      process.stdin.writeln("#$message");
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    try {
      final process = await _future;
      const grace = Duration(milliseconds: 500);
      if (type == GuiDialogType.progress) {
        try {
          // EOF completes pulsating progress, 100 completes determinate progress.
          process.stdin.writeln('100');
          await process.stdin.close().timeout(grace);
          await process.exitCode.timeout(grace);
          return;
        } on IOException {
          // Zenity may already have closed its input.
        } on TimeoutException {
          // Fall through to termination if Zenity is unresponsive.
        }
      }
      process.kill();
      try {
        await process.exitCode.timeout(grace);
      } on TimeoutException {
        process.kill(ProcessSignal.sigkill);
        await process.exitCode.timeout(grace);
      }
    } catch (e) {
      print("Failed to display or close wait dialog: $e");
    }
  }

  Future<int> result() async {
    final process = await _future;
    return await process.exitCode;
  }
}

enum GuiDialogType {
  progress,
  error,
}