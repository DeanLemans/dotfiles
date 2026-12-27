"""signature hyperliquid wants on an order. python has no keccak + no secp256k1, and server only has python itself.

same steps as signing.py of https://github.com/hyperliquid-dex/hyperliquid-python-sdk, tests use its examples.
isnt constant time: fine here, only the bot itself could measure it
"""

import hmac
import re
from collections.abc import Iterator
from typing import Any

# secp256k1, https://www.secg.org/sec2-v2.pdf
FIELD = 2**256 - 2**32 - 977
ORDER = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
Point = tuple[int, int] | None
GENERATOR = (
    0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798,
    0x483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8,
)

KECCAK_BLOCK = 136
LANE = 2**64 - 1


def rotate_left(lane: int, count: int) -> int:
    return (lane << count | lane >> (64 - count)) & LANE


def permute(lanes: list[int]) -> list[int]:
    """keccak-f[1600]. lanes: 25, x + 5 * y"""
    feedback = 1
    for _round in range(24):
        parity = [lanes[x] ^ lanes[x + 5] ^ lanes[x + 10] ^ lanes[x + 15] ^ lanes[x + 20] for x in range(5)]
        lanes = [lanes[i] ^ parity[(i - 1) % 5] ^ rotate_left(parity[(i + 1) % 5], 1) for i in range(25)]
        x, y, moved = 1, 0, lanes[1]
        for step in range(24):
            x, y = y, (2 * x + 3 * y) % 5
            moved, lanes[x + 5 * y] = lanes[x + 5 * y], rotate_left(moved, (step + 1) * (step + 2) // 2 % 64)
        lanes = [
            lanes[i] ^ (~lanes[i // 5 * 5 + (i + 1) % 5] & lanes[i // 5 * 5 + (i + 2) % 5]) & LANE for i in range(25)
        ]
        for bit in range(7):
            feedback = (feedback << 1 ^ (feedback >> 7) * 0x171) & 0xFF
            if feedback & 2:
                lanes[0] ^= 1 << (1 << bit) - 1
    return lanes


def hash_keccak(data: bytes) -> bytes:
    """keccak-256 of ethereum. hashlib.sha3_256 is smth else, other padding"""
    padded = bytearray(data + b"\x01" + bytes(KECCAK_BLOCK - 1 - len(data) % KECCAK_BLOCK))
    padded[-1] |= 0x80
    lanes = [0] * 25
    for start in range(0, len(padded), KECCAK_BLOCK):
        for i in range(KECCAK_BLOCK // 8):
            lanes[i] ^= int.from_bytes(padded[start + 8 * i : start + 8 * i + 8], "little")
        lanes = permute(lanes)
    return b"".join(lane.to_bytes(8, "little") for lane in lanes[:4])


def add_points(first: Point, second: Point) -> Point:
    if first is None or second is None:
        return first or second
    if first[0] == second[0] and (first[1] + second[1]) % FIELD == 0:
        return None
    if first == second:
        slope = 3 * first[0] ** 2 * pow(2 * first[1], -1, FIELD)
    else:
        slope = (second[1] - first[1]) * pow(second[0] - first[0], -1, FIELD)
    x = (slope**2 - first[0] - second[0]) % FIELD
    return x, (slope * (first[0] - x) - first[1]) % FIELD


def multiply_generator(factor: int) -> tuple[int, int]:
    """factor: 1 to ORDER - 1"""
    result, doubled = None, GENERATOR
    while factor:
        if factor & 1:
            result = add_points(result, doubled)
        doubled = add_points(doubled, doubled)
        factor >>= 1
    if result is None:
        raise ValueError("factor is 0")
    return result


def read_key(text: str) -> int:
    """0x + 64 hex. never puts the key in the error"""
    if not re.fullmatch("(0x)?[0-9a-fA-F]{64}", text) or not 0 < int(text, 16) < ORDER:
        raise ValueError("that isnt a private key, needs 0x + 64 hex")
    return int(text, 16)


def get_address(key: int) -> str:
    x, y = multiply_generator(key)
    return "0x" + hash_keccak(x.to_bytes(32) + y.to_bytes(32))[12:].hex()


def make_nonces(key: int, digest: bytes) -> Iterator[int]:
    """rfc 6979: number follows from key + message ∴ bad randomness cant leak the key"""
    message = (int.from_bytes(digest) % ORDER).to_bytes(32)
    state, secret = b"\x01" * 32, bytes(32)
    for separator in (b"\x00", b"\x01"):
        secret = hmac.digest(secret, state + separator + key.to_bytes(32) + message, "sha256")
        state = hmac.digest(secret, state, "sha256")
    while True:
        state = hmac.digest(secret, state, "sha256")
        if 0 < int.from_bytes(state) < ORDER:
            yield int.from_bytes(state)
        secret = hmac.digest(secret, state + b"\x00", "sha256")
        state = hmac.digest(secret, state, "sha256")


def sign_digest(key: int, digest: bytes) -> dict[str, Any]:
    for nonce in make_nonces(key, digest):
        x, y = multiply_generator(nonce)
        r = x % ORDER
        s = pow(nonce, -1, ORDER) * (int.from_bytes(digest) + r * key) % ORDER
        if r and s:
            # both s and -s are valid, ethereum only takes the low one
            is_high = s > ORDER // 2
            is_odd = (y % 2 == 1) != is_high
            return {"r": hex(r), "s": hex(ORDER - s if is_high else s), "v": 27 + is_odd}
    raise AssertionError("make_nonces never ends")


def pack_message(value: Any) -> bytes:
    """msgpack, only the kinds an order has. https://github.com/msgpack/msgpack/blob/master/spec.md"""
    match value:
        case bool():
            return b"\xc3" if value else b"\xc2"
        case int() if 0 <= value < 128:
            return bytes([value])
        case int() if 0 <= value < 2**64:
            code, size = next(
                (code, size) for code, size in ((0xCC, 1), (0xCD, 2), (0xCE, 4), (0xCF, 8)) if value < 256**size
            )
            return bytes([code]) + value.to_bytes(size)
        case str() if len(text := value.encode()) < 32:
            return bytes([0xA0 | len(text)]) + text
        case str() if len(text := value.encode()) < 256:
            return bytes([0xD9, len(text)]) + text
        case list() if len(value) < 16:
            return bytes([0x90 | len(value)]) + b"".join(map(pack_message, value))
        case dict() if len(value) < 16:
            return bytes([0x80 | len(value)]) + b"".join(pack_message(part) for pair in value.items() for part in pair)
    raise ValueError(f"cant pack {value!r}")


def hash_action(action: dict[str, Any], nonce: int, expires_after: int | None) -> bytes:
    """order of the keys in action counts"""
    # 0 = not for a vault or subaccount
    data = pack_message(action) + nonce.to_bytes(8) + b"\x00"
    if expires_after is not None:
        data += b"\x00" + expires_after.to_bytes(8)
    return hash_keccak(data)


def sign_action(
    key: int, action: dict[str, Any], nonce: int, expires_after: int | None, is_mainnet: bool = True
) -> dict[str, Any]:
    """gives back r, s, v. wallet signs an Agent w/ hash of the action in it, eip-712"""
    domain = b"".join(
        [
            hash_keccak(b"EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
            hash_keccak(b"Exchange"),
            hash_keccak(b"1"),
            (1337).to_bytes(32),
            bytes(32),
        ]
    )
    agent = b"".join(
        [
            hash_keccak(b"Agent(string source,bytes32 connectionId)"),
            hash_keccak(b"a" if is_mainnet else b"b"),
            hash_action(action, nonce, expires_after),
        ]
    )
    return sign_digest(key, hash_keccak(b"\x19\x01" + hash_keccak(domain) + hash_keccak(agent)))
