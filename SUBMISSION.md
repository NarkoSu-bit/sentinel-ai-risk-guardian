# Submission — Reactive Omni Buildathon

## Project

- **Name:** Sentinel — an AI risk guardian that protects DeFi positions automatically
- **Track:** Reactive Meets AI
- **Repo:** (public GitHub URL — fill in after pushing)
- **Demo video (< 3 min):** (link — fill in after recording; see `demo/DEMO_SCRIPT.md`)

## Deployed contracts (fill in after deploy)

| Contract | Chain | Address |
|---|---|---|
| PriceFeed | Base Sepolia (84532) | TBD |
| MockERC20 mCOL | Base Sepolia (84532) | TBD |
| MockERC20 mUSD | Base Sepolia (84532) | TBD |
| RiskSignal | Base Sepolia (84532) | TBD |
| SentinelVault | Base Sepolia (84532) | TBD |
| SentinelReactive | Lasna (5318007) | TBD |

## Full-loop transaction hashes (fill in after the demo run)

| Step | Chain | Event | Tx hash |
|---|---|---|---|
| 1. Price crash | Base Sepolia | `PriceUpdated` ($1,500) | TBD |
| 2. AI signal | Base Sepolia | `SignalUpdated` (score 91) | TBD |
| 3. Reactive | Lasna | `ProtectionTriggered` | TBD |
| 4. Callback | Base Sepolia | `Protected` (debt 8,000 → 4,000, HF 1.5 → 3.0) | TBD |

(Scenario A also produces a `SignalIgnored` reactive tx on Lasna — the AI
gating proof. Record its hash here too.)

## Checklist

- [x] Public open-source repo, built during the event
- [x] Contracts: reactive on Lasna, vault/signal on Base Sepolia
- [x] AI is part of the running system (MLP gates every protection)
- [x] Demo script + visuals ready (`demo/`)
- [ ] `forge build` + `forge test` pass (blocked: library install needs user go-ahead)
- [ ] Contracts deployed (needs user's wallet + free faucets)
- [ ] Demo run recorded, tx hashes filled in above
- [ ] Demo video recorded (< 3 min) and linked
- [ ] Submitted on DoraHacks before **Sun 6 Dec 2026 03:00 WIB**

## Judging criteria (self-assessment)

- **Execution:** full loop on-chain — origin event → reactive tx → callback.
  Proven by the four tx hashes above.
- **Integration:** the reactive contract does real work (requests the callback
  that repays debt); the callback contract enforces proxy + sender guards.
- **Usefulness:** liquidations are the most expensive failure in DeFi lending;
  an AI that acts *before* the liquidation, and stays quiet when the user is
  safe, is a real product shape (mock oracle/tokens are the demo simplification).
- **Craft:** readable contracts + tests (incl. full-loop simulation), a
  reproducible model (train from scratch, seed 42), docs, and a shot-by-shot
  demo plan.
