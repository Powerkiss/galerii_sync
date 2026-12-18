import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_service.dart';

class DropboxService {
  // Dropboxi failinimi galerii salvestatud pildiaja järgi.
  String buildDropboxNameFromDate(DateTime dt) {
    return "${dt.year.toString().padLeft(4, '0')}-"
        "${dt.month.toString().padLeft(2, '0')}-"
        "${dt.day.toString().padLeft(2, '0')} "
        "${dt.hour.toString().padLeft(2, '0')}."
        "${dt.minute.toString().padLeft(2, '0')}."
        "${dt.second.toString().padLeft(2, '0')}.jpg";
  }

  // Otsib Dropboxist faili ja tagastab selle tee.
  Future<String?> findFile(DateTime createDateTime) async {
    final fileName = buildDropboxNameFromDate(createDateTime);
    final path = '/Camera Uploads/$fileName';

    print("DROPBOX CHECK: $path");

    try {
      final token = await AuthService.getValidDropboxToken();

      if (token == null) {
        print("DROPBOX AUTH ERROR: token puudub");
        return null;
      }

      final response = await http.post(
        Uri.parse('https://api.dropboxapi.com/2/files/get_metadata'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'path': path}),
      );

      print("DROPBOX STATUS: ${response.statusCode}");

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        if (data['.tag'] == 'file' && data['name'] == fileName) {
          final actualPath = data['path_display'] as String?;

          if (actualPath != null &&
              actualPath.toLowerCase() == path.toLowerCase()) {
            print("DROPBOX FOUND: $actualPath");
            return actualPath;
          }
        }

        print("DROPBOX METADATA MISMATCH");
        return null;
      }

      if (response.statusCode == 409) {
        print("DROPBOX PATH ERROR: ${response.body}");
        return null;
      }

      print("DROPBOX API ERROR: ${response.body}");
      return null;
    } catch (e) {
      print("DROPBOX NETWORK ERROR: $e");
      return null;
    }
  }

  // Kustutab eelnevalt leitud Dropboxi faili.
  Future<bool> deleteFile(String path) async {
    // Turvakontroll: kustutame ainult Camera Uploads kaustast.
    if (!path.toLowerCase().startsWith('/camera uploads/')) {
      print("DROPBOX DELETE BLOCKED: invalid path");
      return false;
    }

    try {
      final token = await AuthService.getValidDropboxToken();

      if (token == null) {
        print("DROPBOX DELETE ERROR: token puudub");
        return false;
      }

      final response = await http.post(
        Uri.parse('https://api.dropboxapi.com/2/files/delete_v2'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'path': path}),
      );

      print("DROPBOX DELETE STATUS: ${response.statusCode}");

      if (response.statusCode != 200) {
        print("DROPBOX DELETE ERROR: ${response.body}");
        return false;
      }

      return true;
    } catch (e) {
      print("DROPBOX DELETE ERROR: $e");
      return false;
    }
  }
}
