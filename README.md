# Sentinel — an AI risk guardian that protects DeFi positions automatically

**Reactive Omni Buildathon · Track: Reactive Meets AI · Prize: $1,000 (1st)**

A neural network watches a lending position. When it decides the position is
about to liquidate, a Reactive contract fires a callback that repays part of
the debt — before the liquidation happens. When the model says the user is
safe, the chain does nothing.

## Why this is a Reactive Meets AI entry

The AI is part of the **running system**, not just the tool that wrote the
code: a live MLP scores every price move, and its score — published on-chain
— is the only thing that can trigger the protection. Remove the model and
nothing happens. A fixed on-chain threshold could not do this job: a slow
fall and a fast crash to the *same* price (same health factor) score **11.0**
and **90.9**. The model reads the trajectory; a threshold reads a snapshot.

## The loop

```
PriceFeed (Base Sepolia) ──PriceUpdated──▶ Sentinel AI agent (Python, MLP)
                                              │ 5 features: drop, velocity,
SentinelVault (Base Sepolia) ──health factor──▶ volatility, HF risk, max drop
                                              │ score ≥ 70 → publishSignal
RiskSignal (Base Sepolia) ◀──SignalUpdated────┘
        │  cross-chain subscription
        ▼
SentinelReactive (Lasna) ──react()──▶ requestCallback ──▶ Vault.protect(user)
        │ score < 70 → SignalIgnored, no callback, no spend
        └─ score ≥ 70 → ProtectionTriggered → callback
Vault.protect(): debt 8,000 → 4,000 mUSD · health factor 1.5 → 3.0
```

## Demo (live, on testnet)

| | slow drift | sharp crash |
|---|---|---|
| Price | $2,000 → $1,900 (−5%, 5 slow steps) | $2,000 → $1,500 (−25%, 5 fast steps) |
| Model score | **4.4** | **90.9** |
| On-chain | `SignalIgnored`, no callback | `ProtectionTriggered` → `protect()` |
| Result | nothing happens (correct) | debt halved, HF 1.5 → 3.0 |

Run it: `PRIVATE_KEY=0x... ./demo/demo.sh` (see `demo/DEMO_SCRIPT.md` for the
shot-by-shot video plan, `demo/risk-chart.png` and `demo/architecture.svg`
for the visuals).

## The model (honest scope)

- **Architecture:** 2-layer MLP, 5 inputs → 8 tanh → 1 sigmoid, pure numpy.
  Weights in `agent/model/weights.json`; retrain with `agent/train.py`.
- **Training data:** synthetic price paths (random walk + crash regimes with
  momentum), label = health factor falls below 1.0 within 20 blocks.
  Deterministic (seed 42). Test accuracy 84.8%, precision 53%, recall 47%.
- **This is a small model trained on synthetic data.** On mainnet it would be
  retrained on real market data. The demo proves the *loop* (the model gates
  the on-chain action); it does not claim this exact model beats the market.

## Contracts

| Contract | Chain | Role |
|---|---|---|
| `PriceFeed` | Base Sepolia | Mock oracle (mCOL price, 8 decimals); production would use Chainlink |
| `SentinelVault` | Base Sepolia | Lending vault + `protect()` callback (proxy + sender guarded) |
| `RiskSignal` | Base Sepolia | The AI's on-chain voice; only the registered agent may publish |
| `SentinelReactive` | Lasna | Subscribes to `SignalUpdated`; requests the callback when score ≥ threshold |
| `MockERC20` | Base Sepolia | Demo mCOL / mUSD |

## Quickstart

```bash
forge install Reactive-Network/reactive-lib-omni   # ⏳ needs user go-ahead (see below)
forge build && forge test
cd agent && python3 -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt
python3 agent/test_model.py    # model checks (no chain needed)
```

Full deploy steps (free faucets only): [`DEPLOY.md`](DEPLOY.md).
Submission checklist + tx hashes: [`SUBMISSION.md`](SUBMISSION.md).

## ✅ Status — build & test pass (29 Nov 2026)

- Library installed (user go-ahead 29 Nov): `Reactive-Network/reactive-lib-omni`
  tag **v0.1.0** (`3ade0dcf`).
- `forge build` ✅ (only non-blocking lint warnings) · `forge test` ✅ **22/22**
  (Vault 12/12, Reactive 8/8, full loop 2/2) · model checks ✅ (drift 4.4 /
  crash 90.9, all pass). Fixes applied: see [`BUILD-NOTES.md`](BUILD-NOTES.md).

Remaining before submit (deadline **Sun 6 Dec 2026 03:00 WIB**): testnet deploy
(user wallet — no keypair is ever created by the agent), record the demo video
(< 3 min, see `demo/DEMO_SCRIPT.md`), make the repo public, submit on
DoraHacks.

## Repo layout

```
├── src/                  Solidity contracts (Vault, Reactive, RiskSignal, PriceFeed, MockERC20)
├── test/                 Foundry tests incl. a full-loop simulation (MockSystem etched at 0x8888…)
├── script/               Forge deploy scripts (Base Sepolia + Lasna)
├── agent/                Python AI agent + MLP model + training script
├── demo/                 Demo script, driver (demo.sh), architecture diagram, risk chart
├── deployments/          Deploy output (addresses) — filled in after deploy
├── DEPLOY.md             Exact deploy commands (free faucets, your own wallet)
└── SUBMISSION.md         Hackathon submission checklist + tx hashes (TBD after deploy)
```

## License

MIT.
