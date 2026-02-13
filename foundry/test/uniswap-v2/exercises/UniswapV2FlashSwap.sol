// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {
    IUniswapV2Pair
} from "../../../src/interfaces/uniswap-v2/IUniswapV2Pair.sol";
import {IERC20} from "../../../src/interfaces/IERC20.sol";

// 自定义错误：无效的代币地址（不在配对中）
error InvalidToken();
// 自定义错误：不是Uniswap配对合约调用
error NotPair();
// 自定义错误：不是原始调用者
error NotSender();

/**
 * @title UniswapV2FlashSwap
 * @dev Uniswap V2 闪电贷实现合约
 *      允许用户从 Uniswap V2 池中借出代币，无需抵押，只需在同一交易中偿还
 *      闪电贷特点：无需抵押，必须在同一笔交易中归还本息，否则交易回滚
 *
 * 使用场景：
 * 1. 套利：在不同交易所之间利用价格差异获利
 * 2. 清算：清算DeFi协议中的抵押品
 * 3. 再平衡：调整投资组合
 * 4. 跨DEX套利：利用不同DEX之间的价差
 */
contract UniswapV2FlashSwap {
    // immutable 变量在构造函数中设置后不可变，节省gas
    // Uniswap V2 配对合约接口
    IUniswapV2Pair private immutable pair;
    // 配对中的第一个代币地址（按地址字典序排列，较小的地址）
    address private immutable token0;
    // 配对中的第二个代币地址（按地址字典序排列，较大的地址）
    address private immutable token1;

    /**
     * @dev 构造函数
     * @param _pair Uniswap V2 配对合约地址
     *              配对合约包含两个代币的流动性池
     *              例如：ETH/USDT配对，token0=ETH地址，token1=USDT地址
     */
    constructor(address _pair) {
        pair = IUniswapV2Pair(_pair);
        // 从配对合约获取两个代币的地址
        // Uniswap V2 中代币按地址大小排序，确保token0 < token1
        token0 = pair.token0();
        token1 = pair.token1();
    }

    /**
     * @dev 发起闪电贷
     * @param token 借出的代币地址（必须是token0或token1之一）
     * @param amount 借出的代币数量
     *
     * 工作流程：
     * 1. 验证代币是否在配对中
     * 2. 调用 pair.swap() 借出代币
     * 3. pair.swap() 会回调 uniswapV2Call 函数
     * 4. 在 uniswapV2Call 中完成业务逻辑并还款
     *
     * 注意：必须确保调用者（caller）有足够的代币来支付手续费
     */
    function flashSwap(address token, uint256 amount) external {
        // 安全检查：验证代币是否为配对合约支持的代币
        // 防止传入错误的代币地址导致交易失败
        if (token != token0 && token != token1) {
            revert InvalidToken();
        }

        // 1. 确定借出的数量（amount0Out 和 amount1Out）
        // 根据要借的代币类型，设置相应的输出数量
        // 如果借token0，则amount0Out=amount，amount1Out=0
        // 如果借token1，则amount0Out=0，amount1Out=amount
        (uint256 amount0Out, uint256 amount1Out) =
            token == token0 ? (amount, uint256(0)) : (uint256(0), amount);

        // 2. 将代币地址和调用者地址编码为字节数组
        // 这些数据会在回调时被解码，用于验证和还款
        // 调用者是实际使用闪电贷的用户，需要由其支付手续费
        bytes memory data = abi.encode(token, msg.sender);

        // 3. 调用 Uniswap V2 配对合约的 swap 函数
        // 这个函数会：
        // a) 立即将 amount0Out 的 token0 和 amount1Out 的 token1 转给 this 合约
        // b) 如果 data 非空，则调用 to 地址的 uniswapV2Call 回调函数
        // c) 在回调完成后，验证 this 合约是否归还了足够的代币
        //    如果未归还或归还不足，整个交易回滚
        //
        // Uniswap V2 Pair 的 swap 函数签名：
        // function swap(
        //     uint256 amount0Out,      // 输出的token0数量
        //     uint256 amount1Out,      // 输出的token1数量
        //     address to,              // 接收代币的地址
        //     bytes calldata data      // 回调数据
        // ) external;
        pair.swap({
            amount0Out: amount0Out,
            amount1Out: amount1Out,
            to: address(this), // 借出的代币转到本合约
            data: data // 回调数据，包含代币和调用者地址
        });
    }

    /**
     * @dev Uniswap V2 配对合约的回调函数
     *      在 pair.swap() 被调用后，Uniswap V2 会自动调用此函数
     *
     * @param sender 调用 swap 的地址（在正常流程中应该是本合约地址）
     * @param amount0 回调时配对合约中的 token0 数量变化
     * @param amount1 回调时配对合约中的 token1 数量变化
     * @param data 在 swap 时传入的自定义数据（编码的 token 和 caller）
     *
     * 工作流程：
     * 1. 安全检查：验证调用者是配对合约
     * 2. 安全检查：验证 sender 是本合约
     * 3. 解码数据：获取借出的代币和实际调用者
     * 4. 计算手续费：Uniswap V2 收取 0.3% 的手续费
     * 5. 从调用者处收取手续费
     * 6. 归还本金和手续费给配对合约
     *
     * 安全注意事项：
     * - 必须验证 msg.sender 是配对合约，防止恶意调用
     * - 必须验证 sender 是本合约，防止重入攻击
     * - 手续费计算必须精确，向上取整确保足够还款
     *
     * Uniswap V2 手续费计算公式：
     * fee = amount * 3 / 997 + 1
     * 其中 3/997 ≈ 0.003009，略高于 0.3%
     * +1 是为了向上取整，确保还款足够
     */
    function uniswapV2Call(
        address sender,
        uint256 amount0,
        uint256 amount1,
        bytes calldata data
    ) external {
        // 安全检查1：确保调用者是 Uniswap V2 配对合约
        // 防止恶意合约直接调用此函数进行攻击
        if (msg.sender != address(pair)) {
            revert NotPair();
        }

        // 安全检查2：确保 sender 是本合约地址
        // 这防止了以下攻击场景：
        // Alice -> FlashSwap ---- to = FlashSwap ----> UniswapV2Pair
        //                    <-- sender = FlashSwap --
        // Eve ------------ to = FlashSwap -----------> UniswapV2Pair
        //          FlashSwap <-- sender = Eve --------
        // 如果Eve试图将to设为FlashSwap但sender设为自己，这个检查会阻止
        if (sender != address(this)) {
            revert NotSender();
        }

        // 3. 从回调数据中解码出代币地址和实际调用者地址
        // token: 被借出的代币地址
        // caller: 实际发起闪电贷的用户（需要支付手续费）
        (address token, address caller) = (abi.decode(data, (address, address)));

        // 4. 确定借出的数量
        // 由于我们只借一种代币，所以 amount0 和 amount1 中只有一个大于0
        // 根据借的代币类型，确定实际借出数量
        uint256 amount = token == token0 ? amount0 : amount1;

        // 5. 计算闪电贷手续费和需要归还的总金额
        // Uniswap V2 闪电贷手续费：0.3%
        // 计算公式：fee = amount * 3 / 997 + 1
        // 解释：
        //   - 3/997 ≈ 0.003009，略高于 0.3%（3/1000）
        //   - 997 来自 x * y = k 公式，确保价格稳定
        //   - +1 用于向上取整，确保还款金额足够（避免因精度问题导致还款不足）
        //   例如：借 1000 ETH，fee = 1000 * 3 / 997 + 1 = 3 + 1 = 4
        //        需要归还 1000 + 4 = 1004 ETH
        uint256 fee = ((amount * 3) / 997) + 1;
        uint256 amountToRepay = amount + fee; // 本金 + 手续费

        // 6. 从实际调用者处收取闪电贷手续费
        // 调用者必须事先授权本合约可以操作其代币
        // 注意：只收取手续费，本金会从本合约中归还
        // 这意味着调用者只需要准备手续费，不需要准备全额本金
        IERC20(token).transferFrom(caller, address(this), fee);

        // 7. 将本金和手续费归还给 Uniswap V2 配对合约
        // 本合约现在拥有：
        //   - 借出的 amount 数量的代币（来自 swap）
        //   - 从调用者收取的 fee 数量的代币（来自 transferFrom）
        // 合计：amount + fee = amountToRepay
        IERC20(token).transfer(address(pair), amountToRepay);
    }
}
