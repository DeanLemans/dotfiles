"""trades coins on hyperliquid (own wallet) + bitvavo, stocks + funds on alpaca. 1 decision per day.

everything it knows is in sqlite + at the exchange.

python3 bot.py folder exchange              1 run. exchange = hyperliquid, bitvavo or alpaca, w/ -paper = fake money
python3 bot.py folder exchange budget 100   gives it 100 euros (others: dollars) more, -100 takes them out

all besides bitvavo-paper + hyperliquid-paper need their key in folder/keys.json, see open_exchange.
run it as user of the bot, sqlite makes files. every exchange has its own money + files, <exchange>.txt = how its doing.
a file STOP in folder stops all of them
"""

import collections
import datetime
import http.client
import itertools
import json
import pathlib
import sqlite3
import sys
import time
import urllib.error
import uuid
from decimal import ROUND_DOWN, Decimal
from typing import NamedTuple

from exchange import DAY, MINUTE, Candle, Exchange, open_exchange

# what it can pick from. add or remove whatever you want: it sells what isnt in here anymore
MARKETS = {
    "bitvavo": "BTC ETH XRP SOL ADA DOGE LTC LINK DOT XLM BCH TRX",
    # more = also in HYPERLIQUID_MARKETS
    "hyperliquid": "BTC ETH SOL ZEC HYPE",
    # usa, tech, europe + japan, poor countries, gold, silver, bonds, oil, then normal stocks
    "alpaca": "SPY QQQ EFA EEM GLD SLV TLT USO AAPL MSFT NVDA AMZN GOOGL ASML",
}
# has at most this many at once, each gets same part of the money
SLOTS = 5

# strategy: these 3 numbers + choose_markets
AVERAGE_DAYS = 50
BAND = Decimal("0.02")
MOVEMENT_DAYS = 30

# exchanges take an order until 10 seconds after `created`, rest is for slow answers
ORDER_CAN_STILL_ARRIVE = MINUTE
# minimum orders. less, and what it buys is too small to sell after a drop
SMALLEST_FIRST_BUY = 2
BIGGEST_PRICE_CHANGE = Decimal("0.5")
# price of an old day only changes that much when 1 share became more shares, or new coins
BIGGEST_CORRECTION = Decimal("0.2")
# stops buying when less than this part of highest point is left
SMALLEST_PART_LEFT = Decimal("0.4")
# longer than 1 day = missed a decision
MAX_TROUBLE_SECONDS = 26 * 60 * 60

HALTED, TOO_MANY_REQUESTS = 409, 429

# start of every order id, shows which orders on the account are from the bot
ORDER_ID_PREFIX = "b07b07b0"
SCHEMA = """
create table if not exists budget (time integer not null, money text not null) strict;
create table if not exists orders (
    id text primary key,
    day integer not null,
    market text not null,
    created integer not null,
    side text not null check (side in ('buy', 'sell')),
    amount text not null,
    state text not null check (state in ('planned', 'done', 'dead', 'empty')),
    coins text, money text, fee text
) strict;
-- exchange said yes to these
create table if not exists accepted (id text primary key references orders) strict;
-- rank: 1 = strongest, null = doesnt want it. problem: does nothing with it that day
create table if not exists decisions (
    day integer not null,
    market text not null,
    price text, decimals integer, rank integer, problem text,
    primary key (day, market)
) strict;
create table if not exists days (day integer primary key, budget text not null, value text not null) strict;
create table if not exists trouble (since integer not null) strict;"""


class Later(Exception):
    """nothing wrong, next run looks again"""


class Refused(Exception):
    """i have to look"""


class Pot(NamedTuple):
    """what the bot has. rest of the account is mine"""

    budget: Decimal
    money: Decimal
    coins: dict[str, Decimal]
    # markets where last order was a buy. not amount of coins: a sell that filled for a part has to go on
    held: set[str]

    def get_value(self, prices: dict[str, Decimal]) -> Decimal:
        return self.money + sum(coins * prices[market] for market, coins in self.coins.items() if coins)


