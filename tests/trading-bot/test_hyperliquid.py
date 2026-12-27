import contextlib
import io
import json
import os
import pathlib
import random
import sqlite3
import tempfile
import threading
import time
import unittest
import urllib.error
from decimal import Decimal
from http.server import BaseHTTPRequestHandler, HTTPServer
from unittest import mock

import bot
from exchange import (
    DAY,
    HOUR,
    HYPERLIQUID_MARKETS,
    MINUTE,
    Hyperliquid,
    HyperliquidPaper,
    open_exchange,
    write_number,
)
from hyperliquid_signing import get_address, hash_keccak, pack_message, read_key, sign_action
from hypothesis import given
from hypothesis import strategies as st
from test_bot import ROWS

# of their sdk, everybody knows it
KEY = "0x0123456789012345678901234567890123456789012345678901234567890123"
ACCOUNT = "0x" + "a1" * 20
ORDER_ID = "b07b07b0-45ee-541d-bfe1-26d72d8da36d"
# prices of btc from other years, so every coin moves different
OFFSETS = {"BTC": 0, "ETH": 700, "SOL": 1300}
SYMBOLS = {HYPERLIQUID_MARKETS[symbol].pair: symbol for symbol in OFFSETS}
# 1 lot is about 1 dollar at most, like the real ones
DECIMALS = {"BTC": 5, "ETH": 5, "SOL": 5}


class TestSigning(unittest.TestCase):
    """answers are from tests/signing_test.py of hyperliquid-python-sdk, besides keccak + address"""

    def test_keccak(self):
        for data, expected in (
            (b"", "c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470"),
            (b"abc", "4e03657aea45a94fc7d47ba826c8d667c0d1e6e33a64a036ec44f58fa12d6c45"),
        ):
            self.assertEqual(hash_keccak(data).hex(), expected)
        # every length around the end of a block gives smth else
        self.assertEqual(len({hash_keccak(bytes(length)) for length in range(280)}), 280)

    def test_address(self):
        self.assertEqual(get_address(1), "0x7e5f4552091a69125d5dfcb7b8c2659029395bdf")

    def test_signatures(self):
        order = {"a": 1, "b": True, "p": "100", "s": "100", "r": False, "t": {"limit": {"tif": "Gtc"}}}
        with_id = {**order, "c": "0x00000000000000000000000000000001"}
        for action, is_mainnet, r, s, v in (
            (
                {"type": "dummy", "num": 100_000_000_000},
                True,
                "0x53749d5b30552aeb2fca34b530185976545bb22d0b3ce6f62e31be961a59298",
                "0x755c40ba9bf05223521753995abb2f73ab3229be8ec921f350cb447e384d8ed8",
                27,
            ),
            (
                {"type": "dummy", "num": 100_000_000_000},
                False,
                "0x542af61ef1f429707e3c76c5293c80d01f74ef853e34b76efffcb57e574f9510",
                "0x17b8b32f086e8cdede991f1e2c529f5dd5297cbe8128500e00cbaf766204a613",
                28,
            ),
            (
                {"type": "order", "orders": [order], "grouping": "na"},
                True,
                "0xd65369825a9df5d80099e513cce430311d7d26ddf477f5b3a33d2806b100d78e",
                "0x2b54116ff64054968aa237c20ca9ff68000f977c93289157748a3162b6ea940e",
                28,
            ),
            (
                {"type": "order", "orders": [with_id], "grouping": "na"},
                True,
                "0x41ae18e8239a56cacbc5dad94d45d0b747e5da11ad564077fcac71277a946e3",
                "0x3c61f667e747404fe7eea8f90ab0e76cc12ce60270438b2058324681a00116da",
                27,
            ),
            (
                {"type": "order", "orders": [with_id], "grouping": "na"},
                False,
                "0xeba0664bed2676fc4e5a743bf89e5c7501aa6d870bdb9446e122c9466c5cd16d",
                "0x7f3e74825c9114bc59086f1eebea2928c190fdfbfde144827cb02b85bbe90988",
                28,
            ),
        ):
            with self.subTest(action, is_mainnet=is_mainnet):
                self.assertEqual(sign_action(read_key(KEY), action, 0, None, is_mainnet), {"r": r, "s": s, "v": v})

    def test_pack(self):
        for value, expected in (
            (127, "7f"),
            (128, "cc80"),
            (256, "cd0100"),
            (65536, "ce00010000"),
            (2**32, "cf0000000100000000"),
        ):
            self.assertEqual(pack_message(value).hex(), expected)
        self.assertEqual(pack_message("a" * 32)[:2].hex(), "d920")
        for value in (-1, 1.5, None, "a" * 256, [0] * 16):
            with self.assertRaises(ValueError):
                pack_message(value)

    @given(st.text())
    def test_wrong_key_isnt_in_error(self, text):
        for wrong in (text, KEY[:-1] + "g", "0x" + "0" * 64, "0x" + "f" * 64):
            with self.assertRaisesRegex(ValueError, "^that isnt a private key, needs 0x"):
                read_key(wrong)


