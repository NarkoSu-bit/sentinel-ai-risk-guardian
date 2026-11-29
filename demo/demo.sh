#!/usr/bin/env bash
# Sentinel demo driver — runs the two demo scenarios live on testnet and
# records every transaction hash to demo/run.log.
#
#   PRIVATE_KEY=0x... ./demo/demo.sh
#
# The deployer key is used for everything in the demo (it owns the PriceFeed,
# the tokens, and is the registered AI agent). In production the agent has its
# own key; here one key keeps the demo to a single signer.
# Requires: cast, forge, python3, and the agent venv (agent/.venv).
# Run from the repo root.
set -euo pipefail

BASE_RPC="${BASE_RPC:-https://sepolia.base.org}"
LASNA_RPC="${LASNA_RPC:-https://lasna-rpc.rnk.dev}"
: "${PRIVATE_KEY:?set PRIVATE_KEY to the deployer/agent key (0x...)}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOG="$ROOT/demo/run.log"
mkdir -p "$ROOT/demo"
: > "$LOG"

say() { echo "==> $*" | tee -a "$LOG"; }
tx() { echo "    tx: $1" | tee -a "$LOG"; }

# --- addresses ---------------------------------------------------------------
read -r MCOL MUSD FEED SIGNAL < <(python3 -c "
import json
d = json.load(open('$ROOT/deployments/base-sepolia.json'))
print(d['mCOL'], d['mUSD'], d['priceFeed'], d['riskSignal'])")
read -r REACTIVE < <(python3 -c "
import json
d = json.load(open('$ROOT/deployments/lasna.json'))
print(d['sentinelReactive'])")
read -r VAULT < <(python3 -c "
import json
d = json.load(open('$ROOT/deployments/vault.json'))
print(d['sentinelVault'])")

USER="$(cast wallet address --private-key "$PRIVATE_KEY")"
say "deployer/agent/user: $USER"
say "mCOL $MCOL | mUSD $MUSD | PriceFeed $FEED"
say "RiskSignal $SIGNAL | Vault $VAULT | Reactive (Lasna) $REACTIVE"

AGENT_PY="$ROOT/agent/.venv/bin/python"
[ -x "$AGENT_PY" ] || AGENT_PY="python3"

position() {
    # prints: collateral debt healthFactor reserve
    read -r col debt < <(cast call "$VAULT" "positions(address)(uint256,uint256)" "$USER" \
        --rpc-url "$BASE_RPC" | tr '\n' ' ')
    hf="$(cast call "$VAULT" "healthFactor(address)(uint256)" "$USER" --rpc-url "$BASE_RPC")"
    reserve="$(cast call "$VAULT" "reserve()(uint256)" --rpc-url "$BASE_RPC")"
    echo "$col $debt $hf $reserve"
}

set_price() { # $1 = price in USD (integer), $2 = label
    local wei8=$(( $1 * 100000000 ))
    local out
    out="$(cast send "$FEED" "setPrice(uint256)" "$wei8" \
        --rpc-url "$BASE_RPC" --private-key "$PRIVATE_KEY" --json 2>/dev/null)"
    local hash
    hash="$(echo "$out" | python3 -c "import json,sys; print(json.load(sys.stdin)['transactionHash'])")"
    say "price -> \$$1 ($2)"
    tx "$hash"
}

agent_once() { # extra args...
    SENTINEL_AGENT_KEY="$PRIVATE_KEY" "$AGENT_PY" "$ROOT/agent/sentinel_agent.py" \
        --rpc "$BASE_RPC" --risk-signal "$SIGNAL" --vault "$VAULT" --price-feed "$FEED" \
        --user "$USER" --once "$@" 2>&1 | tee -a "$LOG"
}

# --- position setup / reset ---------------------------------------------------
read -r COL DEBT HF RESERVE < <(position)
say "position: collateral $(python3 -c "print($COL/1e18)") mCOL, debt $(python3 -c "print($DEBT/1e18)") mUSD, HF $(python3 -c "print($HF/1e18)"), reserve $(python3 -c "print($RESERVE/1e18)") mUSD"

if [ "$DEBT" = "0" ]; then
    say "opening the demo position: 10 mCOL collateral, 8,000 mUSD debt"
    cast send "$MCOL" "mint(address,uint256)" "$USER" 100000000000000000000 \
        --rpc-url "$BASE_RPC" --private-key "$PRIVATE_KEY" >/dev/null
    cast send "$MCOL" "approve(address,uint256)" "$VAULT" 100000000000000000000 \
        --rpc-url "$BASE_RPC" --private-key "$PRIVATE_KEY" >/dev/null
    cast send "$VAULT" "depositCollateral(uint256)" 10000000000000000000 \
        --rpc-url "$BASE_RPC" --private-key "$PRIVATE_KEY" >/dev/null
    cast send "$VAULT" "borrow(uint256)" 8000000000000000000000 \
        --rpc-url "$BASE_RPC" --private-key "$PRIVATE_KEY" >/dev/null
elif [ "$DEBT" != "8000000000000000000000" ]; then
    say "resetting a previously protected position (debt was partly repaid)"
    cast send "$MUSD" "approve(address,uint256)" "$VAULT" "$DEBT" \
        --rpc-url "$BASE_RPC" --private-key "$PRIVATE_KEY" >/dev/null
    cast send "$VAULT" "repay(uint256)" "$DEBT" \
        --rpc-url "$BASE_RPC" --private-key "$PRIVATE_KEY" >/dev/null
    # top the reserve back up to 5,000 mUSD
    read -r _ _ _ RESERVE < <(position)
    TOPUP=$(( 5000000000000000000000 - RESERVE ))
    if [ "$TOPUP" -gt 0 ]; then
        cast send "$MUSD" "approve(address,uint256)" "$VAULT" "$TOPUP" \
            --rpc-url "$BASE_RPC" --private-key "$PRIVATE_KEY" >/dev/null
        cast send "$VAULT" "fundReserve(uint256)" "$TOPUP" \
            --rpc-url "$BASE_RPC" --private-key "$PRIVATE_KEY" >/dev/null
    fi
    cast send "$VAULT" "borrow(uint256)" 8000000000000000000000 \
        --rpc-url "$BASE_RPC" --private-key "$PRIVATE_KEY" >/dev/null
fi
read -r _ DEBT HF _ < <(position)
say "ready: debt $(python3 -c "print($DEBT/1e18)") mUSD, HF $(python3 -c "print($HF/1e18)")"

# --- Scenario A: slow drift ---------------------------------------------------
say "SCENARIO A — slow drift: \$2,000 -> \$1,900 in small steps"
for p in 1980 1960 1940 1920 1900; do
    set_price "$p" "drift step"
    agent_once --dry-run | tail -2
done
say "agent publishes the low score (report-all) so the reactive contract can show it ignoring it:"
agent_once --report-all | tail -3
say "Check Lasna: SentinelReactive should emit SignalIgnored and request NO callback."
sleep 5

# --- Scenario B: sharp crash ---------------------------------------------------
say "SCENARIO B — reset to \$2,000 (a new day, same position), then crash to \$1,500"
set_price 2000 "reset"
for p in 1900 1800 1700 1600 1500; do
    set_price "$p" "crash step"
done
say "agent evaluates the crash:"
agent_once | tee -a "$LOG" | tail -5

# --- wait for the protection ---------------------------------------------------
say "waiting for the reactive callback (Lasna -> Base Sepolia)..."
START_BLOCK="$(cast block-number --rpc-url "$BASE_RPC")"
for i in $(seq 1 18); do
    sleep 10
    read -r _ DEBT HF _ < <(position)
    say "  +$(( i * 10 ))s: debt $(python3 -c "print($DEBT/1e18)") mUSD, HF $(python3 -c "print($HF/1e18)")"
    if [ "$DEBT" = "4000000000000000000000" ]; then
        break
    fi
done

read -r _ DEBT HF _ < <(position)
if [ "$DEBT" = "4000000000000000000000" ]; then
    say "PROTECTED: debt 8,000 -> 4,000 mUSD, health factor -> $(python3 -c "print($HF/1e18)")"
else
    say "WARNING: protection did not fire within 3 minutes. Check the Lasna explorer for the reactive tx and the agent's address on RiskSignal."
fi

# --- proof ---------------------------------------------------------------------
say "callback tx (Protected event on Base Sepolia):"
cast logs --from-block "$START_BLOCK" --address "$VAULT" \
    "Protected(address,uint256,uint256)" --rpc-url "$BASE_RPC" 2>/dev/null | tee -a "$LOG" || true

say "explorers:"
echo "  Vault:      https://sepolia.basescan.org/address/$VAULT" | tee -a "$LOG"
echo "  RiskSignal: https://sepolia.basescan.org/address/$SIGNAL" | tee -a "$LOG"
echo "  Reactive:   https://lasna.reactscan.net/address/$REACTIVE" | tee -a "$LOG"
say "full log: $LOG — copy the four tx hashes into SUBMISSION.md"
