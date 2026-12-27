import collections
import contextlib
import copy
import functools
import http.client
import io
import json
import pathlib
import random
import sqlite3
import subprocess
import sys
import tempfile
import unittest
import urllib.error
from decimal import Decimal
from types import SimpleNamespace
from unittest import mock

import bot
from exchange import DAY, HOUR, MINUTE, Bitvavo, BitvavoPaper, Candle, Market

FEE = Decimal("0.003")
# time, open, high, low, close, volume. last one was still running
ROWS = json.loads(pathlib.Path(__file__).with_name("BTC-EUR.json").read_text())[:-1]
FAULTS = ("lost", "late", "crash", "unsettled")


class Lost(Exception):
    """no answer from exchange"""


class Crash(Exception):
    """process is gone"""


class FakeBitvavo(Bitvavo):
    """market orders fill at open of running candle. fault_chance = chance that smth goes wrong, for each thing"""

    def __init__(self, rows, euros, coins=0, dice=None, fault_chance=0.0):
        self.rows, self.euros = rows, Decimal(euros)
        self.balances = collections.defaultdict(Decimal, BTC=Decimal(coins))
        # market: rows, besides BTC-EUR
        self.other_rows = {}
        self.dice, self.fault_chance = dice, fault_chance
        self.cancel_status_dice = random.Random(5)
        self.filled_orders, self.late_orders, self.now, self.today = {}, [], 0, 0
        # which part of the next orders gets filled before bitvavo cancels them
        self.filled_parts = []
        self.fault_counts = dict.fromkeys(FAULTS, 0)

    @property
    def coins(self):
        return self.balances["BTC"]

    @coins.setter
    def coins(self, coins):
        self.balances["BTC"] = coins

    def get_price(self, market):
        return Decimal(self.other_rows.get(market, self.rows)[self.today][1])

    def happens(self, fault):
        if not self.dice or self.dice.random() >= self.fault_chance:
            return False
        self.fault_counts[fault] += 1
        return True

    def step(self):
        """every question takes time, and can get lost"""
        if not self.dice:
            return
        self.now += self.dice.randrange(200, 3000)
        for late_order in [late_order for late_order in self.late_orders if late_order[0] <= self.now]:
            self.late_orders.remove(late_order)
            self.fill(*late_order[1:])
        if self.happens("lost"):
            raise Lost

    def get_time(self):
        self.step()
        return self.now

    def get_daily_candles(self, market):
        self.step()
        return make_candles(self.other_rows.get(market, self.rows)[max(0, self.today - 60) : self.today + 1])

    def get_market(self, market):
        self.step()
        return Market(True, 8)

    def get_balances(self):
        self.step()
        return collections.defaultdict(Decimal, self.balances, EUR=self.euros)

    def get_orders(self, market):
        self.step()
        by_hand = {
            "status": "filled",
            "filledAmount": "1",
            "filledAmountQuote": "1",
            "feePaid": "0",
            "feeCurrency": "EUR",
        }
        by_hand["fills"] = []
        orders = [by_hand, {**by_hand, "clientOrderId": "11111111-of-another-program"}]
        for order_id, order in self.filled_orders.items():
            if order["market"] != market:
                continue
            is_settled = not self.happens("unsettled")
            fee = order["feePaid"] if is_settled else "0"
            orders.append({**order, "clientOrderId": order_id, "fills": [{"settled": is_settled}], "feePaid": fee})
        return [self.read_order(order) for order in orders]

    def send_market_order(self, market, order_id, side, amount, created):
        self.step()
        # minimum in coins follows the price too late, so it can be above 5 euros
        if side == "buy":
            assert amount >= 5, "below minimum"
        else:
            assert amount * self.get_price(market) >= Decimal("5.2"), "below minimum"
        if self.now > created + 10_000:
            raise Lost
        if self.happens("late"):
            arrives = self.dice.randrange(self.now, created + 10_001)
            self.late_orders.append((arrives, market, order_id, side, amount))
            raise Lost
        self.fill(market, order_id, side, amount)
        if self.happens("lost"):
            raise Lost
        if self.happens("crash"):
            raise Crash

    def fill(self, market, order_id, side, amount):
        # exchange only promises this for open orders
        assert order_id not in self.filled_orders, "same id twice"
        price, symbol = self.get_price(market), market.split("-")[0]
        part = self.filled_parts.pop(0) if self.filled_parts else Decimal(1)
        if part < 1:
            amount = (amount * part).quantize(Decimal("0.01") if side == "buy" else Decimal("1e-8"))
        if side == "buy":
            euros, fee = amount * (1 - FEE), amount * FEE
            coins = (euros / price).quantize(Decimal("1e-8"))
            self.euros -= amount
            self.balances[symbol] += coins
        else:
            coins, euros = amount, amount * price
            fee = euros * FEE
            self.euros += euros - fee
            self.balances[symbol] -= amount
        assert self.euros >= 0 and self.balances[symbol] >= 0
        canceled = ("canceled", "expired", "cancelOnSpreadProtection")
        self.filled_orders[order_id] = {
            "market": market,
            "status": "filled" if part == 1 else self.cancel_status_dice.choice(canceled),
            "filledAmount": str(coins),
            "filledAmountQuote": str(euros),
            "feePaid": str(fee),
            "feeCurrency": "EUR",
            "filled_on": self.today,
        }


def make_candles(rows):
    return [Candle(row[0], Decimal(row[4])) for row in rows]


# prices of btc from other years, so every market moves different
OFFSETS = {f"C{offset}-EUR": offset for offset in (150, 400, 620, 890, 1130, 1400, 1650)}
MANY_MARKETS = ["BTC-EUR", *OFFSETS]


def add_other_markets(exchange):
    for market, offset in OFFSETS.items():
        # starts over at the end
        exchange.other_rows[market] = [[row[0], *other[1:]] for row, other in zip(ROWS, ROWS[offset:] + ROWS[:offset])]


def replay_many(start=300, end=900, slots=3, markets=MANY_MARKETS, fault_chance=0.0, seed=0):
    """like replay, but swaps between all of them"""
    exchange = FakeBitvavo(ROWS, 1000, 0, random.Random(seed) if fault_chance else None, fault_chance)
    add_other_markets(exchange)
    database = sqlite3.connect(":memory:")
    database.executescript(bot.SCHEMA)
    database.execute("insert into budget values (0, '1000')")
    database.commit()
    for today in range(start, end):
        trade_day(database, exchange, today, markets, slots)
    return exchange, database


