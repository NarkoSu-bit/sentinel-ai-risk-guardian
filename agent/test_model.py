"""Checks for the Sentinel risk model (no chain needed).

1. Determinism: same input -> same score.
2. Demo scenarios: slow drift scores low, sharp crash scores high.
3. AI-vs-rules: a slow fall and a fast crash to the SAME final price (same
   health factor) must score differently — the model reads the trajectory,
   a fixed threshold cannot.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from features import compute_features, scenario_price_history  # noqa: E402
from model import RiskModel  # noqa: E402

COLLATERAL = 10.0  # mCOL
DEBT = 8000.0      # mUSD — the demo position


def main():
    model = RiskModel()

    # 1. determinism
    feats = compute_features(scenario_price_history("crash"), COLLATERAL, DEBT)
    assert model.predict(feats) == model.predict(feats)
    print("determinism: OK")

    # 2. demo scenarios
    drift = model.predict(compute_features(scenario_price_history("drift"), COLLATERAL, DEBT))
    crash = model.predict(compute_features(scenario_price_history("crash"), COLLATERAL, DEBT))
    print("drift score: %.1f (must be < 50)" % drift)
    print("crash score: %.1f (must be > 70)" % crash)
    assert drift < 50, "drift scored too high: %.1f" % drift
    assert crash > 70, "crash scored too low: %.1f" % crash

    # 3. AI-vs-rules: same final price ($1,500, HF 1.5), different speed
    slow = [(1000 + i, 2000.0 * (1.0 - 0.25 * i / 30.0)) for i in range(31)]
    slow_score = model.predict(compute_features(slow, COLLATERAL, DEBT))
    print("slow fall to $1,500: %.1f (must be < 70 and < crash %.1f)" % (slow_score, crash))
    assert slow_score < 70, "slow fall should not trigger protection: %.1f" % slow_score
    assert slow_score < crash, "fast crash must score higher than a slow fall to the same price"

    print("OK: all model checks passed.")


if __name__ == "__main__":
    main()
