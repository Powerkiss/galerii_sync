import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

const backgroundTestTask = 'backgroundTest';
const backgroundPeriodicTask = 'backgroundPeriodicTest';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();

    try {
      print('BACKGROUND TASK STARTED: $task');

      final now = DateTime.now();
      final timestamp = now.toIso8601String();

      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setString('background_last_run', timestamp);

      print('BACKGROUND TIMESTAMP: $timestamp');
      print('BACKGROUND TIMESTAMP SAVED: $saved');

      if (!saved) return false;

      if (task == backgroundPeriodicTask) {
        try {
          final notifications = FlutterLocalNotificationsPlugin();

          await notifications.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('@mipmap/ic_launcher'),
            ),
          );

          final formatted =
              '${now.day.toString().padLeft(2, '0')}.'
              '${now.month.toString().padLeft(2, '0')}.'
              '${now.year} '
              '${now.hour.toString().padLeft(2, '0')}:'
              '${now.minute.toString().padLeft(2, '0')}:'
              '${now.second.toString().padLeft(2, '0')}';

          await notifications.show(
            id: now.millisecondsSinceEpoch.remainder(2147483647),
            title: 'Gallery Delete Monitor',
            body: 'Taustatöö käivitus: $formatted',
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails(
                'background_test_channel',
                'Taustatöö test',
                channelDescription: 'WorkManageri käivitumise teavitused',
                importance: Importance.high,
                priority: Priority.high,
              ),
            ),
          );

          print('BACKGROUND NOTIFICATION SENT: $formatted');
        } catch (e) {
          print('BACKGROUND NOTIFICATION ERROR: $e');
        }
      }

      return true;
    } catch (e) {
      print('BACKGROUND TASK ERROR: $e');
      return false;
    }
  });
}
