"""collects news + which coin or stock its about. trades nothing, bot.py doesnt use it (yet).

python3 news.py folder              1 run, gets every feed + saves what is new in folder/news.sqlite
python3 news.py folder show BTC 3   news about BTC of last 3 days, newest first

for later: get_news() gives a brain what was known about a symbol at some moment, so its also good for a backtest
"""

import datetime
import email.utils
import html
import http.client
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
}
# about 1 stock or fund, so everything in it counts for that one, also without its name
SYMBOL_FEED = "https://feeds.finance.yahoo.com/rss/2.0/headline?s={}&region=US&lang=en-US"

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
# some feeds stop getting news but keep answering, wsj does that since 2025. EFA gets some every few weeks
OLDEST_NEWS = 60 * DAY

SCHEMA = """
create table if not exists articles (
    id text primary key, source text not null, title text not null, summary text not null, url text not null,
    published integer not null, fetched integer not null
) strict;
create table if not exists mentions (
    symbol text not null, article text not null references articles, primary key (symbol, article)
) strict;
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


def read_feed(text: bytes) -> list[Article]:
    """rss 2.0. raises when an article misses smth, feed changed then"""
    articles = []
    for item in ElementTree.fromstring(text).iter("item"):
        title, url, published = (item.findtext(name, "").strip() for name in ("title", "link", "pubDate"))
        if not title or not url:
            raise ValueError("article without title or link")
        articles.append(
            Article(
                item.findtext("guid", "").strip() or url,
                clean_text(title),
                clean_text(item.findtext("description", ""))[:LONGEST_SUMMARY],
                clean_text(url),
                int(email.utils.parsedate_to_datetime(published).timestamp() * 1000),
            )
        )
    return articles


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
        found = find_symbols(f"{article.title} {article.summary}", symbols) | ({source} & set(symbols))
        database.executemany("insert or ignore into mentions values (?, ?)", [(symbol, article.id) for symbol in found])
    return count


def collect_news(database: sqlite3.Connection, feeds: dict[str, str], symbols: list[str]) -> tuple[int, str]:
    """1 broken feed doesnt stop the others. gives back (exit code, what happened)"""
    count, problems, exit_code = 0, [], 0
    for source, url in feeds.items():
        now = int(time.time() * 1000)
        database.execute("insert or ignore into feeds values (?, ?)", (source, now))
        try:
            articles = read_feed(fetch_feed(url))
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


def get_news(database: sqlite3.Connection, symbol: str, start: int, end: int) -> list[Article]:
    """what was published after start + already in here at end, newest first. both milliseconds"""
    rows = database.execute(
        "select id, title, summary, url, published from articles join mentions on article = id "
        "where symbol = ? and published >= ? and fetched <= ? order by published desc, id",
        (symbol, start, end),
    )
    return [Article(*row) for row in rows]


def open_database(folder: pathlib.Path) -> sqlite3.Connection:
    """makes the tables when its new"""
    database = sqlite3.connect(folder / "news.sqlite")
    database.executescript(SCHEMA)
    return database


def main(folder: pathlib.Path, arguments: list[str]) -> int:
    symbols = [symbol for text in MARKETS.values() for symbol in text.split()]
    if not arguments:
        feeds = FEEDS | {symbol: SYMBOL_FEED.format(symbol) for symbol in MARKETS["alpaca"].split()}
        exit_code, answer = collect_news(open_database(folder), feeds, symbols)
        print(answer)
        return exit_code
    _show, symbol, days = arguments
    if symbol not in symbols:
        raise ValueError(f"no news about {symbol}, only {', '.join(symbols)}")
    now = int(time.time() * 1000)
    for article in get_news(open_database(folder), symbol, now - int(float(days) * DAY), now):
        moment = datetime.datetime.fromtimestamp(article.published / 1000).isoformat(" ", "minutes")
        print(f"{moment}  {article.title}\n                  {article.url}")
    return 0


if __name__ == "__main__":
    if len(sys.argv) not in (2, 5) or sys.argv[2:3] not in ([], ["show"]):
        sys.exit(__doc__)
    sys.exit(main(pathlib.Path(sys.argv[1]), sys.argv[2:]))
