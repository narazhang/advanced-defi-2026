// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import "forge-std/Script.sol";
import "../src/uniswap-v2/core/UniswapV2Factory.sol";

contract Deploy is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerPrivateKey);

        address feeToSetter = 0xa0Ee7A142d267C1f36714E4a8F75612F20a79720; // 默认账户2
        UniswapV2Factory factory = new UniswapV2Factory(feeToSetter);
        
        console.log("UniswapV2Factory deployed at:", address(factory));
        console.log("FeeToSetter:", factory.feeToSetter());

        vm.stopBroadcast();
    }
}