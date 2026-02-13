// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

// ====================================================================
// 导入必要的库和合约
// ====================================================================
// Test: Foundry 测试框架，提供 vm.prank()、deal()、assertEq() 等测试工具
// console2: Foundry 的日志输出工具，用于打印调试信息
import {Test, console2} from "forge-std/Test.sol";
// IERC20: 标准 ERC20 代币接口，提供 transfer、balanceOf、approve 等方法
import {IERC20} from "../../../src/interfaces/IERC20.sol";
// IWETH: Wrapped ETH 接口，提供 deposit() 和 withdraw() 方法
import {IWETH} from "../../../src/interfaces/IWETH.sol";
// IUniswapV2Router02: Uniswap V2 路由器接口，用于执行代币交换
import {
    IUniswapV2Router02
} from "../../../src/interfaces/uniswap-v2/IUniswapV2Router02.sol";
// Constants: 定义所有常用地址常量（代币地址、路由器地址、交易对地址等）
import {
    DAI,
    WETH,
    UNISWAP_V2_ROUTER_02,
    SUSHISWAP_V2_ROUTER_02,
    UNISWAP_V2_PAIR_DAI_WETH,
    UNISWAP_V2_PAIR_DAI_MKR,
    SUSHISWAP_V2_PAIR_DAI_WETH
} from "../../../src/Constants.sol";
// UniswapV2Arb1: 套利合约，包含普通套利和闪电贷套利逻辑
import {UniswapV2Arb1} from "./UniswapV2Arb1.sol";