def is_uptrend(closes: list[Decimal], is_held: bool) -> bool:
    """closes: oldest first, check_candles makes sure there are enough. between the 2 lines the answer stays is_held"""
    average = sum(closes[-AVERAGE_DAYS:], Decimal(0)) / AVERAGE_DAYS
    return closes[-1] > average * (1 - BAND if is_held else 1 + BAND)


def get_strength(closes: list[Decimal]) -> Decimal:
    """how far above average, counted in normal days. otherwise the wildest coin always wins"""
    average = sum(closes[-AVERAGE_DAYS:], Decimal(0)) / AVERAGE_DAYS
    recent = closes[-MOVEMENT_DAYS - 1 :]
    movements = [abs(after / before - 1) for before, after in itertools.pairwise(recent)]
    return (closes[-1] / average - 1) / (sum(movements, Decimal(0)) / MOVEMENT_DAYS)


def choose_markets(closes: dict[str, list[Decimal]], held: set[str], slots: int) -> list[str]:
    """the brain. gives back what it wants to have, strongest first. everything else gets sold.

    only swaps when smth it has isnt in the best 2 * slots anymore, every swap costs fee
    """
    uptrends = [market for market in closes if is_uptrend(closes[market], market in held)]
    ranking = sorted(uptrends, key=lambda market: get_strength(closes[market]), reverse=True)
    kept = [market for market in ranking[: 2 * slots] if market in held]
    new = [market for market in ranking if market not in held]
    wanted = (kept + new)[:slots]
    return [market for market in ranking if market in wanted]


def is_rejected(problem: Exception) -> bool:
    """4xx = exchange said no, trying again doesnt help"""
    return (
        isinstance(problem, urllib.error.HTTPError)
        and 400 <= problem.code < 500
        and problem.code not in (HALTED, TOO_MANY_REQUESTS)
    )


def update_planned_orders(database: sqlite3.Connection, exchange: Exchange, market: str) -> None:
    """asks exchange what happened to every planned order, writes it down.

    raises Later when an order isnt finished, Refused when exchange has a bot order the database doesnt know
    """
    now = exchange.get_time()
    exchange_orders = {order.id: order for order in exchange.get_orders(market)}
    states = dict(database.execute("select id, state from orders where market = ?", (market,)))
    for order_id in exchange_orders:
        if order_id.startswith(ORDER_ID_PREFIX) and states.get(order_id, "dead") == "dead":
            raise Refused(f"exchange has order {order_id}, database doesnt know that. old backup?")
    for order_id, created in database.execute(
        "select id, created from orders where state = 'planned' and market = ?", (market,)
    ).fetchall():
        order = exchange_orders.get(order_id)
        if order is None and now < created + ORDER_CAN_STILL_ARRIVE:
            raise Later(f"order {order_id} can still arrive")
        elif order is None and database.execute("select 1 from accepted where id = ?", (order_id,)).fetchone():
            # otherwise it buys again every hour
            raise Refused(
                f"exchange took order {order_id}, but doesnt show it. right account? "
                "really not there: make its state 'dead' in table orders"
            )
        elif order is None:
            database.execute("update orders set state = 'dead' where id = ?", (order_id,))
        elif not order.is_finished:
            raise Later(f"order {order_id} still {order.status}")
        elif order.coins == 0:
            database.execute("update orders set state = 'empty' where id = ?", (order_id,))
        elif order.fee_currency != market.split("-")[1]:
            raise Refused(f"fee of order {order_id} is in {order.fee_currency}")
        else:
            database.execute(
                "update orders set state = 'done', coins = ?, money = ?, fee = ? where id = ?",
                (str(order.coins), str(order.money), str(order.fee), order_id),
            )
        database.commit()


