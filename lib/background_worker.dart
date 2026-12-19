import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'dart:convert';

import 'gallery_service.dart';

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

              // Loeme varem taustal avastatud kustutused.
              const detectedKey = 'gallery_background_detected_v1';

              final detectedText = prefs.getString(detectedKey);

              final Map<String, dynamic> detected = detectedText == null
                  ? <String, dynamic>{}
                  : Map<String, dynamic>.from(jsonDecode(detectedText) as Map);

              int newDetected = 0;

              for (final id in missingIds) {
                final photoData = knownData[id];

                if (photoData is! Map) continue;

                final fileName = photoData['fileName'];
                final createDateTime = photoData['createDateTime'];

                // Sama kontroll nagu olemasolevas scanPhotos() meetodis.
                if (fileName is! String ||
                    fileName == 'unknown' ||
                    createDateTime is! String) {
                  continue;
                }

                // Väldime sama kustutuse korduvat lisamist.
                if (detected.containsKey(id)) {
                  continue;
                }

                detected[id] = {
                  'fileName': fileName,
                  'createDateTime': createDateTime,
                  'detectedAt': DateTime.now().toIso8601String(),
                };

                newDetected++;

                print('BACKGROUND DETECTED: $fileName (ID: $id)');
              }

              // Salvestame ainult siis, kui avastasime uusi kustutusi.
              if (newDetected > 0) {
                final savedDetected = await prefs.setString(
                  detectedKey,
                  jsonEncode(detected),
                );

                if (!savedDetected) {
                  throw StateError('BACKGROUND DETECTED SAVE FAILED');
                }

                print(
                  'BACKGROUND DETECTED SAVED: '
                  '$newDetected new, ${detected.length} total',
                );
              } else {
                print(
                  'BACKGROUND DETECTED: 0 new, '
                  '${detected.length} total',
                );
              }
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
