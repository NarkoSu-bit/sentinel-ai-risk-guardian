// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Test } from "forge-std/Test.sol";
import { MockSystem } from "./MockSystem.sol";
import { SentinelReactive } from "../src/SentinelReactive.sol";
import { IReactive } from "@reactive/src/interfaces/IReactive.sol";

contract SentinelReactiveTest is Test {
    address public constant SYSTEM_ADDR = 0x8888888888888888888888888888888888888888;
    address public constant RISK_SIGNAL = address(0x5156);
    address public constant VAULT = address(0x7A017);
    address public constant USER = address(0xBEEF);
    address public constant AGENT = address(0xA6E17);

    SentinelReactive public reactive;
    // Cached in setUp: _signalLog() must NOT call the contract (an external
    // call would consume a pending vm.prank/vm.expectRevert cheatcode).
    uint256 internal signalTopic0;

    event ProtectionTriggered(address indexed user, uint256 riskScore, uint256 healthFactor);
    event SignalIgnored(address indexed user, uint256 riskScore);

    function setUp() public {
        MockSystem mock = new MockSystem();
        vm.etch(SYSTEM_ADDR, address(mock).code);
        reactive = new SentinelReactive(RISK_SIGNAL, 70);
        signalTopic0 = reactive.SIGNAL_TOPIC0();
    }

    function _signalLog(uint256 riskScore, uint256 healthFactor) internal view returns (IReactive.LogRecord memory) {
        return IReactive.LogRecord({
            chainId: 84532,
            contractAddress: RISK_SIGNAL,
            topic0: signalTopic0,
            topic1: uint256(uint160(AGENT)),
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

    function testSubscribesOnDeploy() public view {
        MockSystem sys = MockSystem(SYSTEM_ADDR);
        assertEq(sys.subscriptionCount(), 1);
        (uint256 chainId, address contractAddr, uint256 topic0, uint256 topic1, uint256 topic2, uint256 topic3) =
            sys.subscriptions(0);
        assertEq(chainId, 84532);
        assertEq(contractAddr, RISK_SIGNAL);
        assertEq(topic0, reactive.SIGNAL_TOPIC0());
        // topic1/2/3 are all the REACTIVE_IGNORE wildcard
        assertEq(topic1, topic2);
        assertEq(topic2, topic3);
    }

    function testReactIgnoresWrongTopic() public {
        IReactive.LogRecord memory log = _signalLog(95, 1.5e18);
        log.topic0 = 0x1234; // not SignalUpdated
        vm.prank(SYSTEM_ADDR);
        reactive.react(log);
        assertEq(MockSystem(SYSTEM_ADDR).callbackRequestCount(), 0);
    }

    function testReactIgnoresLowScore() public {
        // react() returns early while callbackTarget is unset, before any
        // event is emitted, so the target must be set for this test.
        reactive.setCallbackTarget(VAULT);

        vm.expectEmit(true, false, false, true, address(reactive));
        emit SignalIgnored(USER, 50);

        vm.prank(SYSTEM_ADDR);
        reactive.react(_signalLog(50, 1.9e18));

        assertEq(MockSystem(SYSTEM_ADDR).callbackRequestCount(), 0);
    }

    function testReactRequestsCallbackOnHighScore() public {
        reactive.setCallbackTarget(VAULT);

        vm.expectEmit(true, false, false, true, address(reactive));
        emit ProtectionTriggered(USER, 85, 1.5e18);

        vm.prank(SYSTEM_ADDR);
        reactive.react(_signalLog(85, 1.5e18));

        MockSystem sys = MockSystem(SYSTEM_ADDR);
        assertEq(sys.callbackRequestCount(), 1);
        (uint256 chainId, address recipient, uint64 gasLimit, bytes memory payload) = sys.callbackRequests(0);
        assertEq(chainId, 84532);
        assertEq(recipient, VAULT);
        assertEq(gasLimit, 1_000_000);

        // payload = protect(address,address): selector + address(0) placeholder + user
        bytes4 selector;
        assembly {
            selector := mload(add(payload, 32))
        }
        assertEq(selector, bytes4(keccak256("protect(address,address)")));
        bytes memory args = new bytes(payload.length - 4);
        for (uint256 i = 0; i < args.length; i++) {
            args[i] = payload[i + 4];
        }
        (address reactiveArg, address userArg) = abi.decode(args, (address, address));
        assertEq(reactiveArg, address(0)); // proxy replaces this with the reactive address
        assertEq(userArg, USER);
    }

    function testReactNoCallbackWhenTargetUnset() public {
        // callbackTarget is still address(0) here
        vm.prank(SYSTEM_ADDR);
        reactive.react(_signalLog(95, 1.5e18));
        assertEq(MockSystem(SYSTEM_ADDR).callbackRequestCount(), 0);
    }

    function testReactRevertsWhenNotSystem() public {
        vm.expectRevert();
        reactive.react(_signalLog(95, 1.5e18));
    }

    function testSetCallbackTargetOnlyOwner() public {
        vm.prank(USER);
        vm.expectRevert("SentinelReactive: not owner");
        reactive.setCallbackTarget(VAULT);
        reactive.setCallbackTarget(VAULT);
        assertEq(reactive.callbackTarget(), VAULT);
    }

    function testThresholdBoundary() public {
        reactive.setCallbackTarget(VAULT);
        // score == threshold triggers; score == threshold - 1 does not
        vm.prank(SYSTEM_ADDR);
        reactive.react(_signalLog(69, 1.5e18));
        assertEq(MockSystem(SYSTEM_ADDR).callbackRequestCount(), 0);

        vm.prank(SYSTEM_ADDR);
        reactive.react(_signalLog(70, 1.5e18));
        assertEq(MockSystem(SYSTEM_ADDR).callbackRequestCount(), 1);
    }
}
