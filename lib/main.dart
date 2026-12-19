import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import 'gallery_service.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'onedrive_service.dart';
import 'dropbox_service.dart';

import 'package:workmanager/workmanager.dart';

import 'background_worker.dart';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Workmanager().initialize(callbackDispatcher);

  await Workmanager().registerPeriodicTask(
    'background-periodic-test-1',
    backgroundPeriodicTask,
    frequency: const Duration(minutes: 15),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );

  final notifications = FlutterLocalNotificationsPlugin();

  await notifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.requestNotificationsPermission();

  runApp(const MyApp());
}

Future<void> checkBackgroundTimestamp() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();

  final timestamp = prefs.getString('background_last_run');

  print('LAST BACKGROUND RUN: ${timestamp ?? "NOT FOUND"}');
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: MonitorPage(),
    );
  }
}

class PendingDelete {
  final String id;
  final PhotoInfo photo;
  bool oneDriveDone;
  bool dropboxDone;

  PendingDelete({
    required this.id,
    required this.photo,
    this.oneDriveDone = false,
    this.dropboxDone = false,
  });

  bool get completed => oneDriveDone && dropboxDone;

  Map<String, dynamic> toJson() => {
    'id': id,
    'photo': photo.toJson(),
    'oneDriveDone': oneDriveDone,
    'dropboxDone': dropboxDone,
  };

  factory PendingDelete.fromJson(Map<String, dynamic> json) {
    return PendingDelete(
      id: json['id'] as String,
      photo: PhotoInfo.fromJson(
        Map<String, dynamic>.from(json['photo'] as Map),
      ),
      oneDriveDone: json['oneDriveDone'] == true,
      dropboxDone: json['dropboxDone'] == true,
    );
  }
}

