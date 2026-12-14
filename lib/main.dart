import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import 'onedrive_service.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(home: MonitorPage());
  }
}

class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key});

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  final msal = MsalService();

  Map<String, String> knownFiles = {};

  String lastDeletedFile = "Mitte ühtegi kustutust";
  String oneDriveStatus = "Pole veel kontrollitud";

  @override
  void initState() {
    super.initState();
    initMonitor();
  }

  Future<void> initMonitor() async {
    final permission = await PhotoManager.requestPermissionExtend();

    if (!permission.hasAccess) {
      return;
    }

    // print("MSAL INIT");
    await msal.init();

    // print("MSAL LOGIN");
    await msal.login();

    await scanPhotos();

    PhotoManager.addChangeCallback((_) async {
      await scanPhotos();
    });

    PhotoManager.startChangeNotify();
  }

  Future<void> scanPhotos() async {
    final albums = await PhotoManager.getAssetPathList(type: RequestType.image);

    if (albums.isEmpty) {
      return;
    }

    final recentAlbum = albums.firstWhere(
      (a) => a.name == "Recent",
      orElse: () => albums.first,
    );

    final photos = await recentAlbum.getAssetListPaged(page: 0, size: 5000);

    final currentFiles = <String, String>{};

    for (final photo in photos) {
      currentFiles[photo.id] = photo.title ?? "unknown";
    }

    for (final oldId in knownFiles.keys) {
      if (!currentFiles.containsKey(oldId)) {
        final deletedFile = knownFiles[oldId] ?? "unknown";

        print("DELETED: $deletedFile");

        Future.delayed(const Duration(seconds: 1), () async {
          // print("START ONEDRIVE CHECK");

          final fileId = await msal.findFileId(deletedFile);

          if (fileId != null) {
            final ok = await msal.deleteFile(fileId);

            setState(() {
              lastDeletedFile = deletedFile;

              oneDriveStatus = ok
                  ? "$deletedFile : DELETED"
                  : "$deletedFile : DELETE FAILED";
            });

            print("DELETE RESULT: $ok");
          } else {
            setState(() {
              lastDeletedFile = deletedFile;

              oneDriveStatus = "$deletedFile : NOT FOUND";
            });
          }
        });
      }
    }

    knownFiles = currentFiles;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Gallery Delete Monitor")),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                "Viimati kustutatud fail",
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),

              // const SizedBox(height: 30),

              // Text(
              //   lastDeletedFile,
              //   textAlign: TextAlign.center,
              //   style: const TextStyle(fontSize: 20),
              // ),
              const SizedBox(height: 20),

              Text(
                "OneDrive: $oneDriveStatus",
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
