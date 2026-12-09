// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console2} from "forge-std/Script.sol";
import {ArbiPerpRouter} from "../src/ArbiPerpRouter.sol";
import {ArbiPerpGateV2} from "../src/ArbiPerpGateV2.sol";
import {ArbiPerpV4Buy} from "../src/ArbiPerpV4Buy.sol";

/// Activates the $ARBIPERP passes: ArbiPerpV4Buy (buys from the Pons v3 launch pool on Uniswap v4) + ArbiPerpGateV2
/// with the coin set, then points the live router v2 at the new gate. Owner = the deployer (router owner).
contract DeployGateV2 is Script {
    address constant PM = 0x8366a39CC670B4001A1121B8F6A443A643e40951;
    address constant TOKEN = 0x8E6cC54ed6fEda8650670900195C926028054900;
    address constant HOOKS = 0xB496109611aAFb4F4B3792fff19F7bc80e5D65Cc;
    address constant ROUTER = 0xCf4473f508336F27c6361a2111b14419a1306724;

    function run() external returns (ArbiPerpGateV2 gate, ArbiPerpV4Buy buyer) {
        require(block.chainid == 4663, "not Robinhood Chain");
        address deployer = msg.sender;
        require(ArbiPerpRouter(ROUTER).owner() == deployer, "sender is not the router owner");
        vm.startBroadcast();
        buyer = new ArbiPerpV4Buy(PM, TOKEN, 0, 200, HOOKS);
        gate = new ArbiPerpGateV2(deployer);
        gate.setAdapter(address(buyer));
        gate.setToken(TOKEN);
        ArbiPerpRouter(ROUTER).setGate(address(gate));
        vm.stopBroadcast();
        require(ArbiPerpRouter(ROUTER).gate() == address(gate), "router gate");
        require(gate.token() == TOKEN && gate.adapter() == address(buyer) && gate.owner() == deployer, "gate state");
        console2.log("GATE", address(gate));
        console2.log("BUYER", address(buyer));
    }
}
