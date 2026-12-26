"""the places where the bot trades, only what it needs. bot.py sees no difference between them.

bitvavo: coins, https://docs.bitvavo.com/docs/rest-api/introduction/
alpaca: us stocks + funds, so also gold, bonds, oil, other countries. https://docs.alpaca.markets/us/docs/trading-api
"""

import collections
import datetime
import hashlib
import hmac
import json
import time
import urllib.error
import urllib.request
from decimal import ROUND_DOWN, ROUND_UP, Decimal
from pathlib import Path
from typing import Any, NamedTuple

# milliseconds, like all times here
MINUTE = 60_000
HOUR = 60 * MINUTE
DAY = 24 * HOUR


class Candle(NamedTuple):
    """1 day. opened = milliseconds"""

    opened: int
    close: Decimal


class Order(NamedTuple):
    """what the exchange says about an order. id is empty when made by hand. coins = shares on a stock exchange.

    fee comes on top of money for a buy, and goes off for a sell
    """

    id: str
    status: str
    is_finished: bool
    coins: Decimal = Decimal(0)
    money: Decimal = Decimal(0)
    fee: Decimal = Decimal(0)
    fee_currency: str = ""


class Market(NamedTuple):
    """decimals = how exact an amount of coins can be"""

    is_trading: bool
    decimals: int


def sign_request(secret: str, timestamp: int, method: str, path: str, body: str) -> str:
    """gives back signature for the Bitvavo-Access-Signature header"""
    return hmac.new(secret.encode(), f"{timestamp}{method}{path}{body}".encode(), hashlib.sha256).hexdigest()


class Exchange:
    """what every exchange has to have. a market is always coin-money, like BTC-EUR or AAPL-USD"""

    # also name of its files
    name: str
    currency: str
    # a finished candle can be this old, first to last of 50 can be this far apart
    longest_candle_age: int
    longest_50_candles: int

    def _request(self, method: str, url: str, body: str = "", headers: dict[str, str] | None = None) -> Any:
        """gives back the answer. raises on everything that isnt 200, never tries again by itself"""
        request = urllib.request.Request(
            url, body.encode() or None, {"Content-Type": "application/json", **(headers or {})}, method=method
        )
        try:
            with urllib.request.urlopen(request, timeout=20) as answer:
                return json.load(answer)
        except urllib.error.HTTPError as problem:
            # they say why in the body, python only shows the number
            problem.msg = problem.read().decode(errors="replace")
            raise

    def get_time(self) -> int:
        """milliseconds, clock of the exchange"""
        raise NotImplementedError

    def is_open(self) -> bool:
        raise NotImplementedError

    def get_market(self, market: str) -> Market:
        raise NotImplementedError

    def get_daily_candles(self, market: str) -> list[Candle]:
        """at least 60 when it exists that long, oldest first. last one can still be running"""
        raise NotImplementedError

    def get_balances(self) -> dict[str, Decimal]:
        """whole account, without what is stuck in open orders. 0 for what it doesnt have"""
        raise NotImplementedError

    def get_orders(self, market: str) -> list[Order]:
        """newest ones of whole account, also the ones that arent from the bot"""
        raise NotImplementedError

    def send_market_order(self, market: str, order_id: str, side: str, amount: Decimal, created: int) -> None:
        """amount = money for a buy, coins for a sell"""
        raise NotImplementedError


