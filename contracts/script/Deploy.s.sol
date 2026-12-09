// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console2} from "forge-std/Script.sol";
import {ArbiPerpRouter} from "../src/ArbiPerpRouter.sol";
import {ArbiPerpGate} from "../src/ArbiPerpGate.sol";

/// Deploys ArbiPerpGate + ArbiPerpRouter (v2, gated opens) on Robinhood Chain mainnet. Owner and treasury = the deployer; fee 0.
contract Deploy is Script {
    address constant FACTORY = 0x1f7d7550B1b028f7571E69A784071F0205FD2EfA;
    address constant USDG = 0x5fc5360D0400a0Fd4f2af552ADD042D716F1d168;
    bytes32 constant CODEHASH = 0x6c1fdd40002dcb440c7fff6a84171404d279ccb057803b65826f7546acd65630;
    address constant NVDA_POOL = 0xd4EB21209C4D6093f80B5b84f5C45cc093EA14a3;

    function run() external returns (ArbiPerpRouter router, ArbiPerpGate gate) {
        require(block.chainid == 4663, "not Robinhood Chain");
        address deployer = msg.sender;
        uint16 feeBps = uint16(vm.envOr("FEE_BPS", uint256(0)));
        vm.startBroadcast();
        gate = new ArbiPerpGate(deployer);
        router = new ArbiPerpRouter(FACTORY, USDG, CODEHASH, deployer, deployer, feeBps, address(gate));
        vm.stopBroadcast();
        // read-back on the live state
        require(router.owner() == deployer && router.treasury() == deployer, "owner");
        require(router.stockOf(NVDA_POOL) == 0xd0601CE157Db5bdC3162BbaC2a2C8aF5320D9EEC, "stockOf");
        require(router.gate() == address(gate) && gate.owner() == deployer, "gate");
        console2.log("ROUTER", address(router));
        console2.log("GATE", address(gate));
    }
}
