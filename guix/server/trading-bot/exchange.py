"""the places where the bot trades, only what it needs. bot.py sees no difference between them.

hyperliquid: coins, no account + nobody else has the key of my wallet, see Hyperliquid.
  https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/api
bitvavo: coins, https://docs.bitvavo.com/docs/rest-api/introduction/
alpaca: us stocks + funds, so also gold, bonds, oil, other countries. https://docs.alpaca.markets/us/docs/trading-api
"""

import collections
import datetime
import hashlib
import hmac
import http.client
import json
import re
import time
import urllib.error
import urllib.request
import uuid
from decimal import ROUND_DOWN, ROUND_UP, Decimal
from pathlib import Path
from typing import Any, NamedTuple

from hyperliquid_signing import get_address, read_key, sign_action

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
    # in its currency. bitvavos is 5, but its minimum in coins follows the price too late
    minimum_order = Decimal(6)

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
        """amount = money for a buy, coins for a sell. never arrives more than 10 seconds after created"""
        raise NotImplementedError

    def _check_not_late(self, order_id: str, created: int) -> None:
        if self.get_time() > created + 10_000:
            raise TimeoutError(f"order {order_id} hung too long, not sent")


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


class Paper(Exchange):
    """real prices, orders only in a file. to see if the whole thing keeps running.

    goes in front of a real exchange, that one has to work without key for public things
    """

    # part of the money
    fee: Decimal

    def __init__(self, file: Path) -> None:
        super().__init__()
        self.file = file

    def get_balances(self) -> dict[str, Decimal]:
        """always enough, the budget is the only limit"""
        return collections.defaultdict(lambda: Decimal("Infinity"))

    def _read_file(self) -> list[dict[str, Any]]:
        """no file = no orders yet"""
        return json.loads(self.file.read_text()) if self.file.exists() else []

    def get_orders(self, market: str) -> list[Order]:
        """file looks like answer of bitvavo, for all of them"""
        return [Bitvavo.read_order(order) for order in self._read_file() if order["market"] == market]

    def send_market_order(self, market: str, order_id: str, side: str, amount: Decimal, created: int) -> None:
        """fills right away for the price of now, writes it in the file"""
        price = self.get_daily_candles(market)[-1].close
        money = amount / (1 + self.fee) if side == "buy" else amount * price
        coins = money / price if side == "buy" else amount
        order = {
            "clientOrderId": order_id,
            "market": market,
            "status": "filled",
            "filledAmount": f"{coins:.8f}",
            "filledAmountQuote": f"{money:.2f}",
            "feePaid": f"{money * self.fee:.2f}",
            "feeCurrency": self.currency,
            "fills": [{"settled": True}],
        }
        self.file.write_text(json.dumps([*self._read_file(), order]))


class BitvavoPaper(Paper, Bitvavo):
    name = "bitvavo-paper"
    fee = Decimal("0.003")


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
        self._check_not_late(order_id, created)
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


class HyperliquidMarket(NamedTuple):
    """names there arent unique, numbers are. pair = against usdc"""

    pair: int
    token: int
    token_name: str


HYPERLIQUID_MARKETS = {
    "BTC": HyperliquidMarket(142, 197, "UBTC"),
    "ETH": HyperliquidMarket(151, 221, "UETH"),
    "SOL": HyperliquidMarket(156, 254, "USOL"),
    "ZEC": HyperliquidMarket(272, 419, "UZEC"),
    "HYPE": HyperliquidMarket(107, 150, "HYPE"),
}