class Bitvavo(Exchange):
    """real account. without key only public things work: time, markets, candles"""

    name = "bitvavo"
    currency = "EUR"
    longest_candle_age = 2 * DAY + HOUR
    # 3 missing days
    longest_50_candles = 52 * DAY

    # names are the keys in keys.json
    def __init__(
        self, key: str = "", secret: str = "", operator: int = 1, host: str = "https://api.bitvavo.com"
    ) -> None:
        self.key, self.secret, self.operator, self.host = key, secret, operator, host

    def _ask(self, method: str, path: str, body: str = "", timestamp: int | None = None) -> Any:
        headers = {}
        if self.key:
            if timestamp is None:
                timestamp = int(time.time() * 1000)
            headers = {
                "Bitvavo-Access-Key": self.key,
                "Bitvavo-Access-Timestamp": str(timestamp),
                "Bitvavo-Access-Signature": sign_request(self.secret, timestamp, method, path, body),
            }
        return self._request(method, self.host + path, body, headers)

    def get_time(self) -> int:
        return self._ask("GET", "/v2/time")["time"]

    def is_open(self) -> bool:
        return True

    def get_market(self, market: str) -> Market:
        answer = self._ask("GET", f"/v2/markets?market={market}")
        return Market(answer["status"] == "trading", answer["quantityDecimals"])

    def get_daily_candles(self, market: str) -> list[Candle]:
        rows = self._ask("GET", f"/v2/{market}/candles?interval=1d&limit=60")
        return [Candle(opened, Decimal(close)) for opened, _open, _high, _low, close, _volume in reversed(rows)]

    def get_balances(self) -> dict[str, Decimal]:
        balances = collections.defaultdict(Decimal)
        for balance in self._ask("GET", "/v2/balance"):
            balances[balance["symbol"]] = Decimal(balance["available"])
        return balances

    def get_orders(self, market: str) -> list[Order]:
        """last 1000"""
        return [self.read_order(order) for order in self._ask("GET", f"/v2/orders?market={market}&limit=1000")]

    @staticmethod
    def read_order(order: dict[str, Any]) -> Order:
        order_id, status = order.get("clientOrderId", ""), order["status"]
        # fee isnt final before every fill is settled
        if status in ("new", "awaitingTrigger", "partiallyFilled") or not all(
            fill["settled"] for fill in order["fills"]
        ):
            return Order(order_id, status, False)
        coins, money = Decimal(order["filledAmount"]), Decimal(order["filledAmountQuote"])
        return Order(order_id, status, True, coins, money, Decimal(order["feePaid"]), order["feeCurrency"])

    def send_market_order(self, market: str, order_id: str, side: str, amount: Decimal, created: int) -> None:
        """signed with `created`, so it cant arrive more than 10 seconds after that"""
        order = {
            "market": market,
            "side": side,
            "orderType": "market",
            "operatorId": self.operator,
            "clientOrderId": order_id,
            "amountQuote" if side == "buy" else "amount": f"{amount:f}",
        }
        self._ask("POST", "/v2/order", json.dumps(order), created)


class BitvavoPaper(Bitvavo):
    """real prices, orders only in a file. to see if the whole thing keeps running"""

    name = "bitvavo-paper"

    def __init__(self, file: Path, fee: Decimal = Decimal("0.003")) -> None:
        super().__init__()
        self.file, self.fee = file, fee

    def get_balances(self) -> dict[str, Decimal]:
        """always enough, the budget is the only limit"""
        return collections.defaultdict(lambda: Decimal("Infinity"))

    def _read_file(self) -> list[dict[str, Any]]:
        """no file = no orders yet"""
        return json.loads(self.file.read_text()) if self.file.exists() else []

    def get_orders(self, market: str) -> list[Order]:
        return [self.read_order(order) for order in self._read_file() if order["market"] == market]

    def send_market_order(self, market: str, order_id: str, side: str, amount: Decimal, created: int) -> None:
        """fills right away for the price of now, writes it in the file"""
        price = self.get_daily_candles(market)[-1].close
        euros = amount / (1 + self.fee) if side == "buy" else amount * price
        coins = euros / price if side == "buy" else amount
        order = {
            "clientOrderId": order_id,
            "market": market,
            "status": "filled",
            "filledAmount": f"{coins:.8f}",
            "filledAmountQuote": f"{euros:.2f}",
            "feePaid": f"{euros * self.fee:.2f}",
            "feeCurrency": "EUR",
            "fills": [{"settled": True}],
        }
        self.file.write_text(json.dumps([*self._read_file(), order]))


