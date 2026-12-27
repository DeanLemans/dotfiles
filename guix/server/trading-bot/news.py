"""collects news + which coin or stock its about. trades nothing, bot.py doesnt use it (yet).

python3 news.py folder              1 run, gets every feed + saves what is new in folder/news.sqlite
python3 news.py folder show BTC 3   news about BTC of last 3 days, newest first, + how much reddit + 4chan talk about it

for later: get_news() gives a brain what was known about a symbol at some moment, so its also good for a backtest
"""

import concurrent.futures
import datetime
import email.utils
import html
import http.client
import json
import pathlib
import re
import sqlite3
import sys
import time
import urllib.request
from typing import NamedTuple
from xml.etree import ElementTree

from bot import MARKETS
from exchange import DAY

# about everything, so symbols get searched in the text
FEEDS = {
    "coindesk": "https://www.coindesk.com/arc/outboundfeeds/rss/",
    "cointelegraph": "https://cointelegraph.com/rss",
    "decrypt": "https://decrypt.co/feed",
    "the block": "https://www.theblock.co/rss.xml",
    "cnbc": "https://www.cnbc.com/id/100003114/device/rss/rss.html",
    "marketwatch": "https://feeds.content.dowjones.io/public/rss/mw_topstories",
    "bbc": "https://feeds.bbci.co.uk/news/business/rss.xml",
    "guardian": "https://www.theguardian.com/uk/business/rss",
    "protos": "https://protos.com/feed/",
    "lemmy": "https://lemmy.world/feeds/c/cryptocurrency.xml?sort=New",
    "monero.town": "https://monero.town/feeds/c/monero.xml?sort=New",
    "monero observer": "https://www.monero.observer/feed-mini.xml",
    "getmonero": "https://www.getmonero.org/feed.xml",
    "stacker news": "https://stacker.news/~bitcoin/rss",
    "bitcoin magazine": "https://bitcoinmagazine.com/feed",
    "bitcoin optech": "https://bitcoinops.org/feed.xml",
    "ethresear.ch": "https://ethresear.ch/latest.rss",
    "solana forum": "https://forum.solana.com/latest.rss",
    "zcash forum": "https://forum.zcashcommunity.com/latest.rss",
}
# these are about 1 coin, so everything in it counts for that one, also without its name
FEED_SYMBOLS = {
    "monero.town": "XMR",
    "monero observer": "XMR",
    "getmonero": "XMR",
    "stacker news": "BTC",
    "bitcoin magazine": "BTC",
    "bitcoin optech": "BTC",
    "ethresear.ch": "ETH",
    "solana forum": "SOL",
    "zcash forum": "ZEC",
}
# same for 1 stock or fund
SYMBOL_FEED = "https://feeds.finance.yahoo.com/rss/2.0/headline?s={}&region=US&lang=en-US"
# how often every symbol got named in last 24 hours, 100 most named ones. reddit itself forbids bots, they give the counts away
# https://apewisdom.io/api/
TALK_FEEDS = {
    "reddit crypto": "https://apewisdom.io/api/v1.0/filter/all-crypto/page/1",
    "reddit stocks": "https://apewisdom.io/api/v1.0/filter/all-stocks/page/1",
    "wallstreetbets": "https://apewisdom.io/api/v1.0/filter/wallstreetbets/page/1",
    "4chan": "https://apewisdom.io/api/v1.0/filter/4chan/page/1",
}
# bot has no place to trade these, but i want the news
ONLY_NEWS = "XMR"

# what news calls them, regex. symbol itself always counts, but only in capitals. no name = only the symbol
NAMES = {
    "BTC": "bitcoin(?! cash)",
    "ETH": "ethereum|ether",
    "XRP": "ripple",
    "SOL": "solana",
    "ADA": "cardano",
    "DOGE": "dogecoin",
    "LTC": "litecoin",
    "LINK": "chainlink",
    "DOT": "polkadot",
    # only stellar is also a normal word
    "XLM": "stellar lumens",
    "BCH": "bitcoin cash",
    "TRX": "tron",
    "ZEC": "zcash",
    "HYPE": "hyperliquid",
    "XMR": "monero",
    "SPY": "s&p 500",
    "QQQ": "nasdaq",
    "EEM": "emerging markets",
    "GLD": "gold",
    "SLV": "silver",
    "TLT": "treasuries|treasury yields?",
    "USO": "oil|crude",
    "AAPL": "apple",
    "MSFT": "microsoft",
    "NVDA": "nvidia",
    "AMZN": "amazon",
    "GOOGL": "google|alphabet",
}

BIGGEST_FEED = 5_000_000
LONGEST_SUMMARY = 500
# feed that didnt work for this long = i have to look
LONGEST_BROKEN = DAY
# some feeds stop getting news but keep answering, wsj does that since 2025. getmonero had nothing for 67 days once
OLDEST_NEWS = 120 * DAY

