# Demo video script — Sentinel (under 3:00)

Record the screen while running `demo/demo.sh`. The script drives the whole
loop live on testnet; the video is the terminal + the explorers + the two
visuals (`architecture.svg`, `risk-chart.png`). No AI video generation is
used (the service is region-blocked on this machine); every frame is a real
on-chain event.

## Setup (before recording)

- Contracts deployed (see `DEPLOY.md`); the demo position is open:
  10 mCOL collateral, 8,000 mUSD debt, health factor 2.0 at $2,000.
- The agent key is the deployer's key (demo only — in production the agent
  has its own key). `demo.sh` re-opens / resets the position if needed.
- Have open: Base Sepolia explorer (Vault + RiskSignal) and the Lasna
  explorer (SentinelReactive).

## Shots

### 0:00–0:20 — The problem
Voiceover: "DeFi liquidations happen in seconds — and a fixed threshold
cannot tell a slow drift from a crash." Show the vault position on the Base
Sepolia explorer: 10 mCOL, 8,000 mUSD debt, health factor 2.0.

### 0:20–0:45 — The system
Show `architecture.svg`. Voiceover: "Sentinel is an AI risk guardian. A
small neural network watches the price and the position. When it says the
risk is high, a reactive contract on Lasna fires a callback that repays part
of the debt — before the liquidation happens." Show `risk-chart.png`: "The
same position, two very different days. The model scores the drift 4.4 and
the crash 90.9. A slow fall and a fast crash to the same price score 11 and
91 — a fixed threshold cannot see that difference."

### 0:45–1:20 — Scenario A: the slow drift (the AI says safe)
Run the drift: price $2,000 → $1,900 in small steps. After each step the
agent prints its score — it stays low (about 4). The agent publishes the low
signal (`--report-all`); on the Lasna explorer the reactive contract emits
`SignalIgnored` and requests **no callback**. Voiceover: "The price fell 5%,
but slowly. The model says the user is safe — and the chain does nothing.
No wasted gas, no wasted reserve."

### 1:20–2:30 — Scenario B: the sharp crash (the AI says act)
Reset the price to $2,000 ("a new day, same position"), then crash it:
$1,900 → $1,800 → $1,700 → $1,600 → $1,500 in five fast steps. The agent
scores **90.9** and publishes the signal. On Lasna the reactive contract
emits `ProtectionTriggered` and requests the callback. Seconds later, on Base
Sepolia, `Vault.protect()` executes: debt 8,000 → 4,000 mUSD, health factor
1.5 → **3.0**. Show the `Protected` event on the explorer.
Voiceover: "Same health factor direction, very different speed. The model
sees the crash coming and the chain protects the position before it
liquidates."

### 2:30–2:55 — The proof (on-chain, verifiable)
Show the four transaction hashes on screen, one per line:
1. Price update tx (Base Sepolia) — the crash.
2. Signal tx (Base Sepolia) — the AI's `publishSignal`, score 91.
3. Reactive tx (Lasna) — `react()` + `ProtectionTriggered`.
4. Callback tx (Base Sepolia) — `Vault.protect()`, `Protected` event.
`demo.sh` prints all four hashes + explorer links at the end; paste them
into `SUBMISSION.md`.

### 2:55–3:00 — Close
"Sentinel — the model decides, the chain acts. Reactive Meets AI."
Repo link on screen.

## After the run

- Copy the four tx hashes from `demo/run.log` into `SUBMISSION.md`.
- If the protection did not fire within ~3 minutes, check: the agent's
  address matches `RiskSignal.agent()`, the reactive contract's
  `callbackTarget` is the Vault, and both contracts are funded (REACT on
  Lasna, native ETH on Base Sepolia for the callback).
