// All content sources live here. Every feed is free and needs no API key.
// To add/remove a source later, edit this file only.

class Source {
  final String name;
  final String url;
  const Source(this.name, this.url);
}

class Section {
  final String id;
  final String label;
  final List<Source> sources;

  /// Drop articles older than this (keeps everything fresh).
  final int maxAgeDays;

  /// Max articles taken from a single source, so one feed can't dominate.
  final int perSource;
  const Section(this.id, this.label, this.sources,
      {this.maxAgeDays = 3, this.perSource = 10});
}

class Topic {
  final String id;
  final String label;
  final String short;
  final List<Section> sections;
  final List<String> exclude;
  const Topic(this.id, this.label, this.short, this.sections,
      {this.exclude = const []});
}

String _gn(String q, {String region = 'IN'}) {
  final lang = region == 'IN' ? 'en-IN' : 'en-US';
  return 'https://news.google.com/rss/search?q=${Uri.encodeQueryComponent(q)}'
      '&hl=$lang&gl=$region&ceid=$region:en';
}

String _gnTopic(String t) =>
    'https://news.google.com/rss/headlines/section/topic/$t?hl=en-IN&gl=IN&ceid=IN:en';

const _noise = [
  'horoscope', 'astrology', 'box office', 'bollywood', 'bigg boss', 'ipl',
  'cricket', 'live score', 'weather today', 'collection day', 'trailer',
  'ott release', 'web series', 'football', 'premier league', 'la liga',
  'champions league', 'grand prix', 'f1', 'tennis', 'wicket', 'odi', 't20',
  'world cup', 'olympic', 'nba', 'nfl', 'match', 'squad', 'celebrity',
  'vs', 'highlights', 'isl', 'chess', 'var', 'goal', 'hockey', 'kabaddi',
  'sportstar', 'cricbuzz', 'espn', 'espncricinfo', 'pinkvilla', 'filmfare',
  'koimoi', 'bollywood hungama', 'sports', 'youtuber', 'influencer',
  'actor', 'actress', 'kapil sharma',
];

const _crime = ['seized', 'arrested', 'murder', 'held for', 'booked for', 'molest'];

const _shopping = [
  'deal', 'deals', 'black friday', 'cyber monday', '% off', 'coupon',
  'gift guide', 'prime day', 'on sale', 'discount', 'save \$', 'lowest price',
  'record-low', 'price drop', 'best gifts', 'buying guide',
];

/// Restrict a Google News query to reputable outlets.
String _sites(List<String> s) => '(${s.map((e) => 'site:$e').join(' OR ')})';

const _indiaNews = ['thehindu.com', 'indianexpress.com', 'theprint.in',
  'hindustantimes.com', 'ndtv.com', 'reuters.com', 'livemint.com', 'scroll.in'];
const _indiaBiz = ['economictimes.indiatimes.com', 'livemint.com',
  'business-standard.com', 'thehindubusinessline.com', 'financialexpress.com',
  'moneycontrol.com', 'reuters.com'];
const _globalBiz = ['reuters.com', 'cnbc.com', 'apnews.com', 'ft.com',
  'bloomberg.com', 'wsj.com', 'economist.com'];
const _techPress = ['reuters.com', 'wired.com', 'arstechnica.com',
  'technologyreview.com', 'bloomberg.com', 'cnbc.com', 'theinformation.com',
  'ft.com', 'theverge.com'];
const _secPress = ['therecord.media', 'securityweek.com', 'darkreading.com',
  'reuters.com', 'theregister.com', 'wired.com', 'cyberscoop.com'];

final topStories = Section('top', 'Top stories', [
  const Source('Google News', 'https://news.google.com/rss?hl=en-IN&gl=IN&ceid=IN:en'),
], maxAgeDays: 2, perSource: 30);
const topExclude = [..._noise, ..._crime];

