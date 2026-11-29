import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'arc/arc_service.dart';
import 'store.dart';

/// Резервная копия КБЖУ Трекера и всех плагинов на свой сервер Winter Chat (видна только тебе).
/// Вход — тот же, что для Winter Arc. Сервер хранит 5 последних копий.
class CloudBackup {
  static const app = 'kbju';
  static const _lastKey = 'cloud_backup_last';
  static const _autoKey = 'cloud_backup_auto';
  static const maxFile = 4 << 20; // файлы плагинов больше 4 МБ (музыка, фото) не берём

  static ArcService get _arc => ArcService.I;
  static bool get available => _arc.connected && _arc.userId.isNotEmpty;

  /// Копия одним JSON: данные КБЖУ и текстовые файлы плагинов.
  static String bundle(String kbjuJson, Map<String, String> pluginFiles) =>
      jsonEncode({'v': 1, 'app': app, 'at': DateTime.now().toIso8601String(), 'kbju': kbjuJson, 'files': pluginFiles});

  /// Разобрать копию: (данные КБЖУ, файлы плагинов). null — не наша копия.
  static (String, Map<String, String>)? unbundle(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map || j['app'] != app || j['kbju'] is! String) return null;
      final files = <String, String>{};
      final f = j['files'];
      if (f is Map) {
        f.forEach((k, v) {
          final key = '$k';
          // Только пути внутри папки плагинов, без «..».
          if (v is String && !key.contains('..') && !key.startsWith('/') && !key.contains(':')) files[key] = v;
        });
      }
      return (j['kbju'] as String, files);
    } catch (_) {
      return null;
    }
  }

  static Future<Directory> _pluginsRoot() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}${Platform.pathSeparator}plugins');
  }

  static Future<Map<String, String>> _readPluginFiles() async {
    final root = await _pluginsRoot();
    final out = <String, String>{};
    if (!await root.exists()) return out;
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final name = e.path.toLowerCase();
      if (!(name.endsWith('.json') || name.endsWith('.txt'))) continue;
      if (await e.length() > maxFile) continue;
      final rel = e.path.substring(root.path.length + 1).replaceAll('\\', '/');
      try {
        out[rel] = await e.readAsString();
      } catch (_) {}
    }
    return out;
  }

  static Future<void> _writePluginFiles(Map<String, String> files) async {
    final root = await _pluginsRoot();
    for (final e in files.entries) {
      final f = File('${root.path}${Platform.pathSeparator}${e.key.replaceAll('/', Platform.pathSeparator)}');
      await f.parent.create(recursive: true);
      await f.writeAsString(e.value, flush: true);
    }
  }

  static Map<String, String> get _auth => {'Authorization': _arc.token};

  /// Сохранить копию на сервер. null — успех, иначе текст ошибки.
  static Future<String?> upload(AppStore s, {String note = ''}) async {
    if (!available) return 'Сначала войди в Winter Arc (логин Winter Chat)';
    try {
      final data = gzip.encode(utf8.encode(bundle(s.exportJson(), await _readPluginFiles())));
      final req = http.MultipartRequest('POST', Uri.parse('${_arc.server}/api/collections/user_backups/records'))
        ..headers.addAll(_auth)
        ..fields['owner'] = _arc.userId
        ..fields['app'] = app
        ..fields['note'] = note.isEmpty ? (Platform.isWindows ? 'ПК' : 'Телефон') : note
        ..fields['size'] = '${data.length}'
        ..files.add(http.MultipartFile.fromBytes('file', data, filename: 'kbju_backup.json.gz'));
      final res = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 60)));
      if (res.statusCode == 404) return 'Обнови Winter Chat Server через Winter Hub — в старом нет копий';
      if (res.statusCode == 401 || res.statusCode == 403) return 'Вход устарел — войди в Winter Arc заново';
      if (res.statusCode != 200) return 'Сервер ответил ${res.statusCode}';
      final p = await SharedPreferences.getInstance();
      await p.setInt(_lastKey, DateTime.now().millisecondsSinceEpoch);
      return null;
    } catch (e) {
      return 'Не получилось: $e';
    }
  }

  /// Копии на сервере: (id, когда, размер в байтах, откуда).
  static Future<List<(String, DateTime, int, String)>> list() async {
    final r = await http.get(
      Uri.parse('${_arc.server}/api/collections/user_backups/records')
          .replace(queryParameters: {'filter': "app = '$app'", 'sort': '-created', 'perPage': '20'}),
      headers: _auth,
    ).timeout(const Duration(seconds: 15));
    if (r.statusCode == 404) throw 'Обнови Winter Chat Server через Winter Hub — в старом нет копий';
    if (r.statusCode != 200) throw 'Сервер ответил ${r.statusCode}';
    final items = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['items'] as List? ?? [];
    return [
      for (final it in items.whereType<Map>())
        ('${it['id']}', DateTime.tryParse('${it['created']}'.replaceFirst(' ', 'T'))?.toLocal() ?? DateTime.now(),
            (it['size'] as num?)?.toInt() ?? 0, '${it['note'] ?? ''}'),
    ];
  }

  /// Восстановить копию. null — успех.
  static Future<String?> restore(AppStore s, String id) async {
    try {
      final rec = await http.get(Uri.parse('${_arc.server}/api/collections/user_backups/records/$id'), headers: _auth);
      if (rec.statusCode != 200) return 'Копия не найдена';
      final file = '${(jsonDecode(rec.body) as Map)['file']}';
      final tok = await http.post(Uri.parse('${_arc.server}/api/files/token'), headers: _auth);
      final token = '${(jsonDecode(tok.body) as Map)['token'] ?? ''}';
      final res = await http.get(Uri.parse('${_arc.server}/api/files/user_backups/$id/$file?token=$token')).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) return 'Не скачалась копия (${res.statusCode})';
      final text = utf8.decode(gzip.decode(res.bodyBytes), allowMalformed: true);
      final parts = unbundle(text);
      if (parts == null) return 'Это не копия КБЖУ Трекера';
      final err = s.importJson(parts.$1);
      if (err != null) return err;
      await _writePluginFiles(parts.$2);
      return null;
    } catch (e) {
      return 'Не получилось: $e';
    }
  }

  static Future<bool> get auto async => (await SharedPreferences.getInstance()).getBool(_autoKey) ?? true;
  static Future<void> setAuto(bool v) async => (await SharedPreferences.getInstance()).setBool(_autoKey, v);

  static Future<DateTime?> get last async {
    final ms = (await SharedPreferences.getInstance()).getInt(_lastKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Раз в сутки — сама (при запуске приложения), если вошёл в Winter Arc.
  static Future<void> autoIfDue(AppStore s) async {
    if (!available || !await auto) return;
    final l = await last;
    if (l != null && DateTime.now().difference(l).inHours < 24) return;
    await upload(s, note: 'автокопия');
  }
}
