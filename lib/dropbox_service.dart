import 'dart:convert';

import 'package:http/http.dart' as http;

import 'secrets.dart';

class DropboxService {
  static const accessToken = Secrets.dropboxToken;

  Future<String?> findFile(DateTime createDateTime) async {
    try {
      final dropboxFileName = buildDropboxNameFromDate(createDateTime);

      print("DROPBOX SEARCH:");
      print(dropboxFileName);

      final response = await http.post(
        Uri.parse('https://api.dropboxapi.com/2/files/search_v2'),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'query': dropboxFileName}),
      );

      print("DROPBOX STATUS: ${response.statusCode}");
      print(response.body);

      final data = jsonDecode(response.body);

      final matches = data["matches"];

      if (matches == null || matches.isEmpty) {
        return null;
      }

      final path = matches[0]["metadata"]["metadata"]["path_display"];

      print("DROPBOX PATH:");
      print(path);

      return path;
    } catch (e) {
      print("DROPBOX ERROR:");
      print(e);

      return null;
    }
  }

  String buildDropboxNameFromDate(DateTime dt) {
    return "${dt.year.toString().padLeft(4, '0')}-"
        "${dt.month.toString().padLeft(2, '0')}-"
        "${dt.day.toString().padLeft(2, '0')} "
        "${dt.hour.toString().padLeft(2, '0')}."
        "${dt.minute.toString().padLeft(2, '0')}."
        "${dt.second.toString().padLeft(2, '0')}.jpg";
  }

  //   String convertToDropboxFileName(String galleryFileName) {
  //     // eemaldame laiendi
  //     final dotIndex = galleryFileName.lastIndexOf('.');
  //     final extension = dotIndex >= 0 ? galleryFileName.substring(dotIndex) : '';

  //     final baseName = dotIndex >= 0
  //         ? galleryFileName.substring(0, dotIndex)
  //         : galleryFileName;

  //     // Screenshot_20261215_012218
  //     final screenshotMatch = RegExp(
  //       r'^Screenshot_(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})$',
  //     ).firstMatch(baseName);

  //     if (screenshotMatch != null) {
  //       return '${screenshotMatch.group(1)}-'
  //           '${screenshotMatch.group(2)}-'
  //           '${screenshotMatch.group(3)} '
  //           '${screenshotMatch.group(4)}.'
  //           '${screenshotMatch.group(5)}.'
  //           '${screenshotMatch.group(6)}'
  //           '$extension';
  //     }

  //     // 20261215_005932
  //     final normalMatch = RegExp(r'^(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})$')
  //         .firstMatch(baseName);

  //     if (normalMatch != null) {
  //       return '${normalMatch.group(1)}-'
  //           '${normalMatch.group(2)}-'
  //           '${normalMatch.group(3)} '
  //           '${normalMatch.group(4)}.'
  //           '${normalMatch.group(5)}.'
  //           '${normalMatch.group(6)}'
  //           '$extension';
  //     }

  //     // 20261215_005932(1)
  //     final duplicateMatch = RegExp(
  //       r'^(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})\((\d+)\)$',
  //     ).firstMatch(baseName);

  //     if (duplicateMatch != null) {
  //       return '${duplicateMatch.group(1)}-'
  //           '${duplicateMatch.group(2)}-'
  //           '${duplicateMatch.group(3)} '
  //           '${duplicateMatch.group(4)}.'
  //           '${duplicateMatch.group(5)}.'
  //           '${duplicateMatch.group(6)}-'
  //           '${duplicateMatch.group(7)}'
  //           '$extension';
  //     }

  //     return galleryFileName;
  //   }

  Future<bool> deleteFile(String path) async {
    final response = await http.post(
      Uri.parse('https://api.dropboxapi.com/2/files/delete_v2'),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'path': path}),
    );

    print("DROPBOX DELETE STATUS: ${response.statusCode}");

    return response.statusCode == 200;
  }
}
