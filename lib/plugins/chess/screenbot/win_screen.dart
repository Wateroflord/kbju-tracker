import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'core.dart';

/// Экран и мышка Windows через системные библиотеки (user32, gdi32).
/// Координаты — в настоящих пикселях экрана (КБЖУ на Windows понимает масштаб 125–150 %).
class WinScreen {
  WinScreen._();

  static bool get supported => Platform.isWindows;

  static final _user = DynamicLibrary.open('user32.dll');
  static final _gdi = DynamicLibrary.open('gdi32.dll');

  static final _getDC = _user.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('GetDC');
  static final _releaseDC = _user.lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>('ReleaseDC');
  static final _metrics = _user.lookupFunction<Int32 Function(Int32), int Function(int)>('GetSystemMetrics');
  static final _setCursor = _user.lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>('SetCursorPos');
  static final _getCursor = _user.lookupFunction<Int32 Function(Pointer<Int32>), int Function(Pointer<Int32>)>('GetCursorPos');
  static final _mouseEvent =
      _user.lookupFunction<Void Function(Uint32, Uint32, Uint32, Uint32, IntPtr), void Function(int, int, int, int, int)>('mouse_event');
  static final _keyState = _user.lookupFunction<Int16 Function(Int32), int Function(int)>('GetAsyncKeyState');

  static final _createDC = _gdi.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('CreateCompatibleDC');
  static final _createBmp = _gdi.lookupFunction<IntPtr Function(IntPtr, Int32, Int32), int Function(int, int, int)>('CreateCompatibleBitmap');
  static final _select = _gdi.lookupFunction<IntPtr Function(IntPtr, IntPtr), int Function(int, int)>('SelectObject');
  static final _bitBlt = _gdi.lookupFunction<Int32 Function(IntPtr, Int32, Int32, Int32, Int32, IntPtr, Int32, Int32, Uint32),
      int Function(int, int, int, int, int, int, int, int, int)>('BitBlt');
  static final _getBits = _gdi.lookupFunction<Int32 Function(IntPtr, IntPtr, Uint32, Uint32, Pointer<Void>, Pointer<Void>, Uint32),
      int Function(int, int, int, int, Pointer<Void>, Pointer<Void>, int)>('GetDIBits');
  static final _deleteObj = _gdi.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteObject');
  static final _deleteDC = _gdi.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteDC');

  /// Весь экран (все мониторы): левый верхний угол и размер.
  static (int, int, int, int) virtualScreen() => (_metrics(76), _metrics(77), _metrics(78), _metrics(79));

  /// Снимок прямоугольника экрана.
  static Shot capture(int x, int y, int w, int h) {
    final screen = _getDC(0);
    final mem = _createDC(screen);
    final bmp = _createBmp(screen, w, h);
    final old = _select(mem, bmp);
    final info = calloc<Uint8>(44);
    final bits = calloc<Uint8>(w * h * 4);
    try {
      _bitBlt(mem, 0, 0, w, h, screen, x, y, 0x00CC0020 | 0x40000000); // SRCCOPY | CAPTUREBLT
      final hdr = ByteData.sublistView(info.asTypedList(44));
      hdr.setUint32(0, 40, Endian.little); // biSize
      hdr.setInt32(4, w, Endian.little);
      hdr.setInt32(8, -h, Endian.little); // сверху вниз
      hdr.setUint16(12, 1, Endian.little); // planes
      hdr.setUint16(14, 32, Endian.little); // бит на точку
      hdr.setUint32(16, 0, Endian.little); // BI_RGB
      _getBits(mem, bmp, 0, h, bits.cast(), info.cast(), 0);
      return Shot(Uint8List.fromList(bits.asTypedList(w * h * 4)), w, h);
    } finally {
      calloc.free(info);
      calloc.free(bits);
      _select(mem, old);
      _deleteObj(bmp);
      _deleteDC(mem);
      _releaseDC(0, screen);
    }
  }

  static (int, int) cursor() {
    final p = calloc<Int32>(2);
    try {
      _getCursor(p);
      return (p[0], p[1]);
    } finally {
      calloc.free(p);
    }
  }

  static void moveTo(int x, int y) => _setCursor(x, y);

  static void down() => _mouseEvent(0x0002, 0, 0, 0, 0);
  static void up() => _mouseEvent(0x0004, 0, 0, 0, 0);

  /// Нажата ли клавиша (виртуальный код, например 0x77 — F8).
  static bool key(int vk) => (_keyState(vk) & 0x8000) != 0;
}
