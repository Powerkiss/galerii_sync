import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'gallery_service.dart';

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

  // Salvestab põhijärjekorra JSON-kujul.
  static Future<void> savePendingDeletes(
    List<Map<String, dynamic>> items,
  ) async {
    final prefs = await SharedPreferences.getInstance();

    final saved = await prefs.setString(pendingKey, jsonEncode(items));

    if (!saved) {
      throw StateError('Kustutamisjärjekorra salvestamine ebaõnnestus');
    }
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
}
