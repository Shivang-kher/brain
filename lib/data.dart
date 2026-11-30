import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as hp;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

import 'content.dart';
import 'sources.dart';

// ───────────────────────── models ─────────────────────────

class Article {
  final String title, link, source, summary;
  final DateTime? date;
  const Article(this.title, this.link, this.source, this.summary, this.date);

  Map<String, dynamic> toJson() => {
        't': title, 'l': link, 's': source, 'd': summary,
        'p': date?.millisecondsSinceEpoch,
      };
  factory Article.fromJson(Map<String, dynamic> j) => Article(
        j['t'], j['l'], j['s'], j['d'] ?? '',
        j['p'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['p']),
      );
}

class Word {
  final String word, pron, pos, meaning, example, note, link;
  final DateTime? date;
  const Word(this.word, this.pron, this.pos, this.meaning, this.example,
      this.note, this.link, this.date);

  Map<String, dynamic> toJson() => {
        'w': word, 'r': pron, 'p': pos, 'm': meaning, 'e': example,
        'n': note, 'l': link, 'd': date?.millisecondsSinceEpoch,
      };
  factory Word.fromJson(Map<String, dynamic> j) => Word(
        j['w'], j['r'], j['p'], j['m'], j['e'], j['n'], j['l'],
        j['d'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['d']),
      );
}

class Moment {
  final int year;
  final String text;
  const Moment(this.year, this.text);
}

class Daily {
  final String dateKey;
  final List<Moment> onThisDay;
  final String readTitle, readText, readLink;
  const Daily(this.dateKey, this.onThisDay, this.readTitle, this.readText,
      this.readLink);
}

// ───────────────────────── fetching ─────────────────────────

const _ua = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/130.0 Mobile Safari/537.36 Brain/1.0';

Future<String?> fetchText(String url) async {
  try {
    final r = await http
        .get(Uri.parse(url), headers: {'User-Agent': _ua, 'Accept': '*/*'})
        .timeout(const Duration(seconds: 15));
    if (r.statusCode == 200) return utf8.decode(r.bodyBytes, allowMalformed: true);
  } catch (_) {}
  return null;
}

String cleanText(String s, {int max = 240}) {
  if (s.isEmpty) return '';
  var t = hp.parseFragment(s).text ?? '';
  t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.length > max) {
    t = t.substring(0, max);
    final cut = t.lastIndexOf(' ');
    if (cut > max * .6) t = t.substring(0, cut);
    t = '$t…';
  }
  return t;
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};
const _zones = {
  'GMT': 0, 'UT': 0, 'UTC': 0, 'Z': 0, 'EST': -300, 'EDT': -240,
  'CST': -360, 'CDT': -300, 'PST': -480, 'PDT': -420, 'IST': 330,
};

DateTime? parseDate(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  if (s.isEmpty) return null;
  final iso = DateTime.tryParse(s);
  if (iso != null) return iso.toUtc();
  final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Z]{1,4})?')
      .firstMatch(s);
  if (m == null) return null;
  final mon = _months[m.group(2)!.toLowerCase()];
  if (mon == null) return null;
  var d = DateTime.utc(int.parse(m.group(3)!), mon, int.parse(m.group(1)!),
      int.parse(m.group(4)!), int.parse(m.group(5)!), int.parse(m.group(6) ?? '0'));
  final z = m.group(7);
  int offset = 0;
  if (z != null) {
    if (z.startsWith('+') || z.startsWith('-')) {
      final h = int.parse(z.substring(1, 3)), mm = int.parse(z.substring(3, 5));
      offset = (h * 60 + mm) * (z.startsWith('-') ? -1 : 1);
    } else {
      offset = _zones[z] ?? 0;
    }
  }
  return d.subtract(Duration(minutes: offset));
}

XmlElement? _child(XmlElement e, String name) {
  for (final c in e.childElements) {
    if (c.name.local == name || c.name.qualified == name) return c;
  }
  return null;
}

String _text(XmlElement e, String name) => _child(e, name)?.innerText.trim() ?? '';

