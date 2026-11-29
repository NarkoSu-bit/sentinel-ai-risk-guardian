# Sentinel agent (off-chain AI)

The AI half of Sentinel: a small neural network that watches the vault and the
price feed on Base Sepolia and publishes a liquidation-risk score on-chain.
The reactive contract on Lasna subscribes to that score — the model, not a
fixed threshold, decides whether protection fires.

## Model

- **Architecture:** 2-layer MLP, 5 inputs → 8 tanh → 1 sigmoid, pure numpy.
  Weights in `model/weights.json`.
- **Features (all normalised to [0, 1]):** price drop from the recent peak,
  drop velocity (per block), rolling volatility, health-factor risk, and the
  largest single-block drop.
- **Training:** `train.py` — synthetic price paths (random walk + crash regimes
  with momentum), label = health factor falls below 1.0 within 20 blocks.
  Deterministic (seed 42). Test accuracy 84.8%, precision 53%, recall 47% —
  a small model on synthetic data, reported honestly.
- **Demo separation:** slow drift scores **4.4**, sharp crash scores **90.9**
  (threshold 70). A slow fall and a fast crash to the *same* price ($1,500,
  same health factor 1.5) score very differently — that is the point: a fixed
  on-chain threshold cannot tell them apart, the model can.

Honest scope: the model is trained on synthetic data. On mainnet it would be
retrained on real market data. The demo proves the *loop* (the model gates the
on-chain action); it does not claim this exact model beats the market.

## Setup

```bash
cd agent
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
```

## Run

```bash
# Evaluate once, print the score, publish nothing:
python3 sentinel_agent.py --risk-signal 0x... --vault 0x... --price-feed 0x... \
  --user 0x... --once --dry-run

# Run live (publishes when risk >= 70). The agent key comes from the
# environment and is never stored in this repo:
export SENTINEL_AGENT_KEY=0x...
python3 sentinel_agent.py --risk-signal 0x... --vault 0x... --price-feed 0x... \
  --user 0x... --threshold 70
```

The agent's address (derived from the key) must match the address registered
on `RiskSignal` at deploy time (`SENTINEL_AGENT_ADDRESS` in `DeployBase`).

## Tests

```bash
python3 test_model.py   # determinism + demo scenarios + AI-vs-rules check
python3 train.py        # retrain from scratch (rewrites model/weights.json)
```
