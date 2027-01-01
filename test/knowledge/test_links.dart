import '../../desktop/lib/knowledge/links.dart';
import '../prompts/test_prompt.dart' show check, reject;

void main() {
  final a = LinkIndex.open('examples/links/before'),
      b = LinkIndex.open('examples/links/after');
  check(
    a.links.length == 2 && b.links.length == 3 && b.links.last['line'] == 2,
  );
  check(
    LinkIndex({
          'a.md': r'''[x](https://example.invalid) ![img](missing) `[c](no)`
~~~
[ignored](no)
~~~
[doc](./a%20b.md#test)''',
        }).links.single['target'] ==
        'a b.md',
  );
  reject(() => LinkIndex({'a.md': '[oops](%zz)'}));
  check(a.missing.isEmpty && b.missing.single['target'] == 'old.md');
  check(LinkIndex({'a.md': '[x](../a.md) [y](A.md)'}).missing.length == 2);
  check(a.issues.isEmpty && b.issues.last['reason'] == 'missing-heading');
  check(
    LinkIndex({'a.md': '# Über uns!\n# Über uns!\n[go](#%C3%BCber-uns-1)'})
        .issues
        .isEmpty,
  );
  check(
    b.incoming('guide.md').single['reason'] == 'missing-heading' &&
        a.incoming('notes.md').isEmpty,
  );
  reject(() => a.incoming('unknown.md'));
  check(a.unreachable('index.md').single == 'notes.md');
  check(b.unreachable('index.md').length == 2);
  reject(() => b.unreachable('missing'));
  check(a.route('index.md', 'index.md').single == 'index.md');
  check(b.route('index.md', 'guide.md').isEmpty);
  check(
    LinkIndex({'a.md': '[b](b.md)[c](c.md)', 'b.md': '[c](c.md)', 'c.md': ''})
            .route('a.md', 'c.md')
            .length ==
        2,
  );
  check(b.delta(a)['new'].length == 2 && a.delta(b)['resolved'].length == 2);
  final shifted = LinkIndex({'a.md': '\n[one](x.md)\n[two](x.md)'})
      .delta(LinkIndex({'a.md': '[old](x.md)'}));
  check(
    shifted['persistent'].length == 1 && shifted['new'].single['line'] == 3,
  );
  check(
    a.summary['broken'] == 0 &&
        b.summary['broken'] == 2 &&
        !b.summary.toString().contains('old.md'),
  );
}