class Hyperliquid(Exchange):
    """real, non custodial: no account, no id check, money stays on an address only my own wallet has the key of.

    bot gets an api wallet: can trade, cant withdraw. a thief of that key can still trade the money away, so not harmless.
    1. cake wallet: arbitrum wallet w/ usdc (not usdc.e) + some eth for the fee. its own swap needs no account either
    2. app.hyperliquid.xyz, connect w/ walletconnect (cake wallet: settings > arbitrum settings > walletconnect)
    3. deposit usdc. ⚠ less than 5 is lost forever. account mode "standard": also move it from perps to spot, others
       have 1 balance. or no swap: deposit btc from the bitcoin wallet, sell it for usdc there
    4. app.hyperliquid.xyz/API: make an api wallet w/ max days, 180 (default is 90, then it stops). its key = agent_key,
       address in cake wallet = account

    coins are the ones of unit (UBTC, UETH): real coin sits at their bridge, so i do trust that. no monero from them
    """

    name = "hyperliquid"
    currency = "USDC"
    longest_candle_age = Bitvavo.longest_candle_age
    longest_50_candles = Bitvavo.longest_50_candles
    # theirs is 10, price can drop before the order gets there
    minimum_order = Decimal(12)
    # an order can move the price this much, otherwise there is too little to trade with
    biggest_slippage = Decimal("0.02")

    # names are the keys in keys.json
    def __init__(self, account: str = "", agent_key: str = "", host: str = "https://api.hyperliquid.xyz") -> None:
        self.account, self.agent_key, self.host = account.lower(), agent_key, host
        if (account or agent_key) and not re.fullmatch("0x[0-9a-fA-F]{40}", account):
            raise ValueError("account has to be the address of my wallet, 0x + 40 hex")
        self.history, self.history_until = ([], []), 0.0

    def _ask(self, kind: str, **question: Any) -> Any:
        return self._request("POST", f"{self.host}/info", json.dumps({"type": kind, **question}))

    def _get_market(self, market: str) -> HyperliquidMarket:
        return HYPERLIQUID_MARKETS[market.split("-")[0]]

    def get_time(self) -> int:
        """time of their last block"""
        return self._ask("l2Book", coin=f"@{HYPERLIQUID_MARKETS['BTC'].pair}")["time"]

    def is_open(self) -> bool:
        return True

    def get_market(self, market: str) -> Market:
        """they have no stop for 1 coin"""
        pair, token, token_name = self._get_market(market)
        answer = self._ask("spotMeta")
        tokens = {row["index"]: row for row in answer["tokens"]}
        pairs = {row["index"]: row["tokens"] for row in answer["universe"]}
        if pairs.get(pair) != [token, 0] or tokens[token]["name"] != token_name or tokens[0]["name"] != "USDC":
            raise self._make_rejection(f"pair {pair} isnt {token_name} for usdc")
        return Market(True, tokens[token]["szDecimals"])

    def get_daily_candles(self, market: str) -> list[Candle]:
        now = int(time.time() * 1000)
        question = {"coin": f"@{self._get_market(market).pair}", "interval": "1d"}
        rows = self._ask("candleSnapshot", req={**question, "startTime": now - 60 * DAY, "endTime": now})
        return [Candle(row["t"], Decimal(row["c"])) for row in rows]

    def _check_key(self) -> None:
        """also says no to key of the wallet itself, that one can withdraw"""
        role = self._ask("userRole", user=get_address(read_key(self.agent_key)))
        if role["role"] != "agent" or role["data"]["user"] != self.account:
            raise self._make_rejection("agent_key isnt of an api wallet of my account, or its too old. make a new one")

    def get_balances(self) -> dict[str, Decimal]:
        # every run, otherwise i only know when it wants to sell
        self._check_key()
        symbols = {0: self.currency} | {market.token: symbol for symbol, market in HYPERLIQUID_MARKETS.items()}
        balances = collections.defaultdict(Decimal)
        for balance in self._ask("spotClearinghouseState", user=self.account)["balances"]:
            if balance["token"] in symbols:
                balances[symbols[balance["token"]]] = Decimal(balance["total"]) - Decimal(balance["hold"])
        return balances

    def _get_history(self) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
        """(orders, fills) of all markets. full ones for every market = more than they allow per minute.

        old one is dangerous: an order that arrived after it looks like it never did, bot counts on that after a minute
        """
        if time.monotonic() >= self.history_until:
            until = time.monotonic() + 20
            # in this order, so a filled order always has its fills
            self.history = tuple(self._ask(kind, user=self.account) for kind in ("historicalOrders", "userFills"))
            self.history_until = until
        return self.history

    def get_orders(self, market: str) -> list[Order]:
        """last 2000. what they rejected never got in, so that isnt an order"""
        coin = f"@{self._get_market(market).pair}"
        rows, all_fills = self._get_history()
        fills = collections.defaultdict(list)
        for fill in all_fills:
            fills[fill["oid"]].append(fill)
        # an order is in there once per status, newest has to win
        newest = {}
        for row in sorted(rows, key=lambda row: (row["statusTimestamp"], row["status"] != "open")):
            if row["order"]["coin"] == coin:
                newest[row["order"]["oid"]] = row
        return [
            self.read_order(row, fills[order_number], self._get_market(market).token_name)
            for order_number, row in newest.items()
            # this one did get in, but nobody wanted to trade for that price
            if row["status"] == "iocCancelRejected" or not row["status"].lower().endswith("rejected")
        ]

    def read_order(self, row: dict[str, Any], fills: list[dict[str, Any]], token_name: str) -> Order:
        """fee of a buy goes off the coins"""
        order, status = row["order"], row["status"]
        order_id = read_order_number(order["cloid"]) if order["cloid"] else ""
        coins = sum((Decimal(fill["sz"]) for fill in fills), Decimal(0))
        is_over = status in ("filled", "iocCancelRejected") or status.lower().endswith("canceled")
        if not is_over or coins != Decimal(order["origSz"]) - Decimal(order["sz"]):
            return Order(order_id, status, False)
        money = sum((Decimal(fill["sz"]) * Decimal(fill["px"]) for fill in fills), Decimal(0))
        fees = collections.defaultdict(Decimal)
        for fill in fills:
            fees[fill["feeToken"]] += Decimal(fill["fee"])
        coins -= fees.pop(token_name, Decimal(0))
        fee = fees.pop(self.currency, Decimal(0))
        # smth else = bot refuses
        return Order(order_id, status, True, coins, money, fee, next(iter(fees), self.currency))

    def get_order_price(self, market: str, side: str, amount: Decimal) -> Decimal:
        """worst price i take. deep enough in the book for 3 orders like this, others trade too"""
        book = self._ask("l2Book", coin=f"@{self._get_market(market).pair}")["levels"]
        middle = sum((Decimal(level["px"]) for levels in book for level in levels[:1]), Decimal(0)) / 2
        available = Decimal(0)
        for level in book[side == "buy"]:
            price, coins = Decimal(level["px"]), Decimal(level["sz"])
            if abs(price / middle - 1) > self.biggest_slippage:
                break
            available += coins * price if side == "buy" else coins
            if available >= 3 * amount:
                return price
        raise self._make_rejection(f"too little to {side} {amount} {market}")

    def _make_rejection(self, reason: str) -> urllib.error.HTTPError:
        """same as when an exchange answers 400, bot knows what to do with that"""
        return urllib.error.HTTPError(f"{self.host}/exchange", 400, reason, http.client.HTTPMessage(), None)

    def send_market_order(self, market: str, order_id: str, side: str, amount: Decimal, created: int) -> None:
        """they only have limit orders. ioc = what doesnt fill right away gets canceled. too late after 10 seconds"""
        price = self.get_order_price(market, side, amount)
        coins = amount / price if side == "buy" else amount
        coins = coins.quantize(Decimal(1).scaleb(-self.get_market(market).decimals), ROUND_DOWN)
        order = {
            "a": 10_000 + self._get_market(market).pair,
            "b": side == "buy",
            "p": write_number(price),
            "s": write_number(coins),
            "r": False,
            "t": {"limit": {"tif": "Ioc"}},
            "c": "0x" + order_id.replace("-", ""),
        }
        # otherwise they say no, then it waits till tomorrow
        self._check_not_late(order_id, created)
        action = {"type": "order", "orders": [order], "grouping": "na"}
        # they want every nonce only once, `created` can be same for 2 orders
        nonce, expires_after = int(time.time() * 1000), created + 10_000
        signature = sign_action(read_key(self.agent_key), action, nonce, expires_after)
        body = {"action": action, "nonce": nonce, "signature": signature, "expiresAfter": expires_after}
        self.history_until = 0.0
        answer = self._request("POST", f"{self.host}/exchange", json.dumps(body))
        # they also answer 200 when they say no
        if answer["status"] != "ok":
            raise self._make_rejection(str(answer["response"]))
        (status,) = answer["response"]["data"]["statuses"]
        if "error" in status and "could not immediately match" not in status["error"]:
            raise self._make_rejection(status["error"])