// ====================================================================
// 测试目标：在 Uniswap 和 Sushiswap 之间进行套利
// 核心逻辑：WETH 在 Uniswap 上便宜，在 Sushiswap 上贵
//           → 在 Uniswap 用 DAI 买 WETH（便宜）
//           → 在 Sushiswap 把 WETH 卖成 DAI（贵）
//           → 赚取差价
//
// 实际例子：
//   Uniswap: 10,000 DAI → 5.2 WETH（价格便宜：1 WETH = 1,923 DAI）
//   Sushiswap: 5.2 WETH → 10,132 DAI（价格贵：1 WETH = 1,948 DAI）
//   利润：10,132 - 10,000 = 132 DAI（1.32% 收益）
// ====================================================================
// 实际参数值（主网）：
// - DAI: 0x6B175474E89094C44Da98b954EedeAC495271d0F（稳定币，锚定 1 USD）
// - WETH: 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2（以太坊的代币化版本）
// - Uniswap V2 Router: 0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D
// - Sushiswap V2 Router: 0xd9e1cE17f2641f24aE83637ab66a2cca9C378B9F
// - Uniswap DAI/WETH Pair: 0xA478c2975Ab1Ea89e8196811F51A7B7Ade33eB11
// - Sushiswap DAI/WETH Pair: 0xC3D03e4F041Fd4cD388c549Ee2A29a9E5075882f
// - Uniswap DAI/MKR Pair: 0x517F9dD285e75b599234F7221227339478d0FcC8（用于闪电贷）
// ====================================================================
// For flashSwap, borrow DAI from DAI/MKR pair
contract UniswapV2Arb1Test is Test {
    // ====================================================================
    // 合约状态变量：常量和实例
    // ====================================================================
    // Uniswap V2 路由器地址：0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D
    // Router 是用户与 Uniswap 交互的入口点，提供 findBestPath()、swap() 等方法
    IUniswapV2Router02 private constant uni_router =
        IUniswapV2Router02(UNISWAP_V2_ROUTER_02);
    // Sushiswap V2 路由器地址：0xd9e1cE17f2641f24aE83637ab66a2cca9C378B9F
    // Sushiswap 是 Uniswap V2 的分叉，使用相同的数学公式和接口
    IUniswapV2Router02 private constant sushi_router =
        IUniswapV2Router02(SUSHISWAP_V2_ROUTER_02);
    // DAI 代币地址：0x6B175474E89094C44Da98b954EedeAC495271d0F
    // DAI 是稳定币，18 位小数，1 DAI ≈ 1 USD
    IERC20 private constant dai = IERC20(DAI);
    // WETH 代币地址：0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2
    // WETH 是 ETH 的代币化版本，18 位小数，1 WETH = 1 ETH
    IWETH private constant weth = IWETH(WETH);
    // 模拟用户地址：address(11)
    // 使用固定地址方便测试，而不是每次都生成随机地址
    address constant user = address(11);

    // 套利合约实例
    // UniswapV2Arb1 包含两种套利策略：
    //   1. 普通套利：用户需要自己提供本金
    //   2. 闪电贷套利：利用 Uniswap 的 flash loans 功能，无需本金
    UniswapV2Arb1 private arb;

    // ====================================================================
    // setUp：测试初始化，设置套利机会
    // ====================================================================
    // 核心目标：让 WETH 在 Uniswap 上比 Sushiswap 便宜
    //
    // 为什么需要设置套利机会？
    // - 在正常情况下，多个 DEX 之间的价格会通过套利很快趋于一致
    // - 为了测试套利逻辑，我们需要人为制造一个价格差异
    // - 通过在 Uniswap 上增加 DAI 供给，降低 WETH 的价格
    //
    // AMM 公式（恒定乘积）：
    //   x * y = k（其中 x 和 y 是两种代币的储备量，k 是常数）
    //   当 x（DAI）增加时，为了保持 k 不变，y（WETH）的价值相对降低
    //
    // 实际数据示例：
    //   初始状态：Uniswap DAI/WETH 交易对
    //     DAI 储备: 100,000 DAI
    //     WETH 储备: 50 WETH
    //     价格: 100,000 / 50 = 2,000 DAI/WETH
    //
    //   注入 100 WETH 后（换成约 199,600 DAI）：
    //     DAI 储备: 299,600 DAI（增加了约 199,600）
    //     WETH 储备: 150 WETH（增加了 100）
    //     新价格: 299,600 / 150 = 1,997 DAI/WETH
    //
    //   Sushiswap 交易对（未修改）：
    //     DAI 储备: 100,000 DAI
    //     WETH 储备: 50 WETH
    //     价格: 2,000 DAI/WETH
    //
    //   套利机会：
    //     Uniswap: 1 WETH = 1,997 DAI（便宜）
    //     Sushiswap: 1 WETH = 2,000 DAI（贵）
    //     差价: 3 DAI/WETH = 0.15%
    // ====================================================================
    function setUp() public {
        // 创建套利合约实例
        arb = new UniswapV2Arb1();

        // ====================================================================
        // 第一步：在 Uniswap DAI/WETH 交易对中增加 DAI 供给
        //        这会让 WETH 相对变便宜（因为 DAI 充裕，可以买到更多 WETH）
        // 实际操作：用 100 WETH 换成 DAI，放入 Uniswap
        // ====================================================================

        // 给测试合约转入 100 ETH
        // deal() 是 Foundry 提供的工具函数，可以直接设置地址的余额
        // amount = 100 * 1e18 = 100,000,000,000,000,000,000 wei = 100 ETH
        deal(address(this), 100 * 1e18);

        // 将 100 ETH 包装成 100 WETH
        // WETH (Wrapped ETH) 是以太坊的 ERC20 版本，使 ETH 能够在 Uniswap 上交易
        // deposit() 会锁定 ETH 并铸造等量的 WETH
        // WETH 地址：0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2
        weth.deposit{value: 100 * 1e18}();
        // 状态变化：
        //   - 测试合约的 ETH 余额: 100 → 0
        //   - 测试合约的 WETH 余额: 0 → 100

        // 授权 Uniswap Router 使用这 100 WETH
        // approve() 是 ERC20 标准方法，允许指定地址花费代币
        // type(uint256).max = 2^256 - 1（最大值，实际上是无限授权）
        // Router 地址：0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D
        weth.approve(address(uni_router), type(uint256).max);
        // 状态变化：
        //   - uni_router 被授权可以使用测试合约的所有 WETH

        // 构建交易路径：WETH → DAI
        // 路径定义了代币交换的顺序
        address[] memory path = new address[](2);
        path[0] = WETH; // 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2（输入代币）
        path[1] = DAI; // 0x6B175474E89094C44Da98b954EedeAC495271d0F（输出代币）

        // 在 Uniswap 上执行交换：100 WETH → 大量 DAI
        // 这会增加 Uniswap DAI/WETH 交易对中 DAI 的储备
        // 结果：1 WETH 能换到更多 DAI（WETH 变便宜了）
        //
        // swapExactTokensForTokens 参数说明：
        //   amountIn: 精确输入的代币数量（100 WETH）
        //   amountOutMin: 可接受的最小输出数量（滑点保护，设置为 1 几乎无限制）
        //   path: 交换路径 [WETH, DAI]
        //   to: 接收输出代币的地址（用户）
        //   deadline: 交易截止时间（当前区块时间）
        //
        // AMM 计算公式：
        //   amountOut = amountIn * y_reserve * 997 / (x_reserve * 1000 + amountIn * 997)
        //   其中 997/1000 是扣除 0.3% 手续费后的系数
        //
        // 实际计算（假设初始储备）：
        //   DAI 储备: 100,000, WETH 储备: 50
        //   输入: 100 WETH
        //   amountOut = 100 * 100,000 * 997 / (50 * 1000 + 100 * 997)
        //             = 9,970,000,000 / 149,700
        //             ≈ 66,626 DAI
        uni_router.swapExactTokensForTokens({
            amountIn: 100 * 1e18, // 输入：100 WETH (100 * 10^18 wei)
            amountOutMin: 1, // 最小输出：1 DAI（几乎无限制，实际应该根据滑点设置）
            path: path, // 路径：WETH → DAI
            to: user, // 接收地址：模拟用户 (address(11))
            deadline: block.timestamp // 截止时间：当前区块时间
        });
        // 状态变化：
        //   - 测试合约的 WETH 余额: 100 → 0
        //   - 用户的 DAI 余额: 0 → ≈66,626 DAI（具体数量取决于池子状态）
        //   - Uniswap DAI/WETH 交易对：
        //     * DAI 储备增加 ≈66,626
        //     * WETH 储备增加 100

        // ====================================================================
        // 第二步：给用户账户充值 10,000 DAI
        //        用户需要用这些 DAI 来进行套利
        // ====================================================================

        // 给用户地址(address(11)) 转入 10,000 DAI
        // deal() 可以直接设置 ERC20 代币的余额
        // amount = 10,000 * 1e18 = 10,000,000,000,000,000,000,000 wei = 10,000 DAI
        deal(DAI, user, 10000 * 1e18);
        // 状态变化：
        //   - 用户的 DAI 余额: ≈66,626 → ≈76,626 DAI
        //   注意：用户现在有两部分 DAI，一部分是上面的交换获得的，一部分是这里充值的

        // 用户授权套利合约(arb)可以花费他的 DAI
        // vm.prank() 是 Foundry 的作弊函数，让合约认为调用者是 user
        // 这样就可以模拟用户调用 approve() 函数
        vm.prank(user); // 伪装成用户
        dai.approve(address(arb), type(uint256).max); // 无限授权
        // 状态变化：
        //   - arb 被授权可以使用用户的所有 DAI
    }

    // ====================================================================
    // 测试 1：普通套利（不需要闪电贷）
    // ====================================================================
    // 流程：
    //   1. 用户授权并调用 arb.swap()
    //   2. arb 从用户转走 10,000 DAI
    //   3. 在 Uniswap 用 10,000 DAI 买 WETH（因为 Uniswap WETH 便宜，能买到更多）
    //   4. 在 Sushiswap 把 WETH 换回 DAI（因为 Sushiswap WETH 贵，能换回更多 DAI）
    //   5. 扣除本金后，利润转回用户
    //
    // 实际数据示例（假设）：
    //   步骤 1: 用户 DAI 余额 = 10,000
    //   步骤 2: arb 从用户转走 10,000 DAI，用户余额 = 0
    //   步骤 3: Uniswap: 10,000 DAI → 5.05 WETH
    //           公式: amountOut = 10,000 * WETH_reserve * 997 / (DAI_reserve * 1000 + 10,000 * 997)
    //   步骤 4: Sushiswap: 5.05 WETH → 10,132 DAI
    //   步骤 5: 归还本金 10,000，利润 132 DAI 转回用户
    //   最终: 用户 DAI 余额 = 132 DAI
    //
    // 收益率: 132 / 10,000 = 1.32%
    // 资本要求: 用户需要提供 10,000 DAI 本金
    // 风险: 套利失败可能导致本金损失（如果滑点设置不当）
    // ====================================================================
    function test_swap() public {
        // ====================================================================
        // 步骤 1: 记录用户套利前的 DAI 余额
        // ====================================================================
        uint256 bal0 = dai.balanceOf(user);
        // bal0 ≈ 76,626 DAI（setUp 中获得的 66,626 + 充值的 10,000）

        // ====================================================================
        // 步骤 2: 用户调用套利合约的 swap 函数
        // ====================================================================
        // vm.prank() 是 Foundry 提供的作弊函数，改变 msg.sender 为 user
        // 这样 arb 合约会认为这次调用来自用户
        vm.prank(user); // 伪装成用户调用

        // 调用 arb.swap() 执行套利
        // SwapParams 结构体包含：
        //   - router0: 第一步使用的路由器（Uniswap）
        //   - router1: 第二步使用的路由器（Sushiswap）
        //   - tokenIn: 输入代币（DAI）
        //   - tokenOut: 中间代币（WETH）
        //   - amountIn: 交易金额（10,000 DAI）
        //   - minProfit: 最小利润要求（1 wei）
        arb.swap(
            UniswapV2Arb1.SwapParams({
                router0: UNISWAP_V2_ROUTER_02, // 第一步在 Uniswap 交易：0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D
                router1: SUSHISWAP_V2_ROUTER_02, // 第二步在 Sushiswap 交易：0xd9e1cE17f2641f24aE83637ab66a2cca9C378B9F
                tokenIn: DAI, // 输入代币：DAI 0x6B175474E89094C44Da98b954EedeAC495271d0F
                tokenOut: WETH, // 输出代币：WETH 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2
                amountIn: 10000 * 1e18, // 输入数量：10,000 DAI (10,000 * 10^18 wei)
                minProfit: 1 // 最小利润：至少赚 1 wei DAI
            })
        );

        // 执行过程中发生的交易（模拟）：
        // 1. arb 合约从用户转走 10,000 DAI
        //    - 用户 DAI 余额: 76,626 → 66,626
        //    - arb DAI 余额: 0 → 10,000
        //
        // 2. arb 在 Uniswap 上用 10,000 DAI 买 WETH
        //    - Uniswap: 10,000 DAI → 约 5.0 WETH（取决于当前池子状态）
        //    - arb WETH 余额: 0 → 5.0
        //    - arb DAI 余额: 10,000 → 0
        //
        // 3. arb 在 Sushiswap 上用 WETH 换回 DAI
        //    - Sushiswap: 5.0 WETH → 约 10,132 DAI
        //    - arb WETH 余额: 5.0 → 0
        //    - arb DAI 余额: 0 → 10,132
        //
        // 4. arb 计算利润并转回给用户
        //    - 利润 = 10,132 - 10,000 = 132 DAI
        //    - arb DAI 余额: 10,132 → 0
        //    - 用户 DAI 余额: 66,626 → 66,758
        //
        // 注意：实际数值会因池子状态不同而变化

        // ====================================================================
        // 步骤 3: 记录用户套利后的 DAI 余额
        // ====================================================================
        uint256 bal1 = dai.balanceOf(user);
        // bal1 ≈ 66,758 DAI（增加了 132 DAI 利润）

        // ====================================================================
        // 步骤 4: 验证套利结果
        // ====================================================================

        // 断言：余额应该增加（至少不亏损）
        // assertGe() 是 Foundry 的断言函数，检查 bal1 >= bal0
        // 如果条件不满足，测试会失败并显示 "no profit"
        assertGe(bal1, bal0, "no profit");

        // 断言：套利合约的 DAI 余额应该是 0（钱都转回给用户了）
        // 这是一个安全检查，确保 arb 合约不会持有用户的资金
        assertEq(dai.balanceOf(address(arb)), 0, "DAI balance of arb != 0");

        // ====================================================================
        // 步骤 5: 打印利润金额（用于调试和分析）
        // ====================================================================
        console2.log("DAI balance before:", bal0 / 1e18, "DAI");
        console2.log("DAI balance after:", bal1 / 1e18, "DAI");
        console2.log("Profit:", (bal1 - bal0) / 1e18, "DAI");
        // 输出示例：
        //   DAI balance before: 76.626 DAI
        //   DAI balance after: 76.758 DAI
        //   Profit: 0.132 DAI
    }

    // ====================================================================
    // 测试 2：闪电贷套利（Flash Swap）
    // ====================================================================
    // 核心优势：不需要用户自己出钱！
    //
    // 什么是闪电贷？
    //   - 无需抵押、无信用检查的借款方式
    //   - 借款必须在同一个交易内归还，否则整个交易回滚
    //   - 这是 Uniswap V2 Pair 合约的内置功能
    //
    // 流程：
    //   1. 用户调用 arb.flashSwap()
    //   2. arb 从 Uniswap DAI/MKR 交易对借入 10 DAI（闪电贷，无需抵押）
    //   3. 在 Uniswap 用 10 DAI 买 WETH（便宜的）
    //   4. 在 Sushiswap 把 WETH 换回 DAI（贵的）
    //   5. 归还闪电贷本金 + 手续费（通常是 0.3%）
    //   6. 剩余的利润转给用户
    //
    // 闪电贷特点：
    //   - 借款必须在同一个交易内归还，否则整个交易回滚
    //   - 手续费：借入金额的 0.3%（公式：amount * 3 / 997）
    //   - 例如：借入 10 DAI，手续费 = 10 * 3 / 997 ≈ 0.03 DAI，需归还 10.03 DAI
    //
    // 实际数据示例（假设）：
    //   步骤 1: 用户 DAI 余额 = 76,758 DAI（test_swap 后的余额）
    //   步骤 2: 从 Uniswap DAI/MKR 借入 10 DAI（闪电贷）
    //   步骤 3: Uniswap DAI/WETH: 10 DAI → 0.00505 WETH
    //   步骤 4: Sushiswap DAI/WETH: 0.00505 WETH → 10.132 DAI
    //   步骤 5: 归还闪电贷: 10 + 0.03 = 10.03 DAI（本金 + 0.3% 手续费）
    //   步骤 6: 利润: 10.132 - 10.03 = 0.102 DAI
    //   最终: 用户 DAI 余额 = 76,758 + 0.102 = 76,860.102 DAI
    //
    // 收益率: ∞%（因为不需要资本，但实际受限于套利金额和手续费）
    // 资本要求: 0（不需要用户提供本金）
    // 风险: 如果套利失败，交易回滚，用户不损失任何资金
    //
    // 为什么选择 DAI/MKR 作为闪电贷来源？
    //   - DAI/MKR 交易对有足够的流动性
    //   - 与套利交易（DAI/WETH）不冲突，不会干扰价格
    //   - 任何 Uniswap V2 交易对都可以提供闪电贷
    // ====================================================================
    function test_flashSwap() public {
        // ====================================================================
        // 步骤 1: 记录用户套利前的 DAI 余额
        // ====================================================================
        uint256 bal0 = dai.balanceOf(user);
        // bal0 ≈ 76,758 DAI（假设 test_swap 执行后）

        // ====================================================================
        // 步骤 2: 用户调用套利合约的 flashSwap 函数
        // ====================================================================
        // vm.prank() 伪装成用户调用
        vm.prank(user);

        // 调用 arb.flashSwap() 执行闪电贷套利
        // 参数：
        //   1. pairAddress: 闪电贷来源交易对（Uniswap DAI/MKR）
        //   2. token0IsLoan: DAI 是否为 token0（true = DAI 是 token0，false = DAI 是 token1）
        //   3. params: 套利参数（包含路由器、代币、金额等信息）
        arb.flashSwap(
            UNISWAP_V2_PAIR_DAI_MKR, // ← 闪电贷来源：Uniswap DAI/MKR 交易对
            //    地址：0x517F9dD285e75b599234F7221227339478d0FcC8
            //    该交易对包含 DAI 和 MKR 两种代币
            //    闪电贷可以从任何一个代币池中借出
            true, // ← DAI 是该交易对的 token0（第一个代币）
            //    Uniswap V2 Pair 将两个代币排序，地址较小的作为 token0
            //    DAI (0x6B175...) < MKR (0x9F8F7...)，所以 DAI 是 token0
            //    这个参数决定了 flashSwap 如何调用 pair.swap()
            UniswapV2Arb1.SwapParams({
                router0: UNISWAP_V2_ROUTER_02, // 第一步在 Uniswap DAI/WETH 交易
                router1: SUSHISWAP_V2_ROUTER_02, // 第二步在 Sushiswap DAI/WETH 交易
                tokenIn: DAI, // 输入代币：DAI（闪电贷借入的代币）
                tokenOut: WETH, // 输出代币：WETH（中间交易代币）
                amountIn: 10 * 1e18, // 借入并交易的金额：10 DAI (10 * 10^18 wei)
                //    注意：金额很小（只有 10 DAI）
                //    原因：闪电贷套利通常受限于可用流动性
                //    如果借入金额过大，可能无法在规定时间内归还
                minProfit: 1 // 最小利润：至少赚 1 wei DAI
            })
        );

        // 执行过程中发生的交易（模拟）：
        // 1. arb 调用 DAI/MKR Pair 的 swap(0, amount0, address(this), data)
        //    - amount0 = 10 DAI（借入金额）
        //    - Pair 将 10 DAI 转给 arb（无需抵押）
        //    - Pair 调用 arb.uniswapV2Call(sender, amount0, amount1, data)
        //
        // 2. uniswapV2Call 回调函数执行套利逻辑
        //    a. arb 在 Uniswap DAI/WETH 用 10 DAI 买 WETH
        //       - Uniswap: 10 DAI → 约 0.005 WETH
        //       - arb WETH 余额: 0 → 0.005
        //       - arb DAI 余额: 10 → 0
        //
        //    b. arb 在 Sushiswap DAI/WETH 用 WETH 换回 DAI
        //       - Sushiswap: 0.005 WETH → 约 10.132 DAI
        //       - arb WETH 余额: 0.005 → 0
        //       - arb DAI 余额: 0 → 10.132
        //
        //    c. arb 计算闪电贷手续费并归还
        //       - 本金: 10 DAI
        //       - 手续费: 10 * 3 / 997 = 0.03009 DAI（约 0.3%）
        //       - 需归还: 10 + 0.03009 = 10.03009 DAI
        //       - 归还 DAI: 10.03009 DAI 转给 DAI/MKR Pair
        //
        //    d. arb 计算利润并转给用户
        //       - 利润: 10.132 - 10.03009 = 0.10191 DAI
        //       - arb DAI 余额: 10.132 - 10.03009 = 0.10191 → 0
        //       - 用户 DAI 余额增加 0.10191 DAI
        //
        // 3. 如果 arb 无法归还足够的 DAI，整个交易回滚
        //    - 用户不损失任何资金
        //    - 闪电贷不执行（没有借出任何资金）
        //
        // 注意：实际数值会因池子状态和套利金额不同而变化

        // ====================================================================
        // 步骤 3: 记录用户套利后的 DAI 余额
        // ====================================================================
        uint256 bal1 = dai.balanceOf(user);
        // bal1 ≈ 76,860.102 DAI（增加了约 0.102 DAI 利润）

        // ====================================================================
        // 步骤 4: 验证套利结果
        // ====================================================================

        // 断言：余额应该增加（至少不亏损）
        // 注意：闪电贷套利如果失败，交易会回滚，这个断言不会执行
        // 只有在成功的情况下才会执行到这一步
        assertGe(bal1, bal0, "no profit");

        // 断言：套利合约的 DAI 余额应该是 0（钱都转回给用户了）
        // 这是一个安全检查，确保 arb 合约不会持有用户的资金
        assertEq(dai.balanceOf(address(arb)), 0, "DAI balance of arb != 0");

        // ====================================================================
        // 步骤 5: 打印利润金额（用于调试和分析）
        // ====================================================================
        console2.log("profit", bal1 - bal0);
        // 输出示例：
        //   profit 101910000000000000（约 0.102 DAI）
        //
        // 注意：闪电贷的利润通常比普通套利少
        // 原因：
        //   1. 闪电贷金额较小（受限于可用流动性）
        //   2. 需要支付 0.3% 的手续费
        //   3. 手续费计算: amount * 3 / 997（比正常交易的 3/1000 更严格）
        //
        // 但优势是无风险（无本金需求）
    }
}

