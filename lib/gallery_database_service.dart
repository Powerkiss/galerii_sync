import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class GalleryDatabaseService {
  static Database? _database;

  static Future<Database> getDatabase() async {
    if (_database != null) {
      return _database!;
    }

    final databasePath = await getDatabasesPath();

    final path = join(databasePath, 'gallery_sync.db');

    _database = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE pending_deletes (
            id TEXT PRIMARY KEY,
            file_name TEXT NOT NULL,
            create_date_time TEXT NOT NULL,
            one_drive_done INTEGER NOT NULL DEFAULT 0,
            dropbox_done INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
    );

    return _database!;
  }

  static Future<int> getPendingCount() async {
    final db = await getDatabase();

    final result = await db.rawQuery(
      'SELECT COUNT(*) AS count FROM pending_deletes',
    );

    return Sqflite.firstIntValue(result) ?? 0;
  }

  static Future<int> importPendingDeletes(
    List<Map<String, dynamic>> items,
  ) async {
    final db = await getDatabase();

    return db.transaction((txn) async {
      int imported = 0;

      for (final item in items) {
        final photo = Map<String, dynamic>.from(item['photo'] as Map);

        final result = await txn.insert('pending_deletes', {
          'id': item['id'],
          'file_name': photo['fileName'],
          'create_date_time': photo['createDateTime'],
          'one_drive_done': item['oneDriveDone'] == true ? 1 : 0,
          'dropbox_done': item['dropboxDone'] == true ? 1 : 0,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);

        if (result > 0) {
          imported++;
        }
      }

      return imported;
    });
  }

  static Future<List<Map<String, dynamic>>> loadPendingDeletes() async {
    final db = await getDatabase();

    return db.query('pending_deletes', orderBy: 'id ASC');
  }

  static Future<void> clearPendingDeletes() async {
    final db = await getDatabase();

    await db.delete('pending_deletes');

    print('SQLITE QUEUE CLEARED');
  }
}