def count_pot(database: sqlite3.Connection) -> Pot:
    """less than the smallest amount it can sell isnt from the bot anymore: hyperliquid sells that by itself every night"""
    budget = sum((Decimal(money) for (money,) in database.execute("select money from budget")), Decimal(0))
    left, all_coins, held = budget, collections.defaultdict(Decimal), set()
    for market, side, coins, money, fee, decimals in database.execute(
        "select market, side, coins, money, fee, decimals from orders left join decisions using (day, market) "
        "where state = 'done' order by day, orders.rowid"
    ):
        sign = 1 if side == "buy" else -1
        all_coins[market] += sign * Decimal(coins)
        left -= sign * Decimal(money) + Decimal(fee)
        if decimals is not None and 0 < all_coins[market] < Decimal(1).scaleb(-decimals):
            all_coins[market] = Decimal(0)
        if side == "buy" and all_coins[market]:
            held.add(market)
        else:
            held.discard(market)
    return Pot(budget, left, all_coins, held)


def check_balances(database: sqlite3.Connection, exchange: Exchange) -> None:
    """raises Refused when account has less than the bot thinks"""
    pot = count_pot(database)
    balances = exchange.get_balances()
    if count_pot(database) != pot or database.execute("select 1 from orders where state = 'planned'").fetchone():
        raise Later("another run traded in the meantime")
    if balances[exchange.currency] < pot.money:
        raise Refused(f"less on the account than bot should have, {exchange.currency}")
    for market, coins in pot.coins.items():
        if balances[market.split("-")[0]] < coins:
            raise Refused(f"less on the account than bot should have, {market}")


def check_candles(candles: list[Candle], now: int, exchange: Exchange) -> None:
    """raises Refused when finished candles are too few, too old, have holes or a strange price"""
    if len(candles) < AVERAGE_DAYS:
        raise Refused(f"only {len(candles)} candles")
    before, last = candles[-2:]
    if now - last.opened > exchange.longest_candle_age:
        raise Refused("candle too old")
    if last.opened - candles[-AVERAGE_DAYS].opened > exchange.longest_50_candles:
        raise Refused("too many days missing")
    if abs(last.close / before.close - 1) > BIGGEST_PRICE_CHANGE:
        raise Refused(f"price went from {before.close} to {last.close} in 1 day")
    if len({candle.close for candle in candles[-MOVEMENT_DAYS - 1 :]}) == 1:
        raise Refused(f"same price for {MOVEMENT_DAYS} days")


def check_correction(database: sqlite3.Connection, market: str, candles: list[Candle]) -> None:
    """raises Refused when price of an old day isnt what it was. then amount of coins in database is wrong too"""
    row = database.execute(
        "select day, price from decisions where market = ? and price is not null order by day desc limit 1", (market,)
    ).fetchone()
    if row is None:
        return
    day, price = row[0], Decimal(row[1])
    for candle in candles:
        if candle.opened == day and abs(candle.close / price - 1) > BIGGEST_CORRECTION:
            raise Refused(
                f"price of an old day was {price}, now {candle.close}. split? "
                "fix coins in table orders, then delete the market from table decisions"
            )


def get_part_left(database: sqlite3.Connection, budget: Decimal, value: Decimal) -> Decimal:
    """gives back value now / highest point, 1 = its the highest now.

    counts like price of 1 share, so putting in or taking out money changes nothing
    """
    days = [tuple(map(Decimal, row)) for row in database.execute("select budget, value from days order by day")]
    share_price = highest_share_price = Decimal(1)
    for (budget_before, value_before), (budget_after, value_after) in zip(days, days[1:] + [(budget, value)]):
        share_price *= (value_after - budget_after + budget_before) / value_before
        highest_share_price = max(highest_share_price, share_price)
    return share_price / highest_share_price


def check_loss_before_buy(database: sqlite3.Connection, budget: Decimal, value: Decimal) -> None:
    """raises Refused when too much is lost since highest point. never call it for a sell, thats the way out"""
    part_left = get_part_left(database, budget, value)
    if part_left < SMALLEST_PART_LEFT:
        raise Refused(f"lost {100 * (1 - part_left):.0f}% since highest point")


def get_last_prices(database: sqlite3.Connection) -> dict[str, Decimal]:
    """price of every market at its last decision"""
    # sqlite takes price from the row that has max(day)
    rows = database.execute("select market, price, max(day) from decisions where price is not null group by market")
    return {market: Decimal(price) for market, price, _day in rows}


