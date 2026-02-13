// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {
    IUniswapV2Pair
} from "../../../src/interfaces/uniswap-v2/IUniswapV2Pair.sol";
import {
    IUniswapV2Router02
} from "../../../src/interfaces/uniswap-v2/IUniswapV2Router02.sol";
import {IERC20} from "../../../src/interfaces/IERC20.sol";

/**
 * @title UniswapV2 套利合约
 * @notice 在 Uniswap 和 Sushiswap 之间执行三角套利
 *
 * ╔══════════════════════════════════════════════════════════════════════╗
 * ║                      套利原理解释                                    ║
 * ╠══════════════════════════════════════════════════════════════════════╣
 * ║  假设市场状态：                                                      ║
 * ║  • Uniswap DAI/WETH:  1 WETH = 2000 DAI (WETH 便宜)                ║
 * ║  • Sushiswap DAI/WETH: 1 WETH = 2050 DAI (WETH 贵)                 ║
 * ║                                                                     ║
 * ║  套利策略：                                                          ║
 * ║  1. 在 Uniswap 用 DAI 买 WETH（便宜买入）                           ║
 * ║     10,000 DAI → 5 WETH                                            ║
 * ║  2. 在 Sushiswap 卖 WETH 换 DAI（高价卖出）                         ║
 * ║     5 WETH → 10,250 DAI                                            ║
 * ║  3. 利润 = 10,250 - 10,000 = 250 DAI                               ║
 * ╚══════════════════════════════════════════════════════════════════════╝
 */
