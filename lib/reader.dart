import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/material.dart' hide Ink;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as hp;
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'data.dart';
import 'main.dart' show Ink, serif, ago;

// ───────────────────────── extraction ─────────────────────────

enum BlockKind { p, h, quote, li }

class Block {
  final BlockKind kind;
  final String text;
  const Block(this.kind, this.text);
}

class Extracted {
  final String title, image, site;
  final List<Block> blocks;
  const Extracted(this.title, this.image, this.site, this.blocks);
  int get chars => blocks.fold(0, (n, b) => n + b.text.length);
  int get minutes => (blocks.fold(0, (n, b) => n + b.text.split(' ').length) / 220).ceil();
}

final _junkAttr = RegExp(
    r'comment|share|social|related|promo|newsletter|subscribe|advert|\bad\b|ad-|ads|sidebar|footer|'
    r'nav|cookie|breadcrumb|author-bio|recommend|popup|modal|also-read|read-more|trending|widget|'
    r'outbrain|taboola|caption|tags',
    caseSensitive: false);

final _junkLine = RegExp(
    r'^(also read|read more|subscribe|sign up|click here|follow us|advertisement|download the|'
    r'catch all the|for all the latest|first published|published on|updated on|disclaimer|'
    r'you can now|join our|get the latest|watch:|also watch)',
    caseSensitive: false);

String _clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

String? _meta(dom.Document d, String key) {
  final el = d.querySelector('meta[property="$key"]') ?? d.querySelector('meta[name="$key"]');
  final c = el?.attributes['content']?.trim();
  return (c == null || c.isEmpty) ? null : c;
}

/// A small "readability" pass: find the element whose paragraphs hold the
/// most text, then pull clean paragraphs/headings/quotes out of it.
Extracted? extractArticle(String html, String url) {
  final doc = hp.parse(html);
  final title = _meta(doc, 'og:title') ?? _clean(doc.querySelector('h1')?.text ?? doc.querySelector('title')?.text ?? '');
  var image = _meta(doc, 'og:image') ?? _meta(doc, 'twitter:image') ?? '';
  if (image.startsWith('//')) image = 'https:$image';
  if (image.isNotEmpty && !image.startsWith('http')) {
    image = Uri.parse(url).resolve(image).toString();
  }
  final site = _meta(doc, 'og:site_name') ?? '';
  final ldBody = _ldArticleBody(doc);

  for (final sel in ['script', 'style', 'noscript', 'nav', 'header', 'footer', 'aside', 'form', 'iframe', 'svg', 'figure', 'button']) {
    for (final e in doc.querySelectorAll(sel)) {
      e.remove();
    }
  }
  for (final e in doc.querySelectorAll('[class], [id]').toList()) {
    if (e.localName == 'body' || e.localName == 'html' || e.localName == 'article' || e.localName == 'main') continue;
    final attr = '${e.className} ${e.id}';
    if (_junkAttr.hasMatch(attr) && _clean(e.text).length < 600) e.remove();
  }

  // Score parents of paragraphs.
  final score = <dom.Element, double>{};
  for (final p in doc.querySelectorAll('p')) {
    final len = _clean(p.text).length;
    if (len < 40) continue;
    final s = 1 + len / 100;
    final parent = p.parent;
    if (parent == null) continue;
    score[parent] = (score[parent] ?? 0) + s;
    final gp = parent.parent;
    if (gp != null) score[gp] = (score[gp] ?? 0) + s / 2;
  }
  if (score.isEmpty) return _fromLd(title, image, site, ldBody);
  final best = score.entries.reduce((a, b) => a.value >= b.value ? a : b).key;

  final blocks = <Block>[];
  final seen = <String>{};
  for (final e in best.querySelectorAll('p, h2, h3, h4, blockquote, li')) {
    // Skip paragraphs nested inside a quote/list item we already take whole.
    var anc = e.parent;
    var nested = false;
    while (anc != null && anc != best) {
      if (anc.localName == 'blockquote' || anc.localName == 'li') {
        nested = true;
        break;
      }
      anc = anc.parent;
    }
    if (nested) continue;
    final text = _clean(e.text);
    if (text.isEmpty || _junkLine.hasMatch(text) || !seen.add(text)) continue;
    switch (e.localName) {
      case 'h2' || 'h3' || 'h4':
        if (text.length < 140) blocks.add(Block(BlockKind.h, text));
      case 'blockquote':
        if (text.length > 20) blocks.add(Block(BlockKind.quote, text));
      case 'li':
        if ((text.length > 30 && e.querySelector('a') == null) || text.length > 80) {
          blocks.add(Block(BlockKind.li, text));
        }
      default:
        if (text.length >= 25) blocks.add(Block(BlockKind.p, text));
    }
  }
  // Trim trailing headings with nothing after them.
  while (blocks.isNotEmpty && blocks.last.kind == BlockKind.h) {
    blocks.removeLast();
  }
  final ex = Extracted(_clean(title), image, site, blocks);
  final paras = blocks.where((b) => b.kind == BlockKind.p).length;
  final ld = _fromLd(title, image, site, ldBody);
  if (ld != null && ld.chars > ex.chars * 1.3) return ld;
  if (ex.chars < 500 || paras < 2) return ld;
  return ex;
}