final topics = <Topic>[
  Topic('geo', 'Geopolitics', 'Geo', [
    Section('geo_in', 'India', [
      Source('Google News', _gn('India (diplomacy OR "foreign policy" OR MEA OR bilateral OR defence OR border OR summit OR "external affairs") ${_sites(_indiaNews)} when:3d')),
      Source('Google News', _gn('India (Parliament OR "Supreme Court" OR "Union Cabinet" OR "Lok Sabha" OR "Rajya Sabha" OR ministry OR "Election Commission" OR "chief minister") ${_sites(_indiaNews)} when:2d')),
      Source('Google News', _gnTopic('NATION')),
    ], perSource: 12),
    Section('geo_world', 'World', [
      const Source('BBC', 'https://feeds.bbci.co.uk/news/world/rss.xml'),
      const Source('Al Jazeera', 'https://www.aljazeera.com/xml/rss/all.xml'),
      const Source('The Hindu', 'https://www.thehindu.com/news/international/feeder/default.rss'),
      Source('Google News', _gnTopic('WORLD')),
    ], perSource: 8),
  ], exclude: [..._noise, ..._crime]),
  Topic('tech', 'AI & Tech', 'Tech', [
    Section('tech_ai', 'AI', [
      const Source('The Decoder', 'https://the-decoder.com/feed/'),
      const Source('TechCrunch', 'https://techcrunch.com/category/artificial-intelligence/feed/'),
      const Source('The Verge', 'https://www.theverge.com/rss/ai-artificial-intelligence/index.xml'),
      const Source('MIT Tech Review', 'https://www.technologyreview.com/topic/artificial-intelligence/feed'),
      Source('Google News', _gn('(AI OR "artificial intelligence" OR OpenAI OR Anthropic OR DeepMind OR Nvidia) ${_sites(_techPress)} when:3d', region: 'US')),
    ], maxAgeDays: 4, perSource: 8),
    Section('tech_cyber', 'Cybersecurity', [
      const Source('The Hacker News', 'https://feeds.feedburner.com/TheHackersNews'),
      const Source('BleepingComputer', 'https://www.bleepingcomputer.com/feed/'),
      const Source('The Record', 'https://therecord.media/feed'),
      const Source('Krebs on Security', 'https://krebsonsecurity.com/feed/'),
      Source('Google News', _gn('(cyberattack OR breach OR ransomware OR vulnerability OR hackers) ${_sites(_secPress)} when:3d', region: 'US')),
      Source('Google News', _gn('India (cyberattack OR "data breach" OR ransomware OR CERT-In OR "cyber fraud") ${_sites(_indiaNews)} when:5d')),
    ], maxAgeDays: 5, perSource: 6),
    Section('tech_gen', 'Tech', [
      const Source('Hacker News', 'https://hnrss.org/frontpage?points=200'),
      Source('Google News', _gn('(tech OR startup OR smartphone OR chip OR semiconductor OR Apple OR Google OR Microsoft) ${_sites(_techPress)} when:2d', region: 'US')),
      Source('Google News', _gn('India (startup OR tech OR semiconductor OR UPI OR telecom OR funding) ${_sites([..._indiaBiz, 'inc42.com', 'entrackr.com', 'techcrunch.com'])} when:3d')),
    ], perSource: 10),
  ], exclude: _shopping),
  Topic('money', 'Finance & Economy', 'Money', [
    Section('money_mkt', 'Markets', [
      const Source('Economic Times', 'https://economictimes.indiatimes.com/markets/rssfeeds/1977021501.cms'),
      const Source('Mint', 'https://www.livemint.com/rss/markets'),
      Source('Google News', _gn('(Sensex OR Nifty OR "stock market" OR IPO OR "mutual fund") ${_sites(_indiaBiz)} when:2d')),
    ]),
    Section('money_eco', 'Economy', [
      const Source('Economic Times', 'https://economictimes.indiatimes.com/news/economy/rssfeeds/1373380680.cms'),
      Source('Google News', _gn('India (RBI OR inflation OR GDP OR "repo rate" OR budget OR SEBI OR rupee OR economy OR GST) ${_sites(_indiaBiz)} when:3d')),
    ], perSource: 15),
    Section('money_global', 'Global', [
      const Source('BBC', 'https://feeds.bbci.co.uk/news/business/rss.xml'),
      Source('Google News', _gn('(economy OR markets OR "Federal Reserve" OR oil OR tariffs OR inflation OR "central bank") ${_sites(_globalBiz)} when:2d', region: 'US')),
    ], perSource: 15),
  ], exclude: _noise),
  Topic('mind', 'Mind', 'Mind', [
    Section('mind_psy', 'Psychology', [
      const Source('PsyPost', 'https://www.psypost.org/feed/'),
      const Source('ScienceDaily', 'https://www.sciencedaily.com/rss/mind_brain.xml'),
      const Source('Neuroscience News', 'https://neurosciencenews.com/feed/'),
    ], maxAgeDays: 10, perSource: 12),
  ]),
];

const wordFeed = 'https://www.merriam-webster.com/wotd/feed/rss2';
String wikiFeatured(DateTime d) =>
    'https://en.wikipedia.org/api/rest_v1/feed/featured/${d.year}/'
    '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
