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
      version: 3,

      onCreate: (db, version) async {
        await db.execute('''
      CREATE TABLE pending_deletes (
        id TEXT PRIMARY KEY,
        file_name TEXT NOT NULL,
        create_date_time TEXT NOT NULL,

        one_drive_done INTEGER NOT NULL DEFAULT 0,
        dropbox_done INTEGER NOT NULL DEFAULT 0,

        one_drive_status TEXT NOT NULL DEFAULT 'pending',
        dropbox_status TEXT NOT NULL DEFAULT 'pending',

        detected_at TEXT,
        last_checked_at TEXT,
        next_check_at TEXT,

        one_drive_attempts INTEGER NOT NULL DEFAULT 0,
        dropbox_attempts INTEGER NOT NULL DEFAULT 0,

        one_drive_last_checked_at TEXT,
        one_drive_next_check_at TEXT,

        dropbox_last_checked_at TEXT,
        dropbox_next_check_at TEXT
      )
    ''');
      },

      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('''
        ALTER TABLE pending_deletes
        ADD COLUMN one_drive_status TEXT NOT NULL DEFAULT 'pending'
      ''');

          await db.execute('''
        ALTER TABLE pending_deletes
        ADD COLUMN dropbox_status TEXT NOT NULL DEFAULT 'pending'
      ''');

          await db.execute('''
        ALTER TABLE pending_deletes
        ADD COLUMN detected_at TEXT
      ''');

          await db.execute('''
        ALTER TABLE pending_deletes
        ADD COLUMN last_checked_at TEXT
      ''');

          await db.execute('''
        ALTER TABLE pending_deletes
        ADD COLUMN next_check_at TEXT
      ''');

          await db.execute('''
        ALTER TABLE pending_deletes
        ADD COLUMN one_drive_attempts INTEGER NOT NULL DEFAULT 0
      ''');

          await db.execute('''
        ALTER TABLE pending_deletes
        ADD COLUMN dropbox_attempts INTEGER NOT NULL DEFAULT 0
      ''');
        }
        if (oldVersion < 3) {
          await db.execute('''
            ALTER TABLE pending_deletes
            ADD COLUMN one_drive_last_checked_at TEXT
          ''');

          await db.execute('''
            ALTER TABLE pending_deletes
            ADD COLUMN one_drive_next_check_at TEXT
          ''');

          await db.execute('''
            ALTER TABLE pending_deletes
            ADD COLUMN dropbox_last_checked_at TEXT
          ''');

          await db.execute('''
            ALTER TABLE pending_deletes
            ADD COLUMN dropbox_next_check_at TEXT
          ''');
        }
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

  static Future<List<Map<String, dynamic>>> loadPendingDeletesAsJson() async {
    final rows = await loadPendingDeletes();

    return rows.map((row) {
      return <String, dynamic>{
        'id': row['id'],
        'photo': {
          'fileName': row['file_name'],
          'createDateTime': row['create_date_time'],
        },
        'oneDriveDone': row['one_drive_done'] == 1,
        'dropboxDone': row['dropbox_done'] == 1,
      };
    }).toList();
  }

  static Future<void> clearPendingDeletes() async {
    final db = await getDatabase();

    await db.delete('pending_deletes');

    print('SQLITE QUEUE CLEARED');
  }

  static Future<bool> addPendingDelete({
    required String id,
    required String fileName,
    required DateTime createDateTime,
  }) async {
    final db = await getDatabase();

    final result = await db.insert('pending_deletes', {
      'id': id,
      'file_name': fileName,
      'create_date_time': createDateTime.toIso8601String(),
      'one_drive_done': 0,
      'dropbox_done': 0,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);

    return result > 0;
  }

  static Future<bool> updateCloudCheck({
    required String id,
    required bool oneDrive,
    required String status,
    required DateTime nextCheckAt,
  }) async {
    const allowedStatuses = {
      'pending',
      'not_found',
      'deleted',
      'failed',
      'expired',
    };

    if (!allowedStatuses.contains(status)) {
      throw ArgumentError('Invalid cloud status: $status');
    }

    final db = await getDatabase();

    final statusColumn = oneDrive ? 'one_drive_status' : 'dropbox_status';

    final attemptsColumn = oneDrive ? 'one_drive_attempts' : 'dropbox_attempts';
    final lastCheckedColumn = oneDrive
        ? 'one_drive_last_checked_at'
        : 'dropbox_last_checked_at';

    final nextCheckColumn = oneDrive
        ? 'one_drive_next_check_at'
        : 'dropbox_next_check_at';

    final now = DateTime.now().toUtc().toIso8601String();

    final updated = await db.rawUpdate(
      '''
    UPDATE pending_deletes
    SET
      $statusColumn = ?,
      $attemptsColumn = $attemptsColumn + 1,
      $lastCheckedColumn = ?,
      $nextCheckColumn = ?
    WHERE id = ?
    ''',
      [status, now, nextCheckAt.toUtc().toIso8601String(), id],
    );

    return updated == 1;
  }

  static Future<bool> markCloudDeleted(
    String id, {
    required bool oneDrive,
  }) async {
    final db = await getDatabase();

    final updated = await db.update(
      'pending_deletes',
      {oneDrive ? 'one_drive_done' : 'dropbox_done': 1},
      where: 'id = ?',
      whereArgs: [id],
    );

    return updated == 1;
  }

  static Future<bool> removeCompletedDelete(String id) async {
    final db = await getDatabase();

    final deleted = await db.delete(
      'pending_deletes',
      where: '''
      id = ?
      AND one_drive_done = 1
      AND dropbox_done = 1
    ''',
      whereArgs: [id],
    );

    return deleted == 1;
  }

  static Future<void> checkDatabaseVersion() async {
    final db = await getDatabase();

    final version = await db.getVersion();

    final columns = await db.rawQuery('PRAGMA table_info(pending_deletes)');

    print('SQLITE DATABASE VERSION: $version');

    for (final column in columns) {
      print('SQLITE COLUMN: ${column['name']}');
    }
  }
}
