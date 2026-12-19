import 'dart:io';
import 'dart:typed_data';

/// Files and lists from the printers, kept on this device so they open at once
/// the next time (a 40 MB G-code takes minutes over a printer's weak Wi-Fi).
/// Keys carry the file's size and time, so a changed file is fetched again.
/// Everything here can be lost at any moment: a miss only costs a download.
class FileCache {
  /// Off under `flutter test`: real file access hangs widget tests.
  static Directory? dir = Platform.environment.containsKey('FLUTTER_TEST')
      ? null
      : Directory('${Directory.systemTemp.path}/printer-hub-cache');
  static int maxBytes = 1 << 30;
  static int _seq = 0;

  static File? _file(String key) {
    final d = dir;
    if (d == null) return null;
    var h = 0xcbf29ce484222325; // FNV-1a, 64 bits
    for (final c in key.codeUnits) {
      h = (h ^ c) * 0x100000001b3;
    }
    return File('${d.path}/${(h >>> 32).toRadixString(16)}-${(h & 0xffffffff).toRadixString(16)}');
  }

  static Future<Uint8List?> get(String key) async {
    final f = _file(key);
    if (f == null) return null;
    try {
      final b = await f.readAsBytes();
      f.setLastModified(DateTime.now()).ignore(); // the oldest go first
      return b;
    } catch (_) {
      return null;
    }
  }

  static Future<void> put(String key, List<int> bytes) async {
    final f = _file(key);
    if (f == null || bytes.length > maxBytes ~/ 4) return;
    try {
      await dir!.create(recursive: true);
      // Written beside it and renamed, so a half-written file is never read.
      final tmp = await File('${f.path}.${_seq++}.tmp').writeAsBytes(bytes);
      await tmp.rename(f.path);
      await _trim();
    } catch (_) {} // disk full, folder cleaned: just not kept
  }

  static Future<void> _trim() async {
    final files = <(File, FileStat)>[
      await for (final e in dir!.list())
        if (e is File) (e, await e.stat()),
    ]..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
    var total = 0;
    for (final (f, s) in files) {
      total += s.size;
      if (total > maxBytes) f.delete().ignore();
    }
  }
}
