// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script, console } from "forge-std/Script.sol";
import { MockERC20 } from "../src/MockERC20.sol";
import { SentinelVault } from "../src/SentinelVault.sol";
import { IPayable } from "@reactive/src/interfaces/IPayable.sol";

/// @title Deploy the Vault on Base Sepolia and fund it.
/// @notice Run with the deployer's key (never stored in this repo):
///   forge script script/DeployVault.s.sol --rpc-url https://sepolia.base.org \
///     --broadcast --private-key $PRIVATE_KEY
/// Env: REACTIVE_ADDRESS — SentinelReactive on Lasna (from DeployReactive).
///      MCOL_ADDRESS, MUSD_ADDRESS, PRICE_FEED_ADDRESS — from DeployBase.
/// Base Sepolia callback proxy: 0x476F44b11F5C942c58f4c8E3d0300E5710743585.
/// After this, wire the reactive contract to the vault (see DEPLOY.md):
///   cast send --rpc-url https://lasna-rpc.rnk.dev --private-key $PRIVATE_KEY \
///     $REACTIVE "setCallbackTarget(address)" $VAULT
/// Output: deployments/vault.json
contract DeployVault is Script {
    address public constant BASE_SEPOLIA_PROXY = 0x476F44b11F5C942c58f4c8E3d0300E5710743585;

    function run() external {
        address reactive = vm.envAddress("REACTIVE_ADDRESS");
        address mCOL = vm.envAddress("MCOL_ADDRESS");
        address mUSD = vm.envAddress("MUSD_ADDRESS");
        address priceFeed = vm.envAddress("PRICE_FEED_ADDRESS");

        vm.startBroadcast();

        SentinelVault vault = new SentinelVault(
            IPayable(payable(BASE_SEPOLIA_PROXY)),
            reactive,
            mCOL,
            mUSD,
            priceFeed
        );

        // Lending pool: mUSD the vault lends out.
        MockERC20(mUSD).mint(address(vault), 1_000_000 ether);
        // Protection reserve: mUSD the vault uses to repay debt on protect().
        MockERC20(mUSD).mint(msg.sender, 100_000 ether);
        MockERC20(mUSD).approve(address(vault), type(uint256).max);
        vault.fundReserve(5_000 ether);

        vm.stopBroadcast();

        console.log("SentinelVault (Base Sepolia):", address(vault));
        console.log("Callback proxy:              ", BASE_SEPOLIA_PROXY);
        console.log("Callback sender (reactive):  ", reactive);
        console.log("Reserve funded:              5000 mUSD");

        string memory obj = "vault";
        vm.serializeAddress(obj, "sentinelVault", address(vault));
        string memory json = vm.serializeAddress(obj, "reactive", reactive);
        vm.writeJson(json, "./deployments/vault.json");
    }
}
