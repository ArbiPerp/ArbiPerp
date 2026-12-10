// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console2} from "forge-std/Script.sol";
import {ArbiPerpRouter} from "../src/ArbiPerpRouter.sol";
import {ArbiPerpGateV3} from "../src/ArbiPerpGateV3.sol";
import {ArbiPerpV4Buy} from "../src/ArbiPerpV4Buy.sol";

/// ArbiPerp v3 set from the new deployer: ArbiPerpV4Buy, ArbiPerpGateV3 (coin and adapter fixed, Gate v2 passes carried)
/// and a fresh ArbiPerpRouter gated by it. Owner and treasury = the deployer; fee 0. The v2 set is left as it is, retired.
contract DeployV3 is Script {
    address constant PM = 0x8366a39CC670B4001A1121B8F6A443A643e40951;
    address constant TOKEN = 0x8E6cC54ed6fEda8650670900195C926028054900;
    address constant HOOKS = 0xB496109611aAFb4F4B3792fff19F7bc80e5D65Cc;
    address constant FACTORY = 0x1f7d7550B1b028f7571E69A784071F0205FD2EfA;
    address constant USDG = 0x5fc5360D0400a0Fd4f2af552ADD042D716F1d168;
    bytes32 constant CODEHASH = 0x6c1fdd40002dcb440c7fff6a84171404d279ccb057803b65826f7546acd65630;
    address constant GATE_V2 = 0x5D80F4B572B358A65bBD90209655F05f83A8Df4a;
    address constant NVDA_POOL = 0xd4EB21209C4D6093f80B5b84f5C45cc093EA14a3;
    address constant DEPLOYER = 0x56625FC59d95C04428b79DE91B7C7B9B4F9a84ec;

    function run() external returns (ArbiPerpRouter router, ArbiPerpGateV3 gate, ArbiPerpV4Buy buyer) {
        require(block.chainid == 4663, "not Robinhood Chain");
        require(msg.sender == DEPLOYER, "sender is not the new deployer");
        vm.startBroadcast();
        buyer = new ArbiPerpV4Buy(PM, TOKEN, 0, 200, HOOKS);
        gate = new ArbiPerpGateV3(DEPLOYER, TOKEN, address(buyer), GATE_V2);
        router = new ArbiPerpRouter(FACTORY, USDG, CODEHASH, DEPLOYER, DEPLOYER, 0, address(gate));
        vm.stopBroadcast();
        require(router.owner() == DEPLOYER && router.treasury() == DEPLOYER && router.gate() == address(gate), "router");
        require(router.stockOf(NVDA_POOL) == 0xd0601CE157Db5bdC3162BbaC2a2C8aF5320D9EEC, "stockOf");
        require(gate.token() == TOKEN && gate.adapter() == address(buyer) && gate.prior() == GATE_V2 && gate.owner() == DEPLOYER, "gate");
        console2.log("BUYER", address(buyer));
        console2.log("GATE", address(gate));
        console2.log("ROUTER", address(router));
    }
}
