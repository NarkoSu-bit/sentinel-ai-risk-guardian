// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title RiskSignal — the AI agent's on-chain voice.
/// @notice The off-chain Sentinel agent (a small neural network) publishes a
/// liquidation-risk score here. The reactive contract subscribes to
/// `SignalUpdated` and only acts when the model says the risk is high.
/// Only the registered agent address may publish, so a signal always comes
/// from the model — never from a bystander.
/// @dev Event topic0 = keccak256("SignalUpdated(address,address,uint256,uint256)")
///     = 0xf8a8abfb9dcfc9ae671767906e61ae732041324ff72a6b81d16af03b4c7b84c4
contract RiskSignal {
    address public owner;
    address public agent;

    struct Signal {
        uint256 riskScore; // 0-100
        uint256 healthFactor; // 1e18 scale
        uint256 timestamp;
    }

    mapping(address => Signal) public latestSignal;

    event SignalUpdated(
        address indexed agent,
        address indexed user,
        uint256 riskScore,
        uint256 healthFactor,
        uint256 timestamp
    );
    event AgentSet(address indexed agent);

    modifier onlyOwner() {
        require(msg.sender == owner, "RiskSignal: not owner");
        _;
    }

    modifier onlyAgent() {
        require(msg.sender == agent, "RiskSignal: not agent");
        _;
    }

    constructor(address agent_) {
        owner = msg.sender;
        agent = agent_;
    }

    function setAgent(address agent_) external onlyOwner {
        agent = agent_;
        emit AgentSet(agent_);
    }

    /// @notice Publish a fresh risk assessment for `user`.
    /// @dev Called by the AI agent only. `riskScore` is 0-100.
    function publishSignal(address user, uint256 riskScore, uint256 healthFactor) external onlyAgent {
        require(user != address(0), "RiskSignal: zero user");
        require(riskScore <= 100, "RiskSignal: score > 100");
        latestSignal[user] = Signal({
            riskScore: riskScore,
            healthFactor: healthFactor,
            timestamp: block.timestamp
        });
        emit SignalUpdated(msg.sender, user, riskScore, healthFactor, block.timestamp);
    }
}
