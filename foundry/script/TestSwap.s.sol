// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/uniswap-v2/core/interfaces/IUniswapV2Factory.sol";
import "../src/uniswap-v2/core/interfaces/IUniswapV2Pair.sol";
import "../src/ERC20.sol";

contract TestSwap is Script {
    // 已部署的合约地址
    IUniswapV2Factory private constant FACTORY =
        IUniswapV2Factory(0x2279B7A0a67DB372996a5FaB50D91eAA73d2eBe6);
    ERC20 private constant TOKEN_A =
        ERC20(0x8A791620dd6260079BF849Dc5567aDC3F2FdC318);
    ERC20 private constant TOKEN_B =
        ERC20(0x610178dA211FEF7D417bC0e6FeD39F05609AD788);

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        vm.startBroadcast(deployerPrivateKey);

        // 获取交易对地址
        address pairAddress =
            FACTORY.getPair(address(TOKEN_A), address(TOKEN_B));
        IUniswapV2Pair pair = IUniswapV2Pair(pairAddress);

        console.log("Pair address:", pairAddress);

        // 给部署者账户铸造一些代币用于测试
        TOKEN_A.mint(deployer, 10000 * 1e18);
        TOKEN_B.mint(deployer, 10000 * 1e18);

        console.log("Minted 10000 TOKEN_A to deployer");
        console.log("Minted 10000 TOKEN_B to deployer");

        // 授权给交易对合约
        TOKEN_A.approve(address(pair), type(uint256).max);
        TOKEN_B.approve(address(pair), type(uint256).max);

        console.log("Approved tokens for pair contract");

        // 添加流动性
        // 添加1000个TOKEN_A和2000个TOKEN_B作为初始流动性
        TOKEN_A.transfer(address(pair), 1000 * 1e18);
        TOKEN_B.transfer(address(pair), 2000 * 1e18);

        // 调用mint函数添加流动性
        pair.mint(deployer);

        console.log("Added liquidity: 1000 TOKEN_A and 2000 TOKEN_B");
        console.log("LP tokens received:", pair.balanceOf(deployer));

        // 查看储备量
        (uint112 reserve0, uint112 reserve1,) = pair.getReserves();
        console.log("Reserve0:", reserve0);
        console.log("Reserve1:", reserve1);

        // 执行一次交换
        // 尝试用10个TOKEN_A换TOKEN_B
        TOKEN_A.transfer(address(pair), 10 * 1e18);

        // 计算输出数量
        uint256 amountOut = _getAmountOut(10 * 1e18, reserve0, reserve1);
        console.log("Expected TOKEN_B output:", amountOut);

        // 执行交换
        pair.swap(0, amountOut, deployer, new bytes(0));

        console.log("Swapped 10 TOKEN_A for TOKEN_B");
        console.log("TOKEN_A balance after swap:", TOKEN_A.balanceOf(deployer));
        console.log("TOKEN_B balance after swap:", TOKEN_B.balanceOf(deployer));

        vm.stopBroadcast();
    }

    // 计算输出金额的辅助函数
    function _getAmountOut(
        uint256 amountIn,
        uint256 reserveIn,
        uint256 reserveOut
    ) internal pure returns (uint256 amountOut) {
        uint256 amountInWithFee = amountIn * 997;
        uint256 numerator = amountInWithFee * reserveOut;
        uint256 denominator = reserveIn * 1000 + amountInWithFee;
        amountOut = numerator / denominator;
    }
}
