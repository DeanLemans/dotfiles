import contextlib
import datetime
import http.server
import io
import json
import os
import pathlib
import random
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.parse
from decimal import Decimal

import bot
from exchange import DAY, HOUR, MINUTE, Alpaca, Bitvavo, Candle, Order, open_exchange, sign_request
from test_bot import ROWS

requests = []


class Handler(http.server.BaseHTTPRequestHandler):
    def answer_request(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode()
        requests.append((self.command, self.path, dict(self.headers), body))
        code, answer = 200, [{"symbol": "EUR", "available": "12.30", "inOrder": "1"}]
        if self.command == "POST" and '"sell"' in body:
            code, answer = 503, {"errorCode": 109}
        elif "/candles" in self.path:
            # newest first, like bitvavo
            answer = [[2000, "1", "4", "0.5", "3.5", "9"], [1000, "1", "3", "0.5", "2.5", "9"]]
        self.send_response(code)
        self.end_headers()
        self.wfile.write(json.dumps(answer).encode())

    do_GET = do_POST = answer_request

    def log_message(self, *arguments):
        """keeps test output clean"""


class Test(unittest.TestCase):
    def test_signature_from_docs(self):
        body = '{"market":"BTC-EUR","side":"buy","price":"5000","amount":"1.23","orderType":"limit"}'
        self.assertEqual(
            sign_request("bitvavo", 1548172481125, "POST", "/v2/order", body),
            "44d022723a20973a18f7ee97398b9fdd405d2d019c8d39e24b8cc0dcb39ca016",
        )

    def test_requests(self):
        server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        bitvavo = Bitvavo("key", "bitvavo", 7, f"http://127.0.0.1:{server.server_port}")
        self.assertEqual(bitvavo.get_balances()["EUR"], Decimal("12.30"))
        candles = [Candle(1000, Decimal("2.5")), Candle(2000, Decimal("3.5"))]
        self.assertEqual(bitvavo.get_daily_candles("BTC-EUR"), candles)
        bitvavo.send_market_order("BTC-EUR", "id", "buy", Decimal("1E+2"), 1000)
        _method, _path, headers, body = requests[-1]
        headers = {name.lower(): value for name, value in headers.items()}
        self.assertEqual(
            json.loads(body),
            {
                "market": "BTC-EUR",
                "side": "buy",
                "orderType": "market",
                "operatorId": 7,
                "clientOrderId": "id",
                "amountQuote": "100",
            },
        )
        self.assertEqual(
            (headers["bitvavo-access-timestamp"], headers["bitvavo-access-signature"]),
            ("1000", sign_request("bitvavo", 1000, "POST", "/v2/order", body)),
        )
        requests_before = len(requests)
        with self.assertRaises(urllib.error.HTTPError) as problem:
            bitvavo.send_market_order("BTC-EUR", "id", "sell", Decimal("0.00001000"), 1000)
        self.assertEqual(len(requests), requests_before + 1, "tried again by itself")
        self.assertEqual(problem.exception.code, 503)
        self.assertIn('{"errorCode": 109}', repr(problem.exception))
        self.assertEqual(json.loads(requests[-1][3])["amount"], "0.00001000")
        server.shutdown()

    @unittest.skipUnless(os.environ.get("LIVE"), "LIVE=1 asks real bitvavo, only public things")
    def test_live(self):
        bitvavo = Bitvavo()
        candles = bitvavo.get_daily_candles("BTC-EUR")
        now = bitvavo.get_time()
        self.assertEqual(len(candles), 60)
        self.assertLess(candles[0].opened, candles[-1].opened)
        self.assertEqual(candles[-1].opened % DAY, 0)
        self.assertTrue(candles[-1].opened <= now < candles[-1].opened + DAY)
        self.assertLess(abs(now - time.time() * 1000), 2000)


def write_time(milliseconds):
    return datetime.datetime.fromtimestamp(milliseconds / 1000, datetime.UTC).isoformat()


# prices of btc from other years, so every stock moves different
ALPACA_OFFSETS = {"SPY": 0, "GLD": 700, "AAPL": 1300}


class FakeAlpaca(http.server.HTTPServer):
    """answers like docs.alpaca.markets/us/reference. fills for price of today, sometimes only a part"""

    def __init__(self):
        super().__init__(("127.0.0.1", 0), FakeAlpacaHandler)
        self.dice, self.now, self.cash = random.Random(3), 0, Decimal(300)
        self.positions, self.orders = dict.fromkeys(ALPACA_OFFSETS, Decimal(0)), []
        # new york: no days in weekend, a day starts at 5:00 utc
        first_day = ROWS[0][0]
        self.days = [day for day in range(first_day, first_day + 600 * DAY, DAY) if self.is_weekday(day)]
        self.answers = {"rejected": 0, "partial": 0}

    @staticmethod
    def is_weekday(milliseconds):
        return datetime.datetime.fromtimestamp(milliseconds / 1000, datetime.UTC).weekday() < 5

    def is_open(self):
        return self.is_weekday(self.now) and 14.5 * HOUR <= self.now % DAY < 21 * HOUR

    def get_price(self, symbol):
        return Decimal(ROWS[sum(day <= self.now for day in self.days) + ALPACA_OFFSETS[symbol]][4]) / 100

    def answer(self, method, path, query, body):
        name = path.split("/")[3] if path.count("/") > 2 else ""
        if path == "/v2/clock":
            return {"timestamp": write_time(self.now), "is_open": self.is_open()}
        if path == "/v2/account":
            return {"cash": f"{self.cash}"}
        if path == "/v2/positions":
            return [{"symbol": symbol, "qty_available": f"{qty}"} for symbol, qty in self.positions.items() if qty]
        if path.startswith("/v2/assets/"):
            return {"symbol": name, "status": "active", "tradable": name != "OLD", "fractionable": name != "WHOLE"}
        if path.startswith("/v2/stocks/"):
            assert query["timeframe"] == ["1Day"] and "start" in query and query["feed"] == ["iex"]
            assert query["adjustment"] == ["all"], "a split looks like a crash"
            days = [day for day in self.days if day + 5 * HOUR <= self.now][-68:]
            index = len([day for day in self.days if day < days[0]]) + ALPACA_OFFSETS[name] if days else 0
            bars = [{"t": write_time(day + 5 * HOUR), "c": float(row[4]) / 100} for day, row in zip(days, ROWS[index:])]
            return {"bars": bars or None, "symbol": name}
        assert path == "/v2/orders", path
        if method == "GET":
            return [order for order in reversed(self.orders) if [order["symbol"]] == query["symbols"]]
        return self.fill(body)

    def fill(self, body):
        assert self.is_open() and body["type"] == "market" and body["time_in_force"] == "day"
        assert body["client_order_id"] not in [order["client_order_id"] for order in self.orders]
        price, part = self.get_price(body["symbol"]), Decimal(1)
        if self.dice.random() < 0.1:
            part = Decimal("0.4")
            self.answers["partial"] += 1
        if body["side"] == "buy":
            assert Decimal(body["notional"]).as_tuple().exponent == -2 and Decimal(body["notional"]) >= 1
            qty = (Decimal(body["notional"]) * part / price).quantize(Decimal("1e-9"), "ROUND_DOWN")
            self.cash -= qty * price
        else:
            assert "notional" not in body and Decimal(body["qty"]).as_tuple().exponent >= -9
            qty = (Decimal(body["qty"]) * part).quantize(Decimal("1e-9"), "ROUND_DOWN")
            self.cash += qty * price
        self.positions[body["symbol"]] += qty if body["side"] == "buy" else -qty
        # their fee
        self.cash -= Decimal("0.02")
        assert self.cash >= 0 and self.positions[body["symbol"]] >= 0
        order = {
            "notional": None,
            "qty": None,
            **body,
            "status": "filled" if part == 1 else "canceled",
            "filled_qty": str(qty),
            "filled_avg_price": str(price),
        }
        self.orders.append(order)
        return order


class FakeAlpacaHandler(http.server.BaseHTTPRequestHandler):
    server: FakeAlpaca

    def answer_request(self):
        assert self.headers["APCA-API-KEY-ID"] == "my key" and self.headers["APCA-API-SECRET-KEY"] == "my secret"
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        url = urllib.parse.urlsplit(self.path)
        answer = self.server.answer(
            self.command, url.path, urllib.parse.parse_qs(url.query), json.loads(body) if body else None
        )
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps(answer).encode())

    do_GET = do_POST = answer_request

    def log_message(self, *arguments):
        """keeps test output clean"""


