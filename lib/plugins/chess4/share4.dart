import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../arc/arc_service.dart';
import '../common/ui.dart';
import 'board4.dart';
import 'rules.dart';

// ---------------- Отправить в Winter Chat ----------------

class ChatTarget4 {
  const ChatTarget4(this.id, this.title, this.group);
  final String id, title;
  final bool group;
}

/// Сообщения в Winter Chat от имени вошедшего в Winter Arc (тот же логин).
class ChatShare4 {
  static ArcService get _arc => ArcService.I;
  static bool get connected => _arc.connected;

  static Future<List<ChatTarget4>> chats() async {
    final q = Uri.parse('${_arc.server}/api/collections/chats/records').replace(queryParameters: {
      'sort': '-last_at',
      'perPage': '80',
      'expand': 'members',
    });
    final r = await http.get(q, headers: {'Authorization': _arc.token}).timeout(const Duration(seconds: 15));
    if (r.statusCode == 401) throw 'Вход устарел — войди заново в Winter Arc';
    if (r.statusCode != 200) throw 'Не удалось загрузить чаты (${r.statusCode})';
    final items = ((jsonDecode(utf8.decode(r.bodyBytes)) as Map)['items'] as List).cast<Map>();
    final out = <ChatTarget4>[];
    for (final c in items) {
      if ('${c['kind'] ?? ''}' == 'voice') continue; // голосовые комнаты
      final group = c['is_group'] == true;
      var title = '${c['name'] ?? ''}'.trim();
      if (!group) {
        final members = ((c['expand'] as Map?)?['members'] as List?)?.cast<Map>() ?? const [];
        for (final m in members) {
          if ('${m['id']}' == _arc.userId) continue;
          final n = '${m['name'] ?? ''}'.trim();
          title = n.isNotEmpty ? n : '${m['username'] ?? ''}';
        }
      } else if ('${c['parent'] ?? ''}'.isNotEmpty) {
        title = '# $title';
      }
      if (title.isEmpty) title = 'Чат';
      out.add(ChatTarget4('${c['id']}', title, group));
    }
    return out;
  }

  static Future<void> send(String chatId, {String text = '', String? filePath}) async {
    final req = http.MultipartRequest('POST', Uri.parse('${_arc.server}/api/collections/messages/records'))
      ..headers['Authorization'] = _arc.token
      ..fields['chat'] = chatId
      ..fields['text'] = text;
    if (filePath != null) req.files.add(await http.MultipartFile.fromPath('files', filePath));
    final r = await req.send().timeout(const Duration(seconds: 60));
    if (r.statusCode != 200) throw 'Winter Chat не принял сообщение (${r.statusCode})';
  }
}

/// Выбрать чат и отправить туда текст и/или файл.
Future<void> shareToChat(BuildContext context, {String text = '', String? filePath}) async {
  if (!ChatShare4.connected) {
    toast(context, 'Войди в Winter Arc в КБЖУ тем же логином, что в Winter Chat');
    return;
  }
  List<ChatTarget4> chats;
  try {
    chats = await ChatShare4.chats();
  } catch (e) {
    if (context.mounted) toast(context, '$e');
    return;
  }
  if (!context.mounted) return;
  final pick = await showModalBottomSheet<ChatTarget4>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.7),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
          const Padding(padding: EdgeInsets.fromLTRB(4, 4, 4, 8), child: Text('Отправить в Winter Chat', style: W.h2)),
          if (chats.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Чатов пока нет', style: W.small)),
          for (final ch in chats)
            ListTile(
              leading: Icon(ch.group ? Icons.groups_outlined : Icons.person_outline, color: W.accent),
              title: Text(ch.title),
              onTap: () => Navigator.pop(c, ch),
            ),
        ]),
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  try {
    await ChatShare4.send(pick.id, text: text, filePath: filePath);
    if (context.mounted) toast(context, 'Отправлено в «${pick.title}»');
  } catch (e) {
    if (context.mounted) toast(context, '$e');
  }
}

/// Поделиться файлом через систему (Telegram, сохранить и т. п.).
Future<void> shareSystem(String path, {String text = ''}) async {
  try {
    await SharePlus.instance.share(ShareParams(files: [XFile(path)], text: text));
  } catch (_) {}
}

// ---------------- GIF партии ----------------

const _letters = ['', 'P', 'N', 'B', 'R', 'Q', 'K', 'Q'];

