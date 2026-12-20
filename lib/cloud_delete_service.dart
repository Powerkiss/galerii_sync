import 'package:flutter/foundation.dart';

import 'pending_delete.dart';

class CloudDeleteService {
  // AJUTINE: tegelik pilvekustutamine on keelatud.
  static const bool dryRun = true;

  static Future<void> processPendingDeletes(
    List<PendingDelete> pendingDeletes,
  ) async {
    debugPrint(
      'CLOUD DELETE SERVICE START: '
      '${pendingDeletes.length} pending',
    );

    for (final item in pendingDeletes) {
      debugPrint(
        'CLOUD DELETE CHECK: '
        '${item.photo.fileName} '
        '(ID: ${item.id})',
      );

      if (dryRun) {
        debugPrint(
          'CLOUD DELETE DRY RUN: '
          'OneDrive=${item.oneDriveDone}, '
          'Dropbox=${item.dropboxDone}',
        );

        continue;
      }
    }

    debugPrint('CLOUD DELETE SERVICE FINISHED');
  }
}