/// Many news sites embed the full text as structured data (JSON-LD).
String _ldArticleBody(dom.Document doc) {
  String best = '';
  void walk(dynamic j) {
    if (j is Map) {
      final b = j['articleBody'];
      if (b is String && b.length > best.length) best = b;
      j.values.forEach(walk);
    } else if (j is List) {
      j.forEach(walk);
    }
  }
  for (final s in doc.querySelectorAll('script[type="application/ld+json"]')) {
    try {
      walk(jsonDecode(s.text));
    } catch (_) {}
  }
  return best;
}

Extracted? _fromLd(String title, String image, String site, String body) {
  if (body.length < 500) return null;
  // Body may contain HTML entities or tags.
  final text = (hp.parseFragment(body.replaceAll(RegExp(r'<br\s*/?>|</p>'), '\n')).text ?? body);
  final parts = <String>[];
  for (final para in text.split(RegExp(r'\n+')).map(_clean).where((t) => t.length > 1)) {
    if (para.length <= 600) {
      parts.add(para);
      continue;
    }
    // Long blob: regroup sentences into readable paragraphs (~350 chars).
    final sentences = para.split(RegExp(r'(?<=[.!?]["”’]?)\s+(?=["“‘]?[A-Z0-9])'));
    var buf = '';
    for (final x in sentences) {
      buf = buf.isEmpty ? x : '$buf $x';
      if (buf.length > 350) {
        parts.add(buf);
        buf = '';
      }
    }
    if (buf.isNotEmpty) parts.add(buf);
  }
  final blocks = parts.where((t) => !_junkLine.hasMatch(t)).map((t) => Block(BlockKind.p, t)).toList();
  if (blocks.length < 2) return null;
  return Extracted(_clean(title), image, site, blocks);
}

final _cache = <String, Extracted?>{};

Future<Extracted?> loadArticle(String url) async {
  if (_cache.containsKey(url)) return _cache[url];
  final html = await fetchText(url);
  Extracted? ex;
  if (html != null) {
    try {
      ex = await Isolate.run(() => extractArticle(html, url));
    } catch (_) {}
  }
  _cache[url] = ex;
  return ex;
}

bool _isGoogle(String url) {
  final h = Uri.tryParse(url)?.host ?? '';
  return h.endsWith('google.com') || h.endsWith('gstatic.com') || h.endsWith('googleusercontent.com');
}

// ───────────────────────── reader screen ─────────────────────────

enum _Mode { loading, reader, web }

class ReaderPage extends StatefulWidget {
  final Article article;
  const ReaderPage(this.article, {super.key});
  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  _Mode mode = _Mode.loading;
  Extracted? ex;
  late String url = widget.article.link;
  WebViewController? web;
  int webProgress = 0;
  Timer? _resolveTimeout;
  WebViewController? _resolver;

