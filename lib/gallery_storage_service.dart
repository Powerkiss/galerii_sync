import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'gallery_service.dart';
import 'gallery_database_service.dart';

class GalleryStorageService {
  static const String knownKey = 'gallery_known_v1';
  static const String pendingKey = 'gallery_pending_v1';
  static const String detectedKey = 'gallery_background_detected_v1';

  // Loeb teadaolevate piltide registri.
  static Future<Map<String, PhotoInfo>> loadKnownFiles() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final text = prefs.getString(knownKey);

    if (text == null) {
      return <String, PhotoInfo>{};
    }

    final decoded = jsonDecode(text) as Map<String, dynamic>;

    return decoded.map(
      (id, value) => MapEntry(
        id,
        PhotoInfo.fromJson(Map<String, dynamic>.from(value as Map)),
      ),
    );
  }

  // Salvestab teadaolevate piltide registri.
  static Future<void> saveKnownFiles(Map<String, PhotoInfo> files) async {
    final prefs = await SharedPreferences.getInstance();

    final data = files.map((id, photo) => MapEntry(id, photo.toJson()));

    final saved = await prefs.setString(knownKey, jsonEncode(data));

    if (!saved) {
      throw StateError('Galerii registri salvestamine ebaõnnestus');
    }
  }

  // Loeb põhijärjekorra JSON-kujul.
  // PendingDelete mudelit ei tõsta veel main.dart failist välja.
  static Future<List<Map<String, dynamic>>> loadPendingDeletes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final text = prefs.getString(pendingKey);

    if (text == null) {
      return <Map<String, dynamic>>[];
    }

    final decoded = jsonDecode(text) as List<dynamic>;

    return decoded
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  // Salvestab põhijärjekorra
  static Future<void> savePendingDeletes(
    List<Map<String, dynamic>> items,
  ) async {
    // AJUTINE: kopeerime uued kirjed kõigepealt SQLite'i.
    // SQLite ei ole veel põhisalvestus.
    final imported = await GalleryDatabaseService.importPendingDeletes(items);

    print('SQLITE SHADOW IMPORT: $imported new items');

    // Säilitame olemasoleva SharedPreferencesi salvestamise.
    final prefs = await SharedPreferences.getInstance();

    final saved = await prefs.setString(pendingKey, jsonEncode(items));

    if (!saved) {
      throw StateError('Kustutamisjärjekorra salvestamine ebaõnnestus');
    }
  }

  static Future<bool> markCloudDeleted(
    String id, {
    required bool oneDrive,
  }) async {
    final items = await loadPendingDeletes();

    final index = items.indexWhere((item) => item['id'] == id);

    if (index == -1) {
      return false;
    }

    if (oneDrive) {
      items[index]['oneDriveDone'] = true;
    } else {
      items[index]['dropboxDone'] = true;
    }

    await savePendingDeletes(items);

    return true;
  }

  static Future<bool> removeCompletedDelete(String id) async {
    final items = await loadPendingDeletes();

    final index = items.indexWhere((item) => item['id'] == id);

    if (index == -1) {
      return false;
    }

    final item = items[index];

    // Kustutust ei eemaldata enne mõlema pilveteenuse õnnestumist.
    if (item['oneDriveDone'] != true || item['dropboxDone'] != true) {
      return false;
    }

    items.removeAt(index);

    await savePendingDeletes(items);

    return true;
  }

  // Loeb WorkManageri avastatud kustutused.
  static Future<Map<String, dynamic>> loadBackgroundDetected() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final text = prefs.getString(detectedKey);

    if (text == null) {
      return <String, dynamic>{};
    }

    return Map<String, dynamic>.from(jsonDecode(text) as Map);
  }

  // Salvestab WorkManageri avastatud kustutused.
  static Future<void> saveBackgroundDetected(
    Map<String, dynamic> detected,
  ) async {
    final prefs = await SharedPreferences.getInstance();

    final saved = await prefs.setString(detectedKey, jsonEncode(detected));

    if (!saved) {
      throw StateError('Taustaregistri salvestamine ebaõnnestus');
    }
  }

  static const String detectedPrefix = 'gallery_detected_item_v1_';

  static Future<void> saveDetectedItem(
    String id,
    Map<String, dynamic> data,
  ) async {
    final prefs = await SharedPreferences.getInstance();

    final key = '$detectedPrefix$id';

    final saved = await prefs.setString(key, jsonEncode(data));

    if (!saved) {
      throw StateError(
        'Taustal tuvastatud kustutuse salvestamine ebaõnnestus: $id',
      );
    }
  }

  static Future<Map<String, Map<String, dynamic>>> loadDetectedItems() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final result = <String, Map<String, dynamic>>{};

    for (final key in prefs.getKeys()) {
      if (!key.startsWith(detectedPrefix)) continue;

      final id = key.substring(detectedPrefix.length);
      final text = prefs.getString(key);

      if (id.isEmpty || text == null) continue;

      result[id] = Map<String, dynamic>.from(jsonDecode(text) as Map);
    }

    return result;
  }

  static Future<void> removeDetectedItem(String id) async {
    final prefs = await SharedPreferences.getInstance();

    final key = '$detectedPrefix$id';

    final removed = await prefs.remove(key);

    if (!removed) {
      throw StateError('Taustakirje eemaldamine ebaõnnestus: $id');
    }
  }
}
