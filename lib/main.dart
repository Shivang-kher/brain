import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'content.dart';
import 'data.dart';
import 'notify.dart';
import 'reader.dart';
import 'sources.dart';

final navKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.i.init();
  try {
    await Notify.i.init();
  } catch (_) {}
  runApp(const BrainApp());
  refreshEverything();
}

/// Refresh content, then re-plan notifications with the freshest word/headline.
Future<void> refreshEverything({bool force = false}) async {
  await Store.i.refreshAll(force: force);
  await Notify.i.reschedule();
}

// ───────────────────────── theme ─────────────────────────

class Ink {
  final Color bg, card, ink, sub, faint, line;
  const Ink(this.bg, this.card, this.ink, this.sub, this.faint, this.line);
  static const light = Ink(Color(0xFFF7F6F2), Color(0xFFFFFFFF), Color(0xFF141414),
      Color(0xFF6B6A66), Color(0xFFA3A29D), Color(0xFFE6E4DE));
  static const dark = Ink(Color(0xFF0E0E0E), Color(0xFF181818), Color(0xFFEDEDEA),
      Color(0xFF9A9994), Color(0xFF5F5E5A), Color(0xFF262626));
  static Ink of(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark ? dark : light;
}

ThemeData _theme(Brightness b) {
  final k = b == Brightness.dark ? Ink.dark : Ink.light;
  final base = ThemeData(brightness: b, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: k.bg,
    colorScheme: base.colorScheme.copyWith(
      primary: k.ink, onPrimary: k.bg, surface: k.bg, onSurface: k.ink,
      secondaryContainer: k.line,
    ),
    splashFactory: InkSparkle.splashFactory,
    dividerColor: k.line,
    textTheme: base.textTheme.apply(bodyColor: k.ink, displayColor: k.ink),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: k.bg,
      surfaceTintColor: Colors.transparent,
      indicatorColor: k.line,
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontSize: 11.5,
            letterSpacing: .2,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w400,
            color: s.contains(WidgetState.selected) ? k.ink : k.sub,
          )),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            size: 22, color: s.contains(WidgetState.selected) ? k.ink : k.sub)),
    ),
  );
}

const serif = 'serif';

class BrainApp extends StatelessWidget {
  const BrainApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Brain',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        navigatorKey: navKey,
        home: const Shell(),
      );
}

// ───────────────────────── shell ─────────────────────────

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: () => refreshEverything());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Notify.i.askOnce();
      await Notify.i.reschedule();
    });
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  void go(int i) => setState(() => tab = i);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    SystemChrome.setSystemUIOverlayStyle(
        dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(index: tab, children: [
          TodayPage(onOpenTab: go),
          for (final t in topics.where((t) => t.id != 'mind')) TopicPage(topic: t),
          const MindPage(),
        ]),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: go,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.wb_sunny_outlined), selectedIcon: Icon(Icons.wb_sunny), label: 'Today'),
          NavigationDestination(icon: Icon(Icons.public_outlined), selectedIcon: Icon(Icons.public), label: 'Geo'),
          NavigationDestination(icon: Icon(Icons.memory_outlined), selectedIcon: Icon(Icons.memory), label: 'Tech'),
          NavigationDestination(icon: Icon(Icons.show_chart_outlined), selectedIcon: Icon(Icons.show_chart), label: 'Money'),
          NavigationDestination(icon: Icon(Icons.psychology_outlined), selectedIcon: Icon(Icons.psychology), label: 'Mind'),
        ],
      ),
    );
  }
}

// ───────────────────────── helpers ─────────────────────────

/// Opens an article inside the app (reader view, or in-app web as fallback).
void openArticle(Article a) {
  if (a.link.isEmpty) return;
  navKey.currentState?.push(MaterialPageRoute(builder: (_) => ReaderPage(a)));
}

String ago(DateTime? d) {
  if (d == null) return '';
  final diff = DateTime.now().difference(d.toLocal());
  if (diff.inMinutes < 1) return 'now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  return '${diff.inDays}d';
}

const _wd = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _mo = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December'];

String greeting() {
  final h = DateTime.now().hour;
  if (h < 5) return 'Late night';
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  return 'Good evening';
}

