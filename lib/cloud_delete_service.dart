import 'package:flutter/foundation.dart';

import 'pending_delete.dart';
import 'onedrive_service.dart';
import 'dropbox_service.dart';
import 'gallery_storage_service.dart';

class CloudDeleteService {
  final MsalService msal;
  final DropboxService dropbox;

  CloudDeleteService({required this.msal, required this.dropbox});

  // AJUTINE: tegelik pilvekustutamine on keelatud.
  static const bool dryRun = true;
  // static const bool dryRun = false;
  // AJUTINE: ainult selle ID-ga faili lubame testida.
  static const String testFileId = '1000007680';
  static const String testFileName = '20261219_193814.jpg';

  Future<void> processPendingDeletes(List<PendingDelete> pendingDeletes) async {
    final storedData = await GalleryStorageService.loadPendingDeletes();

    pendingDeletes
      ..clear()
      ..addAll(storedData.map((item) => PendingDelete.fromJson(item)));

    debugPrint('CLOUD QUEUE RELOADED: ${pendingDeletes.length} pending');

    for (final item in List<PendingDelete>.from(pendingDeletes)) {
      // AJUTINE TURVAKONTROLL:
      // Lubame töödelda ainult täpselt määratud ID ja failinime.
      if (item.id != testFileId || item.photo.fileName != testFileName) {
        debugPrint(
          'CLOUD DELETE BLOCKED: '
          '${item.photo.fileName} (ID: ${item.id})',
        );
        continue;
      }

      debugPrint(
        'CLOUD DELETE VERIFIED: '
        '${item.photo.fileName} (ID: ${item.id})',
      );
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

      // OneDrive'i kustutamisloogika.
      if (!item.oneDriveDone) {
        try {
          final fileId = await msal.findFileId(item.photo.fileName);

          if (fileId != null) {
            final ok = await msal.deleteFile(fileId);

            if (ok) {
              final saved = await GalleryStorageService.markCloudDeleted(
                item.id,
                oneDrive: true,
              );

              if (saved) {
                item.oneDriveDone = true;
              } else {
                debugPrint('CLOUD ONEDRIVE STATE SAVE FAILED: ${item.id}');
              }

              debugPrint('CLOUD ONEDRIVE DELETED: ${item.photo.fileName}');
            } else {
              debugPrint(
                'CLOUD ONEDRIVE DELETE FAILED: ${item.photo.fileName}',
              );
            }
          } else {
            debugPrint('CLOUD ONEDRIVE NOT FOUND: ${item.photo.fileName}');
          }
        } catch (e) {
          debugPrint('CLOUD ONEDRIVE ERROR: $e');
        }
        // TEST: CloudDeleteService WorkManageris.
        // Pilvekustutamine on dry-run režiimis.
        try {
          print('BACKGROUND CLOUD SERVICE TEST START');

          final msal = MsalService();
          await msal.init();

          final authenticated = await msal.loginSilentOnly();

          if (!authenticated) {
            print('BACKGROUND CLOUD SERVICE SKIPPED: MSAL auth failed');
          } else {
            final dropbox = DropboxService();

            final cloudService = CloudDeleteService(
              msal: msal,
              dropbox: dropbox,
            );

            final storedData = await GalleryStorageService.loadPendingDeletes();

            final pendingDeletes = storedData
                .map((item) => PendingDelete.fromJson(item))
                .toList();

            await cloudService.processPendingDeletes(pendingDeletes);

            print('BACKGROUND CLOUD SERVICE TEST FINISHED');
          }
        } catch (e) {
          print('BACKGROUND CLOUD SERVICE TEST ERROR: $e');
        }
      } // OneDrive'i if-ploki lõpp
      // Dropboxi kustutamisloogika.
      if (!item.dropboxDone) {
        try {
          final path = await dropbox.findFile(item.photo.createDateTime);

          if (path != null) {
            final ok = await dropbox.deleteFile(path);

            if (ok) {
              final saved = await GalleryStorageService.markCloudDeleted(
                item.id,
                oneDrive: false,
              );

              if (saved) {
                item.dropboxDone = true;
              } else {
                debugPrint('CLOUD DROPBOX STATE SAVE FAILED: ${item.id}');
              }

              debugPrint('CLOUD DROPBOX DELETED: ${item.photo.fileName}');
            } else {
              debugPrint('CLOUD DROPBOX DELETE FAILED: ${item.photo.fileName}');
            }
          } else {
            debugPrint('CLOUD DROPBOX NOT FOUND: ${item.photo.fileName}');
          }
        } catch (e) {
          debugPrint('CLOUD DROPBOX ERROR: $e');
        }
      }
      // Eemaldame järjekorrast ainult täielikult lõpetatud kustutused.
      if (item.completed) {
        final removed = await GalleryStorageService.removeCompletedDelete(
          item.id,
        );

        if (removed) {
          pendingDeletes.removeWhere((entry) => entry.id == item.id);

          debugPrint('SYNC COMPLETE: ${item.photo.fileName}');
        } else {
          debugPrint('CLOUD DELETE REMOVE SKIPPED: ${item.id}');
        }
      }
    } // for-tsükli lõpp
    debugPrint('CLOUD DELETE SERVICE FINISHED');
  }
}