class HyperliquidPaper(Paper, Hyperliquid):
    name = "hyperliquid-paper"
    # 0.07% + smth for the slippage
    fee = Decimal("0.001")


def read_order_number(number: str) -> str:
    """0x + 32 hex > id like the bot makes"""
    return str(uuid.UUID(number.removeprefix("0x")))


def write_number(number: Decimal) -> str:
    """no zeros at the end, otherwise signature is wrong"""
    text = f"{number:f}"
    return text.rstrip("0").rstrip(".") if "." in text else text


def read_time(text: str) -> int:
    """2026-12-24T09:30:00.123456789-05:00 > milliseconds"""
    return int(datetime.datetime.fromisoformat(text).timestamp() * 1000)


def open_exchange(name: str, folder: Path) -> Exchange:
    """keys.json = {"bitvavo": {"key": "", "secret": ""}, "hyperliquid": {"account": "", "agent_key": ""}, "alpaca": ...}"""
    papers = {exchange.name: exchange for exchange in (BitvavoPaper, HyperliquidPaper)}
    if name in papers:
        return papers[name](folder / f"{name}.json")
    exchanges = {exchange.name: exchange for exchange in (Bitvavo, Hyperliquid, Alpaca, AlpacaPaper)}
    if name not in exchanges:
        raise ValueError(f"no exchange {name}, only {', '.join([*papers, *exchanges])}")
    return exchanges[name](**json.loads((folder / "keys.json").read_text())[name])