class FakeHyperliquid(HTTPServer):
    """answers like their docs. order book has 3 prices, fee of a buy goes off the coins"""

    def __init__(self):
        super().__init__(("127.0.0.1", 0), Handler)
        self.now, self.balances = 0, {"USDC": Decimal(300), **dict.fromkeys(OFFSETS, Decimal(0))}
        self.orders, self.fills, self.nonces, self.sent = [], [], set(), []
        # what happens to the next orders
        self.surprises = []
        self.asked = []
        # part of the answers that gets lost, after it did what was asked
        self.faults, self.random = 0, random.Random(1)
        self.roles = {get_address(read_key(KEY)): {"role": "agent", "data": {"user": ACCOUNT}}}
        self.depth = Decimal(1)

    def get_rows(self, symbol):
        return ROWS[OFFSETS[symbol] :]

    def get_price(self, symbol):
        """5 digits at most"""
        price = Decimal(self.get_rows(symbol)[(self.now - ROWS[0][0]) // DAY][4])
        return price.quantize(Decimal(1).scaleb(price.adjusted() - 4))

    def sell_dust(self):
        """real one does this every night, but only when its less than 1 dollar"""
        for symbol, decimals in DECIMALS.items():
            if self.balances[symbol] < Decimal(1).scaleb(-decimals):
                self.balances[symbol] = Decimal(0)

    def get_book(self, symbol):
        price = self.get_price(symbol)
        return [
            [
                {
                    "px": str(price * (1 + sign * part)),
                    "sz": str((coins * self.depth / price).quantize(Decimal("1e-5"))),
                    "n": 1,
                }
                for part, coins in ((Decimal("0.0001"), 60), (Decimal("0.001"), 5000), (Decimal("0.05"), 100_000))
            ]
            for sign in (-1, 1)
        ]

    def answer_info(self, body):
        self.asked.append(body["type"])
        match body["type"]:
            case "l2Book":
                return {"time": self.now, "levels": self.get_book(SYMBOLS[int(body["coin"][1:])])}
            case "spotMeta":
                tokens = [{"name": "USDC", "index": 0, "szDecimals": 8}]
                tokens += [
                    {"name": f"U{symbol}", "index": HYPERLIQUID_MARKETS[symbol].token, "szDecimals": DECIMALS[symbol]}
                    for symbol in OFFSETS
                ]
                pairs = [
                    {"index": pair, "tokens": [HYPERLIQUID_MARKETS[symbol].token, 0]}
                    for pair, symbol in SYMBOLS.items()
                ]
                return {"tokens": tokens, "universe": pairs}
            case "candleSnapshot":
                question = body["req"]
                assert question["interval"] == "1d"
                rows = self.get_rows(SYMBOLS[int(question["coin"][1:])])
                today = (self.now - ROWS[0][0]) // DAY
                return [{"t": ROWS[0][0] + day * DAY, "c": str(rows[day][4])} for day in range(today - 60, today + 1)]
            case "userRole":
                return self.roles.get(body["user"], {"role": "missing"})
        # agent instead of account gives nothing, without error
        is_account = body["user"] == ACCOUNT
        match body["type"]:
            case "spotClearinghouseState":
                numbers = {"USDC": 0} | {symbol: HYPERLIQUID_MARKETS[symbol].token for symbol in OFFSETS}
                rows = [
                    {"coin": "x", "token": numbers[symbol], "total": str(total + 1), "hold": "1.0"}
                    for symbol, total in self.balances.items()
                ]
                # scam token w/ same name
                return {
                    "balances": [*rows, {"coin": "UBTC", "token": 9999, "total": "7", "hold": "0"}]
                    if is_account
                    else []
                }
            case "historicalOrders":
                return self.orders[::-1] if is_account else []
            case "userFills":
                return self.fills[::-1] if is_account else []
        raise AssertionError(body)

    def answer_exchange(self, body):
        signature = sign_action(read_key(KEY), body["action"], body["nonce"], body["expiresAfter"])
        assert body["signature"] == signature and body["nonce"] not in self.nonces
        self.nonces.add(body["nonce"])
        # bot counts an order as dead after a minute, so later than that it cant come in
        assert body["expiresAfter"] <= self.now + 10_000
        if self.now > body["expiresAfter"]:
            return {"status": "err", "response": "expired"}
        (order,) = body["action"]["orders"]
        self.sent.append(order)
        surprise = self.surprises.pop(0) if self.surprises else "fine"
        if surprise == "no wallet":
            return {"status": "err", "response": "User or API Wallet 0x1 does not exist."}
        symbol, coins, limit = SYMBOLS[order["a"] - 10_000], Decimal(order["s"]), Decimal(order["p"])
        assert -coins.as_tuple().exponent <= DECIMALS[symbol]
        row = {"coin": f"@{order['a'] - 10_000}", "cloid": order["c"], "oid": len(self.orders), "origSz": order["s"]}
        row |= {"timestamp": self.now, "sz": order["s"], "tif": "Ioc"}

        def write(status, left=order["s"]):
            self.orders.append({"order": {**row, "sz": str(left)}, "status": status, "statusTimestamp": self.now})

        def refuse(status, text):
            write(status)
            return {"status": "ok", "response": {"type": "order", "data": {"statuses": [{"error": text}]}}}

        if coins * limit < 10:
            return refuse("minTradeNtlRejected", "Order must have minimum value of $10.")
        if surprise == "no match":
            return refuse("iocCancelRejected", "Order could not immediately match against any resting orders. asset=1")
        left = coins * Decimal("0.6").quantize(Decimal("0.1")) if surprise == "partial" else Decimal(0)
        left = left.quantize(Decimal(1).scaleb(-DECIMALS[symbol]))
        write("open")
        todo = coins - left
        for level in self.get_book(symbol)[order["b"]]:
            price = Decimal(level["px"])
            size = min(todo, Decimal(level["sz"]).quantize(Decimal(1).scaleb(-DECIMALS[symbol]), "ROUND_DOWN"))
            if not size or (price > limit if order["b"] else price < limit):
                break
            todo -= size
            fee = (size if order["b"] else size * price) * Decimal("0.0007")
            self.balances[symbol] += size - fee if order["b"] else -size
            self.balances["USDC"] += -size * price if order["b"] else size * price - fee
            fee_token = f"U{symbol}" if order["b"] else "USDC"
            self.fills.append(
                {"oid": row["oid"], "px": str(price), "sz": str(size), "fee": str(fee), "feeToken": fee_token}
            )
        assert not todo and min(self.balances.values()) >= 0, "spent too much"
        # real one also says filled when it filled for a part
        write("filled", left)
        return {"status": "ok", "response": {"type": "order", "data": {"statuses": [{"filled": {"oid": row["oid"]}}]}}}


class Handler(BaseHTTPRequestHandler):
    server: FakeHyperliquid

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        answer = {"/info": self.server.answer_info, "/exchange": self.server.answer_exchange}[self.path](body)
        if self.server.random.random() < self.server.faults:
            return
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps(answer).encode())

    def log_message(self, *arguments):
        """keeps test output clean"""


class TestHyperliquid(unittest.TestCase):
    def setUp(self):
        self.server = FakeHyperliquid()
        threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        self.host = f"http://127.0.0.1:{self.server.server_port}"
        self.exchange = Hyperliquid(ACCOUNT, KEY, self.host)
        self.server.now = ROWS[0][0] + 120 * DAY + 7 * MINUTE
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = pathlib.Path(folder.name)
        self.database = bot.open_database(self.folder, "hyperliquid")
        self.addCleanup(self.database.close)
        self.output = self.enterContext(contextlib.redirect_stdout(io.StringIO()))

    def run_bot(self, symbols, slots):
        """1 run, gives back exit code. new exchange every time, like the timer does"""
        exchange = Hyperliquid(ACCOUNT, KEY, self.host)
        return bot.main(self.folder, exchange, [f"{symbol}-USDC" for symbol in symbols], slots)

    def send(self, side, amount, created=None):
        created = self.server.now if created is None else created
        self.exchange.send_market_order("BTC-USDC", ORDER_ID, side, Decimal(amount), created)

    def test_whole_bot(self):
        """gets everything on the account, so 1 cent wrong = less on the account"""
        surprises = ["partial", "no match", "fine", "fine"]
        bot.add_budget(self.database, Decimal(300))
        for day in range(120, 420):
            for hour in (1, 2):
                self.server.now = ROWS[0][0] + day * DAY + hour * HOUR
                if hour == 1:
                    self.server.sell_dust()
                self.server.surprises = [surprises[day % 4]] if hour == 1 else []
                self.assertEqual(self.run_bot(OFFSETS, 2), 0, self.output.getvalue()[-300:])
                pot = bot.count_pot(self.database)
                self.assertEqual(pot.money, self.server.balances["USDC"])
                for symbol in OFFSETS:
                    coins, balance = pot.coins[f"{symbol}-USDC"], self.server.balances[symbol]
                    self.assertTrue(
                        coins == balance or (coins == 0 and balance < 10 ** -DECIMALS[symbol]),
                        (day, hour, symbol, coins, balance),
                    )
        statuses = {row["status"] for row in self.server.orders}
        self.assertEqual(statuses, {"open", "filled", "iocCancelRejected"})
        self.assertGreater(len(self.server.fills), 20)
        self.assertEqual({order["b"] for order in self.server.sent}, {True, False})

    def test_lost_answers(self):
        """never buys twice when it doesnt hear that an order got in"""
        self.server.faults = 0.05
        bot.add_budget(self.database, Decimal(100))
        for hour in range(120 * 24, 200 * 24, 3):
            self.server.now = ROWS[0][0] + hour * HOUR + MINUTE
            self.assertEqual(self.run_bot(OFFSETS, 2), 0, self.output.getvalue()[-300:])
        self.server.faults = 0
        self.server.now += HOUR
        self.assertEqual(self.run_bot(OFFSETS, 2), 0)
        pot = bot.count_pot(self.database)
        self.assertIn("next time", self.output.getvalue())
        self.assertEqual(pot.money + 200, self.server.balances["USDC"])
        filled = [
            (row["order"]["coin"], row["statusTimestamp"] // DAY)
            for row in self.server.orders
            if row["status"] == "filled"
        ]
        self.assertGreater(len(filled), 10)
        self.assertEqual(len(filled), len(set(filled)))

    def test_dust(self):
        """buy that only filled for less than 1 lot, then a normal one that got sold"""
        with contextlib.closing(sqlite3.connect(":memory:")) as database:
            database.executescript(bot.SCHEMA)
            for day, side, coins, expected in (
                (1, "buy", "0.0009", (0, set())),
                (2, "buy", "0.0109", (Decimal("0.0109"), {"SOL-USDC"})),
                (3, "sell", "0.01", (0, set())),
            ):
                database.execute("insert into decisions values (?, 'SOL-USDC', '100', 3, 1, null)", (day,))
                database.execute(
                    "insert into orders values (?, ?, 'SOL-USDC', 0, ?, '1', 'done', ?, '1', '0')",
                    (day, day, side, coins),
                )
                pot = bot.count_pot(database)
                self.assertEqual((pot.coins["SOL-USDC"], pot.held), expected)

    def test_rejected(self):
        """bot has to see a no as 400, and never as an order it doesnt know"""
        self.server.surprises = ["no wallet"]
        for amount, created, reason in (
            (20, None, "does not exist"),
            (5, None, "minimum"),
        ):
            with self.subTest(reason), self.assertRaisesRegex(urllib.error.HTTPError, reason) as problem:
                self.send("buy", amount, created)
            self.assertTrue(bot.is_rejected(problem.exception))
        self.assertEqual(self.exchange.get_orders("BTC-USDC"), [])
        self.assertEqual(self.server.fills, [])

    def test_late(self):
        """has to try again next hour, so no rejection"""
        with self.assertRaises(TimeoutError):
            self.send("buy", 20, self.server.now - 10_001)
        self.assertEqual(self.server.sent, [])

    def test_never_sent(self):
        """10 bad hours, then it just buys"""
        bot.add_budget(self.database, Decimal(100))
        with mock.patch.object(Hyperliquid, "send_market_order", side_effect=TimeoutError):
            for _hour in range(10):
                self.assertEqual(self.run_bot(["BTC"], 1), 0)
                self.server.now += HOUR
        self.assertEqual(self.run_bot(["BTC"], 1), 0)
        self.assertEqual(len(self.server.sent), 1)

    def test_forgets_orders(self):
        """like when i gave it the wrong account. not a new order every hour"""
        self.server.balances["USDC"] = Decimal(3000)
        bot.add_budget(self.database, Decimal(100))
        with mock.patch.object(Hyperliquid, "get_orders", return_value=[]):
            exit_codes = []
            for _run in range(20):
                exit_codes.append(self.run_bot(OFFSETS, 2))
                self.server.now += 7 * HOUR
            self.assertEqual((exit_codes, len(self.server.sent)), ([0] + [1] * 19, 1))
            self.assertIn("right account?", self.output.getvalue())
            # what the message says i have to do
            self.database.execute("update orders set state = 'dead'")
            self.database.commit()
            self.assertEqual(self.run_bot(OFFSETS, 2), 0)
        self.assertEqual(len(self.server.sent), 2)

    def test_pair_is_gone(self):
        """others go on"""
        bot.add_budget(self.database, Decimal(100))
        with mock.patch.dict(HYPERLIQUID_MARKETS, SOL=HYPERLIQUID_MARKETS["SOL"]._replace(pair=99999)):
            self.assertEqual(self.run_bot(["BTC", "SOL"], 2), 1)
        self.assertIn("buy", self.output.getvalue())
        self.assertIn("SOL-USDC: HTTP Error 400: pair 99999 isnt USOL", self.output.getvalue())

    def test_nobody_wants_it(self):
        self.server.surprises = ["no match"]
        self.send("buy", 20)
        (order,) = self.exchange.get_orders("BTC-USDC")
        self.assertEqual((order.id, order.is_finished, order.coins), (ORDER_ID, True, 0))

    def test_empty_book(self):
        """rather no order than for a price 5% worse"""
        self.server.depth = Decimal("0.01")
        with self.assertRaisesRegex(urllib.error.HTTPError, "too little"):
            self.send("buy", 20)
        self.assertEqual(self.server.sent, [])

    def test_strange_book(self):
        """best price can be a bad one too"""
        price = self.server.get_price("BTC")
        for bid, ask, side in ((1, 3, "buy"), (Decimal("0.4"), 1, "sell"), (None, 1, "buy"), (1, None, "sell")):
            book = [[{"px": str(price * part), "sz": "99", "n": 1}] if part else [] for part in (bid, ask)]
            with (
                self.subTest(bid=bid, ask=ask),
                mock.patch.object(self.server, "get_book", return_value=book),
                self.assertRaisesRegex(urllib.error.HTTPError, "too little"),
            ):
                self.exchange.get_order_price("BTC-USDC", side, Decimal(1))

    def test_order(self):
        self.send("buy", 20)
        (order,) = self.exchange.get_orders("BTC-USDC")
        self.assertEqual((order.id, order.status, order.is_finished), (ORDER_ID, "filled", True))
        self.assertTrue(10 < order.money <= 20)
        self.assertEqual((order.fee, order.fee_currency), (0, "USDC"))
        self.assertEqual(self.exchange.get_orders("ETH-USDC"), [])
        # filled, but fills arent there yet
        self.server.fills.clear()
        self.assertTrue(self.exchange.get_orders("BTC-USDC")[0].is_finished)
        with mock.patch("time.monotonic", return_value=time.monotonic() + 20):
            self.assertFalse(self.exchange.get_orders("BTC-USDC")[0].is_finished, "remembers it too long")

    def test_asks_little(self):
        """2000 orders + fills cost 240 of the 1200 they allow per minute"""
        bot.add_budget(self.database, Decimal(300))
        self.assertEqual(self.run_bot(OFFSETS, 3), 0)
        self.assertGreater(len(self.server.sent), 0)
        for kind in ("historicalOrders", "userFills"):
            self.assertEqual(self.server.asked.count(kind), 1 + len(self.server.sent))

    def test_balances(self):
        """without what is in open orders, fake has 1 of everything in there"""
        self.server.balances["BTC"] = Decimal("0.5")
        balances = self.exchange.get_balances()
        self.assertEqual((balances["USDC"], balances["BTC"], balances["DOGE"]), (300, Decimal("0.5"), 0))

    def test_strange_fee(self):
        self.send("buy", 20)
        self.server.fills[0]["feeToken"] = "HYPE"
        self.assertEqual(self.exchange.get_orders("BTC-USDC")[0].fee_currency, "HYPE")

    def test_other_token(self):
        """number of a pair has to be the coin i think it is"""
        with (
            mock.patch.dict(HYPERLIQUID_MARKETS, BTC=HYPERLIQUID_MARKETS["BTC"]._replace(pair=999)),
            self.assertRaisesRegex(urllib.error.HTTPError, "pair 999 isnt UBTC"),
        ):
            self.exchange.get_market("BTC-USDC")
        wrong = HYPERLIQUID_MARKETS["BTC"]._replace(token_name="UFAKE")
        with (
            mock.patch.dict(HYPERLIQUID_MARKETS, BTC=wrong),
            self.assertRaisesRegex(urllib.error.HTTPError, "isnt UFAKE"),
        ):
            self.exchange.get_market("BTC-USDC")

    def test_numbers(self):
        for number, expected in (
            ("100", "100"),
            ("0.500", "0.5"),
            ("1E+2", "100"),
            ("7.0", "7"),
            ("0.00001", "0.00001"),
        ):
            self.assertEqual(write_number(Decimal(number)), expected)

    def test_keys(self):
        self.assertEqual(Hyperliquid(ACCOUNT.replace("a1", "A1"), KEY, self.host).get_balances()["USDC"], 300)
        for role in ({"role": "user"}, {"role": "missing"}, {"role": "agent", "data": {"user": "0x" + "b" * 40}}):
            self.server.roles[get_address(read_key(KEY))] = role
            with self.subTest(role), self.assertRaisesRegex(urllib.error.HTTPError, "isnt of an api wallet"):
                self.exchange.get_balances()
        for account in ("", "0x12", KEY):
            with self.assertRaisesRegex(ValueError, "address of my wallet"):
                Hyperliquid(account, KEY)
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder)
            (path / "keys.json").write_text(json.dumps({"hyperliquid": {"account": ACCOUNT, "agent_key": KEY}}))
            self.assertEqual(open_exchange("hyperliquid", path).name, "hyperliquid")
            self.assertIsInstance(open_exchange("hyperliquid-paper", path), HyperliquidPaper)

    def test_bot_markets(self):
        self.assertLessEqual(set(bot.MARKETS["hyperliquid"].split()), set(HYPERLIQUID_MARKETS))

    @unittest.skipUnless(os.environ.get("LIVE"), "LIVE=1 asks real hyperliquid, only public things")
    def test_live(self):
        exchange = Hyperliquid()
        now = exchange.get_time()
        self.assertLess(abs(now - time.time() * 1000), 5000)
        for symbol in bot.MARKETS["hyperliquid"].split():
            self.assertTrue(exchange.get_market(f"{symbol}-USDC").is_trading)
            candles = exchange.get_daily_candles(f"{symbol}-USDC")
            bot.check_candles(candles, now, exchange)
            self.assertGreater(exchange.get_order_price(f"{symbol}-USDC", "buy", Decimal(100)), candles[-1].close / 2)


if __name__ == "__main__":
    unittest.main()
