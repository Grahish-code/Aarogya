import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/dates.dart';
import '../models/day_verdict.dart';
import '../models/food_item.dart';
import '../models/log_entry.dart';
import '../models/misc.dart';
import '../models/promise.dart';
import '../models/user_profile.dart';

/// Everything lives in one local SQLite file on the phone. Rows are stored as
/// JSON in a `data` column; only the columns we filter by are real columns.
class AppDatabase {
  Database? _db;

  Database get db {
    final d = _db;
    if (d == null) throw StateError('Database is not open yet');
    return d;
  }

  Future<void> open() async {
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dir, 'arogyacharya.db'),
      version: 2,
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
              'CREATE TABLE IF NOT EXISTS verdicts (day TEXT PRIMARY KEY, data TEXT NOT NULL)');
        }
      },
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE verdicts (day TEXT PRIMARY KEY, data TEXT NOT NULL)');
        await db.execute('CREATE TABLE kv (k TEXT PRIMARY KEY, v TEXT)');
        await db.execute(
            'CREATE TABLE logs (id TEXT PRIMARY KEY, ts INTEGER NOT NULL, data TEXT NOT NULL)');
        await db.execute('CREATE INDEX idx_logs_ts ON logs (ts)');
        await db.execute(
            'CREATE TABLE exercises (id TEXT PRIMARY KEY, ts INTEGER NOT NULL, data TEXT NOT NULL)');
        await db.execute('CREATE INDEX idx_ex_ts ON exercises (ts)');
        await db.execute('CREATE TABLE promises (id TEXT PRIMARY KEY, data TEXT NOT NULL)');
        await db.execute(
            'CREATE TABLE chat (id TEXT PRIMARY KEY, ts INTEGER NOT NULL, data TEXT NOT NULL)');
        await db.execute('CREATE TABLE steps (day TEXT PRIMARY KEY, data TEXT NOT NULL)');
        await db.execute('CREATE TABLE weights (day TEXT PRIMARY KEY, data TEXT NOT NULL)');
        await db.execute('CREATE TABLE custom_foods (id TEXT PRIMARY KEY, data TEXT NOT NULL)');
      },
    );
  }

  Map<String, dynamic> _decode(Object? data) =>
      jsonDecode(data as String) as Map<String, dynamic>;

  // ------------------------------------------------------------------- kv
  Future<String?> getKv(String key) async {
    final rows = await db.query('kv', where: 'k = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['v'] as String?;
  }

  Future<void> setKv(String key, String value) async {
    await db.insert('kv', {'k': key, 'v': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // -------------------------------------------------------------- profile
  Future<UserProfile?> getProfile() async {
    final s = await getKv('profile');
    if (s == null) return null;
    return UserProfile.fromJson(jsonDecode(s) as Map<String, dynamic>);
  }

  Future<void> saveProfile(UserProfile profile) =>
      setKv('profile', jsonEncode(profile.toJson()));

  // ----------------------------------------------------------------- logs
  Future<void> insertLog(LogEntry e) async {
    await db.insert(
        'logs', {'id': e.id, 'ts': e.time.millisecondsSinceEpoch, 'data': jsonEncode(e.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteLog(String id) async {
    await db.delete('logs', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<LogEntry>> logsBetween(DateTime from, DateTime to) async {
    final rows = await db.query('logs',
        where: 'ts >= ? AND ts < ?',
        whereArgs: [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
        orderBy: 'ts ASC');
    return rows.map((r) => LogEntry.fromJson(_decode(r['data']))).toList();
  }

  // ------------------------------------------------------------ exercises
  Future<void> insertExercise(ExerciseEntry e) async {
    await db.insert('exercises',
        {'id': e.id, 'ts': e.time.millisecondsSinceEpoch, 'data': jsonEncode(e.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteExercise(String id) async {
    await db.delete('exercises', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<ExerciseEntry>> exercisesBetween(DateTime from, DateTime to) async {
    final rows = await db.query('exercises',
        where: 'ts >= ? AND ts < ?',
        whereArgs: [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
        orderBy: 'ts ASC');
    return rows.map((r) => ExerciseEntry.fromJson(_decode(r['data']))).toList();
  }

  // ------------------------------------------------------------- promises
  Future<void> upsertPromise(Promise pr) async {
    await db.insert('promises', {'id': pr.id, 'data': jsonEncode(pr.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deletePromise(String id) async {
    await db.delete('promises', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Promise>> allPromises() async {
    final rows = await db.query('promises');
    final list = rows.map((r) => Promise.fromJson(_decode(r['data']))).toList();
    list.sort((a, b) => b.startDate.compareTo(a.startDate));
    return list;
  }

  // ----------------------------------------------------------------- chat
  Future<void> insertChat(ChatMessage m) async {
    await db.insert(
        'chat', {'id': m.id, 'ts': m.time.millisecondsSinceEpoch, 'data': jsonEncode(m.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Oldest first.
  Future<List<ChatMessage>> recentChat({int limit = 80}) async {
    final rows = await db.query('chat', orderBy: 'ts DESC', limit: limit);
    final list = rows.map((r) => ChatMessage.fromJson(_decode(r['data']))).toList();
    return list.reversed.toList();
  }

  Future<void> clearChat() async {
    await db.delete('chat');
  }

  // ---------------------------------------------------------------- steps
  Future<void> upsertSteps(StepDay s) async {
    await db.insert('steps', {'day': dayKey(s.day), 'data': jsonEncode(s.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Inclusive on both ends.
  Future<List<StepDay>> stepsBetween(DateTime from, DateTime to) async {
    final rows = await db.query('steps',
        where: 'day >= ? AND day <= ?',
        whereArgs: [dayKey(from), dayKey(to)],
        orderBy: 'day ASC');
    return rows.map((r) => StepDay.fromJson(_decode(r['data']))).toList();
  }

  // -------------------------------------------------------------- weights
  Future<void> upsertWeight(WeightEntry w) async {
    await db.insert('weights', {'day': dayKey(w.day), 'data': jsonEncode(w.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<WeightEntry>> allWeights() async {
    final rows = await db.query('weights', orderBy: 'day ASC');
    return rows.map((r) => WeightEntry.fromJson(_decode(r['data']))).toList();
  }

  // ------------------------------------------------------------- verdicts
  Future<void> upsertVerdict(DayVerdict v) async {
    await db.insert('verdicts', {'day': dayKey(v.day), 'data': jsonEncode(v.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<DayVerdict>> allVerdicts() async {
    final rows = await db.query('verdicts', orderBy: 'day ASC');
    return rows.map((r) => DayVerdict.fromJson(_decode(r['data']))).toList();
  }

  // ---------------------------------------------------------- custom foods
  Future<void> upsertCustomFood(FoodItem f) async {
    await db.insert('custom_foods', {'id': f.id, 'data': jsonEncode(f.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteCustomFood(String id) async {
    await db.delete('custom_foods', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<FoodItem>> customFoods() async {
    final rows = await db.query('custom_foods');
    return rows.map((r) => FoodItem.fromJson(_decode(r['data']))).toList();
  }

  // --------------------------------------------------------- export / wipe
  Future<Map<String, dynamic>> exportAll({String notes = ''}) async {
    final far = DateTime(2000);
    final future = DateTime(2100);
    return {
      'exportedAt': DateTime.now().toIso8601String(),
      'profile': (await getProfile())?.toJson(),
      'notes': notes,
      'logs': (await logsBetween(far, future)).map((e) => e.toJson()).toList(),
      'exercises': (await exercisesBetween(far, future)).map((e) => e.toJson()).toList(),
      'promises': (await allPromises()).map((e) => e.toJson()).toList(),
      'steps': (await stepsBetween(far, future)).map((e) => e.toJson()).toList(),
      'weights': (await allWeights()).map((e) => e.toJson()).toList(),
      'verdicts': (await allVerdicts()).map((e) => e.toJson()).toList(),
      'customFoods': (await customFoods()).map((e) => e.toJson()).toList(),
      'chat': (await recentChat(limit: 100000)).map((e) => e.toJson()).toList(),
    };
  }

  Future<void> wipe() async {
    for (final t in [
      'kv',
      'logs',
      'exercises',
      'promises',
      'chat',
      'steps',
      'weights',
      'verdicts',
      'custom_foods'
    ]) {
      await db.delete(t);
    }
  }
}
