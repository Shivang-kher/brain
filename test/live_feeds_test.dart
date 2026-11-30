import 'package:flutter_test/flutter_test.dart';
import 'package:brain/data.dart';
import 'package:brain/sources.dart';

void main() {
  test('live sections', () async {
    for (final t in [Topic("x", "Top", "T", [topStories], exclude: topExclude), ...topics]) {
      for (final s in t.sections) {
        final l = await fetchSection(s, t.exclude);
        final undated = l.where((a) => a.date == null).length;
        print('== ${t.id}/${s.id}: ${l.length} items, undated=$undated, sources=${l.map((a) => a.source).toSet().take(6)}');
        for (final a in l.take(3)) print('   [${a.source}] ${a.date?.toLocal()} ${a.title} | ${a.summary.length > 60 ? a.summary.substring(0, 60) : a.summary}');
      }
    }
  }, timeout: Timeout(Duration(minutes: 3)));
  test('words', () async {
    final w = parseWords((await fetchText(wordFeed))!);
    print('words: ${w.length}');
    for (final x in w.take(3)) print('${x.word} | ${x.pron} | ${x.pos} | ${x.meaning} | EX: ${x.example} | NOTE: ${x.note.length > 80 ? x.note.substring(0, 80) : x.note}');
  });
}