def trade_day(database, exchange, today, markets, slots):
    exchange.today, exchange.now = today, ROWS[today][0] + MINUTE
    for _ in range(300):
        try:
            return bot.trade_once(database, exchange, markets, slots)
        except (Lost, Crash, bot.Later):
            database.rollback()
            exchange.now += exchange.dice.choice((1000, 30_000))
    raise AssertionError("never finished")


def get_wallet(exchange):
    return {f"{symbol}-EUR": coins for symbol, coins in exchange.balances.items() if coins}


def trade_btc(database, exchange):
    return bot.trade_once(database, exchange, ["BTC-EUR"], 1)


def replay(rows=ROWS, fault_chance=0.0, seed=0, start=300, end=900, own=(0, 0)):
    """runs bot on every day from start until end. own = my euros + coins on the same account"""
    exchange = FakeBitvavo(rows, 100 + own[0], own[1], random.Random(seed) if fault_chance else None, fault_chance)
    database = sqlite3.connect(":memory:")
    database.executescript(bot.SCHEMA)
    database.execute("insert into budget values (0, '100')")
    database.commit()
    for today in range(start, end):
        exchange.today, exchange.now = today, rows[today][0] + MINUTE
        for _ in range(300):
            try:
                trade_btc(database, exchange)
                break
            except (Lost, Crash, bot.Later):
                database.rollback()
                exchange.now += exchange.dice.choice((1000, 30_000))
        else:
            raise AssertionError("never finished")
    return exchange, database


@functools.cache
def every_day(start, end):
    """replay(end=today) for every today, but with 1 replay. database as bytes"""
    replays = {}
    exchange, database = replay(start=start, end=start)
    for today in range(start, end):
        replays[today] = copy.deepcopy(exchange, {id(exchange.rows): exchange.rows}), database.serialize()
        exchange.today, exchange.now = today, ROWS[today][0] + MINUTE
        trade_btc(database, exchange)
    return replays


def day_before(today, own=(0, 0), days=(300, 660)):
    """same as replay(end=today), but faster"""
    exchange, database_bytes = every_day(*days)[today]
    exchange = copy.deepcopy(exchange, {id(exchange.rows): exchange.rows})
    exchange.euros += own[0]
    exchange.coins += own[1]
    database = sqlite3.connect(":memory:")
    database.deserialize(database_bytes)
    return exchange, database


def get_euros_and_coins(database):
    pot = bot.count_pot(database)
    return pot.money, pot.coins["BTC-EUR"]


def first_buy():
    return next(today for today in range(300, 600) if len(day_before(today + 1)[0].filled_orders) == 1)


