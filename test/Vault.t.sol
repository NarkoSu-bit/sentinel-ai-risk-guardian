// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Test } from "forge-std/Test.sol";
import { MockERC20 } from "../src/MockERC20.sol";
import { PriceFeed } from "../src/PriceFeed.sol";
import { RiskSignal } from "../src/RiskSignal.sol";
import { SentinelVault } from "../src/SentinelVault.sol";
import { IPayable } from "@reactive/src/interfaces/IPayable.sol";

/// @notice Base Sepolia callback proxy (0x476F44b11F5C942c58f4c8E3d0300E5710743585).
/// No code lives there in the test env; the Vault constructor only stores it,
/// and `protect` is invoked by pranking this address.
contract VaultTest is Test {
    address public constant PROXY = 0x476F44b11F5C942c58f4c8E3d0300E5710743585;
    address public constant REACTIVE = address(0x9999);
    address public constant USER = address(0xBEEF);
    address public constant AGENT = address(0xA6E17);

    MockERC20 public mCOL;
    MockERC20 public mUSD;
    PriceFeed public feed;
    RiskSignal public signal;
    SentinelVault public vault;

    event Protected(address indexed user, uint256 debtRepaid, uint256 newHealthFactor);

    function setUp() public {
        mCOL = new MockERC20("Mock Collateral", "mCOL", 18);
        mUSD = new MockERC20("Mock USD", "mUSD", 18);
        feed = new PriceFeed(2000e8); // $2,000
        signal = new RiskSignal(AGENT);
        vault = new SentinelVault(
            IPayable(payable(PROXY)),
            REACTIVE,
            address(mCOL),
            address(mUSD),
            address(feed)
        );

        // Lending pool: the vault needs mUSD to lend.
        mUSD.mint(address(vault), 1_000_000 ether);
        // User collateral.
        mCOL.mint(USER, 100 ether);
        // Owner funds the protection reserve.
        mUSD.mint(address(this), 100_000 ether);
        mUSD.approve(address(vault), type(uint256).max);
    }

    function _openPosition() internal {
        vm.startPrank(USER);
        mCOL.approve(address(vault), type(uint256).max);
        vault.depositCollateral(10 ether);
        vault.borrow(8000 ether);
        vm.stopPrank();
    }

    // ------------------------------------------------------------- positions

    function testDepositBorrowHealthFactor() public {
        _openPosition();
        // 10 mCOL @ $2,000 = $20,000 collateral; HF = 20,000 * 0.8 / 8,000 = 2.0
        assertEq(vault.healthFactor(USER), 2e18);
        (uint256 collateral, uint256 debt) = vault.positions(USER);
        assertEq(collateral, 10 ether);
        assertEq(debt, 8000 ether);
    }

    function testBorrowBlockedBelowMinHealthFactor() public {
        vm.startPrank(USER);
        mCOL.approve(address(vault), type(uint256).max);
        vault.depositCollateral(10 ether);
        // Borrowing 16,000 mUSD would put HF at 1.0 < 1.2 minimum.
        vm.expectRevert("Vault: health factor too low");
        vault.borrow(16000 ether);
        vm.stopPrank();
    }

    function testRepayAndWithdraw() public {
        _openPosition();
        mUSD.mint(USER, 8000 ether);
        vm.startPrank(USER);
        mUSD.approve(address(vault), type(uint256).max);
        vault.repay(8000 ether);
        vault.withdrawCollateral(10 ether);
        vm.stopPrank();
        (uint256 collateral, uint256 debt) = vault.positions(USER);
        assertEq(collateral, 0);
        assertEq(debt, 0);
        assertEq(mCOL.balanceOf(USER), 100 ether);
    }

    function testHealthFactorFallsWithPrice() public {
        _openPosition();
        feed.setPrice(1500e8); // -25% crash
        // 10 mCOL @ $1,500 = $15,000; HF = 15,000 * 0.8 / 8,000 = 1.5
        assertEq(vault.healthFactor(USER), 1.5e18);
    }

    // ---------------------------------------------------------------- protect

    function testProtectRepaysHalfDebtFromReserve() public {
        _openPosition();
        feed.setPrice(1500e8);
        vault.fundReserve(5000 ether);

        vm.expectEmit(true, false, false, true, address(vault));
        emit Protected(USER, 4000 ether, 3e18);

        vm.prank(PROXY);
        vault.protect(REACTIVE, USER);

        (, uint256 debt) = vault.positions(USER);
        assertEq(debt, 4000 ether);
        assertEq(vault.reserve(), 1000 ether);
        // 10 mCOL @ $1,500 = $15,000; HF = 15,000 * 0.8 / 4,000 = 3.0
        assertEq(vault.healthFactor(USER), 3e18);
    }

    function testProtectRevertsWhenNotCalledByProxy() public {
        _openPosition();
        vm.expectRevert();
        vault.protect(REACTIVE, USER);
    }

    function testProtectRevertsWhenWrongCallbackSender() public {
        _openPosition();
        vm.prank(PROXY);
        vm.expectRevert();
        vault.protect(address(0x1234), USER);
    }

    function testProtectRevertsWhenNoDebt() public {
        vm.prank(PROXY);
        vm.expectRevert(SentinelVault.NothingToProtect.selector);
        vault.protect(REACTIVE, USER);
    }

    function testProtectRevertsWhenReserveTooSmall() public {
        _openPosition();
        vault.fundReserve(100 ether); // less than the 4,000 needed
        vm.prank(PROXY);
        vm.expectRevert(SentinelVault.InsufficientReserve.selector);
        vault.protect(REACTIVE, USER);
    }

    // --------------------------------------------------------- price feed & signal

    function testPriceFeedOnlyOwner() public {
        vm.prank(USER);
        vm.expectRevert("PriceFeed: not owner");
        feed.setPrice(1900e8);
        feed.setPrice(1900e8);
        assertEq(feed.getPrice(), 1900e8);
    }

    function testRiskSignalOnlyAgent() public {
        vm.prank(USER);
        vm.expectRevert("RiskSignal: not agent");
        signal.publishSignal(USER, 42, 2e18);

        vm.prank(AGENT);
        signal.publishSignal(USER, 42, 2e18);
        (uint256 score, uint256 hf, ) = signal.latestSignal(USER);
        assertEq(score, 42);
        assertEq(hf, 2e18);
    }

    function testRiskSignalRejectsScoreOver100() public {
        vm.prank(AGENT);
        vm.expectRevert("RiskSignal: score > 100");
        signal.publishSignal(USER, 101, 2e18);
    }
}
