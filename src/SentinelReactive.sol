// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { ISystemContract } from "@reactive/src/interfaces/ISystemContract.sol";
import { IReactive } from "@reactive/src/interfaces/IReactive.sol";
import { AbstractReactive } from "@reactive/src/base/AbstractReactive.sol";

/// @title SentinelReactive — the reactive half of the Sentinel AI liquidation guardian.
/// @notice Lives on Reactive Lasna (chain 5318007). Subscribes to `SignalUpdated`
/// events emitted by the RiskSignal contract on Base Sepolia (chain 84532).
/// When the AI model's risk score for a user meets the threshold, it requests a
/// callback to `SentinelVault.protect()` on Base Sepolia. When the model says the
/// user is safe, it does nothing — the AI, not a fixed threshold, is the trigger.
/// The contract is funded in testnet REACT at deployment (reactive txs are paid
/// by this contract); the callback itself is billed to the Vault on Base Sepolia.
contract SentinelReactive is AbstractReactive {
    uint256 public constant BASE_SEPOLIA_CHAIN_ID = 84532;
    uint64 public constant CALLBACK_GAS_LIMIT = 1_000_000;

    /// @dev keccak256("SignalUpdated(address,address,uint256,uint256)")
    uint256 public constant SIGNAL_TOPIC0 =
        0xf8a8abfb9dcfc9ae671767906e61ae732041324ff72a6b81d16af03b4c7b84c4;

    address public immutable riskSignal;
    address public owner;
    uint256 public riskThreshold;
    address public callbackTarget; // SentinelVault on Base Sepolia

    event ProtectionTriggered(address indexed user, uint256 riskScore, uint256 healthFactor);
    event SignalIgnored(address indexed user, uint256 riskScore);
    event CallbackTargetSet(address indexed target);
    event RiskThresholdSet(uint256 threshold);

    modifier onlyOwner() {
        require(msg.sender == owner, "SentinelReactive: not owner");
        _;
    }

    /// @param riskSignal_ RiskSignal contract on Base Sepolia.
    /// @param riskThreshold_ Minimum model score (0-100) that triggers protection.
    constructor(address riskSignal_, uint256 riskThreshold_) payable {
        require(riskSignal_ != address(0), "SentinelReactive: zero signal");
        riskSignal = riskSignal_;
        riskThreshold = riskThreshold_;
        owner = msg.sender;
        SYSTEM.subscribe(
            BASE_SEPOLIA_CHAIN_ID,
            riskSignal_,
            SIGNAL_TOPIC0,
            REACTIVE_IGNORE,
            REACTIVE_IGNORE,
            REACTIVE_IGNORE
        );
    }

    /// @notice Point the callback at the deployed Vault (owner-only).
    /// @dev The Vault needs this contract's address at construction, so the
    /// recipient is set after the Vault is deployed.
    function setCallbackTarget(address target_) external onlyOwner {
        require(target_ != address(0), "SentinelReactive: zero target");
        callbackTarget = target_;
        emit CallbackTargetSet(target_);
    }

    function setRiskThreshold(uint256 threshold_) external onlyOwner {
        require(threshold_ <= 100, "SentinelReactive: threshold > 100");
        riskThreshold = threshold_;
        emit RiskThresholdSet(threshold_);
    }

    /// @notice Settles outstanding debt from this contract's own balance.
    function coverDebt() external {
        _coverDebt();
    }

    /// @inheritdoc IReactive
    function react(LogRecord memory log_) external override onlySystem {
        if (log_.topic0 != SIGNAL_TOPIC0) return;
        if (log_.opCode != 3) return; // SignalUpdated has 2 indexed params -> LOG3
        if (callbackTarget == address(0)) return;

        (uint256 riskScore, uint256 healthFactor) = abi.decode(log_.data, (uint256, uint256));
        address user = address(uint160(log_.topic2));

        if (riskScore < riskThreshold) {
            // The model says the user is safe: no callback, no spend.
            emit SignalIgnored(user, riskScore);
            return;
        }

        bytes memory payload = abi.encodeWithSignature(
            "protect(address,address)",
            address(0), // replaced by the proxy with this contract's address
            user
        );
        SYSTEM.requestCallbackV_1_0(
            ISystemContract.CallbackConfiguration_V_1_0({
                chainId: BASE_SEPOLIA_CHAIN_ID,
                recipient: callbackTarget,
                gasLimit: CALLBACK_GAS_LIMIT,
                payload: payload
            })
        );
        emit ProtectionTriggered(user, riskScore, healthFactor);
    }
}
