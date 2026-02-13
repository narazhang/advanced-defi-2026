// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

// 导入Uniswap V2配对合约接口
import {
    IUniswapV2Pair
} from "../../../src/interfaces/uniswap-v2/IUniswapV2Pair.sol";
// 导入ERC20代币接口
import {IERC20} from "../../../src/interfaces/IERC20.sol";

// 自定义错误：无效的代币
error InvalidToken();
// 自定义错误：不是Uniswap配对合约
error NotPair();
// 自定义错误：不是原始调用者
error NotSender();

// Uniswap V2闪电贷合约
contract UniswapV2FlashSwap {
    // 不可变的Uniswap V2配对合约实例
    IUniswapV2Pair private immutable pair;
    // 不可变的token0地址（配对合约中的第一个代币）
    address private immutable token0;
    // 不可变的token1地址（配对合约中的第二个代币）
    address private immutable token1;

    // 构造函数：初始化配对合约和代币地址
    constructor(address _pair) {
        pair = IUniswapV2Pair(_pair);
        token0 = pair.token0(); // 获取token0地址
        token1 = pair.token1(); // 获取token1地址
    }

    // 闪电贷入口函数：发起闪电贷
    function flashSwap(address token, uint256 amount) external {
        // 验证请求的代币必须是配对合约中的代币之一
        if (token != token0 && token != token1) {
            revert InvalidToken();
        }
        // Write your code here
        // Don't change any other code

        // 1. 确定amount0Out和amount1Out的值（决定从配对合约中提取哪些代币）
        (uint256 amount0Out, uint256 amount1Out) =
            token == token0 ? (amount, uint256(0)) : (uint256(0), amount);

        // 2. 将代币地址和调用者(msg.sender)编码为字节数据
        bytes memory data = abi.encode(token, msg.sender);

        // 3. 调用Uniswap V2配对合约的swap函数，发起闪电贷
        pair.swap({
            amount0Out: amount0Out, // 提取的token0数量
            amount1Out: amount1Out, // 提取的token1数量
            to: address(this), // 转账目标地址（本合约）
            data: data // 传递给回调函数的数据
        });
    }

    // Uniswap V2回调函数：处理闪电贷还款
    function uniswapV2Call(
        address sender, // 发起swap的合约地址（本应该等于address(this)）
        uint256 amount0, // 借入的token0数量
        uint256 amount1, // 借入的token1数量
        bytes calldata data // 在swap时传递的数据
    ) external {
        // Write your code here
        // Don't change any other code

        // 1. 验证msg.sender必须是配对合约
        // 防止恶意合约直接调用uniswapV2Call函数绕过闪电贷流程
        // 2. 验证sender必须是本合约
        // Alice -> FlashSwap ---- to = FlashSwap ----> UniswapV2Pair
        //                    <-- sender = FlashSwap --
        // Eve ------------ to = FlashSwap -----------> UniswapV2Pair
        //          FlashSwap <-- sender = Eve --------
        if (msg.sender != address(pair)) {
            revert NotPair();
        }
        // 2. 检查sender是否为本合约（防止跨合约攻击）
        if (sender != address(this)) {
            revert NotSender();
        }
        // 3. 从data中解码出代币地址和原始调用者
        (address token, address caller) = abi.decode(data, (address, address));
        // 4. 确定实际借入的代币数量（amount0和amount1只有一个大于0）
        uint256 amount = token == token0 ? amount0 : amount1;

        // 5. 计算闪电贷费用和需要还款的总额
        // 费用计算公式：borrowed amount * 3 / 997 + 1（向上取整）
        // Uniswap V2闪电贷费率为0.3%
        uint256 fee = ((amount * 3) / 997) + 1;
        uint256 amountToRepay = amount + fee; // 总还款额 = 本金 + 费用

        // 6. 从调用者那里获取闪电贷费用
        IERC20(token).transferFrom(caller, address(this), fee);
        // 7. 向Uniswap V2配对合约偿还本金+费用
        IERC20(token).transfer(address(pair), amountToRepay);
    }
}
