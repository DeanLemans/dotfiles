"""hypothesis makes up what goes wrong + in which order. prints shortest way to break it, and tries that one first next time"""

import contextlib
import io
import pathlib
import sqlite3
import tempfile
import unittest
from decimal import Decimal
from unittest import mock

import bot
from exchange import HOUR, MINUTE
from hypothesis import settings
from hypothesis import strategies as st
from hypothesis.stateful import RuleBasedStateMachine, initialize, rule
from test_bot import ROWS, Crash, FakeBitvavo, add_other_markets

# mine, on the same account
OWN_EUROS, OWN_COINS = 1000, 1
real_connect = sqlite3.connect
# refusals that would mean the bot lost track
NEVER_PRINTED = ("doesnt know that", "less on the account", "fee of order", "too old", "missing")


class Exchange(FakeBitvavo):
    """does what `faults` says, 1 for every question"""

    def __init__(self):
        super().__init__(ROWS, 100 + OWN_EUROS, OWN_COINS)
        self.faults, self.sending, self.wait, self.second_run = [], "fine", 0, None

    def move(self, milliseconds):
        self.now += milliseconds
        while self.today + 1 < len(ROWS) and ROWS[self.today + 1][0] <= self.now:
            self.today += 1
        for order in [order for order in self.late_orders if order[0] <= self.now]:
            self.late_orders.remove(order)
            self.fill(*order[1:])

    def step(self):
        self.move(200)
        fault = self.faults.pop(0) if self.faults else "fine"
        if fault == "lost":
            raise OSError
        if fault == "crash":
            raise Crash
        if fault == "second run":
            self.second_run()

    def get_orders(self, market):
        unsettled = self.faults[:1] == ["unsettled"]
        orders = super().get_orders(market)
        if unsettled:
            orders = [order._replace(is_finished=False) for order in orders]
        return orders

    def send_market_order(self, market, order_id, side, amount, created):
        sending, self.sending = self.sending, "fine"
        if sending == "hangs":
            self.move(self.wait * 20)
        self.step()
        if sending == "never arrives" or self.now > created + 10_000:
            raise OSError
        if sending == "late":
            self.late_orders.append((min(self.now + self.wait, created + 10_000), market, order_id, side, amount))
            raise OSError
        self.fill(market, order_id, side, amount)
        if sending == "answer lost":
            raise OSError
        if sending == "crash":
            raise Crash


class AnyOrder(RuleBasedStateMachine):
    markets, slots = ("BTC-EUR",), 1

    @initialize(day=st.integers(300, 900))
    def start(self, day):
        self.temporary = tempfile.TemporaryDirectory()
        self.folder = pathlib.Path(self.temporary.name)
        self.exchange = Exchange()
        add_other_markets(self.exchange)
        self.exchange.second_run = self.run_bot
        self.exchange.today, self.exchange.now = day, ROWS[day][0] + 7 * MINUTE
        self.database = sqlite3.connect(self.folder / "bitvavo.sqlite")
        self.database.executescript(bot.SCHEMA)
        self.change_budget(100)

    def change_budget(self, euros):
        self.database.execute("insert into budget values (0, ?)", (str(euros),))
        self.database.commit()

    def run_bot(self):
        output, connections = io.StringIO(), []

        def connect(path):
            connections.append(real_connect(path))
            return connections[-1]

        with contextlib.redirect_stdout(output), mock.patch("sqlite3.connect", connect):
            try:
                bot.main(self.folder, self.exchange, list(self.markets), self.slots)
            # IntegrityError = 2nd run wrote same order first
            except (Crash, sqlite3.IntegrityError):
                pass
            finally:
                # process is gone, so is its lock
                connections[0].close()
        for problem in NEVER_PRINTED:
            assert problem not in output.getvalue(), output.getvalue()

    @rule(
        faults=st.lists(st.sampled_from(("fine", "lost", "crash", "unsettled", "second run")), max_size=8),
        sending=st.sampled_from(("fine", "never arrives", "answer lost", "late", "crash", "hangs")),
        wait=st.integers(0, 10_000),
        filled=st.sampled_from(("1", "0", "0.4", "0.7")),
    )
    def run_with_faults(self, faults, sending, wait, filled):
        self.exchange.faults, self.exchange.sending, self.exchange.wait = list(faults), sending, wait
        self.exchange.filled_parts = [Decimal(filled)]
        self.run_bot()
        self.exchange.faults, self.exchange.sending, self.exchange.filled_parts = [], "fine", []

    @rule(seconds=st.integers(1, 20))
    def wait_seconds(self, seconds):
        self.exchange.move(seconds * 1000)

    @rule(hours=st.integers(1, 24 * 40))
    def server_is_off(self, hours):
        self.exchange.move(hours * HOUR)

    @rule()
    def run_without_faults(self):
        """after that database + exchange have to agree to the last cent"""
        self.exchange.move(2 * MINUTE)
        self.run_bot()
        pot = bot.count_pot(self.database)
        assert pot.money == self.exchange.euros - OWN_EUROS and pot.money >= 0
        for market in self.markets:
            symbol = market.split("-")[0]
            own = OWN_COINS if symbol == "BTC" else 0
            assert pot.coins[market] == self.exchange.balances[symbol] - own and pot.coins[market] >= 0
        assert len(pot.held) <= self.slots
        assert not self.database.execute("select 1 from orders where state = 'planned'").fetchone()
        days_with_2_orders = "select day from orders where state = 'done' and cast(coins as real) > 0 group by day, market having count(*) > 1"
        assert not self.database.execute(days_with_2_orders).fetchone()

    @rule(euros=st.integers(1, 500))
    def put_in(self, euros):
        self.exchange.euros += euros
        self.change_budget(euros)

    @rule(percent=st.integers(1, 100))
    def take_out(self, percent):
        self.run_without_faults()
        euros = (bot.count_pot(self.database).money * percent / 100).quantize(Decimal("0.01"), "ROUND_DOWN")
        self.exchange.euros -= euros
        self.change_budget(-euros)

    def teardown(self):
        if hasattr(self, "database"):
            try:
                self.run_without_faults()
            finally:
                self.database.close()
                self.temporary.cleanup()


class AnyOrderManyMarkets(AnyOrder):
    markets, slots = ("BTC-EUR", "C150-EUR", "C620-EUR", "C1130-EUR"), 2


class TestSecondRun(unittest.TestCase):
    def test_sells_while_first_one_asks_balance(self):
        for sending in ("fine", "answer lost"):
            for questions_before in range(12):
                with self.subTest(sending=sending, questions_before=questions_before):
                    machine = AnyOrderManyMarkets()
                    machine.start(day=639)
                    machine.server_is_off(hours=2000)
                    machine.run_with_faults([], "fine", 0, "1")
                    machine.server_is_off(hours=447)
                    machine.run_with_faults(["fine"] * questions_before + ["second run"], sending, 0, "1")
                    machine.teardown()


TestAnyOrder = AnyOrder.TestCase
TestAnyOrder.settings = settings(deadline=None, max_examples=200)
TestAnyOrderManyMarkets = AnyOrderManyMarkets.TestCase
TestAnyOrderManyMarkets.settings = settings(deadline=None, max_examples=200)
