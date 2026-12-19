import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// What the name of every export begins with, here and on the server.
const kExportName = 'nasab-baraas-';

/// An export made without a connection goes to the share sheet as a file of the
/// app's temporary folder, with the private fields in the open. The app that
/// got it may read it after the sheet has closed, so it is deleted at the next
/// start. [temp]: for tests.
Future<void> deleteSharedExports([Directory? temp]) async {
  if (temp == null && (kIsWeb || !(Platform.isAndroid || Platform.isIOS))) return;
  try {
    final dir = temp ?? await getTemporaryDirectory();
    // One folder for the file, another for the copy the sharing makes of it.
    await for (final folder in dir.list()) {
      if (folder is! Directory) continue;
      await for (final f in folder.list()) {
        if (f is File && f.uri.pathSegments.last.startsWith(kExportName)) await f.delete();
      }
    }
  } on FileSystemException {
    // The next start tries again.
  }
}
