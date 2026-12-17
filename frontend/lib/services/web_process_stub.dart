class Process {
  void kill([dynamic signal]) {}
  static Future<Process> start(
    String executable,
    List<String> arguments, {
    bool runInShell = false,
  }) async {
    throw UnsupportedError('Process.start is not supported on Web');
  }
}

class Platform {
  static bool get isWindows => false;
}
