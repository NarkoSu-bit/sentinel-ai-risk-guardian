// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title PriceFeed — mock oracle for the demo.
/// @notice Reports the mCOL price in USD with 8 decimals (Chainlink style:
/// 2000e8 = $2,000). `setPrice` is owner-only here; in production this contract
/// is replaced by a Chainlink feed and no one can push prices by hand.
contract PriceFeed {
    uint8 public constant DECIMALS = 8;

    uint256 public price; // USD, 8 decimals
    address public owner;

    event PriceUpdated(uint256 price, uint256 timestamp);

    modifier onlyOwner() {
        require(msg.sender == owner, "PriceFeed: not owner");
        _;
    }

    constructor(uint256 initialPrice_) {
        owner = msg.sender;
        price = initialPrice_;
    }

    function setPrice(uint256 price_) external onlyOwner {
        require(price_ > 0, "PriceFeed: price is zero");
        price = price_;
        emit PriceUpdated(price_, block.timestamp);
    }

    function getPrice() external view returns (uint256) {
        return price;
    }
}
