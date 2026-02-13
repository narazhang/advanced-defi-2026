// SPDX-License-Identifier: MIT
// 许可证声明：MIT 开源许可证
pragma solidity ^0.8.24;

// ======================= 导入声明 =======================
// 导入 Foundry 测试框架，提供测试工具和 console2 日志功能
import {Test, console2} from "forge-std/Test.sol";
// 导入 ERC20 代币接口，用于与 DAI 等代币交互
import {IERC20} from "../../../src/interfaces/IERC20.sol";
// 导入 WETH 接口，用于包装 ETH
import {IWETH} from "../../../src/interfaces/IWETH.sol";
// 导入 Uniswap V2 Router02 接口，用于添加/移除流动性
import {
    IUniswapV2Router02
} from "../../../src/interfaces/uniswap-v2/IUniswapV2Router02.sol";
// 导入 Uniswap V2 Pair 接口，用于查询 LP 代币余额
import {
    IUniswapV2Pair
} from "../../../src/interfaces/uniswap-v2/IUniswapV2Pair.sol";
// 导入常量配置，包括 DAI、WETH 地址和 Router、Pair 地址
import {
    DAI,
    WETH,
    UNISWAP_V2_ROUTER_02,
    UNISWAP_V2_PAIR_DAI_WETH
} from "../../../src/Constants.sol";