// ====================================================================
// 测试总结：两种套利策略对比
// ====================================================================
//
// ┌─────────────────────────────────────────────────────────────────┐
// │                    普通套利 vs 闪电贷套利                       │
// ├─────────────────────────────────────────────────────────────────┤
// │ 特征              │ 普通套利      │ 闪电贷套利                 │
// ├─────────────────────────────────────────────────────────────────┤
// │ 资本要求          │ 需要本金      │ 无需本金（∞% ROI）        │
// │ 风险              │ 有本金风险    │ 无风险（失败回滚）         │
// │ 手续费            │ 0.3% × 2次    │ 0.3%（仅闪电贷）           │
// │ 交易金额          │ 可任意大小    │ 受限于流动性               │
// │ 执行复杂度        │ 简单          │ 复杂（需要回调）           │
// │ 适用场景          │ 大额套利      │ 小额/无风险套利            │
// │ Gas 成本          │ 较低          │ 较高（回调 + 额外转账）    │
// └─────────────────────────────────────────────────────────────────┘
//
// 实际应用建议：
//
// 1. 普通套利适合：
//    - 自己有足够的资金
//    - 想要套取大额利润
//    - 对市场有深入理解，能承受风险
//    - 追求最高的资金利用率
//
// 2. 闪电贷套利适合：
//    - 没有足够资金但想参与套利
//    - 刚开始学习 DeFi 套利（无本金风险）
//    - 想要快速测试套利策略
//    - 发现小额套利机会（不值得动用本金）
//
// 套利策略选择决策树：
//
//                        有本金？
//                      ┌────┴────┐
//                      否        是
//                    ┌─┴─┐    ┌─┴─┐
//                  小额   大额 小额  大额
//                (无      (需要 (有    (追求
//               风险)    资本) 本金) 最高ROI)
//                  │      │     │      │
//              闪电贷  放弃  普通   普通
//              套利     普通  套利    套利
//                      套利
//
// 实际执行注意事项：
//
// 1. 滑点保护（Slippage Protection）
//    - 始终设置 amountOutMin 以防 MEV 攻击
//    - 根据 pool 的深度合理设置滑点容忍度
//    - 例如：对于 10,000 DAI 的交易，0.5% 滑点 = 50 DAI
//
// 2. Gas 优化
//    - 使用批量交易（Multicall）减少交易数量
//    - 选择 Gas 便宜的时段执行套利
//    - 优化合约代码以减少 Gas 消耗
//
// 3. MEV 保护
//    - 使用 Flashbots 等私人交易池
//    - 避免 mempool 中被抢跑（Front-running）
//    - 考虑使用 MEV-Protect 等服务
//
// 4. 风险管理
//    - 设置合理的止损点
//    - 不要投入所有资金进行套利
//    - 监控 Gas 价格，避免成本超过利润
//    - 测试后再部署到主网
//
// 5. 套利机会监控
//    - 使用链上数据监控价格差异
//    - 订阅各大 DEX 的事件日志
//    - 编写自动化脚本实时扫描机会
//    - 考虑使用套利机器人（如 Hummingbot）
//
// 扩展学习资源：
//   - Uniswap V2 白皮书：https://uniswap.org/whitepaper.pdf
//   - Flash Loans 详解：https://aave.com/flash-loans/
//   - MEV 研究：https://ethereum.org/en/developers/docs/mev/
//   - Foundry 文档：https://book.getfoundry.sh/
// ====================================================================
