import 'package:flutter_test/flutter_test.dart';
import 'package:brain/data.dart';
import 'package:brain/reader.dart';
import 'package:brain/sources.dart';

void main() {
  test('extract direct-feed articles', () async {
    final results = <String, List<int>>{};
    for (final t in topics) {
      for (final s in t.sections) {
        for (final src in s.sources.where((x) => !x.url.contains('news.google.com'))) {
          final list = await fetchSection(Section('x', 'x', [src]), const []);
          for (final a in list.take(2)) {
            final ex = await loadArticle(a.link);
            final ok = ex != null;
            results.putIfAbsent(src.name, () => [0, 0]);
            results[src.name]![ok ? 0 : 1]++;
            print('${ok ? "OK  " : "WEB "} ${src.name.padRight(18)} ${ok ? "${ex.blocks.length}b ${ex.chars}c img=${ex.image.isNotEmpty}" : ""} ${a.title.length > 60 ? a.title.substring(0, 60) : a.title}');
            if (ok && src.name == 'BBC') print('      first: ${ex.blocks.first.text.substring(0, 80)} | last: ${ex.blocks.last.text.length > 80 ? ex.blocks.last.text.substring(0, 80) : ex.blocks.last.text}');
          }
        }
      }
    }
    print(results);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
