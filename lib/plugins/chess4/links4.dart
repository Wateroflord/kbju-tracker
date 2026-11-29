import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../kbju_app.dart';
import '../shell.dart';
import 'analysis4.dart';
import 'online4.dart';
import 'rules.dart';
import 'tourn4.dart';

/// Ссылки «winterkbju://chess4?pos=…», «…?game=…», «…?tourn=…» — кнопки «Открыть в КБЖУ» в Winter Chat.
///
/// Android: ссылку ловит MainActivity и отдаёт через канал виджета (game/widget_service.dart).
/// Windows: КБЖУ сам регистрирует схему в реестре пользователя; если КБЖУ уже открыт,
/// второй запуск передаёт ссылку первому через локальный порт и закрывается.
class Links4 {
  static const scheme = 'winterkbju';
  static const _port = 47391;

  static String posLink(String code) => '$scheme://chess4?pos=${Uri.encodeComponent(code)}';
  static String gameLink(String id) => '$scheme://chess4?game=$id';

  static String? _find(List<String> args) {
    for (final a in args) {
      if (a.startsWith('$scheme:')) return a;
    }
    return null;
  }

  /// Windows: КБЖУ уже запущен — передать ссылку ему. true — передали, этот запуск можно закрыть.
  static Future<bool> forwardToRunning(List<String> args) async {
    if (!Platform.isWindows) return false;
    final link = _find(args);
    if (link == null) return false;
    try {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, _port, timeout: const Duration(milliseconds: 600));
      s.write('$link\n');
      await s.flush();
      await s.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Windows: зарегистрировать схему, слушать ссылки от следующих запусков, открыть ссылку из аргументов.
  static Future<void> startWindows(List<String> args) async {
    if (!Platform.isWindows) return;
    unawaited(_register());
    try {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, _port);
      server.listen((c) {
        c.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
          if (line.startsWith('$scheme:')) open(line.trim());
        });
      });
    } catch (_) {}
    final link = _find(args);
    if (link != null) {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      await open(link);
    }
  }

  static Future<void> _register() async {
    try {
      const key = r'HKCU\Software\Classes\winterkbju';
      final exe = Platform.resolvedExecutable;
      await Process.run('reg', ['add', key, '/ve', '/d', 'URL:Winter KBJU', '/f']);
      await Process.run('reg', ['add', key, '/v', 'URL Protocol', '/d', '', '/f']);
      await Process.run('reg', ['add', '$key\\shell\\open\\command', '/ve', '/d', '"$exe" "%1"', '/f']);
    } catch (_) {}
  }

  /// Открыть ссылку: позицию — в доске анализа, стол — в игре по сети.
  static Future<void> open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != scheme) return;
    final posCode = uri.queryParameters['pos'];
    final game = uri.queryParameters['game'];
    final tourn = uri.queryParameters['tourn'];
    Widget? page;
    if (posCode != null) {
      final p = Pos.fromCode(posCode);
      if (p != null) page = Chess4Analysis(start: p);
    } else if (game != null && game.isNotEmpty) {
      page = Online4Game(tableId: game);
    } else if (tourn != null && tourn.isNotEmpty) {
      page = Tourn4Screen(id: tourn);
    }
    if (page == null) return;
    await WinterShell.switchTo('kbju');
    NavigatorState? nav;
    for (var i = 0; i < 40 && (nav = kbjuNavKey.currentState) == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final target = page;
    nav?.push(MaterialPageRoute(builder: (_) => target));
  }
}
