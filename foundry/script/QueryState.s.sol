// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/uniswap-v2/core/interfaces/IUniswapV2Factory.sol";
import "../src/uniswap-v2/core/interfaces/IUniswapV2Pair.sol";
import "../src/ERC20.sol";

contract QueryState is Script {
    // 已部署的合约地址
    IUniswapV2Factory private constant FACTORY = IUniswapV2Factory(0x2279B7A0a67DB372996a5FaB50D91eAA73d2eBe6);
    ERC20 private constant TOKEN_A = ERC20(0x8A791620dd6260079BF849Dc5567aDC3F2FdC318);
    ERC20 private constant TOKEN_B = ERC20(0x610178dA211FEF7D417bC0e6FeD39F05609AD788);
    
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 获取交易对地址
        address pairAddress = FACTORY.getPair(address(TOKEN_A), address(TOKEN_B));
        IUniswapV2Pair pair = IUniswapV2Pair(pairAddress);
        
        console.log("=== CONTRACT ADDRESSES ===");
        console.log("Factory:", address(FACTORY));
        console.log("Token A:", address(TOKEN_A));
        console.log("Token B:", address(TOKEN_B));
        console.log("Pair:", pairAddress);
        
        console.log("\n=== TOKEN BALANCES ===");
        console.log("Deployer TOKEN_A balance:", TOKEN_A.balanceOf(deployer));
        console.log("Deployer TOKEN_B balance:", TOKEN_B.balanceOf(deployer));
        console.log("Pair contract TOKEN_A balance:", TOKEN_A.balanceOf(address(pair)));
        console.log("Pair contract TOKEN_B balance:", TOKEN_B.balanceOf(address(pair)));
        
        console.log("\n=== LIQUIDITY INFO ===");
        console.log("Deployer LP token balance:", pair.balanceOf(deployer));
        console.log("Total LP supply:", pair.totalSupply());
        
        (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast) = pair.getReserves();
        console.log("\n=== RESERVES ===");
        console.log("Reserve0:", reserve0);
        console.log("Reserve1:", reserve1);
        console.log("Block timestamp last:", blockTimestampLast);
        
        // 获取交易对中的代币地址
        address token0 = pair.token0();
        address token1 = pair.token1();
        console.log("\n=== TOKEN ADDRESSES IN PAIR ===");
        console.log("Token0:", token0);
        console.log("Token1:", token1);
        
        // 获取价格信息
        console.log("\n=== PRICE INFO ===");
        console.log("Price0CumulativeLast:", pair.price0CumulativeLast());
        console.log("Price1CumulativeLast:", pair.price1CumulativeLast());
        
        vm.stopBroadcast();
    }
}