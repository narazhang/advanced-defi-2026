// SPDX-License-Identifier: MIT
pragma solidity >=0.4 <0.9;

import {
    IUniswapV2Pair
} from "../../../src/interfaces/uniswap-v2/IUniswapV2Pair.sol";
import {FixedPoint} from "../../../src/uniswap-v2/FixedPoint.sol";

// Modified from https://github.com/Uniswap/v2-periphery/blob/master/contracts/examples/ExampleOracleSimple.sol
// 修改自 https://github.com/Uniswap/v2-periphery/blob/master/contracts/examples/ExampleOracleSimple.sol
// Do not use this contract in production
// 不要在生产环境中使用此合约
contract UniswapV2Twap {
    using FixedPoint for *;

    // Minimum wait time in seconds before the function update can be called again
    // 调用 update 函数前必须等待的最短时间（秒）
    // TWAP of time > MIN_WAIT
    // TWAP 的时间窗口必须大于 MIN_WAIT，以防止价格操纵
    uint256 private constant MIN_WAIT = 300;

    IUniswapV2Pair public immutable pair;
    address public immutable token0;
    address public immutable token1;

    // Cumulative prices are uq112x112 price * seconds
    // 累积价格：价格 × 时间（秒）的累积值
    uint256 public price0CumulativeLast;
    uint256 public price1CumulativeLast;
    // Last timestamp the cumulative prices were updated
    // 上次更新累积价格时的时间戳
    uint32 public updatedAt;

    // TWAP of token0 and token1
    // 时间加权平均价格 (TWAP)
    // range: [0, 2**112 - 1]
    // 取值范围: [0, 2**112 - 1]
    // resolution: 1 / 2**112
    // 精度: 1 / 2**112
    // TWAP of token0 in terms of token1
    // price0Avg：以 token1 计价的 token0 的平均价格
    FixedPoint.uq112x112 public price0Avg;
    // TWAP of token1 in terms of token0
    // price1Avg：以 token0 计价的 token1 的平均价格
    FixedPoint.uq112x112 public price1Avg;

    // Exercise 1
    // 练习 1：构造函数
    constructor(address _pair) {
        // 1. Set pair contract from constructor input
        // 1. 从构造函数参数设置交易对合约地址
        pair = IUniswapV2Pair(_pair);
        // 2. Set token0 and token1 from pair contract
        // 2. 从交易对合约中获取并设置 token0 和 token1 地址
        token0 = pair.token0();
        token1 = pair.token1();
        // 3. Store price0CumulativeLast and price1CumulativeLast from pair contract
        // 3. 从交易对合约获取当前的累积价格 price0CumulativeLast 和 price1CumulativeLast
        price0CumulativeLast = pair.price0CumulativeLast();
        price1CumulativeLast = pair.price1CumulativeLast();

        // 4. Call pair.getReserve to get last timestamp the reserves were updated
        //    and store it into the state variable updatedAt
        // 4. 调用 pair.getReserves() 获取储备量最后一次更新的时间戳
        //    并将其存储到状态变量 updatedAt 中
        (,, updatedAt) = pair.getReserves();
    }

    // Exercise 2
    // 练习 2：计算累积价格
    // Calculates cumulative prices up to current timestamp
    // 计算到当前时间戳为止的累积价格
    function _getCurrentCumulativePrices()
        internal
        view
        returns (uint256 price0Cumulative, uint256 price1Cumulative)
    {
        // 1. Get latest cumulative prices from the pair contract
        // 1. 从交易对合约获取最新的累积价格（price0Cumulative 和 price1Cumulative）
        price0Cumulative = pair.price0CumulativeLast();
        price1Cumulative = pair.price1CumulativeLast();

        // If current block timestamp > last timestamp reserves were updated,
        // calculate cumulative prices until current time.
        // Otherwise return latest cumulative prices retrieved from the pair contract.
        // 如果当前区块时间戳 > 储备量最后更新的时间戳，
        // 则计算从上次更新到当前时间的累积价格。
        // 否则直接返回从交易对合约获取的最新累积价格。

        // 2. Get reserves and last timestamp the reserves were updated from
        //    the pair contract
        // 2. 从交易对合约获取储备量和储备量最后更新的时间戳
        (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast) =
            pair.getReserves();

        // 3. Cast block.timestamp to uint32
        // 3. 将 block.timestamp 转换为 uint32 类型（只取低32位）
        uint32 blockTimestamp = uint32(block.timestamp);
        if (blockTimestampLast != blockTimestamp) {
            // 4. Calculate elapsed time
            // 4. 计算经过的时间（秒）
            uint32 dt = blockTimestamp - blockTimestampLast;

            // Addition overflow is desired
            // 加法溢出是预期行为（因为累积价格会不断累加）
            unchecked {
                // 5. Add spot price * elapsed time to cumulative prices.
                //    - Use FixedPoint.fraction to calculate spot price.
                //    - FixedPoint.fraction returns UQ112x112, so cast it into uint256.
                //    - Multiply spot price by time elapsed
                // 5. 将"现货价格 × 经过的时间"加到累积价格上
                //    - 使用 FixedPoint.fraction() 计算现货价格（reserve1/reserve0 或 reserve0/reserve1）
                //    - FixedPoint.fraction() 返回 UQ112x112 类型，需要转换为 uint256
                //    - 将现货价格乘以经过的时间，得到这段时间的价格累积值
                price0Cumulative += uint256(
                    FixedPoint.fraction(reserve0, reserve1)._x
                ) * dt;

                price1Cumulative += uint256(
                    FixedPoint.fraction(reserve1, reserve0)._x
                ) * dt;
            }
        }
    }

    // Exercise 3
    // 练习 3：更新累积价格并计算 TWAP
    // Updates cumulative prices
    // 更新累积价格
    function update() external {
        // 1. Cast block.timestamp to uint32
        // 1. 将当前区块时间戳 block.timestamp 转换为 uint32 类型
        uint32 blockTimestamp = uint32(block.timestamp);
        // 2. Calculate elapsed time since last time cumulative prices were
        //    updated in this contract
        // 2. 计算自上次在本合约中更新累积价格以来经过的时间（秒）
        uint32 dt = blockTimestamp - updatedAt;
        // 3. Require time elapsed >= MIN_WAIT
        // 3. 要求经过时间 >= MIN_WAIT（防止价格操纵，确保有足够的时间窗口）
        require(dt >= MIN_WAIT, "dt < min wait");
        // 4. Call the internal function _getCurrentCumulativePrices to get
        //    current cumulative prices
        // 4. 调用内部函数 _getCurrentCumulativePrices 获取当前累积价格
        (uint256 price0Cumulative, uint256 price1Cumulative) =
            _getCurrentCumulativePrices();

        // Overflow is desired, casting never truncates
        // 溢出是预期行为，类型转换不会截断数据
        // https://docs.uniswap.org/contracts/v2/guides/smart-contract-integration/building-an-oracle
        // Subtracting between two cumulative price values will result in
        // a number that fits within the range of uint256 as long as the
        // observations are made for periods of max 2^32 seconds, or ~136 years
        // 两个累积价格值相减的结果会适配 uint256 的范围，只要观测时间段
        // 不超过 2^32 秒（约 136 年），就不会出现问题
        unchecked {
            // 5. Calculate TWAP price0Avg and price1Avg
            //    - TWAP = (current cumulative price - last cumulative price) / dt
            //    - Cast TWAP into uint224 and then into FixedPoint.uq112x112
            // 5. 计算 TWAP 时间加权平均价格 price0Avg 和 price1Avg
            //    - TWAP = (当前累积价格 - 上次累积价格) / 经过的时间
            //    - 将 TWAP 转换为 uint224 类型，再转换为 FixedPoint.uq112x112
            price0Avg = FixedPoint.uq112x112(
                uint224((price0Cumulative - price0CumulativeLast) / dt)
            );
            price1Avg = FixedPoint.uq112x112(
                uint224((price1Cumulative - price1CumulativeLast) / dt)
            );
        }

        price0CumulativeLast = price0Cumulative;
        price1CumulativeLast = price1Cumulative;
        updatedAt = blockTimestamp;

        // 6. Update state variables price0CumulativeLast, price1CumulativeLast and updatedAt
        // 6. 更新状态变量 price0CumulativeLast、price1CumulativeLast 和 updatedAt
    }

    // Exercise 4
    // 练习 4：查询价格
    // Returns the amount out corresponding to the amount in for a given token
    // 根据输入代币数量，返回对应的输出代币数量
    function consult(address tokenIn, uint256 amountIn)
        external
        view
        returns (uint256 amountOut)
    {
        // 1. Require tokenIn is either token0 or token1
        // 1. 要求输入的代币地址必须是 token0 或 token1 之一
        require(tokenIn == token0 || tokenIn == token1, "invalid token !");

        // 2. Calculate amountOut
        //    - amountOut = TWAP of tokenIn * amountIn
        //    - Use FixePoint.mul to multiply TWAP of tokenIn with amountIn
        //    - FixedPoint.mul returns uq144x112, use FixedPoint.decode144 to return uint144
        // 2. 计算输出代币数量 amountOut
        //    - amountOut = 输入代币的 TWAP 价格 × 输入数量
        //    - 使用 FixedPoint.mul() 将 TWAP 价格与 amountIn 相乘
        //    - FixedPoint.mul() 返回 uq144x112 类型，使用 FixedPoint.decode144() 转换为 uint144

        if (tokenIn == token0) {
            // Example
            // 示例：
            //   token0 = WETH
            //   token0 = WETH (以太坊)
            //   token1 = USDC
            //   token1 = USDC (美元稳定币)
            //   price0Avg = avg price of WETH in terms of USDC = 2000 USDC / 1 WETH
            //   price0Avg = WETH 的平均价格，以 USDC 计价 = 2000 USDC / 1 WETH
            //   tokenIn = WETH
            //   tokenIn = WETH
            //   amountIn = 2
            //   amountIn = 2 (输入 2 个 WETH)
            //   amountOut = price0Avg * amountIn = 4000 USDC
            //   amountOut = price0Avg × amountIn = 2000 × 2 = 4000 USDC
            amountOut = FixedPoint.mul(price0Avg , amountIn).decode144();
        } else {
            amountOut = FixedPoint.mul(price1Avg , amountIn).decode144();
        }
    }
}