class Alpaca(Exchange):
    """real account. dividends go to the account, bot doesnt count them ∴ theyre mine"""

    name = "alpaca"
    currency = "USD"
    host = "https://api.alpaca.markets"
    # thursday candle on tuesday, when friday + monday are free. 1 day more for the hours
    longest_candle_age = 6 * DAY
    # 10 weeks + 5 free days
    longest_50_candles = 75 * DAY
    # they take < 1 cent per kind of fee + round up, at end of the day ∴ not in the order
    fee = Decimal("0.03")

    # names are the keys in keys.json
    def __init__(self, key: str, secret: str, host: str = "", data_host: str = "https://data.alpaca.markets") -> None:
        self.headers = {"APCA-API-KEY-ID": key, "APCA-API-SECRET-KEY": secret}
        self.host, self.data_host = host or self.host, data_host

    def _ask(self, method: str, path: str, body: str = "") -> Any:
        return self._request(method, self.host + path, body, self.headers)

    def get_time(self) -> int:
        return read_time(self._ask("GET", "/v2/clock")["timestamp"])

    def is_open(self) -> bool:
        return self._ask("GET", "/v2/clock")["is_open"]

    def get_market(self, market: str) -> Market:
        """when i cant buy part of a share its closed for the bot"""
        answer = self._ask("GET", f"/v2/assets/{market.split('-')[0]}")
        return Market(answer["tradable"] and answer["fractionable"], 9)

    def get_daily_candles(self, market: str) -> list[Candle]:
        """old prices are corrected for splits + dividends, otherwise those look like a crash"""
        symbol = market.split("-")[0]
        start = datetime.datetime.now(datetime.UTC).date() - datetime.timedelta(days=100)
        # iex = 1 exchange, but the only free one that is complete
        path = f"/v2/stocks/{symbol}/bars?timeframe=1Day&start={start}&limit=1000&adjustment=all&feed=iex"
        bars = self._request("GET", self.data_host + path, "", self.headers)["bars"] or []
        # str: json makes floats of these
        return [Candle(read_time(bar["t"]), Decimal(str(bar["c"]))) for bar in bars]

    def get_balances(self) -> dict[str, Decimal]:
        balances = collections.defaultdict(Decimal, USD=Decimal(self._ask("GET", "/v2/account")["cash"]))
        for position in self._ask("GET", "/v2/positions"):
            balances[position["symbol"]] = Decimal(position["qty_available"])
        return balances

    def get_orders(self, market: str) -> list[Order]:
        """last 500"""
        path = f"/v2/orders?status=all&limit=500&symbols={market.split('-')[0]}"
        return [self.read_order(order) for order in self._ask("GET", path)]

    def read_order(self, order: dict[str, Any]) -> Order:
        order_id, status = order["client_order_id"], order["status"]
        if status not in ("filled", "canceled", "expired", "rejected", "replaced"):
            return Order(order_id, status, False)
        coins = Decimal(order["filled_qty"])
        if not coins:
            return Order(order_id, status, True)
        # average price is rounded, so never counts better than it was
        rounding = ROUND_UP if order["side"] == "buy" else ROUND_DOWN
        money = (coins * Decimal(order["filled_avg_price"])).quantize(Decimal("0.01"), rounding)
        if order["notional"]:
            money = min(money, Decimal(order["notional"]))
        return Order(order_id, status, True, coins, money, self.fee, "USD")

    def send_market_order(self, market: str, order_id: str, side: str, amount: Decimal, created: int) -> None:
        """they take an order however late it comes ∴ i have to check that myself"""
        if self.get_time() > created + 10_000:
            raise TimeoutError(f"order {order_id} hung too long, not sent")
        order = {
            "symbol": market.split("-")[0],
            "side": side,
            "type": "market",
            "time_in_force": "day",
            "client_order_id": order_id,
            "notional" if side == "buy" else "qty": f"{amount - self.fee if side == 'buy' else amount:f}",
        }
        self._ask("POST", "/v2/orders", json.dumps(order))


class AlpacaPaper(Alpaca):
    """their own fake account, $100k. works the same, needs its own key. account only needs a mail address"""

    name = "alpaca-paper"
    host = "https://paper-api.alpaca.markets"


def read_time(text: str) -> int:
    """2026-12-24T09:30:00.123456789-05:00 > milliseconds"""
    return int(datetime.datetime.fromisoformat(text).timestamp() * 1000)


def open_exchange(name: str, folder: Path) -> Exchange:
    """keys.json = {"bitvavo": {"key": "", "secret": ""}, "alpaca-paper": {...}}"""
    if name == BitvavoPaper.name:
        return BitvavoPaper(folder / f"{name}.json")
    exchanges = {exchange.name: exchange for exchange in (Bitvavo, Alpaca, AlpacaPaper)}
    if name not in exchanges:
        raise ValueError(f"no exchange {name}, only {BitvavoPaper.name}, {', '.join(exchanges)}")
    return exchanges[name](**json.loads((folder / "keys.json").read_text())[name])
