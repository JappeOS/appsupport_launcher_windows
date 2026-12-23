import 'constants.dart';

class LaunchCommand {
  static const kParamRegenerateDesktopEntry = "--regenDesktopEntry";

  final bool regenerateDesktopEntry;
  final String app;

  const LaunchCommand(this.regenerateDesktopEntry, this.app);

  /// Reads an incoming launch command to a [LaunchCommand] instance.
  factory LaunchCommand.read(List<String> data) {
    int next = 0;

    bool regenerateDesktopEntry = false;
    if (data.elementAtOrNull(next) == kParamRegenerateDesktopEntry) {
      regenerateDesktopEntry = true;
      next++;
    }

    String app = "";
    if (next == 0 && data.elementAtOrNull(next) == "--") {
      next++;
      app = data.elementAtOrNull(next)?.trim() ?? "";
    } else {
      app = data.elementAtOrNull(next)?.trim() ?? "";
      next++;
    }

    return LaunchCommand(regenerateDesktopEntry, app);
  }

  /// Writes a launch command to a [List] of [String].
  Future<List<String>> write([bool containsExePath = true]) async {
    List<String> list = [];
    if (containsExePath) {
      list.add(await getAppExecutableDirectory());
    }
    if (regenerateDesktopEntry) {
      list.add(kParamRegenerateDesktopEntry);
    }
    if (app.isNotEmpty) {
      list.add(app);
    }
    return list;
  }

  /// Writes a launch command returned by [write] to a string
  /// usable as a command directly.
  Future<String> writeAsString() async {
    final cmd = await write(true);
    String str = "";
    for (var part in cmd) {
      if (part.contains(" ")) {
        part = '"$part"';
      }
      str += "$part ";
    }

    return str.trim();
  }
}