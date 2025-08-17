// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/EscrowContract.sol";

contract EscrowDeploy is Script {
    function setUp() public {}

    function run() public {
        vm.startBroadcast();
        EscrowContract escrow = new EscrowContract();
        console2.log("Escrow deployed at:", address(escrow));
        vm.stopBroadcast();
    }
}
