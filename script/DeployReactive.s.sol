// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script, console } from "forge-std/Script.sol";
import { SentinelReactive } from "../src/SentinelReactive.sol";

/// @title Deploy the reactive contract on Reactive Lasna (chain 5318007).
/// @notice Run with the deployer's key (never stored in this repo):
///   forge script script/DeployReactive.s.sol --rpc-url https://lasna-rpc.rnk.dev \
///     --broadcast --private-key $PRIVATE_KEY
/// Env: RISK_SIGNAL_ADDRESS — RiskSignal on Base Sepolia (from DeployBase).
///      RISK_THRESHOLD — minimum model score (0-100) that triggers protection (default 70).
/// The deployer must hold testnet REACT on Lasna (see DEPLOY.md for the faucet
/// flow). 1 REACT is funded into the contract at deploy; that pays for reactive
/// transactions during the demo.
/// Output: deployments/lasna.json
contract DeployReactive is Script {
    uint256 public constant REACT_FUND = 1 ether; // 1 REACT

    function run() external {
        address riskSignal = vm.envAddress("RISK_SIGNAL_ADDRESS");
        uint256 threshold = vm.envOr("RISK_THRESHOLD", uint256(70));

        vm.startBroadcast();

        SentinelReactive reactive = new SentinelReactive{ value: REACT_FUND }(riskSignal, threshold);

        vm.stopBroadcast();

        console.log("SentinelReactive (Lasna):", address(reactive));
        console.log("RiskSignal (Base Sepolia):", riskSignal);
        console.log("Risk threshold:           ", threshold);
        console.log("REACT funded:             ", REACT_FUND);

        string memory obj = "lasna";
        vm.serializeAddress(obj, "sentinelReactive", address(reactive));
        vm.serializeAddress(obj, "riskSignal", riskSignal);
        string memory json = vm.serializeUint(obj, "riskThreshold", threshold);
        vm.writeJson(json, "./deployments/lasna.json");
    }
}