class Label extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const Label(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 12, 6),
      child: Row(children: [
        Expanded(
          child: Text(text.toUpperCase(),
              style: TextStyle(fontSize: 11.5, letterSpacing: 1.4, fontWeight: FontWeight.w600, color: k.sub)),
        ),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

class Cardish extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  const Cardish({super.key, required this.child, this.onTap});
  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: k.card,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: k.line),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class ArticleTile extends StatelessWidget {
  final Article a;
  final bool showSummary;
  final bool divider;
  const ArticleTile(this.a, {super.key, this.showSummary = true, this.divider = true});
  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    final read = Store.i.read.contains(a.link);
    final meta = [a.source, ago(a.date)].where((s) => s.isNotEmpty).join('  ·  ');
    return InkWell(
      onTap: () => openArticle(a),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        decoration: BoxDecoration(
          border: divider ? Border(bottom: BorderSide(color: k.line, width: .7)) : null,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(meta, style: TextStyle(fontSize: 12, color: k.faint, letterSpacing: .1)),
          const SizedBox(height: 5),
          Text(a.title,
              style: TextStyle(
                  fontSize: 16, height: 1.32, fontWeight: FontWeight.w600,
                  color: read ? k.faint : k.ink)),
          if (showSummary && a.summary.isNotEmpty && a.summary != a.title) ...[
            const SizedBox(height: 5),
            Text(a.summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, height: 1.4, color: read ? k.faint : k.sub)),
          ],
        ]),
      ),
    );
  }
}

class Empty extends StatelessWidget {
  final bool loading;
  final bool failed;
  const Empty({super.key, required this.loading, required this.failed});
  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
      child: Center(
        child: loading
            ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: k.sub))
            : Text(failed ? 'Couldn\'t reach the news. Pull down to retry.' : 'Nothing new here yet.',
                style: TextStyle(color: k.sub)),
      ),
    );
  }
}

// ───────────────────────── today ─────────────────────────

class TodayPage extends StatelessWidget {
  final void Function(int) onOpenTab;
  const TodayPage({super.key, required this.onOpenTab});

  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    final now = DateTime.now();
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final s = Store.i;
        final top = s.items['top'] ?? [];
        final w = s.wordOfDay;
        final fact = s.factOfDay;
        final otd = s.daily?.onThisDay ?? [];
        return RefreshIndicator(
          color: k.ink,
          onRefresh: () => refreshEverything(force: true),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text('${greeting()}  ·  Brain',
                          style: TextStyle(fontSize: 13, color: k.sub, letterSpacing: .3)),
                    ),
                    IconButton(
                      tooltip: 'Daily notification',
                      icon: Icon(Notify.i.enabled ? Icons.notifications_none : Icons.notifications_off_outlined,
                          color: k.sub, size: 22),
                      onPressed: () => showNotifySheet(context),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Text('${_wd[now.weekday - 1]}, ${now.day} ${_mo[now.month - 1]}',
                      style: const TextStyle(fontFamily: serif, fontSize: 30, fontWeight: FontWeight.w600, height: 1.15)),
                ]),
              ),
              const Label('Word of the day'),
              WordCard(w),
              Label('Top stories',
                  trailing: s.loading.contains('top')
                      ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.5, color: k.faint))
                      : null),
              if (top.isEmpty)
                Empty(loading: s.loading.contains('top'), failed: s.failed.contains('top'))
              else
                for (final a in top.take(6)) ArticleTile(a, showSummary: false),
              for (final (i, t) in topics.indexed.where((e) => e.$2.id != 'mind')) ...[
                Label(t.label,
                    trailing: TextButton(
                      onPressed: () => onOpenTab(i + 1),
                      style: TextButton.styleFrom(foregroundColor: k.sub, visualDensity: VisualDensity.compact),
                      child: const Text('All  →', style: TextStyle(fontSize: 12.5)),
                    )),
                ..._brief(s, t).map((a) => ArticleTile(a, showSummary: false)),
              ],
              const Label('Mind'),
              FactCard(fact),
              if (otd.isNotEmpty) ...[
                const Label('On this day'),
                for (final m in _pick(otd, 3)) MomentRow(m),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Top 2 from each section of a topic, freshest first.
  List<Article> _brief(Store s, Topic t) {
    final out = <Article>[];
    for (final sec in t.sections) {
      out.addAll((s.items[sec.id] ?? []).take(2));
    }
    return out;
  }

  List<Moment> _pick(List<Moment> all, int n) {
    if (all.length <= n) return all;
    final start = dayIndex() % (all.length - n + 1);
    final l = all.sublist(start, start + n)..sort((a, b) => b.year.compareTo(a.year));
    return l;
  }
}

class WordCard extends StatefulWidget {
  final Word w;
  final bool compact;
  const WordCard(this.w, {super.key, this.compact = false});
  @override
  State<WordCard> createState() => _WordCardState();
}