def get_owned_markets(database: sqlite3.Connection, minimum_order: Decimal) -> list[str]:
    """without what is too small to sell, that stays there forever"""
    prices = get_last_prices(database)
    return [
        market
        for market, coins in count_pot(database).coins.items()
        if coins and (market not in prices or coins * prices[market] >= minimum_order)
    ]


def decide(database: sqlite3.Connection, exchange: Exchange, markets: list[str], slots: int) -> int:
    """looks at last finished day, writes down what it wants to have. gives back that day.

    1 broken market doesnt stop the others. raises Refused when all of them are, then nothing is written
    """
    now = exchange.get_time()
    (last_day,) = database.execute("select max(day) from days").fetchone()
    # next candle cant be finished yet
    if last_day is not None and now < last_day + 2 * DAY:
        return last_day
    pot = count_pot(database)
    candles, decimals, problems = {}, {}, {}
    for market in dict.fromkeys(markets + get_owned_markets(database, exchange.minimum_order)):
        try:
            # before the candles: hyperliquid answers 500 there for a pair that doesnt exist
            is_trading, decimals[market] = exchange.get_market(market)
            if not is_trading:
                raise Refused("halted")
            found = [candle for candle in exchange.get_daily_candles(market) if candle.opened + DAY <= now]
            check_candles(found, now, exchange)
            if pot.coins[market]:
                check_correction(database, market, found)
            candles[market] = found
        except (Refused, urllib.error.HTTPError) as problem:
            if isinstance(problem, urllib.error.HTTPError) and not is_rejected(problem):
                raise
            problems[market] = str(problem)
    if set(problems.values()) == {"halted"} and not candles:
        raise Later("everything is halted")
    if not candles:
        raise Refused(describe_problems(problems))
    day = max(found[-1].opened for found in candles.values())
    if last_day is not None and day <= last_day:
        return last_day

    prices = get_last_prices(database) | {market: found[-1].close for market, found in candles.items()}
    value = pot.get_value(prices)
    if pot.money < SMALLEST_FIRST_BUY * exchange.minimum_order and all(
        coins * prices[market] < exchange.minimum_order for market, coins in pot.coins.items() if coins
    ):
        raise Refused(f"only {value:.2f} left, too small to do anything")
    closes = {market: [candle.close for candle in found] for market, found in candles.items() if market in markets}
    wanted = choose_markets(closes, pot.held, slots)
    for market in candles:
        rank = wanted.index(market) + 1 if market in wanted else None
        # ignore: another run can be first
        database.execute(
            "insert or ignore into decisions values (?, ?, ?, ?, ?, null)",
            (day, market, str(prices[market]), decimals[market], rank),
        )
    for market, problem in problems.items():
        database.execute("insert or ignore into decisions values (?, ?, null, null, null, ?)", (day, market, problem))
    database.execute("insert or ignore into days values (?, ?, ?)", (day, str(pot.budget), str(value)))
    database.commit()
    return day