contract UniswapV2Arb1 {
    // ============================================================
    // 交易参数结构体
    // ============================================================
    struct SwapParams {
        // ┌─────────────────────────────────────────────────────────┐
        // │ 第一次交换的路由器（用 tokenIn 换 tokenOut）             │
        // │ 例如：0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D       │
        // │       (Uniswap V2 Router)                               │
        // └─────────────────────────────────────────────────────────┘
        address router0;

        // ┌─────────────────────────────────────────────────────────┐
        // │ 第二次交换的路由器（用 tokenOut 换回 tokenIn）           │
        // │ 例如：0xd9e1cE17f2641f24aE83637ab66a2cca9C378B9F        │
        // │       (Sushiswap V2 Router)                             │
        // └─────────────────────────────────────────────────────────┘
        address router1;

        // 输入代币地址，例如：0x6B175474E89094C44Da98b954EedeAC495271d0F (DAI)
        address tokenIn;

        // 输出代币地址，例如：0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2 (WETH)
        address tokenOut;

        // 输入数量，例如：10,000 * 1e18 = 10000000000000000000000 (10,000 DAI)
        uint256 amountIn;

        // 最小利润要求，如果利润低于此值则交易回滚
        // 例如：1 wei（防止执行亏损交易）
        uint256 minProfit;
    }

    // ============================================================
    // _swap: 核心套利逻辑（私有函数）
    //
    // 功能：执行两次交换完成套利
    // ============================================================
    /**
     * @dev 执行套利的核心函数
     *
     * ╔═════════════════════════════════════════════════════════════════╗
     * ║  实际数据示例：                                                  ║
     * ╠═════════════════════════════════════════════════════════════════╣
     * ║  输入参数：                                                      ║
     * ║  • router0  = 0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D      ║
     * ║  • router1  = 0xd9e1cE17f2641f24aE83637ab66a2cca9C378B9F      ║
     * ║  • tokenIn  = 0x6B175474...DAI                                ║
     * ║  • tokenOut = 0xC02aaA39...WETH                               ║
     * ║  • amountIn = 10,000 DAI                                      ║
     * ║                                                                 ║
     * ║  执行过程：                                                      ║
     * ║  第一步：Uniswap 用 DAI 买 WETH                                ║
     * ║    10,000 DAI → 5 WETH (假设汇率 1 WETH = 2000 DAI)           ║
     * ║                                                                 ║
     * ║  第二步：Sushiswap 卖 WETH 换 DAI                              ║
     * ║    5 WETH → 10,250 DAI (假设汇率 1 WETH = 2050 DAI)           ║
     * ║                                                                 ║
     * ║  返回：amountOut = 10,250 DAI                                  ║
     * ║  利润：10,250 - 10,000 = 250 DAI                               ║
     * ╚═════════════════════════════════════════════════════════════════╝
     */
    function _swap(SwapParams memory params)
        private
        returns (uint256 amountOut)
    {
        // ═══════════════════════════════════════════════════════════════
        // 第一步：准备在 Uniswap 上用 DAI 买 WETH
        // ═══════════════════════════════════════════════════════════════

        // 授权 Router 可以花费我们的 tokenIn
        // 实际调用：DAI.approve(UniswapRouter, 10,000 * 1e18)
        // 结果：Router 可以代表合约花费最多 10,000 DAI
        IERC20(params.tokenIn).approve(params.router0, params.amountIn);

        // 构建交易路径：DAI → WETH
        // path[0] = 0x6B175474...DAI (输入代币)
        // path[1] = 0xC02aaA39...WETH (输出代币)
        address[] memory path = new address[](2);
        path[0] = params.tokenIn; // DAI
        path[1] = params.tokenOut; // WETH

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 在 Uniswap 上执行第一次交换                                  │
        // │                                                             │
        // │ 调用：swapExactTokensForTokens                              │
        // │   • amountIn:    10,000 DAI                                │
        // │   • amountOutMin: 0 (不设最小输出，信任套利逻辑)            │
        // │   • path:        [DAI, WETH]                               │
        // │   • to:          address(this) (套利合约自己)              │
        // │   • deadline:    block.timestamp                           │
        // │                                                             │
        // │ Uniswap AMM 公式：                                          │
        // │   amountOut = (amountIn * 997 * reserveOut)                │
        // │              / (reserveIn * 1000 + amountIn * 997)         │
        // │                                                             │
        // │ 假设 Uniswap DAI/WETH 池：                                  │
        // │   reserveDAI  = 10,000,000 DAI                             │
        // │   reserveWETH = 5,000 WETH                                 │
        // │                                                             │
        // │ 计算：                                                       │
        // │   amountOut = (10000 * 997 * 5000)                         │
        // │             / (10000000 * 1000 + 10000 * 997)             │
        // │             = 49,850,000,000 / 10,009,970,000             │
        // │             ≈ 4.975 WETH                                   │
        // │                                                             │
        // │ 返回 amounts 数组：                                         │
        // │   amounts[0] = 10,000 DAI (输入)                           │
        // │   amounts[1] = 4.975 WETH (输出)                           │
        // └─────────────────────────────────────────────────────────────┘
        uint256[] memory amounts = IUniswapV2Router02(params.router0)
            .swapExactTokensForTokens({
                amountIn: params.amountIn,
                amountOutMin: 0, // 不设最小输出（风险：交易可能被三明治攻击）
                path: path,
                to: address(this),
                deadline: block.timestamp
            });

        // ═══════════════════════════════════════════════════════════════
        // 第二步：准备在 Sushiswap 上用 WETH 换回 DAI
        // ═══════════════════════════════════════════════════════════════

        // 授权 Sushiswap Router 可以花费我们刚换到的 WETH
        // amounts[1] = 4.975 WETH
        IERC20(params.tokenOut).approve(params.router1, amounts[1]);

        // 构建交易路径：WETH → DAI（反向）
        path[0] = params.tokenOut; // WETH
        path[1] = params.tokenIn; // DAI

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 在 Sushiswap 上执行第二次交换                                │
        // │                                                             │
        // │ 调用：swapExactTokensForTokens                              │
        // │   • amountIn:    4.975 WETH                                │
        // │   • amountOutMin: 10,000 DAI (关键保护！)                  │
        // │   • path:        [WETH, DAI]                               │
        // │                                                             │
        // │ 假设 Sushiswap DAI/WETH 池：                                │
        // │   reserveDAI  = 9,000,000 DAI                              │
        // │   reserveWETH = 4,400 WETH                                 │
        // │                                                             │
        // │ 计算：                                                       │
        // │   amountOut = (4.975 * 997 * 9000000)                      │
        // │             / (4400 * 1000 + 4.975 * 997)                  │
        // │             = 44,627,475,000 / 4,404,960.075               │
        // │             ≈ 10,132 DAI                                   │
        // │                                                             │
        // │ 返回 amounts 数组：                                         │
        // │   amounts[0] = 4.975 WETH (输入)                           │
        // │   amounts[1] = 10,132 DAI (输出)                           │
        // │                                                             │
        // │ ★ 滑点保护：amountOutMin = 10,000 DAI                      │
        // │   如果实际输出 < 10,000 DAI，交易会回滚                     │
        // │   这确保我们至少拿回本金，避免亏损                          │
        // └─────────────────────────────────────────────────────────────┘
        amounts = IUniswapV2Router02(params.router1)
            .swapExactTokensForTokens({
                amountIn: amounts[1], // 4.975 WETH
                amountOutMin: params.amountIn, // 10,000 DAI（滑点保护）
                path: path,
                to: address(this),
                deadline: block.timestamp
            });

        // 返回最终换回的 DAI 数量
        // amounts[1] = 10,132 DAI
        amountOut = amounts[1];
    }

    // ============================================================
    // Exercise 1: 普通套利（需要自有资金）
    //
    // 流程图：
    // 用户 → 授权 DAI → 调用 swap() → 套利完成
    // ============================================================
    /**
     * @notice 执行普通套利（需要用户提供本金）
     *
     * ╔═════════════════════════════════════════════════════════════════╗
     * ║  完整执行流程（带实际数据）：                                    ║
     * ╠═════════════════════════════════════════════════════════════════╣
     * ║                                                                 ║
     * ║  【初始状态】                                                   ║
     * ║  • 用户 DAI 余额：10,000 DAI                                   ║
     * ║  • 套利合约 DAI 余额：0                                        ║
     * ║                                                                 ║
     * ║  【步骤 1】transferFrom - 从用户转入资金                        ║
     * ║  • 用户授权：dai.approve(arb, 10,000 DAI)                      ║
     * ║  • 执行：dai.transferFrom(user, arb, 10,000 DAI)               ║
     * ║  • 结果：用户余额 → 0 DAI                                      ║
     * ║          合约余额 → 10,000 DAI                                 ║
     * ║                                                                 ║
     * ║  【步骤 2】_swap - 执行套利                                     ║
     * ║  • Uniswap：10,000 DAI → 4.975 WETH                           ║
     * ║  • Sushiswap：4.975 WETH → 10,132 DAI                         ║
     * ║  • 返回：amountOut = 10,132 DAI                                ║
     * ║                                                                 ║
     * ║  【步骤 3】计算利润                                            ║
     * ║  • profit = 10,132 - 10,000 = 132 DAI                         ║
     * ║                                                                 ║
     * ║  【步骤 4】检查最小利润                                        ║
     * ║  • require(132 >= 1) ✓ 通过                                   ║
     * ║                                                                 ║
     * ║  【步骤 5】transfer - 返还资金给用户                           ║
     * ║  • dai.transfer(user, 10,132 DAI)                              ║
     * ║  • 结果：用户余额 → 10,132 DAI                                ║
     * ║          合约余额 → 0 DAI                                      ║
     * ║                                                                 ║
     * ║  【最终结果】                                                   ║
     * ║  • 用户净利润：132 DAI                                        ║
     * ║  • 投资回报率：132/10000 = 1.32%                               ║
     * ║                                                                 ║
     * ╚═════════════════════════════════════════════════════════════════╝
     */
    function swap(SwapParams calldata params) external {
        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 1：从调用者转入套利资金                                 │
        // │                                                             │
        // │ 前提条件：用户必须先授权                     │
        // │                                                             │
        // │ 实际调用：                                                   │
        // │   DAI.transferFrom(                                         │
        // │       msg.sender,     // 用户地址: 0x...abcd                │
        // │       address(this),  // 套利合约地址                       │
        // │       10,000 * 1e18   // 10,000 DAI                        │
        // │   )                                                         │
        // │                                                             │
        // │ 执行后状态变化：                                             │
        // │   用户 DAI 余额: 10,000 → 0                                │
        // │   合约 DAI 余额: 0 → 10,000                                │
        // └─────────────────────────────────────────────────────────────┘
        IERC20(params.tokenIn)
            .transferFrom(msg.sender, address(this), params.amountIn);

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 2：执行套利逻辑                                         │
        // │                                                             │
        // │ 调用内部函数 _swap，执行两次交换：                           │
        // │   1. Uniswap:  DAI → WETH (便宜买入)                        │
        // │   2. Sushiswap: WETH → DAI (高价卖出)                       │
        // │                                                             │
        // │ 返回值：                                                     │
        // │   amountOut = 10,132 DAI (最终换回的数量)                   │
        // └─────────────────────────────────────────────────────────────┘
        uint256 amountOut = _swap(params);

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 3：计算利润                                             │
        // │                                                             │
        // │ profit = amountOut - amountIn                               │
        // │        = 10,132 DAI - 10,000 DAI                           │
        // │        = 132 DAI                                            │
        // │                                                             │
        // │ 注意：如果 amountOut < amountIn，这里会下溢出导致交易失败   │
        // │ 这是一种保护机制，避免执行亏损交易                           │
        // └─────────────────────────────────────────────────────────────┘
        uint256 profit = amountOut - params.amountIn;

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 4：验证利润是否满足最小要求                             │
        // │                                                             │
        // │ require(132 >= 1) → 通过                                    │
        // │                                                             │
        // │ 如果 profit < minProfit：                                    │
        // │   • 交易回滚                                     │
        // │   • 所有状态恢复到交易前                                     │
        // │   • Gas 费用由调用者承担                                     │
        // │                                                             │
        // │ 作用：                                                       │
        // │   1. 防止执行无意义的低利润交易（Gas 成本可能高于利润）      │
        // │   2. 给用户一个可控的风险/收益阈值                           │
        // └─────────────────────────────────────────────────────────────┘
        require(profit >= params.minProfit, "profit less than min ");

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 5：返还本金 + 利润给用户                                │
        // │                                                             │
        // │ 实际调用：                                                   │
        // │   DAI.transfer(                                             │
        // │       msg.sender,   // 用户地址                             │
        // │       10,132 DAI    // 本金 + 利润                         │
        // │   )                                                         │
        // │                                                             │
        // │ 执行后状态变化：                                             │
        // │   用户 DAI 余额: 0 → 10,132 DAI                            │
        // │   合约 DAI 余额: 10,132 → 0                                │
        // │                                                             │
        // │ ★ 安全提示：合约不应该保留任何代币，所有资金都返回给用户     │
        // └─────────────────────────────────────────────────────────────┘
        IERC20(params.tokenIn).transfer(msg.sender, amountOut);
    }

    // ============================================================
    // Exercise 2: 闪电贷套利
    //
    // 优势：不需要自有资金！
    // 原理：先借后还，同交易内完成
    // ============================================================
    /**
     * @notice 发起闪电贷套利
     *
     * ╔═════════════════════════════════════════════════════════════════╗
     * ║                    闪电贷原理图解                              ║
     * ╠═════════════════════════════════════════════════════════════════╣
     * ║                                                                 ║
     * ║  用户 ────(1)调用 flashSwap()────→ 套利合约                     ║
     * ║                                        │                        ║
     * ║                                        │ (2) 请求闪电贷          ║
     * ║                                        ↓                        ║
     * ║                               Uniswap Pair                     ║
     * ║                               (DAI/MKR 池)                     ║
     * ║                                        │                        ║
     * ║                     (3) 发送 10 DAI    │   (4) 回调              ║
     * ║                     ←─────────────────┼─── uniswapV2Call ───→  ║
     * ║                                        │                        ║
     * ║                                        │   (5) 执行套利          ║
     * ║                                        │   10 DAI → 10.2 DAI    ║
     * ║                                        │                        ║
     * ║                                        │   (6) 归还贷款          ║
     * ║                                        │   10.03 DAI + 手续费    ║
     * ║                                        │                        ║
     * ║                                        │   (7) 发送利润          ║
     * ║     用户 ←────────────────────────────┼─── 0.17 DAI            ║
     * ║                                                                 ║
     * ╚═════════════════════════════════════════════════════════════════╝
     *
     * @param pair 闪电贷来源的交易对地址
     *             例如：0x517F9dD285e75b599234F7221227339478d0FcC8 (DAI/MKR)
     * @param isToken0 要借入的代币是否是 token0
     *                 在 DAI/MKR 交易对中：
     *                 - token0 = DAI (0x6B175474...)
     *                 - token1 = MKR
     *                 - 所以借 DAI 时 isToken0 = true
     * @param params 套利参数
     */
    function flashSwap(address pair, bool isToken0, SwapParams calldata params)
        external
    {
        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 1：编码回调数据                                         │
        // │                                                             │
        // │ 我们需要把以下信息传递给回调函数：                           │
        // │   1. caller: 调用者地址（最终接收利润的人）                  │
        // │   2. pair: 闪电贷来源（还款时需要知道地址）                  │
        // │   3. params: 套利参数                                       │
        // │                                                             │
        // │ abi.encode 打包数据：                                       │
        // │   bytes data = abi.encode(                                  │
        // │       msg.sender,  // 用户地址: 0x...user                   │
        // │       pair,        // DAI/MKR 交易对                        │
        // │       params       // SwapParams 结构体                     │
        // │   )                                                         │
        // │                                                             │
        // │ 编码后的 data 长度约 320+ 字节                              │
        // └─────────────────────────────────────────────────────────────┘
        bytes memory data = abi.encode(msg.sender, pair, params);

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 2：调用 Pair 的 swap 函数发起闪电贷                     │
        // │                                                             │
        // │ 关键点：data 参数非空 → 触发闪电贷回调                       │
        // │                                                             │
        // │ 调用 IUniswapV2Pair.swap：                                  │
        // │   • amount0Out: isToken0 ? 10 DAI : 0                       │
        // │               = 10 * 1e18 (借入 token0)                     │
        // │   • amount1Out: isToken0 ? 0 : 10 DAI                       │
        // │               = 0 (不借入 token1)                           │
        // │   • to: address(this) (套利合约接收代币)                     │
        // │   • data: 非空 → 触发回调                                   │
        // │                                                             │
        // │ Pair 合约执行流程：                                          │
        // │   1. 检查：amount0Out 或 amount1Out > 0                     │
        // │   2. 更新储备（虚拟扣减）：reserve -= amountOut              │
        // │   3. 转账代币给 to：pair → arb (10 DAI)                     │
        // │   4. 因为 data 非空，调用回调：                              │
        // │      arb.uniswapV2Call(pair, amount0Out, amount1Out, data)  │
        // │   5. 回调返回后，检查储备是否足够                            │
        // │      （确保贷款已归还 + 手续费）                             │
        // │   6. 更新价格累积器（用于 TWAP）                            │
        // │   7. 触发 Sync 事件                                         │
        // └─────────────────────────────────────────────────────────────┘
        IUniswapV2Pair(pair)
            .swap({
                amount0Out: isToken0 ? params.amountIn : 0, // 借入 10 DAI
                amount1Out: isToken0 ? 0 : params.amountIn, // 不借 MKR
                to: address(this),
                data: data // 非空 = 闪电贷模式
            });
    }

    /**
     * @notice 闪电贷回调函数
     * @dev 当调用 pair.swap 并传入非空 data 时会被调用
     *
     * ╔═════════════════════════════════════════════════════════════════╗
     * ║  闪电贷回调执行流程（带实际数据）：                              ║
     * ╠═════════════════════════════════════════════════════════════════╣
     * ║                                                                 ║
     * ║  【接收参数】                                                   ║
     * ║  • sender: 调用 swap 的地址（套利合约地址）                    ║
     * ║  • amount0Out: 10 DAI (借出的 token0)                         ║
     * ║  • amount1Out: 0 (没有借出 token1)                            ║
     * ║  • data: 编码的                        ║
     * ║                                                                 ║
     * ║  【解码数据】                                                   ║
     * ║  • caller: 用户地址                                           ║
     * ║  • pair: DAI/MKR 交易对                                       ║
     * ║  • params: SwapParams                                         ║
     * ║                                                                 ║
     * ║  【执行套利】                                                   ║
     * ║  _swap: 10 DAI → 10.2 DAI                                     ║
     * ║    1. Uniswap: 10 DAI → 0.00497 WETH                         ║
     * ║    2. Sushiswap: 0.00497 WETH → 10.2 DAI                     ║
     * ║                                                                 ║
     * ║  【计算还款】                                                   ║
     * ║  本金: 10 DAI                                                 ║
     * ║  手续费: (10 * 3) / 997 + 1 = 0.03 DAI                        ║
     * ║  还款总额: 10.03 DAI                                           ║
     * ║                                                                 ║
     * ║  【计算利润】                                                   ║
     * ║  profit = 10.2 - 10.03 = 0.17 DAI                             ║
     * ║                                                                 ║
     * ║  【分配资金】                                                   ║
     * ║  • 归还 pair: 10.03 DAI                                       ║
     * ║  • 发送用户: 0.17 DAI (利润)                                  ║
     * ║                                                                 ║
     * ║  【验证通过】                                                   ║
     * ║  Pair 检查储备恢复，交易成功                                   ║
     * ║                                                                 ║
     * ╚═════════════════════════════════════════════════════════════════╝
     */
    function uniswapV2Call(
        address sender, // 调用 swap 的地址（通常是 address(this)）
        uint256 amount0Out, // 借出的 token0 数量：10 DAI
        uint256 amount1Out, // 借出的 token1 数量：0
        bytes calldata data // 编码的回调数据
    ) external {
        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 1：解码回调数据                                         │
        // │                                                             │
        // │ abi.decode 解包数据：                                       │
        // │   (caller, pair, params) = abi.decode(                     │
        // │       data,                                                │
        // │       (address, address, SwapParams)                       │
        // │   )                                                         │
        // │                                                             │
        // │ 解码结果：                                                   │
        // │   caller = 0x...user (原始调用者)                           │
        // │   pair = 0x517F9dD285...DAI/MKR (贷款来源)                  │
        // │   params = SwapParams{...}                                  │
        // └─────────────────────────────────────────────────────────────┘
        (address caller, address pair, SwapParams memory params) =
            abi.decode(data, (address, address, SwapParams));

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 2：执行套利逻辑                                         │
        // │                                                             │
        // │ _swap 内部执行：                                             │
        // │   1. Uniswap: 10 DAI → WETH (假设得到 0.00497 WETH)         │
        // │   2. Sushiswap: WETH → DAI (假设得到 10.2 DAI)             │
        // │                                                             │
        // │ 返回：amountOut = 10.2 DAI                                  │
        // │                                                             │
        // │ 此时合约持有：10.2 DAI                                      │
        // │ 需要归还：10.03 DAI                                         │
        // │ 剩余利润：0.17 DAI                                          │
        // └─────────────────────────────────────────────────────────────┘
        uint256 amountOut = _swap(params);

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 3：计算闪电贷手续费                                     │
        // │                                                             │
        // │ Uniswap V2 手续费公式：                                      │
        // │   fee = amountIn * 3 / 997                                  │
        // │                                                             │
        // │ 为什么是 3/997？                                             │
        // │   • 交易手续费 = 0.3% = 3/1000                              │
        // │   • 但实际计算时用 3/997，原因：                             │
        // │     手续费是从输入金额中扣除的，                             │
        // │     所以有效交易金额 = amountIn * (1 - 0.003)               │
        // │     反推手续费 = amountIn * 0.003 / 0.997                   │
        // │                 = amountIn * 3 / 997                        │
        // │                                                             │
        // │ 实际计算：                                                   │
        // │   fee = (10 * 1e18 * 3) / 997 + 1                          │
        // │        = 30,097,909,472,899,902 ≈ 0.0301 DAI               │
        // │                                                             │
        // │ ★ +1 是为了向上取整，确保 Pair 的储备不会减少                │
        // └─────────────────────────────────────────────────────────────┘
        uint256 fee = ((params.amountIn * 3) / 997) + 1; // ≈ 0.03 DAI

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 4：计算还款总额                                         │
        // │                                                             │
        // │ amountToRepay = amountIn + fee                              │
        // │               = 10 DAI + 0.03 DAI                           │
        // │               = 10.03 DAI                                   │
        // │                                                             │
        // │ 这是必须归还给 Pair 的最小金额                               │
        // └─────────────────────────────────────────────────────────────┘
        uint256 amountToRepay = params.amountIn + fee;

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 5：计算利润                                             │
        // │                                                             │
        // │ profit = amountOut - amountToRepay                          │
        // │        = 10.2 DAI - 10.03 DAI                               │
        // │        = 0.17 DAI                                           │
        // │                                                             │
        // │ 如果 profit < 0（即套利失败），这里会下溢出                  │
        // │ 交易自动回滚，闪电贷也会被取消                               │
        // └─────────────────────────────────────────────────────────────┘
        uint256 profit = amountOut - amountToRepay;

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 6：验证利润是否满足最小要求                             │
        // │                                                             │
        // │ require(0.17 >= 0.000000000000000001) → 通过               │
        // │                                                             │
        // │ 如果验证失败：                                               │
        // │   • 整个交易回滚                                             │
        // │   • 闪电贷借款也会被取消（好像从来没借过）                   │
        // │   • Gas 由调用者承担                                         │
        // └─────────────────────────────────────────────────────────────┘
        require(profit >= params.minProfit, "profit less than minProfit");

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 7：归还闪电贷                                           │
        // │                                                             │
        // │ 转账给 Pair 合约：                                           │
        // │   DAI.transfer(pair, 10.03 DAI)                              │
        // │                                                             │
        // │ Pair 合约会验证：                                            │
        // │   reserveDAI_new >= reserveDAI_old + fee                    │
        // │                                                             │
        // │ 即：归还的金额必须 ≥ 借款 + 手续费                           │
        // │                                                             │
        // │ 执行后合约余额：10.2 - 10.03 = 0.17 DAI                     │
        // └─────────────────────────────────────────────────────────────┘
        IERC20(params.tokenIn).transfer(address(pair), amountToRepay);

        // ┌─────────────────────────────────────────────────────────────┐
        // │ 步骤 8：发送利润给原始调用者                                 │
        // │                                                             │
        // │ 转账给用户：                                                 │
        // │   DAI.transfer(caller, 0.17 DAI)                            │
        // │                                                             │
        // │ 执行后合约余额：0 DAI                                        │
        // │ 用户收益：0.17 DAI（无本金投入，纯利润！）                   │
        // │                                                             │
        // │ ★ 闪电贷的优势：                                            │
        // │   - 不需要自有资金                                          │
        // │   - 无风险套利（失败则回滚）                                │
        // │   - 可以放大杠杆（借入大额资金）                            │
        // └─────────────────────────────────────────────────────────────┘
        IERC20(params.tokenIn).transfer(caller, profit);
    }
}
