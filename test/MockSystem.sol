// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { ISystemContract } from "@reactive/src/interfaces/ISystemContract.sol";

/// @title MockSystem — test double for the Reactive system contract.
/// @notice Etched at 0x8888888888888888888888888888888888888888 in tests so
/// `AbstractReactive`'s `SYSTEM` calls land here. Records subscriptions and
/// callback requests for assertions. Read state through the etched address
/// (MockSystem(SYSTEM_ADDR)) — etched code runs against the etched address's
/// storage, not this contract's own storage.
contract MockSystem {
    struct Subscription {
        uint256 chainId;
        address contractAddress;
        uint256 topic0;
        uint256 topic1;
        uint256 topic2;
        uint256 topic3;
    }

    Subscription[] public subscriptions;
    ISystemContract.CallbackConfiguration_V_1_0[] public callbackRequests;

    function subscribe(
        uint256 chainId_,
        address contract_,
        uint256 topic0_,
        uint256 topic1_,
        uint256 topic2_,
        uint256 topic3_
    ) external {
        subscriptions.push(
            Subscription({
                chainId: chainId_,
                contractAddress: contract_,
                topic0: topic0_,
                topic1: topic1_,
                topic2: topic2_,
                topic3: topic3_
            })
        );
    }

    function unsubscribe(
        uint256 chainId_,
        address contract_,
        uint256 topic0_,
        uint256 topic1_,
        uint256 topic2_,
        uint256 topic3_
    ) external {
        chainId_;
        contract_;
        topic0_;
        topic1_;
        topic2_;
        topic3_;
    }

    function requestCallbackV_1_0(ISystemContract.CallbackConfiguration_V_1_0 memory config_) external {
        callbackRequests.push(config_);
    }

    function requestCallback(ISystemContract.CallbackVersion version_, bytes memory config_) external {
        version_;
        config_;
    }

    function subscriptionCount() external view returns (uint256) {
        return subscriptions.length;
    }

    function callbackRequestCount() external view returns (uint256) {
        return callbackRequests.length;
    }
}