class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key});

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  final msal = MsalService();
  final dropbox = DropboxService();

  static const String knownKey = 'gallery_known_v1';
  static const String pendingKey = 'gallery_pending_v1';

  SharedPreferences? prefs;

  Map<String, PhotoInfo> knownFiles = {};
  List<PendingDelete> pendingDeletes = [];

  bool scanning = false;
  bool scanAgain = false;
  bool processing = false;
  bool initialized = false;

  String lastDeletedFile = 'Mitte ühtegi kustutust';
  String oneDriveStatus = 'Pole veel kontrollitud';
  String dropboxStatus = 'Pole veel kontrollitud';
  String backgroundStatus = 'Pole veel kontrollitud';

  Future<void> showBackgroundTimestamp() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final timestamp = prefs.getString('background_last_run');

    if (!mounted) return;

    setState(() {
      backgroundStatus = timestamp ?? 'NOT FOUND';
    });
  }

  @override
  void initState() {
    super.initState();
    initMonitor();
    showBackgroundTimestamp();
  }

  Future<void> saveKnownFiles() async {
    final data = knownFiles.map((id, photo) => MapEntry(id, photo.toJson()));

    final saved = await prefs!.setString(knownKey, jsonEncode(data));

    if (!saved) {
      throw StateError('Galerii registri salvestamine ebaõnnestus');
    }
  }

  Future<void> savePendingDeletes() async {
    final saved = await prefs!.setString(
      pendingKey,
      jsonEncode(pendingDeletes.map((e) => e.toJson()).toList()),
    );

    if (!saved) {
      throw StateError('Kustutamisjärjekorra salvestamine ebaõnnestus');
    }
  }

  Future<void> loadSavedData() async {
    prefs = await SharedPreferences.getInstance();

    final knownText = prefs!.getString(knownKey);
    final pendingText = prefs!.getString(pendingKey);

    if (knownText != null) {
      final decoded = jsonDecode(knownText) as Map<String, dynamic>;

      knownFiles = decoded.map(
        (id, value) => MapEntry(
          id,
          PhotoInfo.fromJson(Map<String, dynamic>.from(value as Map)),
        ),
      );

      initialized = true;
    }

    if (pendingText != null) {
      final decoded = jsonDecode(pendingText) as List<dynamic>;

      pendingDeletes = decoded
          .map(
            (item) =>
                PendingDelete.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList();
    }
  }

  Future<void> mergeBackgroundDeletes() async {
    if (prefs == null) return;

    const detectedKey = 'gallery_background_detected_v1';

    await prefs!.reload();

    final detectedText = prefs!.getString(detectedKey);

    if (detectedText == null) {
      debugPrint('BACKGROUND MERGE: no detected entries');
      return;
    }

    final detected = Map<String, dynamic>.from(jsonDecode(detectedText) as Map);

    if (detected.isEmpty) {
      debugPrint('BACKGROUND MERGE: empty');
      return;
    }

    // Laeme põhijärjekorra uuesti, et mitte kasutada
    // võimalikku aegunud mälus olevat koopiat.
    final pendingText = prefs!.getString(pendingKey);

    if (pendingText != null) {
      final decoded = jsonDecode(pendingText) as List<dynamic>;

      pendingDeletes = decoded
          .map(
            (item) =>
                PendingDelete.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList();
    }

    int added = 0;

    for (final entry in detected.entries) {
      final id = entry.key;

      final alreadyPending = pendingDeletes.any((item) => item.id == id);

      if (alreadyPending) continue;

      final data = Map<String, dynamic>.from(entry.value as Map);

      final photo = PhotoInfo(
        fileName: data['fileName'] as String,
        createDateTime: DateTime.parse(data['createDateTime'] as String),
      );

      pendingDeletes.add(PendingDelete(id: id, photo: photo));

      added++;
    }

    // Kõigepealt salvestame põhijärjekorra.
    if (added > 0) {
      await savePendingDeletes();
    }

    // Alles seejärel tühjendame taustaregistri.
    final cleared = await prefs!.setString(
      detectedKey,
      jsonEncode(<String, dynamic>{}),
    );

    if (!cleared) {
      throw StateError('BACKGROUND MERGE: clear failed');
    }

    debugPrint(
      'BACKGROUND MERGE COMPLETE: '
      '$added added, ${pendingDeletes.length} pending',
    );

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> initMonitor() async {
    try {
      final permission = await PhotoManager.requestPermissionExtend();

      if (!permission.hasAccess) {
        debugPrint('Galerii ligipääs puudub');
        return;
      }

      await loadSavedData();
      await mergeBackgroundDeletes();
      await msal.init();
      await msal.login();

      await scanPhotos();
      await processPendingDeletes();

      PhotoManager.addChangeCallback((_) {
        unawaited(scanPhotos());
      });

      await PhotoManager.startChangeNotify();
    } catch (e) {
      debugPrint('MONITOR INIT ERROR: $e');
    }
  }

  Future<void> scanPhotos() async {
    if (scanning) {
      scanAgain = true;
      return;
    }

    scanning = true;

    try {
      do {
        scanAgain = false;

        final currentFiles = await GalleryService.readGallery();
        debugPrint('GALLERY READ OK: ${currentFiles.length} photos');

        // Esimesel käivitamisel loome lähteolukorra.
        if (!initialized) {
          knownFiles = currentFiles;
          await saveKnownFiles();
          initialized = true;

          debugPrint('GALERII BASELINE: ${knownFiles.length} pilti');
          continue;
        }

        final newDeletes = <PendingDelete>[];

        for (final entry in knownFiles.entries) {
          if (currentFiles.containsKey(entry.key)) {
            continue;
          }

          if (entry.value.fileName == 'unknown') {
            continue;
          }

          final alreadyPending = pendingDeletes.any(
            (item) => item.id == entry.key,
          );

          if (!alreadyPending) {
            newDeletes.add(PendingDelete(id: entry.key, photo: entry.value));
          }
        }

        if (newDeletes.isNotEmpty) {
          pendingDeletes.addAll(newDeletes);

          // Salvestame kustutused ENNE galerii registri
          // uuendamist ja enne pilvepäringuid.
          await savePendingDeletes();

          for (final item in newDeletes) {
            debugPrint('DELETED: ${item.photo.fileName}');
          }

          if (mounted) {
            setState(() {
              lastDeletedFile = newDeletes.last.photo.fileName;
            });
          }
        }

        knownFiles = currentFiles;
        await saveKnownFiles();
      } while (scanAgain);

      await processPendingDeletes();
    } catch (e) {
      debugPrint('SCAN ERROR: $e');
    } finally {
      scanning = false;
    }
  }

  Future<void> processPendingDeletes() async {
    return; // AJUTINE: pilvekustutamine testimise ajaks välja lülitatud
    // if (processing || prefs == null) return;

    // processing = true;

    // try {
    //   for (final item in List<PendingDelete>.from(pendingDeletes)) {
    //     final fileName = item.photo.fileName;

    //     // OneDrive: jätame senise failinimepõhise loogika.
    //     if (!item.oneDriveDone) {
    //       try {
    //         final fileId = await msal.findFileId(fileName);

    //         if (fileId != null) {
    //           final ok = await msal.deleteFile(fileId);

    //           if (ok) {
    //             item.oneDriveDone = true;
    //             await savePendingDeletes();
    //           }

    //           if (mounted) {
    //             setState(() {
    //               oneDriveStatus = ok ? 'DELETED' : 'PENDING';
    //             });
    //           }
    //         } else {
    //           if (mounted) {
    //             setState(() {
    //               oneDriveStatus = 'PENDING';
    //             });
    //           }
    //         }
    //       } catch (e) {
    //         debugPrint('ONEDRIVE ERROR: $e');
    //       }
    //     }

    //     // Dropbox: kasutame jätkuvalt PhotoManageri pildiaega.
    //     if (!item.dropboxDone) {
    //       try {
    //         final path = await dropbox.findFile(item.photo.createDateTime);

    //         if (path != null) {
    //           final ok = await dropbox.deleteFile(path);

    //           if (ok) {
    //             item.dropboxDone = true;
    //             await savePendingDeletes();
    //           }

    //           if (mounted) {
    //             setState(() {
    //               dropboxStatus = ok ? 'DELETED' : 'PENDING';
    //             });
    //           }
    //         } else {
    //           if (mounted) {
    //             setState(() {
    //               dropboxStatus = 'PENDING';
    //             });
    //           }
    //         }
    //       } catch (e) {
    //         debugPrint('DROPBOX ERROR: $e');
    //       }
    //     }

    //     if (item.completed) {
    //       pendingDeletes.removeWhere((entry) => entry.id == item.id);
    //       await savePendingDeletes();

    //       debugPrint('SYNC COMPLETE: $fileName');
    //     }
    //   }
    // } catch (e) {
    //   debugPrint('QUEUE ERROR: $e');
    // } finally {
    //   processing = false;

    //   if (mounted) {
    //     setState(() {});
    //   }
    // }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Gallery Delete Monitor v1')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Viimati kustutatud fail',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Text(lastDeletedFile, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              Text('OneDrive: $oneDriveStatus'),
              Text('Dropbox: $dropboxStatus'),
              const SizedBox(height: 16),
              Text('Viimane taustatöö: $backgroundStatus'),
              ElevatedButton(
                onPressed: showBackgroundTimestamp,
                child: const Text('Kontrolli taustatööd'),
              ),
              const SizedBox(height: 24),
              Text(
                'Ootel kustutusi: ${pendingDeletes.length}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () async {
                  await scanPhotos();
                  await processPendingDeletes();
                },
                child: const Text('Kontrolli uuesti'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
