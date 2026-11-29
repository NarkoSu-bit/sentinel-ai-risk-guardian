# Deploy guide — Sentinel (all testnet, all free)

No private key is created or stored anywhere in this repo. Every deploy step
below is run with **your own wallet** (`--private-key` on the command line,
or a Foundry keystore). The deployer is also the demo user and the demo AI
agent — one signer keeps the demo simple; in production the agent has its own
key.

## 0. Prerequisites

```bash
# Foundry (forge, cast)
curl -L https://foundry.paradigm.xyz | bash && foundryup
export PATH="$HOME/.foundry/bin:$PATH"

# Python agent
cd agent && python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
```

## 1. Free testnet funds

**Base Sepolia ETH** (gas on Base Sepolia) — free faucets, ~0.5 ETH/day each:
- Chainlink faucet, Alchemy faucet, Chainstack faucet (search "Base Sepolia faucet").

**Testnet REACT** (funds the reactive contract on Lasna) — send Base Sepolia
ETH to the Reactive faucet contract:

```
Base Sepolia faucet: 0x2afaFD298b23b62760711756088F75B7409f5967
```

- Send **0.01 ETH** → ~1 REACT on Lasna (rate: 5 ETH → 500 REACT).
- **Never send more than 5 ETH in one transaction — the excess is lost.**
- Check the balance: `cast balance <your-address> --rpc-url https://lasna-rpc.rnk.dev`

## 2. Install the Reactive library

> ⏳ **Needs the user's go-ahead first** (see README — an execution-risk flag
> was raised on the dependency install; the build is otherwise complete).

```bash
forge install Reactive-Network/reactive-lib-omni
forge build
forge test
```

## 3. Deploy — Base Sepolia

```bash
export PRIVATE_KEY=0x...          # your own key, never committed
export SENTINEL_AGENT_ADDRESS=<your-address>   # the AI agent (defaults to deployer)

forge script script/DeployBase.s.sol --rpc-url https://sepolia.base.org \
  --broadcast --private-key $PRIVATE_KEY
# writes deployments/base-sepolia.json (mCOL, mUSD, PriceFeed, RiskSignal)
```

## 4. Deploy — Lasna (reactive contract)

```bash
export RISK_SIGNAL_ADDRESS=<from step 3>
export RISK_THRESHOLD=70           # optional, default 70

forge script script/DeployReactive.s.sol --rpc-url https://lasna-rpc.rnk.dev \
  --broadcast --private-key $PRIVATE_KEY
# writes deployments/lasna.json (SentinelReactive, funded with 1 REACT)
```

## 5. Deploy — Vault (Base Sepolia) + wire up

```bash
export REACTIVE_ADDRESS=<from step 4>
export MCOL_ADDRESS=<from step 3>
export MUSD_ADDRESS=<from step 3>
export PRICE_FEED_ADDRESS=<from step 3>

forge script script/DeployVault.s.sol --rpc-url https://sepolia.base.org \
  --broadcast --private-key $PRIVATE_KEY
# writes deployments/vault.json; also mints the lending pool + 5,000 mUSD reserve

# Point the reactive contract at the Vault (Lasna, owner-only):
export VAULT=<from deployments/vault.json>
cast send --rpc-url https://lasna-rpc.rnk.dev --private-key $PRIVATE_KEY \
  $REACTIVE_ADDRESS "setCallbackTarget(address)" $VAULT
```

## 6. Run the demo

```bash
PRIVATE_KEY=0x... ./demo/demo.sh
# drives both scenarios live, prints all tx hashes to demo/run.log
```

To run the agent as a daemon instead of one-shot:

```bash
export SENTINEL_AGENT_KEY=0x...   # the registered agent key
python3 agent/sentinel_agent.py --risk-signal $SIGNAL --vault $VAULT \
  --price-feed $FEED --user $USER --threshold 70
```

## 7. Verify the loop on-chain

- **Price tx** (Base Sepolia): `PriceUpdated` on the PriceFeed.
- **Signal tx** (Base Sepolia): `SignalUpdated` on RiskSignal (score 91).
- **Reactive tx** (Lasna): `ProtectionTriggered` on SentinelReactive —
  https://lasna.reactscan.net/address/$REACTIVE_ADDRESS
- **Callback tx** (Base Sepolia): `Protected` on the Vault — debt 8,000 → 4,000,
  health factor 1.5 → 3.0.

Copy the four hashes into `SUBMISSION.md`.

## Reference

| | |
|---|---|
| Lasna testnet | chain 5318007, RPC https://lasna-rpc.rnk.dev, explorer https://lasna.reactscan.net |
| Base Sepolia | chain 84532, RPC https://sepolia.base.org, explorer https://sepolia.basescan.org |
| Base Sepolia callback proxy | `0x476F44b11F5C942c58f4c8E3d0300E5710743585` |
| REACT faucet (Base Sepolia) | `0x2afaFD298b23b62760711756088F75B7409f5967` |
| System contract (Lasna) | `0x8888888888888888888888888888888888888888` |
