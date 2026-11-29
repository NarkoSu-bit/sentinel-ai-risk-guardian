// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script, console } from "forge-std/Script.sol";
import { MockERC20 } from "../src/MockERC20.sol";
import { PriceFeed } from "../src/PriceFeed.sol";
import { RiskSignal } from "../src/RiskSignal.sol";

/// @title Deploy the Base Sepolia side: tokens, price feed, risk signal.
/// @notice Run with the deployer's key (never stored in this repo):
///   forge script script/DeployBase.s.sol --rpc-url https://sepolia.base.org \
///     --broadcast --private-key $PRIVATE_KEY
/// Env: SENTINEL_AGENT_ADDRESS — the off-chain AI agent's address (it will
/// publish risk signals). Defaults to the deployer if unset.
/// Output: deployments/base-sepolia.json
contract DeployBase is Script {
    function run() external {
        address agent = vm.envOr("SENTINEL_AGENT_ADDRESS", msg.sender);

        vm.startBroadcast();

        MockERC20 mCOL = new MockERC20("Mock Collateral", "mCOL", 18);
        MockERC20 mUSD = new MockERC20("Mock USD", "mUSD", 18);
        PriceFeed feed = new PriceFeed(2000e8); // $2,000 starting price
        RiskSignal signal = new RiskSignal(agent);

        vm.stopBroadcast();

        console.log("mCOL:        ", address(mCOL));
        console.log("mUSD:        ", address(mUSD));
        console.log("PriceFeed:   ", address(feed));
        console.log("RiskSignal:  ", address(signal));
        console.log("Agent:       ", agent);

        string memory obj = "base-sepolia";
        vm.serializeAddress(obj, "mCOL", address(mCOL));
        vm.serializeAddress(obj, "mUSD", address(mUSD));
        vm.serializeAddress(obj, "priceFeed", address(feed));
        vm.serializeAddress(obj, "agent", agent);
        string memory json = vm.serializeAddress(obj, "riskSignal", address(signal));
        vm.writeJson(json, "./deployments/base-sepolia.json");
    }
}
