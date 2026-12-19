import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'onedrive_service.dart';
import 'dropbox_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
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

class PhotoInfo {
  final String fileName;
  final DateTime createDateTime;

  const PhotoInfo({required this.fileName, required this.createDateTime});

  Map<String, dynamic> toJson() => {
    'fileName': fileName,
    'createDateTime': createDateTime.toIso8601String(),
  };

  factory PhotoInfo.fromJson(Map<String, dynamic> json) {
    return PhotoInfo(
      fileName: json['fileName'] as String,
      createDateTime: DateTime.parse(json['createDateTime'] as String),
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

  @override
  void initState() {
    super.initState();
    initMonitor();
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

  Future<void> initMonitor() async {
    try {
      final permission = await PhotoManager.requestPermissionExtend();

      if (!permission.hasAccess) {
        debugPrint('Galerii ligipääs puudub');
        return;
      }

      await loadSavedData();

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

  Future<Map<String, PhotoInfo>> readGallery() async {
    final filter = FilterOptionGroup(
      orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)],
    );

    final albums = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      onlyAll: true,
      filterOption: filter,
    );

    if (albums.isEmpty) {
      throw StateError('Galerii albumit ei leitud');
    }

    final album = albums.first;
    final total = await album.assetCountAsync;

    final result = <String, PhotoInfo>{};
    const pageSize = 200;

    for (int page = 0; page * pageSize < total; page++) {
      final photos = await album.getAssetListPaged(page: page, size: pageSize);

      if (photos.isEmpty) {
        throw StateError('Galerii lugemine katkes');
      }

      for (final photo in photos) {
        result[photo.id] = PhotoInfo(
          fileName: photo.title ?? 'unknown',
          createDateTime: photo.createDateTime,
        );
      }
    }

    if (result.length != total) {
      throw StateError(
        'Galerii lugemine pole täielik: '
        '${result.length}/$total',
      );
    }

    return result;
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

        final currentFiles = await readGallery();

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
    if (processing || prefs == null) return;

    processing = true;

    try {
      for (final item in List<PendingDelete>.from(pendingDeletes)) {
        final fileName = item.photo.fileName;

        // OneDrive: jätame senise failinimepõhise loogika.
        if (!item.oneDriveDone) {
          try {
            final fileId = await msal.findFileId(fileName);

            if (fileId != null) {
              final ok = await msal.deleteFile(fileId);

              if (ok) {
                item.oneDriveDone = true;
                await savePendingDeletes();
              }

              if (mounted) {
                setState(() {
                  oneDriveStatus = ok ? 'DELETED' : 'PENDING';
                });
              }
            } else {
              if (mounted) {
                setState(() {
                  oneDriveStatus = 'PENDING';
                });
              }
            }
          } catch (e) {
            debugPrint('ONEDRIVE ERROR: $e');
          }
        }

        // Dropbox: kasutame jätkuvalt PhotoManageri pildiaega.
        if (!item.dropboxDone) {
          try {
            final path = await dropbox.findFile(item.photo.createDateTime);

            if (path != null) {
              final ok = await dropbox.deleteFile(path);

              if (ok) {
                item.dropboxDone = true;
                await savePendingDeletes();
              }

              if (mounted) {
                setState(() {
                  dropboxStatus = ok ? 'DELETED' : 'PENDING';
                });
              }
            } else {
              if (mounted) {
                setState(() {
                  dropboxStatus = 'PENDING';
                });
              }
            }
          } catch (e) {
            debugPrint('DROPBOX ERROR: $e');
          }
        }

        if (item.completed) {
          pendingDeletes.removeWhere((entry) => entry.id == item.id);
          await savePendingDeletes();

          debugPrint('SYNC COMPLETE: $fileName');
        }
      }
    } catch (e) {
      debugPrint('QUEUE ERROR: $e');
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
      appBar: AppBar(title: const Text('Gallery Delete Monitor')),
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
