import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/delivery/delivery.dart';

void main() {
  final dir = Directory.systemTemp.createTempSync('delivery-');
  try {
    final file = File('${dir.path}/queue.json');
    final sample = File('examples/pocock/queue.json').readAsStringSync();
    file.writeAsStringSync(sample);
    dynamic next() => jsonDecode(deliveryCommand(['next', file.path]));
    void check(bool ok) {
      if (!ok) throw StateError('Unexpected queue state');
    }

    void reject(void Function() run) {
      try {
        run();
      } on FormatException {
        return;
      }
      throw StateError('Accepted invalid input');
    }

    void log(
      String action, [
      String actor = 'builder',
      String id = 'save',
      String proof = 'test output',
    ]) {
      final result = deliveryCommand([
        'record',
        file.path,
        id,
        action,
        actor,
        proof,
      ]);
      file.writeAsStringSync('$result\n');
    }

    check(next()['issue']['id'] == 'save');
    reject(() => log('start', 'builder', 'retry'));
    reject(() => log('approve'));
    check(
      jsonDecode(deliveryCommand(['init', file.path]))['issues'].length == 3,
    );
    log('start');
    reject(() => deliveryCommand(['init', file.path]));
    reject(() => log('red', 'other'));
    reject(() => log('red', 'builder', 'save', '  '));
    reject(() => log('green'));
    void cycle() {
      log('red');
      log('green');
      log('refactor');
      check(next()['phase'] == 'review');
    }

    cycle();
    reject(() => log('pass'));
    log('request-changes', 'reviewer');
    check(next()['phase'] == 'red');
    cycle();
    log('pass', 'reviewer');
    reject(() => log('approve', 'reviewer'));
    reject(() => log('approve'));
    log('approve', 'owner');
    check(next()['issue']['id'] == 'retry');
    reject(() => log('start'));
    for (final id in ['retry', 'empty']) {
      for (final action in ['start', 'red', 'green', 'refactor']) {
        log(action, 'builder', id);
      }
      log('pass', 'reviewer', id);
      log('approve', 'owner', id);
    }
    check(next()['phase'] == 'done');
    final edited = jsonDecode(file.readAsStringSync());
    edited['events'].removeAt(1);
    file.writeAsStringSync(jsonEncode(edited));
    reject(next);
    for (final invalid in [
      sample.replaceFirst('["save"]', '["retry"]'),
      sample.replaceFirst('"empty"', '"save"'),
      sample.replaceFirst(':3', ':0'),
      'x' * 65537,
    ]) {
      file.writeAsStringSync(invalid);
      reject(next);
    }
    print('Delivery queue checks passed.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