/// Parses RSS 2.0 or Atom. Runs inside an isolate.
List<Article> parseFeed(String body, String fallbackSource) {
  final doc = XmlDocument.parse(body);
  final out = <Article>[];
  final items = doc.findAllElements('item').toList();
  if (items.isNotEmpty) {
    for (final it in items) {
      var title = cleanText(_text(it, 'title'), max: 400);
      final link = _text(it, 'link');
      if (title.isEmpty || link.isEmpty) continue;
      var source = _text(it, 'source');
      final isGoogle = link.contains('news.google.com');
      if (isGoogle) {
        final dash = title.lastIndexOf(' - ');
        if (dash > 0) {
          if (source.isEmpty) source = title.substring(dash + 3);
          title = title.substring(0, dash);
          // Google cuts long headlines mid-word; mark them as truncated.
          if (title.length >= 90 && !RegExp(r"""[.!?’”"')]$""").hasMatch(title)) title = '$title…';
        }
      }
      if (source.isEmpty) source = fallbackSource;
      final date = parseDate(_text(it, 'pubDate').isNotEmpty
          ? _text(it, 'pubDate')
          : _text(it, 'date'));
      final summary = isGoogle ? '' : cleanText(_text(it, 'description'));
      out.add(Article(title, link, source, summary, date));
    }
    return out;
  }
  for (final en in doc.findAllElements('entry')) {
    final title = cleanText(_text(en, 'title'), max: 400);
    String link = '';
    for (final l in en.childElements.where((c) => c.name.local == 'link')) {
      final rel = l.getAttribute('rel');
      if (rel == null || rel == 'alternate') {
        link = l.getAttribute('href') ?? '';
        break;
      }
    }
    if (title.isEmpty || link.isEmpty) continue;
    final date = parseDate(_text(en, 'published').isNotEmpty
        ? _text(en, 'published')
        : _text(en, 'updated'));
    final sum = _text(en, 'summary').isNotEmpty ? _text(en, 'summary') : _text(en, 'content');
    out.add(Article(title, link, fallbackSource, cleanText(sum), date));
  }
  return out;
}

Future<List<Article>> _fetchSource(Source src) async {
  final body = await fetchText(src.url);
  if (body == null) return [];
  final name = src.name;
  try {
    return await Isolate.run(() => parseFeed(body, name));
  } catch (_) {
    return [];
  }
}

String _key(String title) =>
    title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), '').trim().split(' ').take(8).join(' ');

Future<List<Article>> fetchSection(Section s, List<String> exclude) async {
  final lists = await Future.wait(s.sources.map(_fetchSource));
  if (lists.every((l) => l.isEmpty)) throw Exception('offline');
  final cutoff = DateTime.now().toUtc().subtract(Duration(days: s.maxAgeDays));
  final block = exclude.isEmpty
      ? null
      : RegExp('(?<![a-z0-9])(${exclude.map(RegExp.escape).join('|')})(?![a-z0-9])',
          caseSensitive: false);
  final seen = <String>{};
  final out = <Article>[];
  for (final list in lists) {
    var n = 0;
    for (final a in list) {
      if (n >= s.perSource) break;
      if (a.date != null && a.date!.isBefore(cutoff)) continue;
      if (block != null && block.hasMatch('${a.title} | ${a.source}')) continue;
      final k = _key(a.title);
      if (!seen.add(k)) continue;
      out.add(a);
      n++;
    }
  }
  final far = DateTime.utc(1970);
  out.sort((a, b) => (b.date ?? far).compareTo(a.date ?? far));
  return out;
}

// ── word of the day (Merriam-Webster) ──

List<Word> parseWords(String body) {
  final doc = XmlDocument.parse(body);
  final out = <Word>[];
  for (final it in doc.findAllElements('item')) {
    final word = cleanText(_text(it, 'title'));
    final raw = _text(it, 'description');
    if (word.isEmpty || raw.isEmpty) continue;
    final withBreaks = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</?p[^>]*>', caseSensitive: false), '\n');
    final text = hp.parseFragment(withBreaks).text ?? '';
    final lines = text
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((l) => l.isNotEmpty)
        .toList();
    String pron = '', pos = '', meaning = '', example = '', note = '';
    final head = lines.indexWhere((l) => l.contains('\\'));
    if (head >= 0) {
      pron = RegExp(r'\\([^\\]+)\\').firstMatch(lines[head])?.group(1)?.trim() ?? '';
      final parts = lines[head].split(RegExp(r'[•\u0095]'));
      pos = parts.length > 1 ? parts.last.trim() : '';
      for (var i = head + 1; i < lines.length; i++) {
        final l = lines[i];
        if (l.startsWith('//')) {
          example = l.substring(2).trim();
          break;
        }
        if (meaning.isEmpty && !l.startsWith('See the entry')) meaning = l;
      }
    }
    final dyk = lines.indexWhere((l) => l.toLowerCase().startsWith('did you know'));
    if (dyk >= 0 && dyk + 1 < lines.length) note = lines[dyk + 1];
    if (meaning.isEmpty) continue;
    out.add(Word(word, pron, pos, meaning, example, note, _text(it, 'link'),
        parseDate(_text(it, 'pubDate'))));
  }
  return out;
}

// ───────────────────────── store ─────────────────────────

String dateKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

class Store extends ChangeNotifier {
  Store._();
  static final i = Store._();

  late SharedPreferences _p;
  final items = <String, List<Article>>{};
  final updated = <String, DateTime>{};
  final loading = <String>{};
  final failed = <String>{};
  Set<String> read = {};
  List<Word> words = [];
  Daily? daily;
  int factShift = 0;

