// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {IERC20} from "../../src/interfaces/IERC20.sol";
import {IWETH} from "../../src/interfaces/IWETH.sol";
import {
    IUniswapV2Router02
} from "../../src/interfaces/uniswap-v2/IUniswapV2Router02.sol";
import {
    IUniswapV2Pair
} from "../../src/interfaces/uniswap-v2/IUniswapV2Pair.sol";
import {
    DAI,
    WETH,
    MKR,
    UNISWAP_V2_ROUTER_02,
    UNISWAP_V2_PAIR_DAI_WETH,
    UNISWAP_V2_PAIR_DAI_MKR
} from "../../src/Constants.sol";

contract UniswapV2SwapAmountsTest is Test {
    IWETH private constant weth = IWETH(WETH);
    IERC20 private constant dai = IERC20(DAI);
    IERC20 private constant mkr = IERC20(MKR);

    IUniswapV2Router02 private constant router =
        IUniswapV2Router02(UNISWAP_V2_ROUTER_02);

    function test_getAmountsOut() public view {
        address[] memory path = new address[](3);
        path[0] = WETH;
        path[1] = DAI;
        path[2] = MKR;

        uint256 amountIn = 1e18;
        uint256[] memory amounts = router.getAmountsOut(amountIn, path);

        console2.log("WETH", amounts[0]);
        console2.log("DAI", amounts[1]);
        console2.log("MKR", amounts[2]);
    }

    function test_getAmountsIn() public view {
        address[] memory path = new address[](3);
        path[0] = WETH;
        path[1] = DAI;
        path[2] = MKR;

        uint256 amountOut = 1e16;
        uint256[] memory amounts = router.getAmountsIn(amountOut, path);

        console2.log("WETH", amounts[0]);
        console2.log("DAI", amounts[1]);
        console2.log("MKR", amounts[2]);
    }

    function test_getReservesByToken() public view {
        IUniswapV2Pair pairDAIWETH = IUniswapV2Pair(UNISWAP_V2_PAIR_DAI_WETH);
        address token0 = pairDAIWETH.token0();
        address token1 = pairDAIWETH.token1();

        (uint112 reserve0, uint112 reserve1,) = pairDAIWETH.getReserves();

        // 判断哪个是 DAI，哪个是 WETH
        if (token0 == DAI && token1 == WETH) {
            console2.log("DAI-WETH Pair:");
            console2.log("DAI Reserve:", reserve0);
            console2.log("WETH Reserve:", reserve1);
        } else if (token0 == WETH && token1 == DAI) {
            console2.log("WETH-DAI Pair:");
            console2.log("WETH Reserve:", reserve0);
            console2.log("DAI Reserve:", reserve1);
        }

        // 同样处理 DAI-MKR 配对
        IUniswapV2Pair pairDAIMKR = IUniswapV2Pair(UNISWAP_V2_PAIR_DAI_MKR);
        address token0_MKR = pairDAIMKR.token0();
        address token1_MKR = pairDAIMKR.token1();

        (uint112 reserve0_MKR, uint112 reserve1_MKR,) = pairDAIMKR.getReserves();

        if (token0_MKR == DAI && token1_MKR == MKR) {
            console2.log("DAI-MKR Pair:");
            console2.log("DAI Reserve:", reserve0_MKR);
            console2.log("MKR Reserve:", reserve1_MKR);
        } else if (token0_MKR == MKR && token1_MKR == DAI) {
            console2.log("MKR-DAI Pair:");
            console2.log("MKR Reserve:", reserve0_MKR);
            console2.log("DAI Reserve:", reserve1_MKR);
        }
    }
}