SCHEMA = """
create table if not exists articles (
    id text primary key, source text not null, title text not null, summary text not null, url text not null,
    published integer not null, fetched integer not null
) strict;
create table if not exists mentions (
    symbol text not null, article text not null references articles, found integer not null default 0,
    primary key (symbol, article)
) strict;
create table if not exists talk (
    symbol text not null, source text not null, time integer not null, mentions integer not null,
    primary key (symbol, source, time)
) strict, without rowid;
create table if not exists feeds (source text primary key, worked integer not null) strict;
"""


class Article(NamedTuple):
    """published = milliseconds, what the feed says"""

    id: str
    title: str
    summary: str
    url: str
    published: int


def clean_text(text: str) -> str:
    """no html, 1 line, nothing a terminal would act on"""
    words = " ".join(html.unescape(re.sub("<[^>]*>", " ", text)).split())
    return "".join(letter for letter in words if letter.isprintable())


def fetch_feed(url: str) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": "news-reader/1.0"})
    with urllib.request.urlopen(request, timeout=20) as answer:
        text = answer.read(BIGGEST_FEED + 1)
    if len(text) > BIGGEST_FEED:
        raise ValueError(f"more than {BIGGEST_FEED} bytes")
    return text


def read_time(text: str) -> int:
    """like in rss (Sat, 26 Dec 2026 11:00:00 GMT) or in atom (2026-12-26T11:00:00Z) > milliseconds"""
    if text[:4].isdecimal():
        moment = datetime.datetime.fromisoformat(text)
    else:
        # monero observer only has the day: Sat, 26 Dec 2026 UTC
        moment = email.utils.parsedate_to_datetime(re.sub(r"( \d{4}) (\w+)$", r"\1 00:00:00 \2", text))
    return int(moment.timestamp() * 1000)


def read_feed(text: bytes) -> list[Article]:
    """rss 2.0 or atom. raises when an article misses smth, feed changed then"""
    articles = []
    # {*} = any namespace, atom always has one
    root = ElementTree.fromstring(text)
    for item in [*root.iter("item"), *root.findall("{*}entry")]:

        def find_text(*names: str, item: ElementTree.Element = item) -> str:
            """first one that has text"""
            found = ("".join(part.itertext()).strip() for name in names for part in item.findall(name))
            return next(filter(None, found), "")

        # atom has it in href, and can have more of them: comments, pictures
        links = [
            link.get("href", "") for link in item.findall("{*}link") if link.get("rel", "alternate") == "alternate"
        ]
        title, url = find_text("title", "{*}title"), find_text("link") or next(iter(links), "")
        if not title or not url:
            raise ValueError("article without title or link")
        articles.append(
            Article(
                find_text("guid", "{*}id") or url,
                clean_text(title),
                clean_text(find_text("description", "{*}summary", "{*}content"))[:LONGEST_SUMMARY],
                clean_text(url),
                read_time(find_text("pubDate", "{*}published", "{*}updated")),
            )
        )
    return articles


def read_talk(text: bytes, symbols: list[str]) -> dict[str, int]:
    """gives back {symbol: mentions}, 0 = not in the 100. coins have .X behind it there, otherwise SOL is a stock"""
    names = {symbol if symbol in MARKETS["alpaca"].split() else f"{symbol}.X": symbol for symbol in symbols}
    match json.loads(text):
        case {"results": [_, *_] as rows}:
            pass
        case _:
            raise ValueError("no results in it")
    counts = dict.fromkeys(symbols, 0)
    for row in rows:
        match row:
            case {"ticker": str(ticker), "mentions": int(mentions)}:
                if ticker in names:
                    counts[names[ticker]] = mentions
            case _:
                raise ValueError("result without ticker or mentions")
    return counts


def find_symbols(text: str, symbols: list[str]) -> set[str]:
    return {
        symbol
        for symbol in symbols
        if re.search(rf"\b{symbol}\b", text)
        or (symbol in NAMES and re.search(rf"\b({NAMES[symbol]})\b", text, re.IGNORECASE))
    }


def save_articles(
    database: sqlite3.Connection, source: str, articles: list[Article], symbols: list[str], now: int
) -> int:
    """gives back how many are new. an article keeps its first text, so nothing in here knows the future"""
    count = 0
    for article in articles:
        # some feeds plan articles ahead
        published = min(article.published, now)
        count += database.execute(
            "insert or ignore into articles values (?, ?, ?, ?, ?, ?, ?)",
            (article.id, source, article.title, article.summary, article.url, published, now),
        ).rowcount
        # same article can come from another feed later, or with another text
        (text,) = database.execute(
            "select title || ' ' || summary from articles where id = ?", (article.id,)
        ).fetchone()
        found = find_symbols(text, symbols) | ({FEED_SYMBOLS.get(source, source)} & set(symbols))
        database.executemany(
            "insert or ignore into mentions values (?, ?, ?)", [(symbol, article.id, now) for symbol in found]
        )
    return count