/// Фигуры для GIF: цветные картинки cell×cell (RGBA), ключ — хозяин·8 + фигура.
Future<Map<int, Uint8List>> _sprites(int cell) async {
  final out = <int, Uint8List>{};
  final pics = <int, PictureInfo>{};
  for (var t = pawn; t <= queen1; t++) {
    final key = t == queen1 ? queen : t;
    pics[t] = pics[key] ?? await vg.loadPicture(SvgAssetLoader('assets/plugins/chess/pieces/w${_letters[t]}.svg'), null);
  }
  for (var o = 0; o <= deadOwner; o++) {
    for (var t = pawn; t <= queen1; t++) {
      final info = pics[t]!;
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      final rect = Rect.fromLTWH(0, 0, cell.toDouble(), cell.toDouble());
      c.saveLayer(rect, Paint()..colorFilter = ColorFilter.mode(armyColors[o], BlendMode.modulate));
      c.scale(cell / info.size.width, cell / info.size.height);
      c.drawPicture(info.picture);
      c.restore();
      final im = await rec.endRecording().toImage(cell, cell);
      final bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bd != null) out[o * 8 + t] = bd.buffer.asUint8List();
    }
  }
  return out;
}

typedef _Frame = (Uint8List type, Uint8List owner, int from, int to);

Uint8List _encodeGif(List<_Frame> frames, Map<int, Uint8List> sprites, int cell, int light, int dark, int bottom) {
  final size = cell * boardN;
  final spr = {
    for (final e in sprites.entries)
      e.key: img.Image.fromBytes(width: cell, height: cell, bytes: e.value.buffer, numChannels: 4, order: img.ChannelOrder.rgba),
  };
  img.Color rgb(int c) => img.ColorRgb8((c >> 16) & 255, (c >> 8) & 255, c & 255);
  final lightC = rgb(light), darkC = rgb(dark), bg = img.ColorRgb8(10, 16, 32), mark = img.ColorRgb8(240, 214, 110);
  final enc = img.GifEncoder(delay: 60, repeat: 0, samplingFactor: 20);
  for (final (i, f) in frames.indexed) {
    final (type, owner, from, to) = f;
    final im = img.Image(width: size, height: size);
    img.fill(im, color: bg);
    for (var s = 0; s < squares; s++) {
      if (!isValidSquare(s)) continue;
      final (dr, dc) = toScreen(s, bottom);
      final x = dc * cell, y = (13 - dr) * cell;
      final c = (s == from || s == to) ? mark : ((rowOf(s) + colOf(s)) % 2 == 0 ? darkC : lightC);
      img.fillRect(im, x1: x, y1: y, x2: x + cell - 1, y2: y + cell - 1, color: c);
      if (type[s] != empty) {
        final sp = spr[owner[s] * 8 + type[s]];
        if (sp != null) img.compositeImage(im, sp, dstX: x, dstY: y);
      }
    }
    enc.addFrame(im, duration: i == frames.length - 1 ? 300 : 60);
  }
  return enc.finish()!;
}

/// GIF всей партии: [positions] — позиции до каждого хода и после последнего.
Future<String> gameGif(List<Pos> positions, List<int> moves, {int bottom = red}) async {
  const cell = 22;
  final sprites = await _sprites(cell);
  var idx = [for (var i = 0; i < positions.length; i++) i];
  if (idx.length > 160) {
    // Длинная партия — каждый n-й кадр, последний обязательно.
    final step = (idx.length / 160).ceil();
    idx = [for (var i = 0; i < positions.length; i += step) i];
    if (idx.last != positions.length - 1) idx.add(positions.length - 1);
  }
  final frames = <_Frame>[
    for (final i in idx)
      (
        Uint8List.fromList(positions[i].type),
        Uint8List.fromList(positions[i].owner),
        i > 0 && i - 1 < moves.length && moves[i - 1] >= 0 ? mFrom(moves[i - 1]) : -1,
        i > 0 && i - 1 < moves.length && moves[i - 1] >= 0 ? mTo(moves[i - 1]) : -1,
      ),
  ];
  final theme = Look4.theme;
  final light = theme.light.toARGB32() & 0xFFFFFF, dark = theme.dark.toARGB32() & 0xFFFFFF;
  final bytes = await Isolate.run(() => _encodeGif(frames, sprites, cell, light, dark, bottom));
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}${Platform.pathSeparator}chess4_${DateTime.now().millisecondsSinceEpoch}.gif');
  await f.writeAsBytes(bytes, flush: true);
  return f.path;
}