def choose_order(
    database: sqlite3.Connection, day: int, slots: int, skipped: set[str], minimum_order: Decimal
) -> tuple[str, str, Decimal] | None:
    """next step to what it decided that day: (market, side, amount). first sells, buys need that money. None = got there"""
    pot = count_pot(database)
    traded = {
        market for (market,) in database.execute("select market from orders where day = ? and state = 'done'", (day,))
    }
    decisions = database.execute(
        "select market, price, decimals, rank from decisions where day = ? and problem is null order by rank", (day,)
    ).fetchall()
    decisions = [row for row in decisions if row[0] not in traded | skipped]
    for market, price, decimals, rank in decisions:
        if rank is None:
            # round first, that can push it under the minimum
            coins = pot.coins[market].quantize(Decimal(1).scaleb(-decimals), ROUND_DOWN)
            if coins * Decimal(price) >= minimum_order:
                return market, "sell", coins

    # everything it could sell is sold here, so whats left of these is too small + doesnt need a slot
    full_slots = pot.held - {market for market, _price, _decimals, rank in decisions if rank is None}
    wanted = [market for market, _price, _decimals, rank in decisions if rank is not None]
    empty_slots = slots - len(full_slots)
    if empty_slots > 0:
        candidates = [market for market in wanted if market not in full_slots]
        parts = min(empty_slots, int(pot.money // (SMALLEST_FIRST_BUY * minimum_order)))
    else:
        candidates = [market for market in wanted if market in full_slots]
        parts = min(len(candidates), int(pot.money // minimum_order))
    if not candidates or parts < 1:
        return None
    check_loss_before_buy(database, pot.budget, pot.get_value(get_last_prices(database)))
    return candidates[0], "buy", (pot.money / parts).quantize(Decimal("0.01"), ROUND_DOWN)


def plan_order(
    database: sqlite3.Connection, day: int, slots: int, skipped: set[str], minimum_order: Decimal, created: int
) -> tuple[str, str, str, Decimal] | None:
    """writes next order down, gives back (market, id, side, amount).

    has to be on disk before it goes out, otherwise a crash forgets the order
    """
    with database:
        # nobody else can write until its done, so 2 runs at once cant spend same money
        database.execute("begin immediate")
        if database.execute("select 1 from orders where state = 'planned'").fetchone():
            raise Later("another run is busy with an order")
        order = choose_order(database, day, slots, skipped, minimum_order)
        if order is None:
            return None
        market, side, amount = order
        (tries,) = database.execute(
            "select count(*) from orders where day = ? and market = ?", (day, market)
        ).fetchone()
        order_id = ORDER_ID_PREFIX + str(uuid.uuid5(uuid.NAMESPACE_URL, f"{market} {day} {tries}"))[8:]
        database.execute(
            "insert into orders (id, day, market, created, side, amount, state) values (?, ?, ?, ?, ?, ?, 'planned')",
            (order_id, day, market, created, side, str(amount)),
        )
    return market, order_id, side, amount


def describe_problems(problems: dict[str, str]) -> str:
    return ", ".join(f"{market}: {problem}" for market, problem in problems.items())


def trade_once(database: sqlite3.Connection, exchange: Exchange, markets: list[str], slots: int = SLOTS) -> str:
    """decides once per day, then sends orders until it has what it wants. gives back what it did.

    safe to call again for the same day, at most 1 order per market gets filled. raises Later or Refused
    """
    planned = [market for (market,) in database.execute("select market from orders where state = 'planned'")]
    for market in dict.fromkeys([*markets, *planned, *get_owned_markets(database, exchange.minimum_order)]):
        update_planned_orders(database, exchange, market)
    check_balances(database, exchange)
    # after the checks: orders at exchange but no budget here = lost database
    if not database.execute("select 1 from budget").fetchone():
        return f"waiting: no budget yet for {exchange.name}, see bot.py"
    day = decide(database, exchange, markets, slots)

    answers, skipped = [], set()
    if not exchange.is_open():
        answers.append("closed")
    else:
        while True:
            created = exchange.get_time()
            order = plan_order(database, day, min(slots, len(markets)), skipped, exchange.minimum_order, created)
            if order is None:
                break
            market, order_id, side, amount = order
            try:
                exchange.send_market_order(market, order_id, side, amount, created)
            except urllib.error.HTTPError as problem:
                if not is_rejected(problem) and problem.code != HALTED:
                    raise
                # never got in. others go on, this one tomorrow
                database.execute("update orders set state = 'dead' where id = ?", (order_id,))
                database.execute(
                    "update decisions set problem = ? where day = ? and market = ?", (str(problem), day, market)
                )
                database.commit()
                continue
            database.execute("insert into accepted values (?)", (order_id,))
            database.commit()
            update_planned_orders(database, exchange, market)
            if database.execute("select state from orders where id = ?", (order_id,)).fetchone() == ("empty",):
                skipped.add(market)
            else:
                answers.append(f"{side} {amount} {market}")
    problems = dict(
        database.execute("select market, problem from decisions where day = ? and problem is not null", (day,))
    )
    if problems:
        raise Refused(", ".join([*answers, describe_problems(problems)]))
    if skipped:
        raise Later(", ".join([*answers, f"nothing filled of {', '.join(sorted(skipped))}"]))
    return ", ".join(answers) or "nothing to do"


def add_budget(database: sqlite3.Connection, money: Decimal) -> None:
    """minus = i take money out. bot only counts with it, i move the real money myself"""
    if not money.is_finite() or money == 0:
        raise ValueError(f"budget of {money}")
    database.execute("insert into budget values (?, ?)", (int(time.time() * 1000), str(money)))
    database.commit()


def describe_bot(database: sqlite3.Connection, name: str, answer: str) -> str:
    """rows for dashboard, most important first bc its box is small. value counts with price of last decision"""
    now = datetime.datetime.fromtimestamp(time.time()).isoformat(" ", "minutes")
    label = name.removesuffix("-paper")
    # 1 row, whatever exchange sent
    rows = [("run", f"{now}, {' '.join(answer.split())}")]
    if database.execute("select 1 from days").fetchone():
        pot, prices = count_pot(database), get_last_prices(database)
        value = pot.get_value(prices)
        worth = {market.split("-")[0]: coins * prices[market] for market, coins in pot.coins.items() if coins}
        biggest_first = sorted(worth.items(), key=lambda row: row[1], reverse=True)
        parts = [f"{symbol} {money:.2f}" for symbol, money in biggest_first if money >= Decimal("0.01")]
        part_left = get_part_left(database, pot.budget, value)
        rows = [
            (label, f"{'fake ' if name != label else ''}{value:.2f}, budget {pot.budget}, {value - pot.budget:+.2f}"),
            ("has", ", ".join([*parts, f"money {pot.money:.2f}"])),
            *rows,
            ("left", f"{100 * part_left:.0f}% of highest, no buys under {100 * SMALLEST_PART_LEFT:.0f}%"),
        ]
    else:
        rows.insert(0, (label, "no decision yet"))
    # same columns as print_row in server-status
    return "".join(f"  {name:<9} {text}\n" for name, text in rows)


def open_database(folder: pathlib.Path, name: str) -> sqlite3.Connection:
    """makes the tables when its new"""
    database = sqlite3.connect(folder / f"{name}.sqlite")
    database.executescript(SCHEMA)
    return database


def trade_or_explain(
    database: sqlite3.Connection, exchange: Exchange, markets: list[str], slots: int
) -> tuple[int, str]:
    """trade_once, but problems become text. gives back (exit code, what happened)"""
    try:
        answer = trade_once(database, exchange, markets, slots)
        database.execute("delete from trouble")
        database.commit()
        return 0, answer
    except Refused as problem:
        return 1, f"refused: {problem}"
    # OSError = no internet, or exchange answered with an error
    except (Later, OSError, http.client.HTTPException, json.JSONDecodeError) as problem:
        database.rollback()
        database.execute("insert into trouble select ? where not exists (select 1 from trouble)", (int(time.time()),))
        database.commit()
        (since,) = database.execute("select since from trouble").fetchone()
        is_too_long = time.time() - since > MAX_TROUBLE_SECONDS
        return 1 if is_rejected(problem) or is_too_long else 0, f"next time: {problem!r}"


def main(folder: pathlib.Path, exchange: Exchange, markets: list[str], slots: int = SLOTS) -> int:
    """1 run, prints what happened. gives back exit code: 0 = fine or next hour tries again, 1 = i have to look"""
    database = open_database(folder, exchange.name)
    if (folder / "STOP").exists():
        exit_code, answer = 0, "waiting: file STOP"
    else:
        exit_code, answer = trade_or_explain(database, exchange, markets, slots)
    print(answer)
    (folder / f"{exchange.name}.txt").write_text(describe_bot(database, exchange.name, answer))
    return exit_code


if __name__ == "__main__":
    if len(sys.argv) not in (3, 5) or sys.argv[3:4] not in ([], ["budget"]):
        sys.exit(__doc__)
    folder = pathlib.Path(sys.argv[1])
    exchange = open_exchange(sys.argv[2], folder)
    if len(sys.argv) == 5:
        add_budget(open_database(folder, exchange.name), Decimal(sys.argv[4]))
    else:
        symbols = MARKETS[exchange.name.removesuffix("-paper")].split()
        sys.exit(main(folder, exchange, [f"{symbol}-{exchange.currency}" for symbol in symbols]))
