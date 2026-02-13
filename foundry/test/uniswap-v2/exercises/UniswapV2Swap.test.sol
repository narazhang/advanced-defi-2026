// SPDX-License-Identifier: MIT
// 许可证声明：MIT许可证，表示代码可以自由使用、修改和分发
pragma solidity ^0.8.24;
// Solidity版本要求：使用0.8.24或更高版本编译

import {Test, console2} from "forge-std/Test.sol";
// 导入Foundry测试框架的Test合约和console2（用于控制台日志输出）

import {IERC20} from "../../../src/interfaces/IERC20.sol";
// 导入ERC20代币标准接口，用于代币转账、余额查询等操作

import {IWETH} from "../../../src/interfaces/IWETH.sol";
// 导入WETH（Wrapped ETH）接口，WETH是以太坊的ERC20封装版本

import {
    IUniswapV2Router02
} from "../../../src/interfaces/uniswap-v2/IUniswapV2Router02.sol";
// 导入Uniswap V2路由器接口，路由器负责处理代币交换路径和执行

import {
    IUniswapV2Pair
} from "../../../src/interfaces/uniswap-v2/IUniswapV2Pair.sol";
// 导入Uniswap V2交易对接口，交易对是实际的流动性池

import {
    DAI,
    WETH,
    MKR,
    UNISWAP_V2_PAIR_DAI_MKR,
    UNISWAP_V2_ROUTER_02
} from "../../../src/Constants.sol";

// 导入常量定义：包括代币地址（DAI、WETH、MKR）和合约地址（交易对、路由器）