class _WordCardState extends State<WordCard> {
  bool more = false;
  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    final w = widget.w;
    final sub = [w.pos, if (w.pron.isNotEmpty) '/${w.pron}/'].where((e) => e.isNotEmpty).join('   ');
    return Cardish(
      onTap: w.note.isEmpty ? null : () => setState(() => more = !more),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(w.word,
            style: TextStyle(fontFamily: serif, fontSize: widget.compact ? 24 : 34, fontWeight: FontWeight.w600, height: 1.1)),
        if (sub.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(sub, style: TextStyle(fontSize: 13, color: k.sub, fontStyle: FontStyle.italic)),
        ],
        const SizedBox(height: 14),
        Text(w.meaning, style: const TextStyle(fontSize: 15.5, height: 1.45)),
        if (w.example.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: k.ink, width: 2))),
            child: Text(w.example,
                style: TextStyle(fontFamily: serif, fontSize: 15.5, height: 1.45, fontStyle: FontStyle.italic, color: k.sub)),
          ),
        ],
        if (w.note.isNotEmpty) ...[
          const SizedBox(height: 14),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: more ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: Text('Did you know?  +', style: TextStyle(fontSize: 13, color: k.faint, fontWeight: FontWeight.w500)),
            secondChild: Text(w.note, style: TextStyle(fontSize: 14, height: 1.45, color: k.sub)),
          ),
        ],
      ]),
    );
  }
}

class FactCard extends StatelessWidget {
  final PsychFact fact;
  final VoidCallback? onNext;
  const FactCard(this.fact, {super.key, this.onNext});
  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    return Cardish(
      onTap: onNext,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(fact.title, style: const TextStyle(fontFamily: serif, fontSize: 21, fontWeight: FontWeight.w600, height: 1.2)),
        const SizedBox(height: 10),
        Text(fact.body, style: TextStyle(fontSize: 15, height: 1.5, color: k.sub)),
        if (onNext != null) ...[
          const SizedBox(height: 14),
          Text('Tap for another', style: TextStyle(fontSize: 12.5, color: k.faint)),
        ],
      ]),
    );
  }
}

class MomentRow extends StatelessWidget {
  final Moment m;
  const MomentRow(this.m, {super.key});
  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 56,
          child: Text('${m.year}', style: TextStyle(fontFamily: serif, fontSize: 16, fontWeight: FontWeight.w600, color: k.sub)),
        ),
        Expanded(child: Text(m.text, style: const TextStyle(fontSize: 14.5, height: 1.45))),
      ]),
    );
  }
}

// ───────────────────────── topic ─────────────────────────

class TopicPage extends StatefulWidget {
  final Topic topic;
  const TopicPage({super.key, required this.topic});
  @override
  State<TopicPage> createState() => _TopicPageState();
}

class _TopicPageState extends State<TopicPage> {
  int sec = 0;

  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    final t = widget.topic;
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final s = Store.i;
        final section = t.sections[sec];
        final list = s.items[section.id] ?? [];
        final upd = s.updated[section.id];
        return RefreshIndicator(
          color: k.ink,
          onRefresh: () => s.refreshTopic(t, force: true),
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t.label, style: const TextStyle(fontFamily: serif, fontSize: 30, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    s.loading.contains(section.id)
                        ? 'Updating…'
                        : upd == null ? ' ' : 'Updated ${ago(upd)} ago'.replaceAll('now ago', 'just now'),
                    style: TextStyle(fontSize: 12.5, color: k.faint),
                  ),
                ]),
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _Tabs(
                labels: t.sections.map((e) => e.label).toList(),
                selected: sec,
                onTap: (i) => setState(() => sec = i),
                k: k,
              ),
            ),
            if (list.isEmpty)
              SliverToBoxAdapter(
                  child: Empty(loading: s.loading.contains(section.id), failed: s.failed.contains(section.id)))
            else
              SliverList.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => ArticleTile(list[i]),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ]),
        );
      },
    );
  }
}

class _Tabs extends SliverPersistentHeaderDelegate {
  final List<String> labels;
  final int selected;
  final void Function(int) onTap;
  final Ink k;
  _Tabs({required this.labels, required this.selected, required this.onTap, required this.k});

  @override
  double get minExtent => 52;
  @override
  double get maxExtent => 52;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    return Container(
      color: k.bg,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      alignment: Alignment.centerLeft,
      child: Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: k.line))),
        child: Row(children: [
          for (var i = 0; i < labels.length; i++)
            InkWell(
              onTap: () => onTap(i),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                margin: const EdgeInsets.only(right: 14),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: i == selected ? k.ink : Colors.transparent, width: 2)),
                ),
                child: Text(labels[i],
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: i == selected ? FontWeight.w600 : FontWeight.w400,
                      color: i == selected ? k.ink : k.sub,
                    )),
              ),
            ),
        ]),
      ),
    );
  }

  @override
  bool shouldRebuild(_Tabs old) => old.selected != selected || old.k != k || old.labels != labels;
}