// ======================= 合约定义 =======================
// UniswapV2LiquidityTest: 测试 Uniswap V2 流动性管理的合约
contract UniswapV2LiquidityTest is Test {
    // 定义 WETH 合约实例，WETH 是以太坊的包装代币，1 WETH = 1 ETH
    IWETH private constant weth = IWETH(WETH);
    // 定义 DAI 合约实例，DAI 是稳定币，价值约等于 1 美元
    IERC20 private constant dai = IERC20(DAI);

    // 定义 Uniswap V2 Router 合约实例
    // Router 是核心路由合约，用于执行流动性操作和交易
    IUniswapV2Router02 private constant router =
        IUniswapV2Router02(UNISWAP_V2_ROUTER_02);
    // 定义 DAI/WETH 交易对合约实例
    // Pair 合约管理流动性池和 LP 代币
    IUniswapV2Pair private constant pair =
        IUniswapV2Pair(UNISWAP_V2_PAIR_DAI_WETH);

    // 定义测试用户地址
    address private constant user = address(100);

    // ======================= setUp 函数 =======================
    // setUp: 在每个测试函数执行前运行，用于初始化测试环境
    function setUp() public {
        // ======================= 为用户铸造 WETH =======================
        // 使用 deal 函数给用户地址发送 100 ETH（用于测试）
        // deal 是 Foundry 提供的作弊函数，可以任意设置账户余额
        deal(user, 100 * 1e18);

        // 开始模拟用户操作，后续所有调用都来自 user 地址
        vm.startPrank(user);

        // 将 100 ETH 包装成 WETH
        // weth.deposit 函数需要发送 ETH，value 指定发送的 ETH 数量
        // 1e18 = 1 ETH (18 位小数)
        weth.deposit{value: 100 * 1e18}();

        // 授权 Router 合约可以操作用户的全部 WETH
        // type(uint256).max = 2^256 - 1，表示无限授权
        weth.approve(address(router), type(uint256).max);

        // 停止模拟用户操作
        vm.stopPrank();

        // ======================= 为用户铸造 DAI =======================
        // 给用户地址铸造 1,000,000 DAI（用于测试）
        // DAI 也是 18 位小数，所以 1e18 = 1 DAI
        deal(DAI, user, 1000000 * 1e18);

        // 开始模拟用户操作
        vm.startPrank(user);

        // 授权 Router 合约可以操作用户的全部 DAI
        dai.approve(address(router), type(uint256).max);

        // 停止模拟用户操作
        vm.stopPrank();
    }

    // ======================= test_addLiquidity 函数 =======================
    // test_addLiquidity: 测试添加流动性到 DAI/WETH 交易对
    function test_addLiquidity() public {
        // ======================= 练习说明 =======================
        // 练习：向 DAI/WETH 池添加流动性
        // 在此处编写代码
        // 不要更改其他代码

        // 以用户身份执行以下操作
        vm.prank(user);

        // ======================= 调用 addLiquidity 添加流动性 =======================
        // router.addLiquidity: 向交易对添加两种代币的流动性
        // 参数说明：
        //   - tokenA: 第一个代币地址（DAI）
        //   - tokenB: 第二个代币地址（WETH）
        //   - amountADesired: 用户希望提供的 A 代币数量（1,000,000 DAI）
        //   - amountBDesired: 用户希望提供的 B 代币数量（100 WETH）
        //   - amountAMin: A 代币最小接受数量（滑点保护）
        //   - amountBMin: B 代币最小接受数量（滑点保护）
        //   - to: LP 代币接收地址
        //   - deadline: 交易截止时间戳
        // 返回值：
        //   - amountA: 实际使用的 A 代币数量
        //   - amountB: 实际使用的 B 代币数量
        //   - liquidity: 获得的 LP 代币数量
        (uint256 amountA, uint256 amountB, uint256 liquidity) = router.addLiquidity({
            tokenA: DAI,
            tokenB: WETH,
            amountADesired: 1000000 * 1e18, // 1,000,000 DAI
            amountBDesired: 100 * 1e18, // 100 WETH
            amountAMin: 1, // 最小接受 1 wei DAI
            amountBMin: 1, // 最小接受 1 wei WETH
            to: user, // LP 代币发给用户
            deadline: block.timestamp // 当前区块时间
        });

        // ======================= 打印结果 =======================
        // 输出实际使用的 DAI 数量
        console2.log("DAI", amountA);
        // 输出实际使用的 WETH 数量
        console2.log("WETH", amountB);
        // 输出获得的 LP 代币数量
        console2.log("Liquidity", liquidity);

        // ======================= 验证测试 =======================
        // 断言用户获得的 LP 代币数量大于 0
        // assertGt: Foundry 的断言函数，判断第一个值是否大于第二个值
        // 如果断言失败，测试会失败并显示错误信息 "LP = 0"
        assertGt(pair.balanceOf(user), 0, "LP = 0");
    }

    // ======================= test_removeLiquidity 函数 =======================
    // test_removeLiquidity: 测试从 DAI/WETH 交易对移除流动性
    function test_removeLiquidity() public {
        // 开始模拟用户操作
        vm.startPrank(user);

        // ======================= 先添加流动性 =======================
        // 添加 1,000,000 DAI 和 100 WETH 到流动性池
        (,, uint256 liquidity) = router.addLiquidity({
            tokenA: DAI,
            tokenB: WETH,
            amountADesired: 1000000 * 1e18,
            amountBDesired: 100 * 1e18,
            amountAMin: 1,
            amountBMin: 1,
            to: user,
            deadline: block.timestamp
        });
        console2.log("liquidity:", liquidity);

        // 授权 Router 合约可以销毁用户的 LP 代币
        // liquidity 是获得的 LP 代币数量
        pair.approve(address(router), liquidity);

        // ======================= 练习说明 =======================
        // 练习：从 DAI/WETH 池移除流动性
        // 在此处编写代码
        // 不要更改其他代码

        (uint256 amountA, uint256 amountB) = router.removeLiquidity({
            tokenA: DAI,
            tokenB: WETH,
            liquidity: liquidity,
            amountAMin: 1,
            amountBMin: 1,
            to: user,
            deadline: block.timestamp
        });

        // 停止模拟用户操作
        vm.stopPrank();

        // ======================= 验证测试 =======================
        // 断言用户的 LP 代币余额等于 0
        // assertEq: Foundry 的断言函数，判断两个值是否相等
        // 如果断言失败，测试会失败并显示错误信息 "LP = 0"
        console2.log("amountA:", amountA);
        console2.log("amountB:", amountB);

        assertEq(pair.balanceOf(user), 0, "LP = 0");
    }
}
