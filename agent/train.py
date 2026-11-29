"""Train the Sentinel risk model on synthetic price data.

Data: simulated price paths (normal regime + crash regimes with momentum).
Label: 1 if the position's health factor falls below 1.0 (liquidation) within
the next 20 blocks, else 0. Training position: 10 mCOL collateral, 12,000 mUSD
debt (HF 1.33 at $2,000 — liquidates at $1,500, a 25% drop, so crashes matter).

Model: 5 -> 8 (tanh) -> 1 (sigmoid) MLP, binary cross-entropy, mini-batch SGD,
pure numpy. Deterministic (seed 42). Weights are saved to model/weights.json.

Honest scope: this is a small MLP trained on SYNTHETIC data. On mainnet it
would be retrained on real market data. The demo proves the loop (model gates
the on-chain action), not that this exact model beats the market.
"""
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
from features import WINDOW, compute_features, scenario_price_history

SEED = 42
TRAIN_COLLATERAL = 10.0   # mCOL
TRAIN_DEBT = 12000.0      # mUSD -> liquidates at $1,500
DEMO_COLLATERAL = 10.0
DEMO_DEBT = 8000.0        # mUSD -> the demo position (HF 2.0 at $2,000)
HORIZON = 20              # blocks ahead for the liquidation label
N_PATHS = 60
PATH_LEN = 400
START_PRICE = 2000.0
LIQ_PRICE = TRAIN_DEBT / (TRAIN_COLLATERAL * 0.8)  # 1500.0


def simulate_path(rng):
    """One price path. Normal regime: N(0, 0.3%/block). Crash regime: mean
    -3%/block with 2% vol for 8-25 blocks, started with prob 0.008/block."""
    prices = [START_PRICE]
    in_crash = 0
    for _ in range(PATH_LEN - 1):
        if in_crash > 0:
            r = rng.normal(-0.03, 0.02)
            in_crash -= 1
        else:
            r = rng.normal(0.0, 0.003)
            if rng.random() < 0.008:
                in_crash = rng.integers(8, 26)
        prices.append(prices[-1] * float(np.exp(r)))
    return prices


def build_dataset(rng):
    X, y = [], []
    for _ in range(N_PATHS):
        prices = simulate_path(rng)
        for t in range(WINDOW, PATH_LEN - HORIZON):
            # Skip samples that are already liquidated: the model only ever
            # sees healthy positions (a liquidated position is gone). The
            # label is the TRANSITION — healthy now, liquidated within 20 blocks.
            if prices[t] < LIQ_PRICE:
                continue
            hist = [(i, prices[i]) for i in range(t - WINDOW, t)]
            feats = compute_features(hist, TRAIN_COLLATERAL, TRAIN_DEBT)
            future_min = min(prices[t + 1:t + 1 + HORIZON])
            label = 1.0 if future_min < LIQ_PRICE else 0.0
            X.append(feats)
            y.append(label)
    return np.array(X), np.array(y)


def sigmoid(z):
    return 1.0 / (1.0 + np.exp(-z))


def train(X, y, rng, hidden=8, epochs=300, lr=0.1, batch=256, pos_weight=3.0):
    n, d = X.shape
    W1 = rng.normal(0, 0.5, size=(d, hidden))
    b1 = np.zeros(hidden)
    W2 = rng.normal(0, 0.5, size=hidden)
    b2 = np.zeros(1)
    for epoch in range(epochs):
        perm = rng.permutation(n)
        for i in range(0, n, batch):
            idx = perm[i:i + batch]
            xb, yb = X[idx], y[idx]
            h = np.tanh(xb @ W1 + b1)
            z = h @ W2 + b2
            p = sigmoid(z)
            # class weighting: positives are rare (16%), so upweight them
            w = np.where(yb == 1.0, pos_weight, 1.0)
            dz = (p - yb) * w / len(idx)
            dW2 = h.T @ dz
            db2 = np.array([dz.sum()])
            dh = np.outer(dz, W2)
            dt = dh * (1.0 - h ** 2)
            dW1 = xb.T @ dt
            db1 = dt.sum(axis=0)
            W1 -= lr * dW1
            b1 -= lr * db1
            W2 -= lr * dW2
            b2 -= lr * db2
    return W1, b1, W2, b2


def evaluate(W1, b1, W2, b2, X, y):
    p = sigmoid(np.tanh(X @ W1 + b1) @ W2 + b2)
    pred = (p >= 0.5).astype(float)
    acc = float((pred == y).mean())
    tp = float(((pred == 1) & (y == 1)).sum())
    fp = float(((pred == 1) & (y == 0)).sum())
    fn = float(((pred == 0) & (y == 1)).sum())
    prec = tp / (tp + fp) if tp + fp else 0.0
    rec = tp / (tp + fn) if tp + fn else 0.0
    return acc, prec, rec


def main():
    rng = np.random.default_rng(SEED)
    X, y = build_dataset(rng)
    print("dataset: %d samples, positives: %.1f%%" % (len(y), 100.0 * y.mean()))

    # train/test split (by row, deterministic)
    perm = rng.permutation(len(y))
    cut = int(0.8 * len(y))
    tr, te = perm[:cut], perm[cut:]
    W1, b1, W2, b2 = train(X[tr], y[tr], rng)

    acc_tr, prec_tr, rec_tr = evaluate(W1, b1, W2, b2, X[tr], y[tr])
    acc_te, prec_te, rec_te = evaluate(W1, b1, W2, b2, X[te], y[te])
    print("train: acc %.3f  precision %.3f  recall %.3f" % (acc_tr, prec_tr, rec_tr))
    print("test:  acc %.3f  precision %.3f  recall %.3f" % (acc_te, prec_te, rec_te))

    # demo scenarios with the DEMO position (10 mCOL / 8,000 mUSD)
    from model import RiskModel  # noqa: E402  (needs weights on disk first)

    out_dir = os.path.join(os.path.dirname(__file__), "model")
    os.makedirs(out_dir, exist_ok=True)
    weights = {
        "W1": W1.tolist(),
        "b1": b1.tolist(),
        "W2": W2.tolist(),
        "b2": b2.tolist(),
        "features": ["drop_pct", "velocity", "volatility", "hf_risk", "max_drop"],
        "trained_on": "synthetic GBM + crash-regime simulator, seed 42",
        "note": "Small MLP trained on synthetic data. Retrain on real market data for mainnet.",
    }
    with open(os.path.join(out_dir, "weights.json"), "w") as f:
        json.dump(weights, f, indent=2)

    model = RiskModel()
    for kind in ("drift", "crash"):
        hist = scenario_price_history(kind)
        feats = compute_features(hist, DEMO_COLLATERAL, DEMO_DEBT)
        score = model.predict(feats)
        print("demo %-6s features=%s score=%.1f" % (
            kind, ["%.2f" % v for v in feats], score))

    # AI-vs-rules check: same final price (same HF), different velocity
    drift_hist = scenario_price_history("drift")
    crash_hist = scenario_price_history("crash")
    drift_score = model.predict(compute_features(drift_hist, DEMO_COLLATERAL, DEMO_DEBT))
    crash_score = model.predict(compute_features(crash_hist, DEMO_COLLATERAL, DEMO_DEBT))
    print("separation: drift %.1f vs crash %.1f (threshold 70)" % (drift_score, crash_score))
    assert drift_score < 50, "drift scenario should score low, got %.1f" % drift_score
    assert crash_score > 70, "crash scenario should score high, got %.1f" % crash_score
    print("OK: model separates the demo scenarios. weights.json written.")


if __name__ == "__main__":
    main()
