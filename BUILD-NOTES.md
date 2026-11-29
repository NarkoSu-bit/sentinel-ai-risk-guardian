# Build notes — 29 Nov 2026 (after user go-ahead for the Reactive library)

Go-ahead (verbatim user answer): "Aku izinkan" — to the question of installing
and building with the official Reactive Network library
(`Reactive-Network/reactive-lib-omni`) for the "Sentinel" entry. This covered
`forge install`, `forge build`, and `forge test`. No deploy, no submit, no
wallet, no KYC, no payment was done.

## Library

- `forge install Reactive-Network/reactive-lib-omni` → tag **v0.1.0**
  (`3ade0dcf1d27e67e5783ef807e73a1b9e0c0cce8`), incl. its `forge-std` submodule.
- Forge 1.10.1, solc 0.8.29, optimizer on (200 runs).

## Fixes applied (all verified by `forge build` + `forge test` 22/22)

1. **Remapping doubled `src/`** — `remappings.txt` was
   `@reactive/=lib/reactive-lib-omni/src/`, but the code imports
   `@reactive/src/interfaces/...`. The library layout is
   `lib/reactive-lib-omni/src/{base,interfaces}`. Fixed to
   `@reactive/=lib/reactive-lib-omni/`.
2. **`LogRecord` fields are `uint256`, not `bytes32`** — in the real library
   (`IReactive.sol`), `topic0–3`, `blockHash`, `txHash` are all `uint256`.
   Fixed `_signalLog()` in `test/SentinelReactive.t.sol` and `test/Loop.t.sol`:
   `bytes32(uint256(uint160(X)))` → `uint256(uint160(X))`, `bytes32(0)` → `0`
   (10 occurrences).
3. **`IPayable` needs a payable address** — `IPayable(PROXY)` /
   `IPayable(BASE_SEPOLIA_PROXY)` → `IPayable(payable(...))` in
   `test/Vault.t.sol`, `test/Loop.t.sol`, `script/DeployVault.s.sol`
   (3 occurrences).
4. **Prank/eat-by-helper (the subtle one)** — 6 tests failed with
   `NotAuthorized(test-contract, 0x8888…)` and 1 with "next call did not
   revert as expected". Root cause: `_signalLog()` called
   `reactive.SIGNAL_TOPIC0()` — an *external* call that consumed the pending
   `vm.prank` / `vm.expectRevert` cheatcode, so `react()` was called by the
   test contract instead of the mocked system. Fix: cache `SIGNAL_TOPIC0` in a
   state variable in `setUp()` in both test contracts; `_signalLog()` now
   reads the cached value and makes no external call.
5. **Low-score test missing setup** — `testReactIgnoresLowScore` failed with
   "log != expected log": `react()` returns early while `callbackTarget` is
   `address(0)`, before emitting `SignalIgnored`. That early return is
   deliberate contract behaviour (confirmed by
   `testReactNoCallbackWhenTargetUnset`). Fix: the test now calls
   `reactive.setCallbackTarget(VAULT)` first, like the other react tests.

## Results

- `forge build`: ✅ exit 0. Only non-blocking lint warnings
  (`reentrancy-events` ×6, `missing-zero-check` ×2, `divide-before-multiply`,
  `unsafe-typecast`) — left as-is; none blocks compilation or tests.
- `forge test`: ✅ **22/22** — VaultTest 12/12, SentinelReactiveTest 8/8,
  LoopTest 2/2 (slow drift: no callback, debt stays 8,000; sharp crash:
  callback → `protect()`, debt 8,000 → 4,000, HF 1.5 → 3.0).
- `agent/test_model.py`: ✅ all model checks passed (drift 4.4 < 50, crash
  90.9 > 70, slow fall to $1,500: 11.0 < 70 and < crash).

## Still to do (needs the user / parent — NOT done here)

1. Testnet deploy with the user's wallet (Base Sepolia + Lasna, free faucets
   only) → fill addresses + tx hashes into `SUBMISSION.md`.
2. Record the demo video (< 3 min) per `demo/DEMO_SCRIPT.md` + `demo.sh`.
3. Make the repo public and submit on DoraHacks before **Sun 6 Dec 2026
   03:00 WIB**.
