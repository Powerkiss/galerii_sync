import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import 'onedrive_service.dart';
import 'dropbox_service.dart';
<<<<<<< HEAD
=======
import 'auth_service.dart';
>>>>>>> wip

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

class PhotoInfo {
  final String fileName;
  final DateTime createDateTime;

  const PhotoInfo({required this.fileName, required this.createDateTime});
}

class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key});

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  final dropbox = DropboxService();
  final msal = MsalService();

  Map<String, PhotoInfo> knownFiles = {};

  String lastDeletedFile = "Mitte ühtegi kustutust";
  String oneDriveStatus = "Pole veel kontrollitud";

  @override
  void initState() {
    super.initState();
    initMonitor();
  }

  Future<void> initMonitor() async {
    // await AuthService.loginDropbox(); // ajutine katsetus, kustutada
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
    final filter = FilterOptionGroup(
      orders: [
        const OrderOption(
          type: OrderOptionType.createDate,
          asc: false, // false = kõige uuemad kõige ees
        ),
      ],
    );
    final albums = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      filterOption: filter,
    );

    if (albums.isEmpty) {
      return;
    }

    final recentAlbum = albums.firstWhere(
      (a) => a.name == "Recent",
      orElse: () => albums.first,
    );

    final photos = await recentAlbum.getAssetListPaged(page: 0, size: 5000);

    final currentFiles = <String, PhotoInfo>{};

    for (final photo in photos) {
      currentFiles[photo.id] = PhotoInfo(
        fileName: photo.title ?? "unknown",
        createDateTime: photo.createDateTime,
      );
    }

    for (final oldId in knownFiles.keys) {
      if (!currentFiles.containsKey(oldId)) {
        final deletedInfo = knownFiles[oldId];

        if (deletedInfo == null) {
          continue;
        }

        final deletedFile = deletedInfo.fileName;

        print("DELETED: $deletedFile");

        Future.delayed(const Duration(seconds: 1), () async {
          // print("START ONEDRIVE CHECK");

          // final dropboxName = dropbox.buildDropboxNameFromDate(
          //   deletedInfo.createDateTime,
          // );

          // print("DROPBOX SEARCH:");
          // print(dropboxName);

          final fileId = await msal.findFileId(deletedFile);
          final dropboxResult = await dropbox.findFile(
            deletedInfo.createDateTime,
          );

          if (dropboxResult != null) {
            final ok = await dropbox.deleteFile(dropboxResult);

            print("DROPBOX DELETE RESULT: $ok");
          }

          print("DROPBOX RESULT:");
          print(dropboxResult);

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
<<<<<<< HEAD
      appBar: AppBar(title: const Text("Gallery Delete Monitor v7")),
=======
      appBar: AppBar(title: const Text("Gallery Delete Monitor v8")),

      // Dropboxi sisselogimise nupp
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          debugPrint('DROPBOX BUTTON PRESSED');

          final success = await AuthService.loginDropbox();

          if (!mounted) return;

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                success
                    ? 'Dropbox ühendatud!'
                    : 'Dropboxi ühendamine ebaõnnestus',
              ),
            ),
          );
        },
        icon: const Icon(Icons.login),
        label: const Text('Dropbox login'),
      ),

>>>>>>> wip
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
