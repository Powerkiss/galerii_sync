import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'gallery_service.dart';
import 'gallery_storage_service.dart';
import 'onedrive_service.dart';
import 'dropbox_service.dart';
import 'pending_delete.dart';
import 'cloud_delete_service.dart';
import 'background_worker.dart';
import 'gallery_database_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Workmanager().initialize(callbackDispatcher);

  await Workmanager().registerPeriodicTask(
    'background-periodic-test-1',
    backgroundPeriodicTask,
    frequency: const Duration(minutes: 15),
    initialDelay: const Duration(
      seconds: 10,
    ), // Testimiseks käivitub 10 sekundi pärast!
    existingWorkPolicy:
        ExistingPeriodicWorkPolicy.replace, // Asenda vana ootel töö
    // existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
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

class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key});

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  final msal = MsalService();
  final dropbox = DropboxService();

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
    await GalleryStorageService.saveKnownFiles(knownFiles);
  }

  Future<void> savePendingDeletes() async {
    await GalleryStorageService.savePendingDeletes(
      pendingDeletes.map((e) => e.toJson()).toList(),
    );
  }

  Future<void> loadSavedData() async {
    prefs = await SharedPreferences.getInstance();

    // Kontrollime, kas varasem galerii register eksisteerib.
    await prefs!.reload();
    final knownExists = prefs!.containsKey(GalleryStorageService.knownKey);

    knownFiles = await GalleryStorageService.loadKnownFiles();
    initialized = knownExists;

    final pendingData = await GalleryStorageService.loadPendingDeletes();

    pendingDeletes = pendingData
        .map((item) => PendingDelete.fromJson(item))
        .toList();

    debugPrint(
      'STORAGE LOADED: '
      '${knownFiles.length} known, '
      '${pendingDeletes.length} pending',
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> mergeBackgroundDeletes() async {
    if (prefs == null) return;

    // Loeme vana ja uue salvestusvormingu.
    final oldDetected = await GalleryStorageService.loadBackgroundDetected();

    final newDetected = await GalleryStorageService.loadDetectedItems();

    if (oldDetected.isEmpty && newDetected.isEmpty) {
      debugPrint('BACKGROUND MERGE: empty');
      return;
    }

    // Laeme põhijärjekorra värskelt salvestusteenusest.
    final pendingData = await GalleryStorageService.loadPendingDeletes();

    pendingDeletes = pendingData
        .map((item) => PendingDelete.fromJson(item))
        .toList();

    int added = 0;
    int skipped = 0;

    // Ühendame mõlemad registrid.
    // Uue vormingu kirje on sama ID korral eelistatud.
    final allDetected = <String, dynamic>{...oldDetected, ...newDetected};

    for (final entry in allDetected.entries) {
      final id = entry.key;

      final alreadyPending = pendingDeletes.any((item) => item.id == id);

      if (alreadyPending) {
        skipped++;
        continue;
      }

      final data = Map<String, dynamic>.from(entry.value as Map);

      final photo = PhotoInfo(
        fileName: data['fileName'] as String,
        createDateTime: DateTime.parse(data['createDateTime'] as String),
      );

      pendingDeletes.add(PendingDelete(id: id, photo: photo));

      added++;
    }

    // Salvestame uued taustal tuvastatud kustutused SQLite'i.
    // Olemasolevaid kirjeid ega pilveolekuid ei kirjutata üle.
    if (added > 0) {
      final imported = await GalleryStorageService.addNewPendingDeletes(
        pendingDeletes.map((item) => item.toJson()).toList(),
      );

      debugPrint('SQLITE BACKGROUND MERGE SAVED: $imported new items');

      // Värskendame mälus oleva järjekorra SQLite'ist.
      final storedData = await GalleryStorageService.loadPendingDeletes();

      pendingDeletes = storedData
          .map((item) => PendingDelete.fromJson(item))
          .toList();
    }

    // Alles pärast edukat salvestamist
    // eemaldame üle võetud taustakirjed.
    for (final id in newDetected.keys) {
      await GalleryStorageService.removeDetectedItem(id);
    }

    // Vana registri tühjendamine.
    if (oldDetected.isNotEmpty) {
      await GalleryStorageService.saveBackgroundDetected(<String, dynamic>{});
    }

    debugPrint(
      'BACKGROUND MERGE COMPLETE: '
      '$added added, '
      '$skipped already pending, '
      '${pendingDeletes.length} pending',
    );

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> checkDetectedItems() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    const prefix = GalleryStorageService.detectedPrefix;

    final keys = prefs
        .getKeys()
        .where((key) => key.startsWith(prefix))
        .toList();

    debugPrint('DETECTED ITEMS COUNT: ${keys.length}');

    for (final key in keys) {
      final data = prefs.getString(key);
      debugPrint('DETECTED ITEM: $key = $data');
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
      // TEST: SQLite'i ja SharedPreferencesi järjekordade võrdlus.
      try {
        final sqliteItems =
            await GalleryDatabaseService.loadPendingDeletesAsJson();

        final sharedItems = await GalleryStorageService.loadPendingDeletes();

        debugPrint(
          'QUEUE COMPARE: '
          'SQLite=${sqliteItems.length}, '
          'SharedPreferences=${sharedItems.length}',
        );

        for (final item in sqliteItems) {
          debugPrint(
            'SQLITE QUEUE ITEM: '
            '${item['id']} | '
            '${item['photo']['fileName']} | '
            'OneDrive=${item['oneDriveDone']} | '
            'Dropbox=${item['dropboxDone']}',
          );
        }
      } catch (e) {
        debugPrint('QUEUE COMPARE ERROR: $e');
      }

      // TEST: SQLite'i versiooni ja tabeli kontroll.
      try {
        await GalleryDatabaseService.checkDatabaseVersion();
      } catch (e) {
        debugPrint('SQLITE VERSION CHECK ERROR: $e');
      }
      await checkDetectedItems();
      await mergeBackgroundDeletes();
      await msal.init();
      await msal.login();
      await scanPhotos();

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
          // Salvestame uued kustutused otse SQLite'i.
          // Olemasolevaid kirjeid ei kirjutata üle.
          final imported = await GalleryStorageService.addNewPendingDeletes(
            newDeletes.map((item) => item.toJson()).toList(),
          );

          debugPrint('SQLITE SCAN SAVED: $imported new deletes');

          // Laeme põhijärjekorra uuesti SQLite'ist.
          // Nii ei jää mälus olev nimekiri vananenuks.
          final storedData = await GalleryStorageService.loadPendingDeletes();

          pendingDeletes = storedData
              .map((item) => PendingDelete.fromJson(item))
              .toList();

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
        debugPrint('KNOWN FILES SAVED: ${knownFiles.length} photos');
      } while (scanAgain);
    } catch (e) {
      debugPrint('SCAN ERROR: $e');
    } finally {
      scanning = false;
    }
  }

  Future<void> processPendingDeletes() async {
    if (processing || prefs == null) return;

    processing = true;

    try {
      await CloudDeleteService(
        msal: msal,
        dropbox: dropbox,
      ).processPendingDeletes(pendingDeletes);
    } catch (e) {
      debugPrint('CLOUD DELETE SERVICE ERROR: $e');
    } finally {
      processing = false;

      if (mounted) {
        setState(() {});
      }
    }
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
