"""Feature engineering for the Sentinel risk model.

Five features, all normalised to roughly [0, 1]:

1. drop_pct     — price drop from the recent window peak (normalised by 50%).
2. velocity     — drop per block (normalised by 5%/block). Fast falls are dangerous.
3. volatility   — std of log returns over the window (normalised by 2%).
4. hf_risk      — how close the health factor is to 1.0 (0 = safe at HF>=1.6).
5. max_drop     — the largest single-block percentage drop in the window
                 (normalised by 5%). A crash has violent single-block moves;
                 a slow drift never does.

The point of the model: a static health factor alone cannot tell a slow drift
from a crash. Two positions can share the same health factor while one is
crashing fast (high velocity/volatility) and the other is drifting. The model
reads the trajectory, not just the snapshot.
"""
import math

WINDOW = 30  # blocks of price history used for the features


def _clip(x, lo=0.0, hi=1.0):
    return max(lo, min(hi, x))


def compute_features(price_history, collateral, debt, ltv_bps=8000):
    """price_history: list of (block_number, price_usd) oldest first.
    collateral: mCOL amount (float, token units). debt: mUSD amount (float).
    Returns a list of 5 floats in [0, 1].
    """
    prices = [float(p) for _, p in price_history]
    if len(prices) < 2:
        return [0.0, 0.0, 0.0, 0.0, 0.0]

    window = prices[-WINDOW:]
    last = window[-1]
    peak = max(window)
    peak_idx = window.index(peak)
    blocks_since_peak = max(1, len(window) - 1 - peak_idx)

    # 1. drop from peak
    drop_pct = (peak - last) / peak if peak > 0 else 0.0
    f_drop = _clip(drop_pct / 0.5)

    # 2. velocity: drop per block since the peak
    velocity = drop_pct / blocks_since_peak
    f_velocity = _clip(velocity / 0.05)

    # 3. volatility: std of log returns over the window
    log_rets = [math.log(window[i + 1] / window[i]) for i in range(len(window) - 1)
                if window[i] > 0 and window[i + 1] > 0]
    if len(log_rets) >= 2:
        mean = sum(log_rets) / len(log_rets)
        var = sum((r - mean) ** 2 for r in log_rets) / (len(log_rets) - 1)
        vol = math.sqrt(var)
    else:
        vol = 0.0
    f_vol = _clip(vol / 0.02)

    # 4. health-factor risk: 0 when HF >= 1.6, 1 when HF <= 1.0
    if debt <= 0:
        f_hf = 0.0
    else:
        value = collateral * last
        hf = (value * ltv_bps / 10000.0) / debt
        f_hf = _clip((1.6 - hf) / 0.6)

    # 5. largest single-block percentage drop in the window
    worst = 0.0
    for i in range(len(window) - 1):
        if window[i] > 0:
            worst = max(worst, (window[i] - window[i + 1]) / window[i])
    f_maxdrop = _clip(worst / 0.05)

    return [f_drop, f_velocity, f_vol, f_hf, f_maxdrop]


def scenario_price_history(kind, start_block=1000, start_price=2000.0):
    """Deterministic price paths for the two demo scenarios.

    "drift": slow -5% drift over 30 blocks, low volatility (the safe case).
    "crash": sharp -25% crash over 5 blocks with high volatility (the danger case).
    Returns a list of (block_number, price) pairs.
    """
    import random

    rng = random.Random(7)
    hist = []
    if kind == "drift":
        # gentle decline: -5% spread over 30 blocks, tiny noise
        for i in range(31):
            p = start_price * (1.0 - 0.05 * i / 30.0) * (1.0 + rng.uniform(-0.001, 0.001))
            hist.append((start_block + i, p))
    elif kind == "crash":
        # flat, then a violent 5-block crash (-25%). The history ends at the
        # crash bottom — that is when the agent evaluates, right as the crash
        # lands, not after a flat tail dilutes the velocity.
        for i in range(21):
            p = start_price * (1.0 + rng.uniform(-0.001, 0.001))
            hist.append((start_block + i, p))
        for i in range(1, 6):
            p = start_price * (1.0 - 0.05 * i) * (1.0 + rng.uniform(-0.01, 0.01))
            hist.append((start_block + 20 + i, p))
    else:
        raise ValueError("unknown scenario: %s" % kind)
    return hist
