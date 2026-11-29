#!/usr/bin/env python3
"""Sentinel agent: watches the PriceFeed + Vault on Base Sepolia, runs the
neural risk model, and publishes risk signals to RiskSignal when the score
crosses the threshold.

The model is the only decision maker: no signal below the threshold, a signal
at or above it. The reactive contract on Lasna subscribes to the signal and
requests the on-chain callback.

Usage:
  python3 sentinel_agent.py --risk-signal 0x... --vault 0x... --price-feed 0x... \\
      --user 0x... [--once] [--dry-run] [--threshold 70] \\
      [--rpc https://sepolia.base.org]

Publishing needs SENTINEL_AGENT_KEY in the environment (the agent's own key,
never stored in this repo). --dry-run evaluates and prints without sending.
"""
import argparse
import os
import sys
import time

from web3 import Web3

sys.path.insert(0, os.path.dirname(__file__))
from features import WINDOW, compute_features  # noqa: E402
from model import RiskModel  # noqa: E402

PRICE_FEED_ABI = [
    {"inputs": [], "name": "getPrice", "outputs": [{"type": "uint256"}], "stateMutability": "view", "type": "function"},
    {"anonymous": False, "inputs": [
        {"indexed": False, "name": "price", "type": "uint256"},
        {"indexed": False, "name": "timestamp", "type": "uint256"}],
     "name": "PriceUpdated", "type": "event"},
]

VAULT_ABI = [
    {"inputs": [{"name": "user", "type": "address"}], "name": "healthFactor",
     "outputs": [{"type": "uint256"}], "stateMutability": "view", "type": "function"},
    {"inputs": [{"name": "user", "type": "address"}], "name": "positions",
     "outputs": [{"name": "collateral", "type": "uint256"}, {"name": "debt", "type": "uint256"}],
     "stateMutability": "view", "type": "function"},
]

RISK_SIGNAL_ABI = [
    {"inputs": [
        {"name": "user", "type": "address"},
        {"name": "riskScore", "type": "uint256"},
        {"name": "healthFactor", "type": "uint256"}],
     "name": "publishSignal", "outputs": [], "stateMutability": "nonpayable", "type": "function"},
    {"inputs": [{"name": "user", "type": "address"}], "name": "latestSignal",
     "outputs": [{"type": "uint256"}, {"type": "uint256"}, {"type": "uint256"}],
     "stateMutability": "view", "type": "function"},
    {"inputs": [], "name": "agent", "outputs": [{"type": "address"}],
     "stateMutability": "view", "type": "function"},
]

LOOKBACK_BLOCKS = 5000  # how far back to fetch PriceUpdated events for history


def build_history(w3, feed, from_block):
    """Price history as [(block_number, price_usd)] from PriceUpdated events."""
    logs = feed.events.PriceUpdated.get_logs(from_block=from_block)
    hist = [(log["blockNumber"], log["args"]["price"] / 1e8) for log in logs]
    if not hist:
        # No events yet: fall back to the current price as a single point.
        hist = [(w3.eth.block_number, feed.functions.getPrice().call() / 1e8)]
    return sorted(hist)


def main():
    ap = argparse.ArgumentParser(description="Sentinel AI risk agent")
    ap.add_argument("--rpc", default="https://sepolia.base.org", help="Base Sepolia RPC")
    ap.add_argument("--risk-signal", required=True, help="RiskSignal contract address")
    ap.add_argument("--vault", required=True, help="SentinelVault contract address")
    ap.add_argument("--price-feed", required=True, help="PriceFeed contract address")
    ap.add_argument("--user", required=True, help="Watched user address")
    ap.add_argument("--threshold", type=int, default=70, help="Risk score that triggers a signal (0-100)")
    ap.add_argument("--report-all", action="store_true",
                    help="Publish every evaluation, even below the threshold "
                         "(monitoring mode; also lets the demo show the reactive "
                         "contract ignoring a low score)")
    ap.add_argument("--once", action="store_true", help="Evaluate once and exit")
    ap.add_argument("--dry-run", action="store_true", help="Evaluate and print, never publish")
    ap.add_argument("--poll-interval", type=int, default=12, help="Seconds between evaluations")
    args = ap.parse_args()

    w3 = Web3(Web3.HTTPProvider(args.rpc))
    if not w3.is_connected():
        print("ERROR: cannot connect to %s" % args.rpc, file=sys.stderr)
        sys.exit(1)

    feed = w3.eth.contract(address=args.price_feed, abi=PRICE_FEED_ABI)
    vault = w3.eth.contract(address=args.vault, abi=VAULT_ABI)
    signal = w3.eth.contract(address=args.risk_signal, abi=RISK_SIGNAL_ABI)
    model = RiskModel()

    key = os.environ.get("SENTINEL_AGENT_KEY")
    account = w3.eth.account.from_key(key) if key else None
    if account:
        print("agent address: %s (registered agent on-chain: %s)"
              % (account.address, signal.functions.agent().call()))
    elif not args.dry_run:
        print("ERROR: SENTINEL_AGENT_KEY is not set (needed to publish). "
              "Use --dry-run to evaluate without publishing.", file=sys.stderr)
        sys.exit(1)

    user = Web3.to_checksum_address(args.user)
    last_block = max(0, w3.eth.block_number - LOOKBACK_BLOCKS)
    history = build_history(w3, feed, last_block)
    print("price history: %d events, latest $%.2f" % (len(history), history[-1][1]))

    while True:
        # refresh history with any new PriceUpdated events
        fresh = build_history(w3, feed, history[-1][0] + 1)
        if len(fresh) > 1 or (len(fresh) == 1 and fresh[0][0] > history[-1][0]):
            history.extend(fresh)
        history = history[-100:]

        collateral, debt = vault.functions.positions(user).call()
        hf = vault.functions.healthFactor(user).call()
        feats = compute_features(history, collateral / 1e18, debt / 1e18)
        score = model.predict(feats)
        print("block %d  price $%.2f  HF %.2f  features %s  risk %.1f  %s" % (
            w3.eth.block_number, history[-1][1], hf / 1e18,
            ["%.2f" % f for f in feats], score,
            "TRIGGER" if score >= args.threshold else "safe"))

        if score >= args.threshold or args.report_all:
            last_score, _, last_ts = signal.functions.latestSignal(user).call()
            stale = (time.time() - last_ts) > 60
            changed = abs(int(score) - last_score) >= 5
            if stale or changed or last_score == 0:
                if args.dry_run:
                    print("  [dry-run] would publish signal(user=%s, score=%d, hf=%d)"
                          % (user, int(score), hf))
                else:
                    tx = signal.functions.publishSignal(
                        user, int(score), hf
                    ).build_transaction({
                        "from": account.address,
                        "nonce": w3.eth.get_transaction_count(account.address),
                        "gas": 200_000,
                        "gasPrice": w3.eth.gas_price,
                        "chainId": 84532,
                    })
                    signed = account.sign_transaction(tx)
                    tx_hash = w3.eth.send_raw_transaction(signed.raw_transaction)
                    print("  signal published: %s" % tx_hash.hex())
                    w3.eth.wait_for_transaction_receipt(tx_hash)
            else:
                print("  signal already fresh on-chain (score %d), skipping" % last_score)

        if args.once:
            break
        time.sleep(args.poll_interval)


if __name__ == "__main__":
    main()
