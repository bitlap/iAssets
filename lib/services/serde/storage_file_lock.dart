import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

/// Darwin/Linux 的 flock 锁属于 open file description；同进程不同 isolate
/// 亦会互斥。RandomAccessFile.lock 的进程级记录锁不能提供这一保证。
class StorageFileLock implements Finalizable {
  StorageFileLock._(this._stream) {
    _finalizer.attach(this, _stream, detach: this);
  }
  final Pointer<Void> _stream;
  bool _closed = false;
  static final _native = DynamicLibrary.process();
  static final _finalizer = NativeFinalizer(
    _native.lookup<NativeFunction<Void Function(Pointer<Void>)>>('fclose'),
  );
  static final _allocate = _native
      .lookupFunction<
        Pointer<Void> Function(UintPtr),
        Pointer<Void> Function(int)
      >('malloc');
  static final _free = _native
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('free');
  static final _open = _native
      .lookupFunction<
        Pointer<Void> Function(Pointer<Uint8>, Pointer<Uint8>),
        Pointer<Void> Function(Pointer<Uint8>, Pointer<Uint8>)
      >('fopen');
  static final _descriptor = _native
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('fileno');
  static final _lock = _native
      .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>(
        'flock',
      );
  static final _close = _native
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('fclose');
  static final _errno = _native
      .lookupFunction<Pointer<Int32> Function(), Pointer<Int32> Function()>(
        Platform.isMacOS || Platform.isIOS
            ? '__error'
            : Platform.isAndroid
            ? '__errno'
            : '__errno_location',
      );

  static Pointer<Uint8> _string(String value) {
    final bytes = utf8.encode(value);
    final pointer = _allocate(bytes.length + 1).cast<Uint8>();
    if (pointer == nullptr) throw StateError('Storage lock allocation failed');
    pointer.asTypedList(bytes.length + 1).setAll(0, [...bytes, 0]);
    return pointer;
  }

  static Future<StorageFileLock> acquire(
    String path, {
    Duration? waitLimit,
  }) async {
    if (!Platform.isIOS &&
        !Platform.isMacOS &&
        !Platform.isLinux &&
        !Platform.isAndroid) {
      throw UnsupportedError('Storage locking is unavailable on this platform');
    }
    final name = _string(path), mode = _string('a+');
    late Pointer<Void> stream;
    try {
      stream = _open(name, mode);
    } finally {
      _free(name.cast());
      _free(mode.cast());
    }
    if (stream == nullptr) {
      throw FileSystemException(
        'Cannot open storage lock',
        path,
        OSError('open', _errno().value),
      );
    }
    final lock = StorageFileLock._(stream);
    try {
      final descriptor = _descriptor(stream);
      // LOCK_EX | LOCK_NB：异步等待，不阻塞 Flutter UI 所在的线程。
      final waiting = waitLimit == null ? null : (Stopwatch()..start());
      while (_lock(descriptor, 2 | 4) != 0) {
        final code = _errno().value;
        if (code != 11 && code != 35 && code != 4) {
          throw FileSystemException(
            'Cannot acquire storage lock',
            path,
            OSError('lock', code),
          );
        }
        if (waitLimit != null && waiting!.elapsed >= waitLimit) {
          throw TimeoutException('Storage lock busy', waitLimit);
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return lock;
    } catch (_) {
      lock.close();
      rethrow;
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _finalizer.detach(this);
    _close(_stream); // 关闭描述符释放 flock，进程异常退出时系统亦会释放。
  }
}
