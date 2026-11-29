// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Test } from "forge-std/Test.sol";
import { MockSystem } from "./MockSystem.sol";
import { MockERC20 } from "../src/MockERC20.sol";
import { PriceFeed } from "../src/PriceFeed.sol";
import { RiskSignal } from "../src/RiskSignal.sol";
import { SentinelVault } from "../src/SentinelVault.sol";
import { SentinelReactive } from "../src/SentinelReactive.sol";
import { IReactive } from "@reactive/src/interfaces/IReactive.sol";
import { IPayable } from "@reactive/src/interfaces/IPayable.sol";

/// @title Full-loop simulation: PriceFeed -> AI signal -> reactive -> callback -> protect.
/// @notice Runs entirely locally (no Lasna, no Base Sepolia): the system contract
/// is mocked and etched at the real SYSTEM address, the reactive `react()` is
/// invoked as the system would, and the callback is simulated by pranking the
/// Base Sepolia callback proxy. Proves the wiring end to end before any testnet
/// deployment.
contract LoopTest is Test {
    address public constant SYSTEM_ADDR = 0x8888888888888888888888888888888888888888;
    address public constant PROXY = 0x476F44b11F5C942c58f4c8E3d0300E5710743585;
    address public constant USER = address(0xBEEF);

    MockERC20 public mCOL;
    MockERC20 public mUSD;
    PriceFeed public feed;
    RiskSignal public signal;
    SentinelReactive public reactive;
    SentinelVault public vault;
    // Cached in setUp: _signalLog() must NOT call the contract (an external
    // call would consume a pending vm.prank/vm.expectRevert cheatcode).
    uint256 internal signalTopic0;

    function setUp() public {
        MockSystem mock = new MockSystem();
        vm.etch(SYSTEM_ADDR, address(mock).code);

        mCOL = new MockERC20("Mock Collateral", "mCOL", 18);
        mUSD = new MockERC20("Mock USD", "mUSD", 18);
        feed = new PriceFeed(2000e8);
        signal = new RiskSignal(address(this)); // this test contract plays the AI agent
        reactive = new SentinelReactive(address(signal), 70);
        vault = new SentinelVault(
            IPayable(payable(PROXY)),
            address(reactive),
            address(mCOL),
            address(mUSD),
            address(feed)
        );
        reactive.setCallbackTarget(address(vault));
        signalTopic0 = reactive.SIGNAL_TOPIC0();

        mUSD.mint(address(vault), 1_000_000 ether);
        mCOL.mint(USER, 100 ether);
        mUSD.mint(address(this), 100_000 ether);
        mUSD.approve(address(vault), type(uint256).max);
        vault.fundReserve(5000 ether);

        // Open the demo position: 10 mCOL ($20,000) collateral, 8,000 mUSD debt. HF = 2.0.
        vm.startPrank(USER);
        mCOL.approve(address(vault), type(uint256).max);
        vault.depositCollateral(10 ether);
        vault.borrow(8000 ether);
        vm.stopPrank();
    }

    function _signalLog(uint256 riskScore, uint256 healthFactor) internal view returns (IReactive.LogRecord memory) {
        return IReactive.LogRecord({
            chainId: 84532,
            contractAddress: address(signal),
            topic0: signalTopic0,
            topic1: uint256(uint160(address(this))),
            topic2: uint256(uint160(USER)),
            topic3: 0,
            data: abi.encode(riskScore, healthFactor),
            blockNumber: 1,
            opCode: 3,
            blockHash: 0,
            txHash: 0,
            logIndex: 0
        });
    }

    /// @notice Scenario A: a slow drift. The model scores the risk low (22),
    /// the reactive contract sees the signal and correctly does nothing.
    function testSlowDriftNoProtection() public {
        feed.setPrice(1900e8); // -5% drift
        uint256 hf = vault.healthFactor(USER);
        assertEq(hf, 1.9e18);

        signal.publishSignal(USER, 22, hf);

        vm.prank(SYSTEM_ADDR);
        reactive.react(_signalLog(22, hf));

        assertEq(MockSystem(SYSTEM_ADDR).callbackRequestCount(), 0);
        (, uint256 debt) = vault.positions(USER);
        assertEq(debt, 8000 ether);
    }

    /// @notice Scenario B: a sharp crash. The model scores the risk high (91),
    /// the reactive contract requests the callback, and `protect()` repays half
    /// the debt from the reserve — health factor 1.5 -> 3.0.
    function testSharpCrashTriggersProtection() public {
        feed.setPrice(1500e8); // -25% crash
        uint256 hf = vault.healthFactor(USER);
        assertEq(hf, 1.5e18);

        signal.publishSignal(USER, 91, hf);

        vm.prank(SYSTEM_ADDR);
        reactive.react(_signalLog(91, hf));

        MockSystem sys = MockSystem(SYSTEM_ADDR);
        assertEq(sys.callbackRequestCount(), 1);
        (uint256 chainId, address recipient, uint64 gasLimit, ) = sys.callbackRequests(0);
        assertEq(chainId, 84532);
        assertEq(recipient, address(vault));
        assertEq(gasLimit, 1_000_000);

        // Simulate the callback arriving on Base Sepolia via the proxy.
        vm.prank(PROXY);
        vault.protect(address(reactive), USER);

        (, uint256 debt) = vault.positions(USER);
        assertEq(debt, 4000 ether);
        assertEq(vault.reserve(), 1000 ether);
        assertEq(vault.healthFactor(USER), 3e18);
    }
}
