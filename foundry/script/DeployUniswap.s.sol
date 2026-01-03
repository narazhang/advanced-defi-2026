// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/uniswap-v2/core/UniswapV2Factory.sol";
import "../src/ERC20.sol";

contract DeployUniswap is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerPrivateKey);

        // 部署工厂合约
        address feeToSetter = vm.addr(deployerPrivateKey);
        UniswapV2Factory factory = new UniswapV2Factory(feeToSetter);

        console.log("UniswapV2Factory deployed at:", address(factory));
        console.log("FeeToSetter:", factory.feeToSetter());

        // 部署两个测试代币
        ERC20 tokenA = new ERC20("Token A", "TKNA", 18);
        ERC20 tokenB = new ERC20("Token B", "TKNB", 18);

        console.log("Token A deployed at:", address(tokenA));
        console.log("Token B deployed at:", address(tokenB));

        // 创建交易对
        address pair = factory.createPair(address(tokenA), address(tokenB));
        console.log("Pair created at:", pair);

        vm.stopBroadcast();
    }
}
