// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { IPayable } from "@reactive/src/interfaces/IPayable.sol";
import { AbstractCallback } from "@reactive/src/base/AbstractCallback.sol";
import { MockERC20 } from "./MockERC20.sol";
import { PriceFeed } from "./PriceFeed.sol";

/// @title SentinelVault — a minimal lending vault protected by an AI-driven reactive loop.
/// @notice Users deposit mCOL collateral and borrow mUSD. A protection reserve
/// (mUSD, funded by the owner) lets the vault repay part of a user's debt when
/// the Sentinel reactive contract triggers `protect()` via a Reactive callback.
/// The vault itself never decides — the AI model's risk score is the only trigger.
/// Destination chain: Base Sepolia. Callback proxy:
/// 0x476F44b11F5C942c58f4c8E3d0300E5710743585.
contract SentinelVault is AbstractCallback {
    uint256 public constant LTV_BPS = 8000; // 80%
    uint256 public constant BPS_DENOMINATOR = 10000;
    uint256 public constant MIN_HF = 1.2e18; // borrow/withdraw blocked below this health factor
    uint256 public constant PROTECT_FRACTION_BPS = 5000; // protect() repays up to 50% of debt

    MockERC20 public immutable collateralToken; // mCOL
    MockERC20 public immutable debtToken; // mUSD
    PriceFeed public immutable priceFeed;

    uint256 public reserve; // mUSD earmarked for protection

    struct Position {
        uint256 collateral;
        uint256 debt;
    }

    mapping(address => Position) public positions;

    event Deposited(address indexed user, uint256 amount);
    event Borrowed(address indexed user, uint256 amount);
    event Repaid(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event ReserveFunded(address indexed from, uint256 amount);
    event Protected(address indexed user, uint256 debtRepaid, uint256 newHealthFactor);

    error NothingToProtect();
    error InsufficientReserve();

    constructor(
        IPayable callbackProxy_,
        address callbackSender_,
        address collateralToken_,
        address debtToken_,
        address priceFeed_
    ) payable AbstractCallback(callbackProxy_, callbackSender_) {
        collateralToken = MockERC20(collateralToken_);
        debtToken = MockERC20(debtToken_);
        priceFeed = PriceFeed(priceFeed_);
    }

    // ------------------------------------------------------------------ users

    function depositCollateral(uint256 amount) external {
        require(amount > 0, "Vault: zero amount");
        require(collateralToken.transferFrom(msg.sender, address(this), amount), "Vault: transfer failed");
        positions[msg.sender].collateral += amount;
        emit Deposited(msg.sender, amount);
    }

    function borrow(uint256 amount) external {
        require(amount > 0, "Vault: zero amount");
        Position storage p = positions[msg.sender];
        uint256 newDebt = p.debt + amount;
        require(healthFactor(p.collateral, newDebt) >= MIN_HF, "Vault: health factor too low");
        p.debt = newDebt;
        require(debtToken.transfer(msg.sender, amount), "Vault: transfer failed");
        emit Borrowed(msg.sender, amount);
    }

    function repay(uint256 amount) external {
        Position storage p = positions[msg.sender];
        require(p.debt > 0, "Vault: no debt");
        uint256 amount_ = amount > p.debt ? p.debt : amount;
        require(debtToken.transferFrom(msg.sender, address(this), amount_), "Vault: transfer failed");
        p.debt -= amount_;
        emit Repaid(msg.sender, amount_);
    }

    function withdrawCollateral(uint256 amount) external {
        Position storage p = positions[msg.sender];
        require(amount > 0 && amount <= p.collateral, "Vault: bad amount");
        uint256 newCollateral = p.collateral - amount;
        require(healthFactor(newCollateral, p.debt) >= MIN_HF, "Vault: health factor too low");
        p.collateral = newCollateral;
        require(collateralToken.transfer(msg.sender, amount), "Vault: transfer failed");
        emit Withdrawn(msg.sender, amount);
    }

    /// @notice Fund the protection reserve with mUSD (anyone may contribute).
    function fundReserve(uint256 amount) external {
        require(amount > 0, "Vault: zero amount");
        require(debtToken.transferFrom(msg.sender, address(this), amount), "Vault: transfer failed");
        reserve += amount;
        emit ReserveFunded(msg.sender, amount);
    }

    // ------------------------------------------------------------ risk & protect

    /// @notice Health factor, 1e18 scale. type(uint256).max when debt is zero.
    function healthFactor(address user) external view returns (uint256) {
        Position storage p = positions[user];
        return healthFactor(p.collateral, p.debt);
    }

    function healthFactor(uint256 collateral, uint256 debt) public view returns (uint256) {
        if (debt == 0) return type(uint256).max;
        // collateral value in USD (1e18 scale): collateral (1e18) * price (1e8) / 1e8
        uint256 value = (collateral * priceFeed.getPrice()) / 1e8;
        // HF = value * LTV / debt, on a 1e18 scale
        return (value * LTV_BPS * 1e18) / (BPS_DENOMINATOR * debt);
    }

    /// @notice Repay part of `user_`'s debt from the protection reserve.
    /// @dev Called ONLY via a Reactive callback: the proxy injects the reactive
    /// contract's address as `reactive_`, and both guards must pass. The AI
    /// model's risk score (not a fixed on-chain threshold) is what triggers this.
    function protect(address reactive_, address user_)
        external
        onlyServiceProvider
        onlyCallbackSender(reactive_)
    {
        Position storage p = positions[user_];
        if (p.debt == 0) revert NothingToProtect();
        uint256 repayAmount = (p.debt * PROTECT_FRACTION_BPS) / BPS_DENOMINATOR;
        if (repayAmount > reserve) revert InsufficientReserve();
        p.debt -= repayAmount;
        reserve -= repayAmount;
        emit Protected(user_, repayAmount, healthFactor(p.collateral, p.debt));
    }

    /// @notice Settles outstanding callback debt from this contract's balance.
    function coverDebt() external {
        _coverDebt();
    }
}
