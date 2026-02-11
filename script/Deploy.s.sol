// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {AgentMeshEscrow} from "../src/AgentMeshEscrow.sol";

contract Deploy is Script {
    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);

        console.log("Deployer:", deployer);

        vm.startBroadcast(deployerKey);

        AgentMeshEscrow escrow = new AgentMeshEscrow(deployer, 20);

        vm.stopBroadcast();

        console.log("AgentMeshEscrow deployed at:", address(escrow));
        console.log("Fee recipient:", escrow.feeRecipient());
        console.log("Fee bps:", escrow.feeBps());
    }
}