class Test(unittest.TestCase):
    def test_every_day_is_same_as_replay(self):
        for today in (300, 333, 480, 659):
            (fast, fast_database), (slow, slow_database) = day_before(today), replay(end=today)
            self.assertEqual((fast.euros, fast.coins, fast.filled_orders), (slow.euros, slow.coins, slow.filled_orders))
            self.assertEqual(list(fast_database.iterdump()), list(slow_database.iterdump()))

    def test_same_with_faults_and_own_money(self):
        clean, clean_database = replay()
        self.assertEqual((clean.euros, clean.coins), get_euros_and_coins(clean_database))
        total_faults = dict.fromkeys(FAULTS, 0)
        for seed in range(40):
            dirty, database = replay(fault_chance=0.15, seed=seed, own=(1000, 1))
            for fault, count in dirty.fault_counts.items():
                total_faults[fault] += count
            self.assertEqual(get_euros_and_coins(database), get_euros_and_coins(clean_database))
            self.assertEqual((dirty.euros - 1000, dirty.coins - 1), (clean.euros, clean.coins))
            days = [order["filled_on"] for order in dirty.filled_orders.values()]
            self.assertEqual(len(days), len(set(days)))
        self.assertGreater(min(total_faults.values()), 20, total_faults)

    def test_future_changes_nothing(self):
        def get_orders(rows, end):
            return replay(rows, end=end)[1].execute("select day, side, amount from orders").fetchall()

        for cut in range(400, 700, 10):
            row = ROWS[cut - 1]
            for close in ("1", "9e9"):
                changed = [row[0], row[1], row[1], row[1], close, "0"]
                self.assertEqual(get_orders(ROWS[:cut], cut), get_orders(ROWS[: cut - 1] + [changed], cut))

    def test_refuses(self):
        exchange, database = replay(end=700)
        exchange.today += 1
        exchange.now = ROWS[exchange.today][0] + MINUTE
        exchange.now += 3 * DAY
        with self.assertRaisesRegex(bot.Refused, "too old"):
            trade_btc(database, exchange)
        exchange.now -= 3 * DAY
        exchange.coins = exchange.euros = Decimal(0)
        with self.assertRaisesRegex(bot.Refused, "less on"):
            trade_btc(database, exchange)

    def start_second_run_inside(self, method, crash=False, pause=0):
        """2nd run starts when 1st one calls `method`. gives back most orders on 1 day"""
        most_orders = 0
        for today in range(300, 500):
            exchange, database = day_before(today, own=(1000, 1))
            orders_before = len(exchange.filled_orders)
            exchange.dice = random.Random(today)
            exchange.today, exchange.now = today, ROWS[today][0] + MINUTE
            real_method, real_send = getattr(exchange, method), exchange.send_market_order
            has_second_run_started = False

            def send_then_crash(*order):
                real_send(*order)
                raise Crash

            def run_second_first(*arguments):
                nonlocal has_second_run_started
                if not has_second_run_started:
                    has_second_run_started = True
                    exchange.now += pause
                    send_before = exchange.send_market_order
                    if crash:
                        exchange.send_market_order = send_then_crash
                    with contextlib.suppress(Crash, bot.Later):
                        trade_btc(database, exchange)
                    database.rollback()
                    exchange.send_market_order = send_before
                return real_method(*arguments)

            setattr(exchange, method, run_second_first)
            with contextlib.suppress(sqlite3.IntegrityError, bot.Refused, bot.Later, Lost):
                trade_btc(database, exchange)
            most_orders = max(most_orders, len(exchange.filled_orders) - orders_before)
        return most_orders

    def test_two_runs_at_once(self):
        for method in ("get_orders", "get_daily_candles", "get_balances", "send_market_order"):
            for crash in (False, True):
                with self.subTest(method=method, crash=crash):
                    self.assertEqual(self.start_second_run_inside(method, crash), 1)

    def test_hangs_before_sending(self):
        for pause in (5_000, 30_000, 70_000, 600_000):
            with self.subTest(pause=pause):
                self.assertLessEqual(self.start_second_run_inside("send_market_order", pause=pause), 1)

    def test_old_backup(self):
        def count_orders(some_database):
            return some_database.execute("select count(*) from orders").fetchone()[0]

        refused = same = 0
        for back in range(500, 640, 3):
            exchange, database = day_before(back + 9)
            old = day_before(back)[1]
            orders_before = len(exchange.filled_orders)
            exchange.today += 1
            exchange.now = ROWS[exchange.today][0] + MINUTE
            if count_orders(old) < count_orders(database):
                with self.assertRaisesRegex(bot.Refused, "old backup"):
                    trade_btc(old, exchange)
                self.assertEqual(len(exchange.filled_orders), orders_before)
                refused += 1
                # repair: missing orders by hand as planned, next run gets the rest from exchange
                known_ids = {order_id for (order_id,) in old.execute("select id from orders")}
                for order_id, order in exchange.filled_orders.items():
                    if order_id not in known_ids:
                        old.execute(
                            "insert into orders (id, day, market, created, side, amount, state) values (?, ?, 'BTC-EUR', 0, ?, '0', 'planned')",
                            (
                                order_id,
                                ROWS[order["filled_on"] - 1][0],
                                database.execute("select side from orders where id = ?", (order_id,)).fetchone()[0],
                            ),
                        )
                old.commit()
                trade_btc(old, exchange)
                never_lost = day_before(back + 10)[1]
                self.assertEqual(get_euros_and_coins(old), get_euros_and_coins(never_lost))
            else:
                trade_btc(old, exchange)
                same += 1
        self.assertGreater(min(refused, same), 5)

    def test_same_as_backtest_in_one_loop(self):
        for start, end in ((300, 900), (900, 1500), (1500, 2400)):
            exchange, _ = replay(start=start, end=end)
            euros, is_holding, trades = 100.0, False, 0
            opens, closes = [float(row[1]) for row in ROWS], [float(row[4]) for row in ROWS]
            for today in range(start, end):
                if is_holding and today > start:
                    euros *= opens[today] / opens[today - 1]
                average = sum(closes[today - 50 : today]) / 50
                if (
                    is_holding
                    and closes[today - 1] < average * 0.98
                    or not is_holding
                    and closes[today - 1] > average * 1.02
                ):
                    euros *= 0.997
                    is_holding = not is_holding
                    trades += 1
            self.assertEqual(len(exchange.filled_orders), trades)
            self.assertGreater(trades, 5)
            self.assertAlmostEqual(
                float(exchange.euros + exchange.coins * Decimal(ROWS[end - 1][1])), euros, delta=euros * 0.0001
            )

    def test_exchange_cancels_part(self):
        finished = 0
        for today in range(300, 900, 3):
            exchange, database = replay(start=300, end=today, own=(1000, 1))
            orders_before = len(exchange.filled_orders)
            exchange.filled_parts = [Decimal(0), Decimal("0.4"), Decimal("0.7")]
            for day in range(today, today + 6):
                for hour in (0, 1):
                    exchange.today, exchange.now = day, ROWS[day][0] + MINUTE + hour * HOUR
                    try:
                        trade_btc(database, exchange)
                    except bot.Later as problem:
                        self.assertIn("nothing filled", str(problem))
                planned = database.execute("select count(*) from orders where state = 'planned'").fetchone()[0]
                self.assertEqual(planned, 0)
                self.assertEqual((exchange.euros - 1000, exchange.coins - 1), get_euros_and_coins(database))
            filled = [order["filled_on"] for order in exchange.filled_orders.values() if Decimal(order["filledAmount"])]
            self.assertEqual(len(filled), len(set(filled)))
            if len(exchange.filled_orders) - orders_before >= 4:
                euros, coins = get_euros_and_coins(database)
                self.assertLess(min(euros, coins * Decimal(ROWS[today + 5][1])), 10)
                finished += 1
        self.assertGreater(finished, 5)

    def test_limits(self):
        def change_last_close(last, factor):
            """last = index of last finished candle"""
            rows = [list(row) for row in ROWS[: last + 2]]
            rows[last][4] = str(Decimal(rows[last][4]) * Decimal(factor))
            return rows

        def make_rising_rows(count):
            return [[*row[:4], str(100 + index * 10), row[5]] for index, row in enumerate(ROWS[:count])]

        today = 301
        while (
            today < 900
            and (replay(end=today)[1].execute("select side from orders order by day desc").fetchone() or ("",))[0]
            != "buy"
        ):
            today += 1
        exchange, database = replay(end=today)
        self.assertGreater(exchange.coins, 0)
        # price x1.6 in 1 day, also /3
        for factor in ("1.6", "0.3"):
            exchange.today, exchange.now = today, ROWS[today][0] + MINUTE
            exchange.rows = change_last_close(today - 1, factor)
            with self.assertRaisesRegex(bot.Refused, "in 1 day"):
                trade_btc(database, exchange)
        # highest point far above now: selling still works, buying doesnt
        database.execute("insert into days values (1, '100', '9999')")
        database.commit()
        exchange.rows = change_last_close(today - 1, "0.6")
        self.assertTrue(trade_btc(database, exchange).startswith("sell"))
        exchange.today += 1
        exchange.now += DAY
        exchange.rows = make_rising_rows(exchange.today + 1)
        with self.assertRaisesRegex(bot.Refused, "since highest"):
            trade_btc(database, exchange)
        # more or less budget changes nothing about that
        database.execute("insert into budget values (1, '50')")
        database.commit()
        exchange.euros += 50
        with self.assertRaisesRegex(bot.Refused, "since highest"):
            trade_btc(database, exchange)
        database.execute("delete from days")
        database.commit()
        self.assertTrue(trade_btc(database, exchange).startswith("buy"))
        for highest, value, may_buy in ((1000, 401, True), (1000, 399, False), (2000, 801, True), (2000, 799, False)):
            database.execute("delete from days")
            database.execute("insert into days values (1, '1000', ?)", (str(highest),))
            if may_buy:
                bot.check_loss_before_buy(database, Decimal(1000), Decimal(value))
            else:
                with self.assertRaises(bot.Refused):
                    bot.check_loss_before_buy(database, Decimal(1000), Decimal(value))
        exchange, database = replay(end=301)
        database.execute("insert into budget values (1, '-70')")
        database.commit()
        exchange.euros -= 70
        exchange.today, exchange.now = 302, ROWS[302][0] + MINUTE
        exchange.rows = make_rising_rows(303)
        self.assertTrue(trade_btc(database, exchange).startswith("buy 30"))

    def test_fee_in_coins(self):
        today = first_buy()
        exchange, database = day_before(today)
        real_fill = exchange.fill

        def fill_with_fee_in_coins(market, order_id, *rest):
            real_fill(market, order_id, *rest)
            exchange.filled_orders[order_id]["feeCurrency"] = "BTC"

        exchange.fill = fill_with_fee_in_coins
        exchange.today, exchange.now = today, ROWS[today][0] + MINUTE
        for _ in range(3):
            with self.assertRaisesRegex(bot.Refused, "fee of order"):
                trade_btc(database, exchange)
        self.assertEqual(len(exchange.filled_orders), 1)

    def test_paper(self):
        def get_value(some_database):
            euros, coins = get_euros_and_coins(some_database)
            return euros + coins * Decimal(ROWS[899][1])

        with tempfile.TemporaryDirectory() as folder:
            paper = BitvavoPaper(pathlib.Path(folder) / "bitvavo-paper.json")
            today = 0
            paper.get_time = lambda: ROWS[today][0] + MINUTE
            paper.get_market = lambda market: Market(True, 8)
            paper.get_daily_candles = lambda market: make_candles(
                [*ROWS[today - 60 : today], [ROWS[today][0], *[ROWS[today - 1][4]] * 4, "0"]]
            )
            database = sqlite3.connect(":memory:")
            database.executescript(bot.SCHEMA)
            database.execute("insert into budget values (0, '100')")
            database.commit()
            for today in range(300, 900):
                trade_btc(database, paper)
            real, real_database = replay()
            self.assertEqual(len(paper.get_orders("BTC-EUR")), len(real.filled_orders))
            self.assertAlmostEqual(get_value(database) / get_value(real_database), 1, delta=Decimal("0.02"))

    def start_main(self, budget="100", account=100):
        """gives back function that runs main() at some hour, + its exchange, database, folder"""
        temporary_folder = tempfile.TemporaryDirectory()
        self.addCleanup(temporary_folder.cleanup)
        folder = pathlib.Path(temporary_folder.name)
        exchange = FakeBitvavo(ROWS, account)
        clock = mock.patch.object(bot, "time", SimpleNamespace(time=lambda: exchange.now / 1000))
        clock.start()
        self.addCleanup(clock.stop)
        database = sqlite3.connect(folder / "bitvavo.sqlite")
        self.addCleanup(database.close)
        database.executescript(bot.SCHEMA)
        database.execute("insert into budget values (0, ?)", (budget,))
        database.commit()

        def run_main_at(today, hour=0, bitvavo=exchange):
            exchange.today, exchange.now = today, ROWS[today][0] + hour * HOUR + 7 * MINUTE
            with contextlib.redirect_stdout(io.StringIO()):
                return bot.main(folder, bitvavo, ["BTC-EUR"], 1)

        return run_main_at, exchange, database, folder

    def test_exit_codes(self):
        run_main_at, exchange, database, folder = self.start_main()

        def fail_at(today, hour, problem):
            with mock.patch.object(exchange, "get_time", side_effect=problem):
                return run_main_at(today, hour)

        def http_error(code):
            return urllib.error.HTTPError("", code, "", None, None)

        for today in range(300, 340):
            for hour in (0, 1, 23):
                self.assertEqual(run_main_at(today, hour), 0)
        self.assertEqual(database.execute("select count(*), count(distinct day) from days").fetchone(), (40, 40))
        self.assertGreater(len(exchange.filled_orders), 0)
        temporary_problems = (
            OSError(),
            http.client.IncompleteRead(b""),
            json.JSONDecodeError("", "", 0),
            http_error(429),
            http_error(409),
            http_error(500),
        )
        for hour, exit_code in ((0, 0), (1, 0), (25, 0), (27, 1)):
            for problem in temporary_problems:
                self.assertEqual(fail_at(340, hour, problem), exit_code)
        self.assertEqual(run_main_at(340, 1), 0)
        # worked in between = counts from 0, however long ago
        self.assertEqual(fail_at(340, 60 * 24, OSError()), 0)
        self.assertEqual(run_main_at(340, 1), 0)
        for code in (401, 403, 400):
            self.assertEqual(fail_at(340, 1, http_error(code)), 1)
        self.assertEqual(run_main_at(340, 2), 0)
        # candle too old = Refused
        with mock.patch.object(exchange, "get_time", return_value=ROWS[341][0] + 9 * DAY):
            self.assertEqual(run_main_at(341), 1)
        orders_before = len(exchange.filled_orders)
        (folder / "STOP").touch()
        self.assertEqual(fail_at(341, 0, http_error(401)), 0)
        self.assertEqual(len(exchange.filled_orders), orders_before)

    def test_nothing_ever_fills(self):
        run_main_at, exchange, database, _ = self.start_main()
        today = first_buy()
        exchange.filled_parts = [Decimal(0)] * 999
        exit_codes = [run_main_at(today + hour // 24, hour % 24) for hour in range(40)]
        self.assertEqual(exit_codes[:26], [0] * 26)
        self.assertEqual(set(exit_codes[28:]), {1})
        self.assertEqual(get_euros_and_coins(database), (100, 0))
        self.assertGreater(len(exchange.filled_orders), 30)
        exchange.filled_parts = []
        self.assertEqual(run_main_at(today + 2), 0)
        self.assertGreater(exchange.coins, 0)

    def test_first_trade_is_no_alarm(self):
        run_main_at, exchange, database, _ = self.start_main()
        real_get_orders = exchange.get_orders
        exchange.get_orders = lambda market: [order._replace(is_finished=False) for order in real_get_orders(market)]
        today = first_buy()
        self.assertEqual(run_main_at(today), 0)
        self.assertEqual(len(exchange.filled_orders), 1)
        exchange.get_orders = real_get_orders
        self.assertEqual(run_main_at(today, 1), 0)
        self.assertGreater(get_euros_and_coins(database)[1], 0)

    def test_lost_database_isnt_waiting(self):
        run_main_at, exchange, _, folder = self.start_main()
        run_main_at(first_buy())
        self.assertEqual(len(exchange.filled_orders), 1)
        (folder / "bitvavo.sqlite").unlink()
        self.assertEqual(run_main_at(first_buy(), 1), 1)
        self.assertIn("old backup?", (folder / "bitvavo.txt").read_text())

    def test_paper_never_touches_real(self):
        def run_bot(*arguments):
            command = [sys.executable, bot.__file__, str(folder), *arguments]
            return subprocess.run(command, check=False, capture_output=True, text=True)

        run_main_at, exchange, database, folder = self.start_main(account=1000)
        today = first_buy()
        run_main_at(today)
        before = list(database.iterdump())
        paper = BitvavoPaper(folder / "bitvavo-paper.json")
        paper.get_time = lambda: exchange.now
        paper.get_market = exchange.get_market
        paper.get_daily_candles = exchange.get_daily_candles
        self.assertEqual(run_main_at(today, 0, paper), 0)
        self.assertIn(", waiting: no budget yet for bitvavo-paper", (folder / "bitvavo-paper.txt").read_text())
        fake = sqlite3.connect(folder / "bitvavo-paper.sqlite")
        fake.execute("insert into budget values (0, '100')")
        fake.commit()
        for day in range(today, today + 60):
            self.assertEqual(run_main_at(day, 0, paper), 0)
        self.assertEqual(list(database.iterdump()), before)
        self.assertEqual(len(exchange.filled_orders), 1)
        (folder / "keys.json").symlink_to("/nonexistent/secret")
        self.assertIn("bot.py folder", run_bot().stderr)
        result = run_bot("bitvavo")
        self.assertEqual(result.returncode, 1)
        self.assertIn("keys.json", result.stderr)
        for typo in ("bitvavo-papre", "Bitvavo", "--paper"):
            result = run_bot(typo)
            self.assertEqual(result.returncode, 1)
            self.assertIn(f"no exchange {typo}", result.stderr)

    def test_budget_command(self):
        with tempfile.TemporaryDirectory() as folder:

            def run_bot(*arguments):
                command = [sys.executable, bot.__file__, folder, *arguments]
                return subprocess.run(command, check=False, capture_output=True, text=True).returncode

            self.assertEqual([run_bot("bitvavo-paper", "budget", euros) for euros in ("100", "-30.50")], [0, 0])
            for wrong in ("0", "NaN", "inf", "1e", "1,5"):
                self.assertEqual(run_bot("bitvavo-paper", "budget", wrong), 1, wrong)
            for wrong in (
                ["bitvavo-paper", "budget"],
                ["bitvavo-paper", "budget", "1", "2"],
                ["bitvavo-paper", "bugdet", "1"],
            ):
                self.assertEqual(run_bot(*wrong), 1, wrong)
            self.assertEqual(sorted(file.name for file in pathlib.Path(folder).iterdir()), ["bitvavo-paper.sqlite"])
            database = sqlite3.connect(pathlib.Path(folder) / "bitvavo-paper.sqlite")
            self.assertEqual(bot.count_pot(database)[:2], (Decimal("69.50"), Decimal("69.50")))

    def test_status(self):
        run_main_at, exchange, database, folder = self.start_main(account=1000)

        def read_status():
            text = (folder / "bitvavo.txt").read_text()
            self.assertTrue(text.endswith("\n"))
            return {line[2:11].strip(): line[12:] for line in text.splitlines()}

        with mock.patch.object(exchange, "get_time", side_effect=OSError("no internet")):
            run_main_at(300)
        status = read_status()
        self.assertEqual((list(status), status["bitvavo"]), (["bitvavo", "run"], "no decision yet"))
        self.assertIn("no internet", status["run"])

        today = first_buy()
        run_main_at(today - 1)
        self.assertEqual(read_status()["has"], "money 100.00")
        self.assertEqual(read_status()["bitvavo"], "100.00, budget 100, +0.00")
        run_main_at(today)
        status = read_status()
        self.assertEqual(list(status), ["bitvavo", "has", "run", "left"])
        self.assertTrue(status["run"].endswith(", buy 100.00 BTC-EUR"))
        euros, coins = get_euros_and_coins(database)
        value = euros + coins * Decimal(ROWS[today - 1][4])
        self.assertEqual(status["bitvavo"], f"{value:.2f}, budget 100, {value - 100:+.2f}")
        self.assertEqual(status["has"], f"BTC {value - euros:.2f}, money {euros:.2f}")

        # half of highest point left
        database.execute("update days set value = ?", (str(2 * value),))
        database.commit()
        run_main_at(today, 1)
        self.assertRegex(read_status()["left"], r"^50% of highest, no buys under 40%$")
        self.assertTrue(read_status()["run"].endswith(", nothing to do"))
        (folder / "STOP").touch()
        run_main_at(today, 2)
        self.assertTrue(read_status()["run"].endswith(", waiting: file STOP"))

    def test_status_says_fake(self):
        _, exchange, database, _ = self.start_main()
        exchange.today, exchange.now = 300, ROWS[300][0] + MINUTE
        trade_btc(database, exchange)
        self.assertIn("bitvavo   fake 100.00,", bot.describe_bot(database, "bitvavo-paper", ""))
        self.assertNotIn("fake", bot.describe_bot(database, "bitvavo", ""))

    def test_dead_order_shows_up(self):
        run_main_at, exchange, database, _ = self.start_main(account=1000)
        real_send, lost_orders = exchange.send_market_order, []

        def lose_order(*order):
            lost_orders.append(order)
            raise OSError

        today = first_buy()
        exchange.send_market_order = lose_order
        run_main_at(today)
        exchange.send_market_order = lambda *order: None
        run_main_at(today, 1)
        self.assertEqual(database.execute("select state from orders order by rowid").fetchone(), ("dead",))
        exchange.fill(*lost_orders[0][:4])
        exchange.send_market_order = real_send
        orders_before = len(exchange.filled_orders)
        self.assertEqual([run_main_at(today, 2), run_main_at(today + 1)], [1, 1])
        self.assertEqual(len(exchange.filled_orders), orders_before)

    def test_small_budget_never_stuck(self):
        stuck = 0
        for budget, should_trade in (("0", False), ("11.99", False), ("12", True), ("14", True)):
            bought = 0
            for start in range(300, 1500, 150):
                run_main_at, exchange, database, _ = self.start_main(budget, 100)
                for today in range(start, start + 150):
                    closes = [Decimal(row[4]) for row in ROWS[today - 50 : today]]
                    euros, coins = get_euros_and_coins(database)
                    is_too_small = euros < 12 and coins * closes[-1] < 6
                    stuck += is_too_small and should_trade
                    self.assertEqual(run_main_at(today), 1 if is_too_small else 0)
                    run_main_at(today, 1)
                    if closes[-1] < sum(closes) / 50 * Decimal("0.98"):
                        self.assertEqual(get_euros_and_coins(database)[1], 0)
                bought += len(exchange.filled_orders)
                self.assertTrue(
                    all(
                        Decimal(amount) >= 12
                        for (amount,) in database.execute("select amount from orders where side = 'buy'")
                    )
                )
            self.assertEqual(bought > 0, should_trade)
        self.assertGreater(stuck, 20)

    def test_few_euros_extra_wait(self):
        run_main_at, exchange, database, _ = self.start_main("100", 1000)
        today = first_buy()
        run_main_at(today)
        for extra, orders in (("3", 1), ("3.50", 2)):
            today += 1
            database.execute("insert into budget values (1, ?)", (extra,))
            database.commit()
            self.assertEqual(run_main_at(today), 0)
            self.assertEqual(len(exchange.filled_orders), orders)

    def test_profit_taken_out(self):
        run_main_at, _, database, _ = self.start_main("50", 1000)
        database.execute("insert into orders values ('a', 1, 'BTC-EUR', 1, 'buy', '50', 'done', '0.01', '50', '0')")
        database.execute("insert into orders values ('b', 2, 'BTC-EUR', 1, 'sell', '0.01', 'done', '0.01', '200', '0')")
        database.execute("insert into budget values (1, '-45')")
        database.commit()
        self.assertEqual(run_main_at(first_buy()), 0)
        self.assertEqual(database.execute("select amount from orders order by day desc").fetchone(), ("155.00",))

    def test_drop_limit_is_same_with_euros_in_and_out(self):
        def may_buy(days):
            database = sqlite3.connect(":memory:")
            database.executescript(bot.SCHEMA)
            for day, (budget, value) in enumerate(days[:-1]):
                database.execute("insert into days values (?, ?, ?)", (day, str(budget), str(value)))
            try:
                bot.check_loss_before_buy(database, *days[-1])
                return True
            except bot.Refused:
                return False

        self.assertFalse(
            may_buy([(Decimal(100), Decimal(100)), (Decimal(100), Decimal(39)), (Decimal(150), Decimal(89))])
        )
        self.assertTrue(
            may_buy([(Decimal(100), Decimal(100)), (Decimal(100), Decimal(47)), (Decimal(85), Decimal(32))])
        )
        answers = []
        for seed in range(300):
            dice = random.Random(seed)
            value = Decimal(100)
            same_budget = [(Decimal(100), value)]
            changing_budget = [(Decimal(100), value)]
            budget = changing_value = Decimal(100)
            for _ in range(40):
                move = Decimal(str(round(dice.uniform(0.85, 1.14), 3)))
                value *= move
                same_budget.append((Decimal(100), value))
                put_in = dice.choice((0, 0, 0, Decimal(50), -changing_value * move / 3))
                changing_value = changing_value * move + put_in
                budget += put_in
                changing_budget.append((budget, changing_value))
            highest = max(value for _, value in same_budget)
            may_still_buy = value >= highest * Decimal("0.4")
            answers.append(may_still_buy)
            self.assertEqual((may_buy(same_budget), may_buy(changing_budget)), (may_still_buy, may_still_buy))
        self.assertTrue(30 < sum(answers) < 270, sum(answers))

    def test_partial_sell_goes_on(self):
        tried = between_lines = 0
        for today in range(660, 2200):
            exchange, database = day_before(today, days=(660, 2200))
            if not exchange.coins:
                continue
            exchange.today, exchange.now = today, ROWS[today][0] + MINUTE
            exchange.filled_parts = [Decimal("0.4")]
            if not trade_btc(database, exchange).startswith("sell"):
                continue
            tried += 1
            self.assertGreater(exchange.coins, 0)
            exchange.today += 1
            exchange.now += DAY
            closes = [Decimal(row[4]) for row in ROWS[today - 49 : today + 1]]
            part_of_average = closes[-1] / (sum(closes) / 50)
            if part_of_average < Decimal("1.02"):
                between_lines += part_of_average > Decimal("0.98")
                trade_btc(database, exchange)
                self.assertEqual(exchange.coins, 0)
        self.assertGreater(tried, 5)
        self.assertGreater(between_lines, 0)

    def test_missing_candles(self):
        today = first_buy()
        exchange, database = day_before(today)
        exchange.today, exchange.now = today, ROWS[today][0] + MINUTE
        candles = exchange.get_daily_candles("BTC-EUR")
        for missing, is_allowed in ((1, True), (3, True), (4, False)):
            exchange.get_daily_candles = lambda market: candles[:20] + candles[20 + missing :]
            if is_allowed:
                bot.check_candles(exchange.get_daily_candles("BTC-EUR")[:-1], exchange.now, exchange)
            else:
                with self.assertRaisesRegex(bot.Refused, "missing"):
                    trade_btc(database, exchange)
        exchange.get_daily_candles = lambda market: candles[-50:]
        with self.assertRaisesRegex(bot.Refused, "only 49 candles"):
            trade_btc(database, exchange)

    def test_arrives_at_last_moment(self):
        tried = 0
        for today in range(300, 700):
            exchange, database = replay(start=today, end=today, own=(1000, 1))
            exchange.today, exchange.now = today, ROWS[today][0] + MINUTE

            def send_late(market, order_id, side, amount, created):
                late_orders.append((created + 9_900, market, order_id, side, amount))
                raise Lost

            real_send, exchange.send_market_order, late_orders = exchange.send_market_order, send_late, []
            for _ in range(120):
                for order in [order for order in late_orders if order[0] <= exchange.now]:
                    late_orders.remove(order)
                    exchange.fill(*order[1:])
                    exchange.send_market_order = real_send
                try:
                    trade_btc(database, exchange)
                except (Lost, bot.Later):
                    database.rollback()
                exchange.now += 1000
            self.assertLessEqual(len(exchange.filled_orders), 1)
            tried += len(exchange.filled_orders)
        self.assertGreater(tried, 50)


class TestManyMarkets(unittest.TestCase):
    def test_same_as_loop(self):
        """other way of counting it: floats, no database, no orders"""
        prices = {"BTC-EUR": ROWS} | {
            market: [[row[0], *other[1:]] for row, other in zip(ROWS, ROWS[offset:])]
            for market, offset in OFFSETS.items()
        }
        for start, end, slots in ((300, 700, 3), (300, 700, 1), (600, 1000, 5), (300, 700, 8)):
            money, has, trades = 1000.0, {}, 0
            for today in range(start, end):
                strength = {}
                for market, rows in prices.items():
                    closes = [float(row[4]) for row in rows[today - 50 : today]]
                    distance = closes[-1] / (sum(closes) / 50) - 1
                    if distance > (-0.02 if market in has else 0.02):
                        moves = [abs(closes[i] / closes[i - 1] - 1) for i in range(20, 50)]
                        strength[market] = distance / (sum(moves) / 30)
                best = sorted(strength, key=lambda market: -strength[market])
                for market in [market for market in has if market not in best[: 2 * slots]]:
                    money += has.pop(market) * float(prices[market][today][1]) * 0.997
                    trades += 1
                for market in best:
                    if market not in has and len(has) < slots:
                        part = money / (slots - len(has))
                        has[market] = part * 0.997 / float(prices[market][today][1])
                        money -= part
                        trades += 1
            exchange, database = replay_many(start, end, slots)
            self.assertEqual(set(get_wallet(exchange)), set(has))
            self.assertEqual(len(exchange.filled_orders), trades)
            self.assertGreater(trades, 15)
            value = float(exchange.euros) + sum(
                float(coins) * float(prices[market][end - 1][1]) for market, coins in get_wallet(exchange).items()
            )
            expected = money + sum(coins * float(prices[market][end - 1][1]) for market, coins in has.items())
            self.assertAlmostEqual(value, expected, delta=expected * 0.001)
            database.close()

    def test_same_with_faults(self):
        clean, _ = replay_many(end=500)
        self.assertGreater(len(clean.filled_orders), 10)
        for seed in range(5):
            dirty, database = replay_many(end=500, fault_chance=0.02, seed=seed)
            self.assertGreater(min(dirty.fault_counts["lost"], dirty.fault_counts["unsettled"]), 0)
            self.assertEqual((dirty.euros, get_wallet(dirty)), (clean.euros, get_wallet(clean)))
            pot = bot.count_pot(database)
            self.assertEqual(pot.money, dirty.euros)
            self.assertEqual({market: coins for market, coins in pot.coins.items() if coins}, get_wallet(dirty))

    def test_swaps_for_stronger_one(self):
        """has to sell smth that still goes up, bc others go up more"""
        swaps = 0
        exchange, database = replay_many(end=300, slots=1)
        for today in range(300, 900):
            held = bot.count_pot(database).held
            trade_day(database, exchange, today, MANY_MARKETS, 1)
            for market in held - bot.count_pot(database).held:
                rows = exchange.other_rows.get(market, ROWS)
                swaps += bot.is_uptrend([Decimal(row[4]) for row in rows[today - 50 : today]], True)
        self.assertGreater(swaps, 3)

    def find_day_with_buys(self, count=2):
        """gives back exchange, database, day where it buys at least that many"""
        exchange, database = replay_many(end=300)
        for today in range(300, 900):
            if database.execute("select 1 from orders").fetchone() and count > 2:
                exchange, database = replay_many(start=today, end=today)
            before = copy.deepcopy(exchange), database.serialize()
            if trade_day(database, exchange, today, MANY_MARKETS, 3).count("buy") >= count:
                database = sqlite3.connect(":memory:")
                database.deserialize(before[1])
                return before[0], database, today
        raise AssertionError("never bought that many")

    def test_broken_market_doesnt_stop_others(self):
        def get_bought(database):
            return {
                market
                for (market,) in database.execute(
                    "select market from orders where state = 'done' and day = (select max(day) from days)"
                )
            }

        exchange, database, today = self.find_day_with_buys()
        clean, clean_database = copy.deepcopy(exchange), sqlite3.connect(":memory:")
        clean_database.deserialize(database.serialize())
        trade_day(clean_database, clean, today, MANY_MARKETS, 3)
        broken = clean_database.execute(
            "select market from decisions where day = (select max(day) from days) and rank = 1"
        ).fetchone()[0]
        self.assertIn(broken, get_bought(clean_database))

        def http_error(code):
            return urllib.error.HTTPError("", code, "no", None, None)

        real = {name: getattr(FakeBitvavo, name) for name in ("get_daily_candles", "get_market", "send_market_order")}

        def fail(name, result):
            def fake(self, market, *rest):
                if market != broken:
                    return real[name](self, market, *rest)
                if isinstance(result, Exception):
                    raise result
                return result

            return mock.patch.object(FakeBitvavo, name, fake)

        cases = (
            ("get_daily_candles", []),
            ("get_daily_candles", http_error(400)),
            ("get_market", Market(False, 8)),
            ("send_market_order", http_error(400)),
            ("send_market_order", http_error(409)),
        )
        for name, result in cases:
            with self.subTest(name=name, result=result):
                fake, its_database = copy.deepcopy(exchange), sqlite3.connect(":memory:")
                its_database.deserialize(database.serialize())
                with fail(name, result):
                    # keeps saying it that whole day, w/o new orders
                    for _ in range(3):
                        with self.assertRaisesRegex(bot.Refused, broken):
                            trade_day(its_database, fake, today, MANY_MARKETS, 3)
                bought = get_bought(its_database)
                self.assertNotIn(broken, bought)
                self.assertGreaterEqual(len(bought), 1)
                orders = its_database.execute(
                    "select count(*) from orders where market = ? and state = 'dead'", (broken,)
                )
                self.assertLessEqual(orders.fetchone()[0], 1)
                # next day its fine again
                trade_day(its_database, fake, today + 1, MANY_MARKETS, 3)

    def test_all_broken_decides_nothing(self):
        exchange, database, today = self.find_day_with_buys()
        with (
            mock.patch.object(FakeBitvavo, "get_daily_candles", return_value=[]),
            self.assertRaisesRegex(bot.Refused, "only 0 candles"),
        ):
            trade_day(database, exchange, today, MANY_MARKETS, 3)
        exchange.today, exchange.now = today, ROWS[today][0] + MINUTE
        with (
            mock.patch.object(FakeBitvavo, "get_market", return_value=Market(False, 8)),
            self.assertRaisesRegex(bot.Later, "everything is halted"),
        ):
            bot.trade_once(database, exchange, MANY_MARKETS, 3)
        self.assertGreaterEqual(trade_day(database, exchange, today, MANY_MARKETS, 3).count("buy"), 2)

    def hold_something(self):
        exchange, database, today = self.find_day_with_buys()
        trade_day(database, exchange, today, MANY_MARKETS, 3)
        return exchange, database, today + 1

    def test_sells_what_isnt_in_list_anymore(self):
        exchange, database, today = self.hold_something()
        gone = min(bot.count_pot(database).held)
        markets = [market for market in MANY_MARKETS if market != gone]
        self.assertIn(f"{gone}", trade_day(database, exchange, today, markets, 3))
        self.assertNotIn(gone, get_wallet(exchange))

    def test_held_market_that_breaks_keeps_its_slot(self):
        exchange, database, today = self.hold_something()
        held = bot.count_pot(database).held
        real = FakeBitvavo.get_market
        with (
            mock.patch.object(
                FakeBitvavo,
                "get_market",
                lambda self, market: Market(False, 8) if market in held else real(self, market),
            ),
            self.assertRaisesRegex(bot.Refused, "halted"),
        ):
            for day in range(today, today + 40):
                with contextlib.suppress(bot.Refused):
                    trade_day(database, exchange, day, MANY_MARKETS, 3)
                self.assertLessEqual(held, set(get_wallet(exchange)))
                self.assertLessEqual(len(bot.count_pot(database).held), 3)
            trade_day(database, exchange, day, MANY_MARKETS, 3)

    def test_split(self):
        """2 for 1: old prices are half too now, amount in database is wrong"""
        exchange, database, today = self.hold_something()
        market = min(bot.count_pot(database).held)
        rows = exchange.other_rows.get(market, ROWS)
        exchange.other_rows[market] = [
            [row[0], *[str(Decimal(price) / 2) for price in row[1:5]], row[5]] for row in rows
        ]
        orders_before = len(exchange.filled_orders)
        with self.assertRaisesRegex(bot.Refused, f"{market}: price of an old day"):
            trade_day(database, exchange, today, MANY_MARKETS, 3)
        sold = [order for order in list(exchange.filled_orders.values())[orders_before:] if order["market"] == market]
        self.assertEqual(sold, [])
        # what the message says to do
        exchange.balances[market.split("-")[0]] *= 2
        database.execute("update orders set coins = coins * 2 where market = ? and state = 'done'", (market,))
        database.execute("delete from decisions where market = ?", (market,))
        database.commit()
        trade_day(database, exchange, today + 1, MANY_MARKETS, 3)

    def test_amounts_fit_the_market(self):
        """some coins only go in whole ones"""
        exchange, database, today = self.hold_something()
        gone = min(bot.count_pot(database).held)
        amounts = []
        real = FakeBitvavo.send_market_order

        def send(self, market, order_id, side, amount, created):
            if market == gone:
                amounts.append(str(amount))
            real(self, market, order_id, side, amount, created)

        with (
            mock.patch.object(FakeBitvavo, "get_market", return_value=Market(True, 3)),
            mock.patch.object(FakeBitvavo, "send_market_order", send),
        ):
            trade_day(database, exchange, today, [market for market in MANY_MARKETS if market != gone], 3)
        self.assertRegex(amounts[0], r"^\d+\.\d{3}$")

    def test_small_budget_fills_less_slots(self):
        for budget, expected in ((30, ["15.00", "15.00"]), (23, ["23.00"])):
            exchange, database, today = self.find_day_with_buys(3)
            database.execute("insert into budget values (1, ?)", (str(budget - 1000),))
            database.commit()
            trade_day(database, exchange, today, MANY_MARKETS, 3)
            amounts = [amount for (amount,) in database.execute("select amount from orders where side = 'buy'")]
            self.assertEqual(amounts, expected)

    def test_closed(self):
        exchange, database, today = self.find_day_with_buys()
        with mock.patch.object(FakeBitvavo, "is_open", return_value=False):
            self.assertEqual(trade_day(database, exchange, today, MANY_MARKETS, 3), "closed")
        self.assertEqual(database.execute("select count(*) from orders where state = 'planned'").fetchone(), (0,))
        self.assertGreaterEqual(trade_day(database, exchange, today, MANY_MARKETS, 3).count("buy"), 2)

    def test_two_runs_at_once(self):
        """2nd one starts at every question the 1st one asks"""
        start = self.find_day_with_buys()
        clean, clean_database, today = copy.deepcopy(start[0]), sqlite3.connect(":memory:"), start[2]
        clean_database.deserialize(start[1].serialize())
        trade_day(clean_database, clean, today, MANY_MARKETS, 3)
        for question in range(70):
            exchange = copy.deepcopy(start[0])
            database = sqlite3.connect(":memory:")
            database.deserialize(start[1].serialize())
            exchange.today, exchange.now = today, ROWS[today][0] + MINUTE
            count = 0

            def step():
                nonlocal count
                count += 1
                if count == question + 1:
                    with contextlib.suppress(bot.Later):
                        bot.trade_once(database, exchange, MANY_MARKETS, 3)

            exchange.step = step
            with contextlib.suppress(bot.Later, bot.Refused):
                bot.trade_once(database, exchange, MANY_MARKETS, 3)
            exchange.step = lambda: None
            exchange.now += 2 * MINUTE
            bot.trade_once(database, exchange, MANY_MARKETS, 3)
            self.assertEqual((exchange.euros, get_wallet(exchange)), (clean.euros, get_wallet(clean)))


if __name__ == "__main__":
    unittest.main()