// 测试合约：继承自Foundry的Test基类
contract UniswapV2SwapTest is Test {
    // 声明WETH合约实例的常量引用
    IWETH private constant weth = IWETH(WETH);

    // 声明DAI代币实例的常量引用
    IERC20 private constant dai = IERC20(DAI);

    // 声明MKR代币实例的常量引用
    IERC20 private constant mkr = IERC20(MKR);

    // 声明Uniswap V2路由器02的常量实例
    IUniswapV2Router02 private constant router =
        IUniswapV2Router02(UNISWAP_V2_ROUTER_02);

    // 声明DAI/MKR交易对的常量实例
    IUniswapV2Pair private constant pair =
        IUniswapV2Pair(UNISWAP_V2_PAIR_DAI_MKR);

    // 定义测试用户地址（使用地址100模拟）
    address private constant user = address(100);

    // setUp函数：每个测试用例执行前都会调用，用于初始化测试环境
    function setUp() public {
        // 给测试用户账户打入100个ETH
        deal(user, 100 * 1e18);

        // 开始模拟用户操作，后续的所有操作都将以user的身份执行
        vm.startPrank(user);

        // 将100个ETH存入WETH合约，得到100个WETH代币
        // 这是以太坊主链上将ETH转换为WETH的标准方式
        weth.deposit{value: 100 * 1e18}();

        // 授权路由器合约可以无限制使用用户的WETH
        // type(uint256).max 表示最大uint256值，即无限授权
        weth.approve(address(router), type(uint256).max);

        // 停止模拟用户操作
        vm.stopPrank();

        // === 设置DAI/MKR交易对的流动性 ===
        // 这是直接给交易对合约打入代币来模拟流动性存在
        // 实际场景中，流动性需要通过addLiquidity函数添加

        // 向DAI/MKR交易对直接转入100万个DAI代币
        deal(DAI, address(pair), 1e6 * 1e18);

        // 向DAI/MKR交易对直接转入10万个MKR代币
        deal(MKR, address(pair), 1e5 * 1e18);

        // 调用sync()函数更新交易对的储备量记录
        // pair.sync()会将合约当前持有的代币余额同步到储备量变量
        // 这样交易对就知道池中有多少流动性可用
        pair.sync();
    }

    // 测试函数1：用固定数量的输入代币交换尽可能多的输出代币
    // 例如：我有1个WETH，想换到尽可能多的MKR
    function test_swapExactTokensForTokens() public {
        // 定义交换路径：WETH -> DAI -> MKR
        // 这意味着先在WETH/DAI交易对中交换，再到DAI/MKR交易对中交换
        // 路径数组的长度为3，表示包含3个代币地址
        address[] memory path = new address[](3);
        path[0] = WETH; // 起始代币：WETH
        path[1] = DAI; // 中间代币：DAI
        path[2] = MKR; // 目标代币：MKR

        // 定义输入数量：1个WETH（1 ether = 1e18 wei）
        uint256 amountIn = 1 ether;

        // 定义可接受的最小输出数量：1个MKR单位（非常低，主要是防止失败）
        // 实际应该根据滑点保护计算合理的值
        uint256 amountOutMin = 1;

        // 以user身份执行交换
        vm.prank(user);

        // 调用router的swapExactTokensForTokens函数
        // 参数说明：
        // - amountIn: 固定输入的数量（1 WETH）
        // - amountOutMin: 可接受的最小输出数量（防止滑点过大）
        // - path: 交换路径 [WETH, DAI, MKR]
        // - user: 接收输出代币的地址
        // - block.timestamp: 交易截止时间戳（当前区块时间）
        // 返回值amounts数组：包含每一步交换的数量
        uint256[] memory amounts = router.swapExactTokensForTokens(
            amountIn, amountOutMin, path, user, block.timestamp
        );

        // === 输出调试信息 ===
        console2.log("WETH", amounts[0]); // 输入的WETH数量
        console2.log("DAI", amounts[1]); // 第一步交换得到的DAI数量（也是第二步的输入）
        console2.log("MRK", amounts[2]); // 最终得到的MKR数量

        // 断言：用户获得的MKR数量应该大于或等于最小要求
        // assertGe是"assert greater than or equal"的缩写
        assertGe(mkr.balanceOf(user), amountOutMin, "MKR balance of user");
    }

    // 测试函数2：获得固定数量的输出代币，使用尽可能少的输入代币
    // 例如：我想要精确获得0.1个MKR，愿意用不超过1个WETH去交换
    function test_swapTokensForExactTokens() public {
        // 定义交换路径：WETH -> DAI -> MKR（与上一个测试相同）
        address[] memory path = new address[](3);
        path[0] = WETH; // 起始代币
        path[1] = DAI; // 中间代币
        path[2] = MKR; // 目标代币

        // 定义需要的精确输出数量：0.1个MKR
        uint256 amountOut = 0.1 * 1e18;

        // 定义可接受的最大输入数量：最多用1个WETH
        // 如果计算出的实际输入超过这个值，交易会回滚
        uint256 amountInMax = 1e18;

        // 以user身份执行交换
        vm.prank(user);

        // 调用router的swapTokensForExactTokens函数
        // 参数说明：
        // - amountOut: 需要的精确输出数量（0.1 MKR）
        // - amountInMax: 可接受的最大输入数量（防止滑点过大）
        // - path: 交换路径 [WETH, DAI, MKR]
        // - user: 接收输出代币的地址
        // - block.timestamp: 交易截止时间戳
        // 返回值amounts数组：包含每一步交换的数量
        uint256[] memory amounts = router.swapTokensForExactTokens(
            amountOut, amountInMax, path, user, block.timestamp
        );

        // === 输出调试信息 ===
        console2.log("WETH", amounts[0]); // 实际使用的WETH数量
        console2.log("DAI", amounts[1]); // 中间步骤的DAI数量
        console2.log("MRK", amounts[2]); // 获得的MKR数量

        // === 待补充的测试断言 ===
        // 这里应该添加断言来验证交换结果
        // 提示要求：不要修改其他代码，只需要在这里写代码
        // Write your code here
        // Don't change any other code

        // 断言：用户获得的MKR数量应该精确等于amountOut
        // assertEq是"assert equal"的缩写
        assertEq(mkr.balanceOf(user), amountOut, "MKR balance of user");
    }
}