class TestAlpaca(unittest.TestCase):
    def setUp(self):
        self.server = FakeAlpaca()
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        host = f"http://127.0.0.1:{self.server.server_port}"
        self.alpaca = Alpaca("my key", "my secret", host, host)

    def test_whole_bot(self):
        """gets everything on the account, so 1 cent wrong = less on the account"""
        markets = [f"{symbol}-USD" for symbol in ALPACA_OFFSETS]
        with tempfile.TemporaryDirectory() as folder_name, contextlib.redirect_stdout(io.StringIO()) as output:
            folder = pathlib.Path(folder_name)
            database = bot.open_database(folder, "alpaca")
            bot.add_budget(database, Decimal(300))
            for day in range(120, 420):
                for hour in (6, 15, 20):
                    self.server.now = ROWS[0][0] + day * DAY + hour * HOUR + 7 * MINUTE
                    self.assertEqual(bot.main(folder, self.alpaca, markets, 2), 0, output.getvalue()[-300:])
                    pot = bot.count_pot(database)
                    self.assertLessEqual(pot.money, self.server.cash)
                    self.assertLess(self.server.cash - pot.money, Decimal("0.03") * (len(self.server.orders) + 1))
                    for symbol, qty in self.server.positions.items():
                        self.assertEqual(pot.coins[f"{symbol}-USD"], qty)
            database.close()
        self.assertIn("closed\n", output.getvalue())
        self.assertNotIn("next time", output.getvalue())
        self.assertGreater(len(self.server.orders), 20)
        self.assertGreater(self.server.answers["partial"], 2)
        self.assertEqual({order["side"] for order in self.server.orders}, {"buy", "sell"})

    def test_orders(self):
        order = {
            "client_order_id": "a",
            "side": "buy",
            "notional": "10",
            "filled_qty": "0.5",
            "filled_avg_price": "20.001",
        }
        for status in ("new", "accepted", "pending_new", "partially_filled", "done_for_day", "smth new"):
            self.assertEqual(self.alpaca.read_order({**order, "status": status}), Order("a", status, False))
        # not more than was asked, average is rounded
        self.assertEqual(self.alpaca.read_order({**order, "status": "filled"}).money, 10)
        self.assertEqual(
            self.alpaca.read_order({**order, "status": "canceled", "notional": None}).money, Decimal("10.01")
        )
        sell = {**order, "status": "filled", "side": "sell", "notional": None}
        self.assertEqual(self.alpaca.read_order(sell).money, Decimal("10.00"))
        nothing = {**order, "status": "expired", "filled_qty": "0", "filled_avg_price": None}
        self.assertEqual(self.alpaca.read_order(nothing), Order("a", "expired", True))

    def test_market(self):
        for symbol, is_trading in (("SPY", True), ("OLD", False), ("WHOLE", False)):
            self.assertEqual(self.alpaca.get_market(f"{symbol}-USD").is_trading, is_trading)

    def test_too_late_isnt_sent(self):
        self.server.now = self.server.days[60] + 15 * HOUR
        with self.assertRaises(TimeoutError):
            self.alpaca.send_market_order("SPY-USD", "a", "buy", Decimal(10), self.server.now - 11_000)
        self.assertEqual(self.server.orders, [])

    def test_keys(self):
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder)
            (path / "keys.json").write_text('{"alpaca-paper": {"key": "a", "secret": "b"}}')
            alpaca = open_exchange("alpaca-paper", path)
            self.assertEqual((alpaca.name, alpaca.host), ("alpaca-paper", "https://paper-api.alpaca.markets"))
            # key of paper never opens real one
            with self.assertRaises(KeyError):
                open_exchange("alpaca", path)


if __name__ == "__main__":
    unittest.main()
