#!/bin/sh
# checks: guix/server/trading-bot tests/trading-bot pyproject.toml uv.lock
# tools + settings are in pyproject.toml, versions in uv.lock. newer ones: uv lock --upgrade
set -eu
uv run --locked ruff check
uv run --locked ruff format --check
uv run --locked ty check
uv run --locked pytest
