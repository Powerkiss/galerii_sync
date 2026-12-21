import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:msal_auth/msal_auth.dart';

class MsalService {
  static const clientId = '081f4e19-3d1a-43b1-85f2-988ce0be8e77';

  static const redirectUri =
      'msauth://com.example.galerii_sync/v8shrBuKHJRgklakvlkvLxW03j4%3D';

  SingleAccountPca? pca;

  AuthenticationResult? currentToken;

  Future<void> init() async {
    pca = await SingleAccountPca.create(
      clientId: clientId,
      androidConfig: AndroidConfig(
        configFilePath: 'assets/msal_config.json',
        redirectUri: redirectUri,
      ),
    );
  }

  // Ainult vaikne autentimine taustatöö jaoks.
  // Ei ava interaktiivset sisselogimist.
  Future<bool> loginSilentOnly() async {
    const scopes = [
      'https://graph.microsoft.com/User.Read',
      'https://graph.microsoft.com/Files.ReadWrite',
    ];

    if (pca == null) {
      print('MSAL BACKGROUND ERROR: init() puudub');
      return false;
    }

    try {
      final result = await pca!.acquireTokenSilent(scopes: scopes);

      currentToken = result;

      print('MSAL BACKGROUND SILENT LOGIN OK');
      return true;
    } catch (e) {
      print('MSAL BACKGROUND SILENT LOGIN FAILED: $e');
      return false;
    }
  }

  Future<AuthenticationResult?> login() async {
    const scopes = [
      'https://graph.microsoft.com/User.Read',
      'https://graph.microsoft.com/Files.ReadWrite',
    ];

    if (pca == null) {
      print("MSAL ERROR: init() pole käivitatud");
      return null;
    }

    try {
      // Proovime kõigepealt olemasolevat kontot.
      final result = await pca!.acquireTokenSilent(scopes: scopes);

      currentToken = result;
      print("MSAL SILENT LOGIN OK");
      return result;
    } catch (e) {
      print("MSAL SILENT LOGIN FAILED: $e");
    }

    try {
      // Ainult vajadusel küsime kasutajalt sisselogimist.
      final result = await pca!.acquireToken(scopes: scopes);

      currentToken = result;
      print("MSAL INTERACTIVE LOGIN OK");
      return result;
    } catch (e) {
      print("MSAL LOGIN ERROR: $e");
      return null;
    }
  }

  Future<String?> findFileId(String fileName) async {
    if (currentToken == null) {
      return null;
    }

    // Samsung Gallery callbackist käivitamisel
    // tundus väike viivitus vajalik.
    await Future.delayed(const Duration(seconds: 3));

    try {
      final response = await http.get(
        Uri.parse(
          'https://graph.microsoft.com/v1.0/'
          'me/drive/root:/Pildid/Camera Roll/$fileName',
        ),
        headers: {'Authorization': 'Bearer ${currentToken!.accessToken}'},
      );

      if (response.statusCode != 200) {
        return null;
      }

      final json = jsonDecode(response.body);

      return json["id"];
    } catch (e) {
      print("NETWORK ERROR:");
      print(e);
      return null;
    }
  }

  Future<bool> deleteFile(String fileId) async {
    if (currentToken == null) {
      return false;
    }

    final response = await http.delete(
      Uri.parse('https://graph.microsoft.com/v1.0/me/drive/items/$fileId'),
      headers: {'Authorization': 'Bearer ${currentToken!.accessToken}'},
    );

    return response.statusCode == 204;
  }
}
