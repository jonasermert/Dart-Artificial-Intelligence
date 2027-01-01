// Exercise the actual release binary without a browser or external services.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const module = new WebAssembly.Module(readFileSync(process.argv[2]));
const memory = new WebAssembly.Memory({initial: 256, maximum: 32768});
const imports = {env: {memory}, dart: {}};
for (const item of WebAssembly.Module.imports(module)) {
  if (item.kind !== 'function') continue;
  assert.equal(item.module, 'dart');
  imports.dart[item.name] = () => {
    if (item.name === 'xRandomness') return 0;
    throw new Error('Unexpected external call ' + item.name);
  };
}
const {exports: db} = new WebAssembly.Instance(module, imports);
function string(value) {
  const bytes = new TextEncoder().encode(value + '\0');
  const ptr = db.dart_sqlite3_malloc(bytes.length);
  new Uint8Array(memory.buffer).set(bytes, ptr);
  return ptr;
}
const pointer = () => new DataView(memory.buffer).getUint32(slot, true);
assert.equal(db.sqlite3_libversion_number(), 3050004);
const slot = db.dart_sqlite3_malloc(4);
db.dart_sqlite3_register_vfs(string('memory'), 0, 1);
assert.equal(db.sqlite3_open_v2(string(':memory:'), slot, 6, 0), 0);
const handle = pointer();
assert.equal(db.sqlite3_prepare_v2(handle, string('SELECT 6 * 7'), -1, slot, 0), 0);
const statement = pointer();
assert.equal(db.sqlite3_step(statement), 100);
assert.equal(db.sqlite3_column_int64(statement, 0), 42n);
assert.equal(db.sqlite3_finalize(statement), 0);
assert.equal(db.sqlite3_close_v2(handle), 0);
console.log('SQLite 3.50.4 in-memory query passed.');