  static const staleAfter = Duration(minutes: 30);

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    for (final s in [topStories, ...topics.expand((t) => t.sections)]) {
      final raw = _p.getString('sec:${s.id}');
      if (raw == null) continue;
      try {
        final j = jsonDecode(raw);
        items[s.id] = (j['i'] as List).map((e) => Article.fromJson(e)).toList();
        updated[s.id] = DateTime.fromMillisecondsSinceEpoch(j['t']);
      } catch (_) {}
    }
    read = (_p.getStringList('read') ?? []).toSet();
    try {
      words = (jsonDecode(_p.getString('words') ?? '[]') as List)
          .map((e) => Word.fromJson(e))
          .toList();
    } catch (_) {}
    final d = _p.getString('daily');
    if (d != null) {
      try {
        daily = _parseDaily(jsonDecode(d), _p.getString('dailyKey') ?? '');
      } catch (_) {}
    }
  }

  bool isStale(String id) {
    final u = updated[id];
    return u == null || DateTime.now().difference(u) > staleAfter;
  }

  Future<void> refreshSection(Section s, List<String> exclude, {bool force = false}) async {
    if (loading.contains(s.id) || (!force && !isStale(s.id))) return;
    loading.add(s.id);
    notifyListeners();
    try {
      final list = await fetchSection(s, exclude);
      items[s.id] = list;
      updated[s.id] = DateTime.now();
      failed.remove(s.id);
      _p.setString('sec:${s.id}', jsonEncode({
        't': updated[s.id]!.millisecondsSinceEpoch,
        'i': list.take(40).map((a) => a.toJson()).toList(),
      }));
    } catch (_) {
      failed.add(s.id);
    }
    loading.remove(s.id);
    notifyListeners();
  }

  Future<void> refreshTopic(Topic t, {bool force = false}) => Future.wait(
      t.sections.map((s) => refreshSection(s, t.exclude, force: force)));

  Future<void> refreshDaily({bool force = false}) async {
    final today = dateKey(DateTime.now());
    final futures = <Future>[];
    final wordStale = words.isEmpty ||
        _p.getString('wordsKey') != today ||
        force;
    if (wordStale) {
      futures.add(() async {
        final body = await fetchText(wordFeed);
        if (body == null) return;
        try {
          final w = parseWords(body);
          if (w.isEmpty) return;
          words = w;
          _p.setString('words', jsonEncode(w.map((e) => e.toJson()).toList()));
          _p.setString('wordsKey', today);
        } catch (_) {}
      }());
    }
    if (daily?.dateKey != today || force) {
      futures.add(() async {
        final body = await fetchText(wikiFeatured(DateTime.now()));
        if (body == null) return;
        try {
          final j = jsonDecode(body);
          daily = _parseDaily(j, today);
          _p.setString('daily', body);
          _p.setString('dailyKey', today);
        } catch (_) {}
      }());
    }
    futures.add(refreshSection(topStories, topExclude, force: force));
    await Future.wait(futures);
    notifyListeners();
  }

  Daily _parseDaily(Map<String, dynamic> j, String key) {
    final otd = ((j['onthisday'] as List?) ?? [])
        .map((e) => Moment(e['year'] ?? 0, e['text'] ?? ''))
        .where((m) => m.text.isNotEmpty)
        .toList();
    final tfa = j['tfa'] as Map<String, dynamic>?;
    return Daily(
      key,
      otd,
      tfa?['normalizedtitle'] ?? tfa?['title'] ?? '',
      tfa?['extract'] ?? '',
      tfa?['content_urls']?['mobile']?['page'] ?? '',
    );
  }

  Future<void> refreshAll({bool force = false}) => Future.wait([
        refreshDaily(force: force),
        ...topics.map((t) => refreshTopic(t, force: force)),
      ]);

  void markRead(String link) {
    if (!read.add(link)) return;
    if (read.length > 600) read = read.skip(read.length - 500).toSet();
    _p.setStringList('read', read.toList());
    notifyListeners();
  }

  /// Today's word: newest from the live feed, or a bundled word if offline.
  Word get wordOfDay {
    if (words.isNotEmpty) return words.first;
    final f = fallbackWords[dayIndex() % fallbackWords.length];
    return Word(f[0], '', f[1], f[2], f[3], '', '', null);
  }

  PsychFact get factOfDay =>
      psychFacts[(dayIndex() + factShift) % psychFacts.length];

  void ping() => notifyListeners();

  void nextFact() {
    factShift++;
    notifyListeners();
  }
}

int dayIndex() {
  final now = DateTime.now();
  return DateTime.utc(now.year, now.month, now.day)
          .difference(DateTime.utc(2024))
          .inDays;
}