  @override
  void initState() {
    super.initState();
    Store.i.markRead(widget.article.link);
    if (_isGoogle(url)) {
      _resolveGoogle();
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _resolveTimeout?.cancel();
    super.dispose();
  }

  /// Google News links are redirect pages. Load one in an invisible WebView,
  /// catch the first navigation to the publisher and use that URL instead.
  void _resolveGoogle() {
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (req) {
          if (!_isGoogle(req.url) && req.url.startsWith('http')) {
            _resolved(req.url);
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
        onUrlChange: (ch) {
          final u = ch.url;
          if (u != null && !_isGoogle(u) && u.startsWith('http')) _resolved(u);
        },
      ))
      ..loadRequest(Uri.parse(url));
    setState(() => _resolver = c);
    _resolveTimeout = Timer(const Duration(seconds: 10), () => _showWeb());
  }

  void _resolved(String real) {
    if (_resolver == null || !mounted) return;
    _resolveTimeout?.cancel();
    setState(() {
      _resolver = null;
      url = real;
    });
    _load();
  }

  Future<void> _load() async {
    final r = await loadArticle(url);
    if (!mounted) return;
    if (r == null) {
      _showWeb();
    } else {
      setState(() {
        ex = r;
        mode = _Mode.reader;
      });
    }
  }

  void _showWeb() {
    if (!mounted) return;
    _resolveTimeout?.cancel();
    web ??= WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => webProgress = p);
        },
      ))
      ..loadRequest(Uri.parse(url));
    setState(() {
      _resolver = null;
      mode = _Mode.web;
    });
  }

  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    final a = widget.article;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: k.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: .5,
        titleSpacing: 0,
        title: Text(a.source, style: TextStyle(fontSize: 14.5, color: k.sub, fontWeight: FontWeight.w500)),
        actions: [
          if (mode == _Mode.reader)
            IconButton(
              tooltip: 'Original page',
              icon: Icon(Icons.language, color: k.sub, size: 22),
              onPressed: _showWeb,
            ),
          if (mode == _Mode.web && ex != null)
            IconButton(
              tooltip: 'Reader',
              icon: Icon(Icons.article_outlined, color: k.sub, size: 22),
              onPressed: () => setState(() => mode = _Mode.reader),
            ),
          IconButton(
            tooltip: 'Open in browser',
            icon: Icon(Icons.open_in_new, color: k.sub, size: 20),
            onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          ),
          const SizedBox(width: 4),
        ],
        bottom: mode == _Mode.web && webProgress < 100
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(value: webProgress / 100, minHeight: 2, color: k.ink, backgroundColor: k.line),
              )
            : null,
      ),
      body: Stack(children: [
        // Invisible resolver for Google News redirects.
        if (_resolver != null)
          Positioned(left: 0, top: 0, width: 1, height: 1, child: WebViewWidget(controller: _resolver!)),
        switch (mode) {
          _Mode.loading => _Loading(a),
          _Mode.reader => _ReaderBody(a, ex!),
          _Mode.web => WebViewWidget(controller: web!),
        },
      ]),
    );
  }
}

class _Loading extends StatelessWidget {
  final Article a;
  const _Loading(this.a);
  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    return ListView(padding: const EdgeInsets.fromLTRB(22, 8, 22, 40), children: [
      Text(a.title, style: const TextStyle(fontFamily: serif, fontSize: 26, fontWeight: FontWeight.w600, height: 1.25)),
      const SizedBox(height: 28),
      for (final w in [1.0, .92, .97, .6, 0, 1.0, .88, .95, .7])
        w == 0
            ? const SizedBox(height: 18)
            : Container(
                margin: const EdgeInsets.only(bottom: 12),
                height: 13,
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: w.toDouble(),
                  child: DecoratedBox(decoration: BoxDecoration(color: k.line, borderRadius: BorderRadius.circular(4))),
                ),
              ),
    ]);
  }
}

class _ReaderBody extends StatelessWidget {
  final Article a;
  final Extracted ex;
  const _ReaderBody(this.a, this.ex);

  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    final title = a.title.endsWith('…') && ex.title.isNotEmpty ? ex.title : a.title;
    final meta = [ago(a.date).isEmpty ? '' : '${ago(a.date)} ago', '${ex.minutes} min read']
        .where((s) => s.isNotEmpty)
        .join('  ·  ');
    const body = TextStyle(fontSize: 17, height: 1.62);
    return SelectionArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 48),
        children: [
          Text(title, style: const TextStyle(fontFamily: serif, fontSize: 26, fontWeight: FontWeight.w600, height: 1.25)),
          const SizedBox(height: 10),
          Text(meta, style: TextStyle(fontSize: 13, color: k.faint)),
          if (ex.image.isNotEmpty) ...[
            const SizedBox(height: 20),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Image.network(ex.image, fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink()),
              ),
            ),
          ],
          const SizedBox(height: 22),
          for (final b in ex.blocks)
            switch (b.kind) {
              BlockKind.h => Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 10),
                  child: Text(b.text, style: const TextStyle(fontFamily: serif, fontSize: 20, fontWeight: FontWeight.w600, height: 1.3)),
                ),
              BlockKind.quote => Container(
                  margin: const EdgeInsets.only(bottom: 18),
                  padding: const EdgeInsets.only(left: 14),
                  decoration: BoxDecoration(border: Border(left: BorderSide(color: k.ink, width: 2))),
                  child: Text(b.text, style: body.copyWith(fontFamily: serif, fontStyle: FontStyle.italic, color: k.sub)),
                ),
              BlockKind.li => Padding(
                  padding: const EdgeInsets.only(bottom: 10, left: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.only(top: 1), child: Text('•  ', style: body.copyWith(color: k.sub))),
                    Expanded(child: Text(b.text, style: body)),
                  ]),
                ),
              BlockKind.p => Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Text(b.text, style: body),
                ),
            },
          const SizedBox(height: 12),
          Divider(color: k.line),
          const SizedBox(height: 8),
          Text('Source: ${ex.site.isNotEmpty ? ex.site : a.source}',
              style: TextStyle(fontSize: 13, color: k.faint)),
        ],
      ),
    );
  }
}
