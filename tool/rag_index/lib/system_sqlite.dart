import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

typedef Handle = Pointer<Void>;
typedef Slot = Pointer<Handle>;
typedef TextPtr = Pointer<Uint8>;

final lib = DynamicLibrary.open(
  Platform.isMacOS ? '/usr/lib/libsqlite3.dylib' : 'libsqlite3.so.0',
);
final alloc = lib.lookupFunction<Handle Function(Int32), Handle Function(int)>(
  'sqlite3_malloc',
);
final free = lib.lookupFunction<Void Function(Handle), void Function(Handle)>(
  'sqlite3_free',
);
final openDb = lib
    .lookupFunction<Int32 Function(TextPtr, Slot), int Function(TextPtr, Slot)>(
      'sqlite3_open',
    );
final closeDb = lib
    .lookupFunction<Int32 Function(Handle), int Function(Handle)>(
      'sqlite3_close',
    );
final prepare = lib
    .lookupFunction<
      Int32 Function(Handle, TextPtr, Int32, Slot, Pointer<TextPtr>),
      int Function(Handle, TextPtr, int, Slot, Pointer<TextPtr>)
    >('sqlite3_prepare_v2');
final finish = lib.lookupFunction<Int32 Function(Handle), int Function(Handle)>(
  'sqlite3_finalize',
);
final step = lib.lookupFunction<Int32 Function(Handle), int Function(Handle)>(
  'sqlite3_step',
);
final bind = lib
    .lookupFunction<
      Int32 Function(Handle, Int32, TextPtr, Int32, Handle),
      int Function(Handle, int, TextPtr, int, Handle)
    >('sqlite3_bind_text');
final column = lib
    .lookupFunction<
      TextPtr Function(Handle, Int32),
      TextPtr Function(Handle, int)
    >('sqlite3_column_text');
final length = lib
    .lookupFunction<Int32 Function(Handle, Int32), int Function(Handle, int)>(
      'sqlite3_column_bytes',
    );

Handle reserve(int size) {
  final p = alloc(size);
  if (p == nullptr) throw StateError('SQLite allocation failed');
  return p;
}

TextPtr string(String value) {
  final bytes = utf8.encode(value);
  final ptr = reserve(bytes.length + 1).cast<Uint8>();
  ptr.asTypedList(bytes.length).setAll(0, bytes);
  ptr[bytes.length] = 0;
  return ptr;
}

void check(int rc) {
  if (rc != 0) throw StateError('SQLite status $rc');
}

Map<String, String> run(
  Handle db,
  String sql, [
  List<Object?> args = const [],
]) {
  final slot = reserve(sizeOf<Handle>()).cast<Handle>();
  final query = string(sql);
  final values = <TextPtr>[];
  final result = <String, String>{};
  try {
    check(prepare(db, query, -1, slot, nullptr));
    final statement = slot.value;
    try {
      // SQLITE_STATIC requires the bound strings to outlive the statement.
      for (final (i, value) in args.indexed) {
        values.add(string(value as String));
        check(bind(statement, i + 1, values.last, -1, nullptr));
      }
      String field(int i) {
        final ptr = column(statement, i);
        if (ptr == nullptr)
          throw FormatException("Unexpected null SQLite value");
        return utf8.decode(ptr.asTypedList(length(statement, i)));
      }

      while (true) {
        final status = step(statement);
        if (status == 100 && !sql.startsWith('SELECT ')) continue;
        if (status == 101) break;
        if (status != 100) check(status);
        result[field(0)] = field(1);
      }
    } finally {
      finish(statement);
    }
    return result;
  } finally {
    for (final value in values) {
      free(value.cast());
    }
    free(query.cast());
    free(slot.cast());
  }
}

Future<void> withDatabase(
  String path,
  Future<void> Function(Handle) work,
) async {
  final slot = reserve(sizeOf<Handle>()).cast<Handle>()..value = nullptr;
  final name = string(path);
  try {
    check(openDb(name, slot));
    await work(slot.value);
  } finally {
    final status = slot.value == nullptr ? 0 : closeDb(slot.value);
    free(slot.cast());
    free(name.cast());
    check(status);
  }
}
