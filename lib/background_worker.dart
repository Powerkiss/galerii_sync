import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'dart:convert';

import 'gallery_service.dart';

import 'gallery_storage_service.dart';
import 'auth_service.dart';
import 'onedrive_service.dart';
import 'cloud_delete_service.dart';
import 'dropbox_service.dart';
import 'pending_delete.dart';

const backgroundTestTask = 'backgroundTest';
const backgroundPeriodicTask = 'backgroundPeriodicTest';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();

    try {
      print('BACKGROUND TASK STARTED: $task');

      final now = DateTime.now();
      final timestamp = now.toIso8601String();

      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setString('background_last_run', timestamp);

      print('BACKGROUND TIMESTAMP: $timestamp');
      print('BACKGROUND TIMESTAMP SAVED: $saved');

      if (!saved) return false;

      if (task == backgroundPeriodicTask) {
        try {
          String galleryResult;
          // TEST: Dropboxi autentimine WorkManageri taustaisolaadis.
          try {
            print('BACKGROUND DROPBOX AUTH TEST START');

            final token = await AuthService.getValidDropboxToken();

            if (token != null && token.isNotEmpty) {
              print('BACKGROUND DROPBOX AUTH OK');
            } else {
              print('BACKGROUND DROPBOX AUTH FAILED: token puudub');
            }
          } catch (e) {
            print('BACKGROUND DROPBOX AUTH ERROR: $e');
          }
          // TEST: OneDrive'i vaikne autentimine WorkManageris.
          try {
            print('BACKGROUND ONEDRIVE AUTH TEST START');

            final msal = MsalService();

            await msal.init();

            final success = await msal.loginSilentOnly();

            if (success) {
              print('BACKGROUND ONEDRIVE AUTH OK');
            } else {
              print('BACKGROUND ONEDRIVE AUTH FAILED');
            }
          } catch (e) {
            print('BACKGROUND ONEDRIVE AUTH ERROR: $e');
          }
          // TEST: CloudDeleteService WorkManageris.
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

              final storedData =
                  await GalleryStorageService.loadPendingDeletes();

              final pendingDeletes = storedData
                  .map((item) => PendingDelete.fromJson(item))
                  .toList();

              await cloudService.processPendingDeletes(pendingDeletes);

              print('BACKGROUND CLOUD SERVICE TEST FINISHED');
            }
          } catch (e) {
            print('BACKGROUND CLOUD SERVICE TEST ERROR: $e');
          }
          // Loeme põhijärjekorra ainult kontrollimiseks.
          try {
            final pendingData =
                await GalleryStorageService.loadPendingDeletes();

            print('BACKGROUND QUEUE READ: ${pendingData.length} pending');

            for (final item in pendingData) {
              print(
                'BACKGROUND QUEUE ITEM: '
                '${item['id']} | '
                '${item['photo']['fileName']} | '
                'OneDrive=${item['oneDriveDone']} | '
                'Dropbox=${item['dropboxDone']}',
              );
            }
          } catch (e) {
            print('BACKGROUND QUEUE READ ERROR: $e');
          }

          try {
            final photos = await GalleryService.readGallery();
            final galleryCount = photos.length;

            print('BACKGROUND GALLERY READ OK: $galleryCount photos');

            // Loeme olemasoleva registri, kuid ei muuda seda.
            await prefs.reload();

            final knownText = prefs.getString('gallery_known_v1');

            if (knownText == null) {
              galleryResult = '$galleryCount pilti | register puudub';

              print('BACKGROUND COMPARE: knownFiles register not found');
            } else {
              final knownData = jsonDecode(knownText) as Map<String, dynamic>;

              final missingIds = knownData.keys
                  .where((id) => !photos.containsKey(id))
                  .toList();

              galleryResult =
                  '$galleryCount pilti | ${missingIds.length} puudub';

              print(
                'BACKGROUND COMPARE: '
                '${knownData.length} known, '
                '$galleryCount current, '
                '${missingIds.length} missing',
              );

              // Salvestame iga tuvastatud kustutuse eraldi võtmesse.
              int detectedCount = 0;

              for (final id in missingIds) {
                final photoData = knownData[id];

                if (photoData is! Map) continue;

                final fileName = photoData['fileName'];
                final createDateTime = photoData['createDateTime'];

                if (fileName is! String ||
                    fileName == 'unknown' ||
                    createDateTime is! String) {
                  continue;
                }

                final data = <String, dynamic>{
                  'fileName': fileName,
                  'createDateTime': createDateTime,
                  'detectedAt': DateTime.now().toIso8601String(),
                };

                await GalleryStorageService.saveDetectedItem(id, data);

                detectedCount++;

                print('BACKGROUND DETECTED ITEM SAVED: $fileName (ID: $id)');
              }

              print('BACKGROUND DETECTED ITEMS: $detectedCount');
            }
          } catch (e) {
            galleryResult = 'Galerii võrdlus ebaõnnestus';

            print('BACKGROUND GALLERY ERROR: $e');
          }

          final notifications = FlutterLocalNotificationsPlugin();

          await notifications.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('@mipmap/ic_launcher'),
            ),
          );

          final formatted =
              '${now.day.toString().padLeft(2, '0')}.'
              '${now.month.toString().padLeft(2, '0')}.'
              '${now.year} '
              '${now.hour.toString().padLeft(2, '0')}:'
              '${now.minute.toString().padLeft(2, '0')}:'
              '${now.second.toString().padLeft(2, '0')}';

          await notifications.show(
            id: now.millisecondsSinceEpoch.remainder(2147483647),
            title: 'Gallery Delete Monitor',
            body: 'Taustatöö: $formatted | $galleryResult',
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails(
                'background_test_channel',
                'Taustatöö test',
                channelDescription: 'WorkManageri käivitumise teavitused',
                importance: Importance.high,
                priority: Priority.high,
              ),
            ),
          );

          print('BACKGROUND NOTIFICATION SENT: $formatted');
        } catch (e) {
          print('BACKGROUND NOTIFICATION ERROR: $e');
        }
      }

      return true;
    } catch (e) {
      print('BACKGROUND TASK ERROR: $e');
      return false;
    }
  });
}
