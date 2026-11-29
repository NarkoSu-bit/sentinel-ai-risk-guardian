"""Generate demo/risk-chart.png: price path + live model risk score for the two
demo scenarios (slow drift vs sharp crash). The chart is the visual proof for
the demo video: the same position, the same final health factor direction —
but the model scores the crash 90.9 and the drift 4.4.
"""
import os
import random
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "agent"))
from features import compute_features
from model import RiskModel

COLLATERAL = 10.0
DEBT = 8000.0
THRESHOLD = 70


def extended_history(kind):
    rng = random.Random(7)
    hist = []
    # 30 flat blocks (price discovery / warm-up)
    for i in range(30):
        hist.append((1000 + i, 2000.0 * (1.0 + rng.uniform(-0.001, 0.001))))
    if kind == "drift":
        for i in range(1, 31):
            hist.append((1030 + i, 2000.0 * (1.0 - 0.05 * i / 30.0)
                         * (1.0 + rng.uniform(-0.001, 0.001))))
    else:  # crash
        for i in range(1, 6):
            hist.append((1030 + i, 2000.0 * (1.0 - 0.05 * i)
                         * (1.0 + rng.uniform(-0.01, 0.01))))
        for i in range(6, 31):
            hist.append((1030 + i, 2000.0 * 0.75 * (1.0 + rng.uniform(-0.01, 0.01))))
    return hist


def running_scores(hist, model):
    blocks, scores = [], []
    for t in range(30, len(hist)):
        feats = compute_features(hist[:t + 1], COLLATERAL, DEBT)
        blocks.append(hist[t][0])
        scores.append(model.predict(feats))
    return blocks, scores


def main():
    model = RiskModel()
    fig, (ax_price, ax_score) = plt.subplots(2, 1, figsize=(12, 7), sharex=True)
    fig.suptitle("Sentinel — same position, two very different days", fontsize=14, fontweight="bold")

    for kind, color, label in (("drift", "#2e7d32", "Slow drift  (-5% over 30 blocks)"),
                               ("crash", "#c62828", "Sharp crash (-25% in 5 blocks)")):
        hist = extended_history(kind)
        xs = [b for b, _ in hist]
        ps = [p for _, p in hist]
        ax_price.plot(xs, ps, color=color, linewidth=2, label=label)
        blocks, scores = running_scores(hist, model)
        ax_score.plot(blocks, scores, color=color, linewidth=2, label="%s — risk score" % label)

    ax_price.set_ylabel("mCOL price (USD)")
    ax_price.set_ylim(1400, 2100)
    ax_price.grid(alpha=0.3)
    ax_price.legend(loc="lower left")
    ax_price.set_title("Price: both end lower — only one is dangerous", fontsize=11)

    ax_score.axhline(THRESHOLD, color="#111111", linestyle="--", linewidth=1.5,
                     label="Protection threshold (70)")
    ax_score.set_ylabel("Model risk score (0-100)")
    ax_score.set_xlabel("Block")
    ax_score.set_ylim(0, 105)
    ax_score.grid(alpha=0.3)
    ax_score.legend(loc="upper left")
    ax_score.set_title("Model score: drift 4.4 (no action) vs crash 90.9 (protection fires)",
                       fontsize=11)

    out = os.path.join(os.path.dirname(__file__), "risk-chart.png")
    fig.tight_layout(rect=[0, 0, 1, 0.94])
    fig.savefig(out, dpi=150)
    print("wrote", out)


if __name__ == "__main__":
    main()