def collect_news(database: sqlite3.Connection, feeds: dict[str, str], symbols: list[str]) -> tuple[int, str]:
    """1 broken feed doesnt stop the others. gives back (exit code, what happened)"""
    count, problems, exit_code = 0, [], 0
    # a few at once, otherwise slow ones together take longer than the timer allows
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        answers = {source: pool.submit(fetch_feed, url) for source, url in feeds.items()}
    for source, answer in answers.items():
        now = int(time.time() * 1000)
        database.execute("insert or ignore into feeds values (?, ?)", (source, now))
        try:
            if source in TALK_FEEDS:
                rows = [
                    (symbol, source, now, mentions) for symbol, mentions in read_talk(answer.result(), symbols).items()
                ]
                database.executemany("insert or ignore into talk values (?, ?, ?, ?)", rows)
            else:
                articles = read_feed(answer.result())
                if max((article.published for article in articles), default=0) < now - OLDEST_NEWS:
                    raise ValueError("nothing new in it for a long time")
                count += save_articles(database, source, articles, symbols, now)
            database.execute("update feeds set worked = ? where source = ?", (now, source))
        # OSError = no internet, or an error as answer. ParseError + bad dates = feed changed
        except (OSError, http.client.HTTPException, ElementTree.ParseError, ValueError) as problem:
            problems.append(f"{source}: {problem!r}")
            (worked,) = database.execute("select worked from feeds where source = ?", (source,)).fetchone()
            if now - worked > LONGEST_BROKEN:
                exit_code = 1
        database.commit()
    return exit_code, "\n".join([f"{count} new", *problems])


def get_talk(database: sqlite3.Connection, symbol: str, start: int, end: int) -> list[tuple[str, int, int, float]]:
    """(source, time of last count, mentions then, average mentions) between start + end, all milliseconds"""
    rows = database.execute(
        # sqlite takes mentions from the row that has max(time)
        "select source, max(time), mentions, avg(mentions) from talk "
        "where symbol = ? and time between ? and ? group by source having sum(mentions) > 0 order by source",
        (symbol, start, end),
    )
    return rows.fetchall()


def get_news(database: sqlite3.Connection, symbol: str, start: int, end: int) -> list[Article]:
    """what was published after start + already in here at end, newest first. both milliseconds"""
    rows = database.execute(
        "select id, title, summary, url, published from articles join mentions on article = id "
        "where symbol = ? and published >= ? and max(fetched, found) <= ? order by published desc, id",
        (symbol, start, end),
    )
    return [Article(*row) for row in rows]


def open_database(folder: pathlib.Path) -> sqlite3.Connection:
    """makes the tables when its new"""
    database = sqlite3.connect(folder / "news.sqlite")
    database.executescript(SCHEMA)
    # databases from before 27 december 2026 dont have it
    if "found" not in {row[1] for row in database.execute("pragma table_info(mentions)")}:
        database.execute("alter table mentions add column found integer not null default 0")
    return database


def write_time(milliseconds: int) -> str:
    return datetime.datetime.fromtimestamp(milliseconds / 1000).isoformat(" ", "minutes")


def main(folder: pathlib.Path, arguments: list[str]) -> int:
    symbols = list(dict.fromkeys(" ".join([*MARKETS.values(), ONLY_NEWS]).split()))
    if not arguments:
        feeds = FEEDS | {symbol: SYMBOL_FEED.format(symbol) for symbol in MARKETS["alpaca"].split()} | TALK_FEEDS
        exit_code, answer = collect_news(open_database(folder), feeds, symbols)
        print(answer)
        return exit_code
    _show, symbol, days = arguments
    if symbol not in symbols:
        raise ValueError(f"no news about {symbol}, only {', '.join(symbols)}")
    now = int(time.time() * 1000)
    database, start = open_database(folder), now - int(float(days) * DAY)
    for source, counted, mentions, average in get_talk(database, symbol, start, now):
        print(f"{write_time(counted)}  {source}: named {mentions}x in 24 hours, average {average:.0f}")
    for article in get_news(database, symbol, start, now):
        print(f"{write_time(article.published)}  {article.title}\n                  {article.url}")
    return 0


if __name__ == "__main__":
    if len(sys.argv) not in (2, 5) or sys.argv[2:3] not in ([], ["show"]):
        sys.exit(__doc__)
    sys.exit(main(pathlib.Path(sys.argv[1]), sys.argv[2:]))
