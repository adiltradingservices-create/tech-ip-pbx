import 'dart:io';
import 'dart:typed_data';

Future<String> exportQrPngBytes(Uint8List bytes, String fileName) async {
  final home = Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      '';
  Directory targetDir;
  if (home.isNotEmpty && Directory('$home${Platform.pathSeparator}Downloads').existsSync()) {
    targetDir = Directory('$home${Platform.pathSeparator}Downloads');
  } else if (Directory('/storage/emulated/0/Download').existsSync()) {
    targetDir = Directory('/storage/emulated/0/Download');
  } else {
    targetDir = Directory.systemTemp;
  }
  final file = File('${targetDir.path}${Platform.pathSeparator}$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
