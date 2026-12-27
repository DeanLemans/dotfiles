import contextlib
import http.server
import io
import json
import pathlib
import tempfile
import threading
import time
import unittest
import urllib.error
from unittest import mock

import news
from exchange import DAY, HOUR
from hypothesis import given
from hypothesis import strategies as st

# saturday 26 december 2026, 12:00 utc
NOW = 1_798_286_400_000
SYMBOLS = ["BTC", "BCH", "SOL", "AAPL", "NVDA"]
RSS = '<?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel><title>x</title>{}</channel></rss>'


def write_item(title, url="https://a.example/1", published="Sat, 26 Dec 2026 11:00:00 +0000", rest=""):
    return f"<item><title><![CDATA[{title}]]></title><link>{url}</link><pubDate>{published}</pubDate>{rest}</item>"


class Test(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = pathlib.Path(folder.name)
        self.database = news.open_database(self.folder)
        self.addCleanup(self.database.close)

    def collect(self, feeds, now=NOW):
        """feeds = {source: items, a whole feed or an error}"""

        def fetch(source):
            if isinstance(feeds[source], Exception):
                raise feeds[source]
            return feeds[source] if isinstance(feeds[source], bytes) else RSS.format(feeds[source]).encode()

        with mock.patch("news.fetch_feed", fetch), mock.patch("time.time", lambda: now / 1000):
            return news.collect_news(self.database, {source: source for source in feeds}, SYMBOLS)

    def get_titles(self, symbol, start=0, end=NOW + DAY):
        return [article.title for article in news.get_news(self.database, symbol, start, end)]

    def test_read_feed(self):
        rest = "<guid>abc</guid><description>&lt;p&gt;they &amp;amp; me\n&lt;b&gt;lost&lt;/b&gt; it\u009b31m&lt;/p&gt;</description>"
        (article,) = news.read_feed(RSS.format(write_item("a  <i>b</i>", rest=rest)).encode())
        self.assertEqual(article, news.Article("abc", "a b", "they & me lost it31m", "https://a.example/1", NOW - HOUR))
        (article,) = news.read_feed(RSS.format(write_item("a", published="Sat, 26 Dec 2026 06:00:00 -0500")).encode())
        self.assertEqual((article.id, article.published), ("https://a.example/1", NOW - HOUR))
        (article,) = news.read_feed(RSS.format(write_item("a", published="Sat, 26 Dec 2026 UTC")).encode())
        self.assertEqual(article.published, NOW - DAY // 2)
        long = write_item("a", rest=f"<description>{'b' * 9999}</description>")
        self.assertEqual(len(news.read_feed(RSS.format(long).encode())[0].summary), 500)

    def test_read_atom(self):
        entry = """<entry><title type="html">a &amp;amp; b</title><link href="https://a.example/comments" rel="replies"/>
            <link href="https://a.example/1"/><id>abc</id>{}<updated>2026-12-26T12:00:00Z</updated>
            <content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml">they <b>lost</b> it</div></content></entry>"""
        feed = '<feed xmlns="http://www.w3.org/2005/Atom"><title>x</title><id>x</id>{}</feed>'
        expected = news.Article("abc", "a & b", "they lost it", "https://a.example/1", NOW)
        self.assertEqual(news.read_feed(feed.format(entry.format("")).encode()), [expected])
        published = "<published>2026-12-26T12:00:00+01:00</published><summary></summary>"
        self.assertEqual(
            news.read_feed(feed.format(entry.format(published)).encode()), [expected._replace(published=NOW - HOUR)]
        )
        for wrong in (entry.format("").replace("<link ", "<x "), entry.format("").replace("2026-12-26T", "soon")):
            with self.assertRaises(ValueError):
                news.read_feed(feed.format(wrong).encode())

    def test_feed_about_1_coin(self):
        self.collect({"getmonero": write_item("new release"), "x": write_item("cats", "u")})
        with contextlib.closing(news.open_database(self.folder)) as database:
            self.assertEqual(database.execute("select count(*) from mentions").fetchone(), (0,), "XMR isnt in SYMBOLS")
        self.collect({"stacker news": write_item("new release", "u2")})
        self.assertEqual(self.get_titles("BTC"), ["new release"])
        self.assertLessEqual(set(news.FEED_SYMBOLS), set(news.FEEDS))

    def test_talk(self):
        def write_talk(**counts):
            rows = [{"ticker": ticker.replace("_", "."), "mentions": count} for ticker, count in counts.items()]
            return json.dumps({"results": rows}).encode()

        self.assertEqual(self.collect({"4chan": write_talk(BTC_X=10, SOL=99, AAPL=3, OTHER=1)}), (0, "0 new"))
        self.collect({"4chan": write_talk(BTC_X=40)}, NOW + HOUR)
        self.collect({"wallstreetbets": write_talk(BTC_X=7)}, NOW + HOUR)
        talk = news.get_talk(self.database, "BTC", NOW, NOW + HOUR)
        later = NOW + HOUR
        self.assertEqual(talk, [("4chan", later, 40, 25), ("wallstreetbets", later, 7, 7)])
        self.assertEqual(news.get_talk(self.database, "BTC", 0, NOW), [("4chan", NOW, 10, 10)], "knows the future")
        # not in the 100 anymore
        self.assertEqual(news.get_talk(self.database, "AAPL", 0, later), [("4chan", later, 0, 1.5)])
        # that one is a stock w/ same symbol
        self.assertEqual(news.get_talk(self.database, "SOL", 0, NOW), [])

    def test_broken_talk(self):
        for number, broken in enumerate(
            (b"", b"[]", b"{}", b'{"results": []}', b'{"results": [{"ticker": "BTC.X", "mentions": "5"}]}', b"\xff")
        ):
            with self.subTest(broken):
                now = NOW + number * 7 * DAY
                self.assertEqual(self.collect({"4chan": broken}, now)[0], number > 0)
                self.assertIn("\n4chan: ", self.collect({"4chan": broken}, now)[1])
                self.assertEqual(self.collect({"4chan": broken}, now + 2 * DAY)[0], 1)
        self.assertEqual(news.get_talk(self.database, "BTC", 0, NOW * 2), [])

    def test_find_symbols(self):
        for text, expected in {
            "Bitcoin drops": {"BTC"},
            "Bitcoin Cash drops": {"BCH"},
            "bitcoin cash and bitcoin": {"BCH", "BTC"},
            "BTC, SOL": {"BTC", "SOL"},
            "a sol of btc": set(),
            "SOLD, resolana, pineapple": set(),
            "Apple's boss sues Nvidia": {"AAPL", "NVDA"},
        }.items():
            with self.subTest(text):
                self.assertEqual(news.find_symbols(text, SYMBOLS), expected)

    def test_names_have_markets(self):
        symbols = " ".join([*news.MARKETS.values(), news.ONLY_NEWS]).split()
        self.assertEqual(set(news.NAMES) - set(symbols), set())

    def test_same_article_only_once(self):
        feeds = {
            "AAPL": write_item("they sue nvidia"),
            "SOL": write_item("they sue nvidia"),
            "x": write_item("cats", "u"),
        }
        self.assertEqual(self.collect(feeds), (0, "2 new"))
        self.assertEqual(self.collect(feeds, NOW + HOUR), (0, "0 new"))
        for symbol in ("AAPL", "SOL", "NVDA"):
            self.assertEqual(self.get_titles(symbol), ["they sue nvidia"])
        self.assertEqual(self.get_titles("BTC"), [])

    def test_doesnt_know_future(self):
        """backtest only gets what was in here at that moment, w/ the text it had then"""
        self.collect({"x": write_item("bitcoin up")})
        old = write_item("bitcoin was hacked", "u2", "Sat, 26 Dec 2026 08:00:00 +0000")
        planned = write_item("bitcoin next week", "u3", "Sat, 02 Jan 2027 08:00:00 +0000")
        self.collect({"x": write_item("bitcoin down after all") + old + planned}, NOW + HOUR)
        self.assertEqual(self.get_titles("BTC", end=NOW), ["bitcoin up"])
        self.assertEqual(self.get_titles("BTC", end=NOW + HOUR - 1), ["bitcoin up"])
        self.assertEqual(self.get_titles("BTC"), ["bitcoin next week", "bitcoin up", "bitcoin was hacked"])
        self.assertEqual(self.get_titles("BTC", start=NOW - HOUR), ["bitcoin next week", "bitcoin up"])
        newest = news.get_news(self.database, "BTC", 0, NOW + HOUR)[0]
        self.assertEqual(newest.published, NOW + HOUR)

    def test_mention_doesnt_know_future(self):
        """found out about it later: in feed of that coin, or w/ a new title"""
        self.collect({"x": write_item("big hack")})
        self.collect({"x": write_item("big hack of solana")}, NOW + HOUR)
        self.assertEqual(self.get_titles("SOL"), [])
        self.collect({"SOL": write_item("big hack")}, NOW + 2 * HOUR)
        self.assertEqual(self.get_titles("SOL", end=NOW + 2 * HOUR - 1), [])
        self.assertEqual(self.get_titles("SOL", end=NOW + 2 * HOUR), ["big hack"])

    def test_old_database(self):
        self.collect({"x": write_item("bitcoin")})
        self.database.execute("alter table mentions drop column found")
        self.database.commit()
        with contextlib.closing(news.open_database(self.folder)) as database:
            self.assertEqual(len(news.get_news(database, "BTC", 0, NOW)), 1)
            self.assertEqual(
                news.save_articles(database, "SOL", [news.Article("b", "b", "", "u", NOW)], SYMBOLS, NOW), 1
            )

    def test_broken_feed(self):
        good = write_item("bitcoin")
        old = write_item("bitcoin", "u", "Mon, 27 Jan 2025 14:26:00 -0500")
        no_link = write_item("a", url="")
        for number, broken in enumerate(
            (OSError("no internet"), old, "", "<item>", no_link, write_item("a", published="tomorrow"))
        ):
            with self.subTest(broken):
                name = f"feed {number}"
                exit_code, answer = self.collect({name: broken, "good": good})
                self.assertEqual(exit_code, 0)
                self.assertIn(f"\n{name}: ", answer)
                self.assertEqual(self.get_titles("BTC"), ["bitcoin"])
                self.assertEqual(self.collect({name: broken}, NOW + DAY)[0], 0)
                self.assertEqual(self.collect({name: broken}, NOW + DAY + HOUR)[0], 1)
                # works again, so it counts from there
                self.assertEqual(self.collect({name: good}, NOW + DAY + 2 * HOUR)[0], 0)
                self.assertEqual(self.collect({name: broken}, NOW + 2 * DAY)[0], 0)

    def test_quiet_feed(self):
        self.assertEqual(self.collect({"x": write_item("bitcoin")}, NOW + 70 * DAY), (0, "1 new"))
        self.assertIn("nothing new", self.collect({"x": write_item("bitcoin")}, NOW + 121 * DAY)[1])

    @given(st.one_of(st.binary(), st.text().map(str.encode), st.text().map(lambda text: RSS.format(text).encode())))
    def test_garbage(self, garbage):
        with contextlib.suppress(news.ElementTree.ParseError, ValueError):
            news.read_feed(garbage)

    @given(st.text(alphabet="0123456789 SatDec:,+-"), st.integers(-1, 99999), st.integers(0, 99999))
    def test_garbage_dates(self, text, year, zone):
        for published in (text, f"Sat, 26 Dec {year} 11:00:00 +{zone}", f"Sat, 26 Dec {year} 11:00:00"):
            with contextlib.suppress(ValueError):
                news.read_feed(RSS.format(write_item("a", published=published)).encode())

    def test_xml_bomb(self):
        entities = "".join(f'<!ENTITY a{number + 1} "{f"&a{number};" * 10}">' for number in range(12))
        bomb = f'<!DOCTYPE x [<!ENTITY a0 "{"b" * 100}">{entities}]><rss><item><title>&a12;</title></item></rss>'
        with self.assertRaises(news.ElementTree.ParseError):
            news.read_feed(bomb.encode())

    def test_fetch(self):
        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(200 if self.path != "/broken" else 429)
                self.end_headers()
                with contextlib.suppress(OSError):
                    self.wfile.write(b"a" * (news.BIGGEST_FEED + (self.path == "/big")))

            def log_message(self, *arguments):
                """keeps test output clean"""

        server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        url = f"http://127.0.0.1:{server.server_port}"
        self.assertEqual(len(news.fetch_feed(url)), news.BIGGEST_FEED)
        with self.assertRaises(ValueError):
            news.fetch_feed(f"{url}/big")
        with self.assertRaises(urllib.error.HTTPError):
            news.fetch_feed(f"{url}/broken")

    def test_main(self):
        fetched = []

        def fetch(url):
            fetched.append(url)
            if url in news.TALK_FEEDS.values():
                return b'{"results": [{"ticker": "BTC.X", "mentions": 5}]}'
            now = time.strftime("%a, %d %b %Y %H:%M:%S +0000", time.gmtime())
            return RSS.format(write_item("Bitcoin drama", published=now)).encode()

        with mock.patch("news.fetch_feed", fetch), contextlib.redirect_stdout(io.StringIO()) as output:
            self.assertEqual(news.main(self.folder, []), 0)
            self.assertEqual(news.main(self.folder, ["show", "BTC", "0.5"]), 0)
        self.assertEqual(len(fetched), len(news.FEEDS | news.TALK_FEEDS) + len(news.MARKETS["alpaca"].split()))
        self.assertRegex(
            output.getvalue(),
            r"^1 new\n(\d{4}-\d\d-\d\d \d\d:\d\d  .+: named 5x in 24 hours, average 5\n){4}\d{4}-\d\d-\d\d \d\d:\d\d  Bitcoin drama\n +https://a.example/1\n$",
        )
        with self.assertRaises(ValueError):
            news.main(self.folder, ["show", "btc", "1"])


if __name__ == "__main__":
    unittest.main()
