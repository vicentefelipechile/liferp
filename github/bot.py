#!/usr/bin/env python3
"""Entry point. Run as: python bot.py  (see README.md)."""

from liferp_bot.config import Config
from liferp_bot.github_app import AppClient
from liferp_bot.runner import Runner
from liferp_bot.server import serve
from liferp_bot.store import Store


def main() -> None:
    cfg = Config()
    cfg.validate()
    store = Store(cfg.state_db)
    runner = Runner(cfg, AppClient(cfg), store)
    serve(cfg, runner, store)


if __name__ == "__main__":
    main()