// ───────────────────────── mind ─────────────────────────

class MindPage extends StatelessWidget {
  const MindPage({super.key});
  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    final mind = topics.firstWhere((t) => t.id == 'mind');
    final sec = mind.sections.first;
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final s = Store.i;
        final list = s.items[sec.id] ?? [];
        final d = s.daily;
        return RefreshIndicator(
          color: k.ink,
          onRefresh: () => Future.wait([s.refreshTopic(mind, force: true), s.refreshDaily(force: true)]),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Text('Mind', style: TextStyle(fontFamily: serif, fontSize: 30, fontWeight: FontWeight.w600)),
              ),
              const Label('Psychology fact'),
              FactCard(s.factOfDay, onNext: s.nextFact),
              if (d != null && d.readTitle.isNotEmpty) ...[
                const Label('Today\'s read  ·  Wikipedia'),
                Cardish(
                  onTap: () => openArticle(Article(d.readTitle, d.readLink, 'Wikipedia', '', null)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(d.readTitle, style: const TextStyle(fontFamily: serif, fontSize: 21, fontWeight: FontWeight.w600, height: 1.2)),
                    const SizedBox(height: 10),
                    Text(d.readText, maxLines: 6, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, height: 1.5, color: k.sub)),
                  ]),
                ),
              ],
              const Label('Brain science'),
              if (list.isEmpty)
                Empty(loading: s.loading.contains(sec.id), failed: s.failed.contains(sec.id))
              else
                for (final a in list.take(15)) ArticleTile(a),
              if (s.words.length > 1) ...[
                const Label('Recent words'),
                for (final w in s.words.skip(1).take(10)) _WordRow(w),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _WordRow extends StatelessWidget {
  final Word w;
  const _WordRow(this.w);
  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 20),
        childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        iconColor: k.sub,
        collapsedIconColor: k.faint,
        title: Text.rich(TextSpan(children: [
          TextSpan(text: w.word, style: const TextStyle(fontFamily: serif, fontSize: 18, fontWeight: FontWeight.w600)),
          TextSpan(text: '   ${w.pos}', style: TextStyle(fontSize: 12.5, color: k.faint, fontStyle: FontStyle.italic)),
        ])),
        children: [
          Text(w.meaning, style: const TextStyle(fontSize: 14.5, height: 1.45)),
          if (w.example.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(w.example, style: TextStyle(fontFamily: serif, fontSize: 14.5, height: 1.45, fontStyle: FontStyle.italic, color: k.sub)),
          ],
        ],
      ),
    );
  }
}

// ───────────────────────── notification settings ─────────────────────────

Future<void> showNotifySheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: Ink.of(context).card,
    showDragHandle: true,
    builder: (_) => const _NotifySheet(),
  );
}

class _NotifySheet extends StatefulWidget {
  const _NotifySheet();
  @override
  State<_NotifySheet> createState() => _NotifySheetState();
}

class _NotifySheetState extends State<_NotifySheet> {
  @override
  Widget build(BuildContext context) {
    final k = Ink.of(context);
    final n = Notify.i;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 16, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Daily brief', style: TextStyle(fontFamily: serif, fontSize: 24, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('One quiet notification a day with the word, a fact and the top headline.',
              style: TextStyle(fontSize: 14, height: 1.4, color: k.sub)),
          const SizedBox(height: 16),
          Row(children: [
            const Expanded(child: Text('Notify me', style: TextStyle(fontSize: 16))),
            Switch(
              value: n.enabled,
              activeThumbColor: k.bg,
              activeTrackColor: k.ink,
              onChanged: (v) async {
                await n.setEnabled(v);
                setState(() {});
                Store.i.ping();
              },
            ),
          ]),
          InkWell(
            onTap: !n.enabled
                ? null
                : () async {
                    final t = await showTimePicker(context: context, initialTime: n.time);
                    if (t != null) {
                      await n.setTime(t);
                      setState(() {});
                    }
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(children: [
                Expanded(
                  child: Text('Time',
                      style: TextStyle(fontSize: 16, color: n.enabled ? k.ink : k.faint)),
                ),
                Text(n.time.format(context),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: n.enabled ? k.ink : k.faint)),
                const SizedBox(width: 12),
              ]),
            ),
          ),
          if (n.enabled && !n.exact)
            InkWell(
              onTap: () async {
                await n.requestExact();
                if (mounted) setState(() {});
              },
              child: Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8, right: 12),
                child: Text(
                  'Android may deliver it up to an hour late. Tap to allow "Alarms & reminders" for exact timing  →',
                  style: TextStyle(fontSize: 13, height: 1.4, color: k.sub),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
