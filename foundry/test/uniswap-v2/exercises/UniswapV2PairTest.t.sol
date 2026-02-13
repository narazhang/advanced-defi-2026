// SPDX-License-Identifier: MIT
// 许可证声明：MIT 开源许可证
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {IERC20} from "../../../src/interfaces/IERC20.sol";

// 导入ERC20代币标准接口，用于代币转账、余额查询等操作

import {UniswapV2Pair} from "../../../src/uniswap-v2/core/UniswapV2Pair.sol";

import {ERC20} from "../../../src/ERC20.sol";

import {
    UniswapV2Factory
} from "../../../src/uniswap-v2/core/UniswapV2Factory.sol";

contract ERC20Mintable is ERC20 {
    constructor(string memory _name, string memory _symbol, uint8 _decimals)
        ERC20(_name, _symbol, _decimals)
    {}

    function mint(uint256 _amount) public {
        balanceOf[msg.sender] += _amount;
        totalSupply += _amount;
        emit Transfer(address(0), msg.sender, _amount);
    }
}

contract UniswapV2PairTest is Test {
    UniswapV2Pair pair;
    UniswapV2Factory factory;
    ERC20Mintable token0;
    ERC20Mintable token1;

    function setUp() public {
        token0 = new ERC20Mintable("Token A", "TA", 18);
        token1 = new ERC20Mintable("Token B", "TB", 18);

        factory = new UniswapV2Factory(address(this));

        address pairAddress =
            factory.createPair(address(token0), address(token1));
        pair = UniswapV2Pair(pairAddress);

        token0.mint(10 ether);
        token1.mint(10 ether);
    }

    function testMintBootstrap() public {
        token0.transfer(address(pair), 1 ether);
        token1.transfer(address(pair), 1 ether);

        pair.mint(address(this));

        assertEq(pair.balanceOf(address(this)), 1 ether - 1000);
        assertReserves(1 ether, 1 ether);
        assertEq(pair.totalSupply(), 1 ether);

        console2.log(pair.totalSupply(), pair.balanceOf(address(this)));
    }

    function testMintTwoBootstrap() public {
        token0.transfer(address(pair), 1 ether);
        token1.transfer(address(pair), 1 ether);

        pair.mint(address(this));

        assertEq(pair.balanceOf(address(this)), 1 ether - 1000);
        assertReserves(1 ether, 1 ether);
        assertEq(pair.totalSupply(), 1 ether);

        console2.log(pair.totalSupply(), pair.balanceOf(address(this)));

        /*//////////////////////////////////////////////////////////////
                                    TWO ADD
        //////////////////////////////////////////////////////////////*/

        token0.transfer(address(pair), 2 ether);
        token1.transfer(address(pair), 2 ether);

        pair.mint(address(this));
        assertReserves(3 ether, 3 ether);
        assertEq(pair.balanceOf(address(this)), 3 ether - 1000);
        assertEq(pair.totalSupply(), 3 ether);

        console2.log(pair.totalSupply(), pair.balanceOf(address(this)));
    }

    function assertReserves(uint112 reserve0, uint112 reserve1) internal view {
        (uint112 _reserve0, uint112 _reserve1,) = pair.getReserves();
        assertEq(_reserve0, reserve0);
        assertEq(_reserve1, reserve1);
    }

    function testBurn() public {
        token0.transfer(address(pair), 1 ether);
        token1.transfer(address(pair), 1 ether);

        pair.mint(address(this));

        uint256 liquidity = pair.balanceOf(address(this));
        console2.log(liquidity);
        pair.transfer(address(pair), liquidity);

        pair.burn(address(this));

        assertEq(pair.balanceOf(address(pair)), 0);

        assertReserves(1000, 1000);
        assertEq(token0.balanceOf(address(this)), 10 ether - 1000);
        assertEq(token1.balanceOf(address(this)), 10 ether - 1000);
        console2.log(
            token0.balanceOf(address(this)), token1.balanceOf(address(this))
        );
    }
}
