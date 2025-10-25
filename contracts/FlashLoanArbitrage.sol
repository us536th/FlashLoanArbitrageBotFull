// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@aave/core-v3/contracts/flashloan/base/FlashLoanSimpleReceiverBase.sol";
import "@aave/core-v3/contracts/interfaces/IPool.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@uniswap/v2-periphery/contracts/interfaces/IUniswapV2Router02.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

interface ICurve {
    function exchange(int128 i, int128 j, uint256 dx, uint256 min_dy) external returns (uint256);
}

interface IBalancerVault {
    struct SingleSwap {
        bytes32 poolId;
        uint8 kind;
        address assetIn;
        address assetOut;
        uint256 amount;
        bytes userData;
    }
    struct FundManagement {
        address sender;
        bool fromInternalBalance;
        address recipient;
        bool toInternalBalance;
    }

    function swap(
        SingleSwap calldata,
        FundManagement calldata,
        uint256 limit,
        uint256 deadline
    ) external payable returns (uint256);
}

contract FlashLoanArbitrage is FlashLoanSimpleReceiverBase, Ownable {
    enum DEX { UNISWAP, SUSHISWAP, CURVE, BALANCER }

    address public WETH;
    IUniswapV2Router02 public uniswap;
    IUniswapV2Router02 public sushiswap;
    address public curvePool;
    IBalancerVault public balancerVault;

    constructor(
        address _aavePool,
        address _weth,
        address _uniswap,
        address _sushiswap,
        address _curvePool,
        address _balancerVault
    )
        FlashLoanSimpleReceiverBase(IPool(_aavePool))
    {
        WETH = _weth;
        uniswap = IUniswapV2Router02(_uniswap);
        sushiswap = IUniswapV2Router02(_sushiswap);
        curvePool = _curvePool;
        balancerVault = IBalancerVault(_balancerVault);
    }

    function executeArbitrage(
        address token,
        uint256 amount,
        DEX buyDex,
        DEX sellDex
    ) external onlyOwner {
        POOL.flashLoanSimple(
            address(this),
            token,
            amount,
            abi.encode(token, amount, buyDex, sellDex),
            0
        );
    }

    function executeOperation(
        address asset,
        uint256 amount,
        uint256 premium,
        address initiator,
        bytes calldata params
    ) external override returns (bool) {
        (address token, uint256 loanAmount, DEX buyDex, DEX sellDex) = abi.decode(params, (address, uint256, DEX, DEX));

        IERC20(token).approve(address(uniswap), loanAmount);
        IERC20(token).approve(address(sushiswap), loanAmount);
        IERC20(token).approve(curvePool, loanAmount);
        IERC20(token).approve(address(balancerVault), loanAmount);

        uint256 received = _trade(token, loanAmount, buyDex, sellDex);
        uint256 totalDebt = amount + premium;

        require(received > totalDebt, "No profit");

        IERC20(token).approve(address(POOL), totalDebt);
        IERC20(token).transfer(owner(), received - totalDebt);

        return true;
    }

    function _trade(
        address token,
        uint256 amount,
        DEX buyDex,
        DEX sellDex
    ) internal returns (uint256) {
        address[] memory path = new address[](2);
        path[0] = token;
        path[1] = WETH;

        uint256 ethAmount;

        if (buyDex == DEX.UNISWAP) {
            uint[] memory amounts = uniswap.swapExactTokensForETH(amount, 0, path, address(this), block.timestamp);
            ethAmount = amounts[1];
        } else if (buyDex == DEX.SUSHISWAP) {
            uint[] memory amounts = sushiswap.swapExactTokensForETH(amount, 0, path, address(this), block.timestamp);
            ethAmount = amounts[1];
        } else if (buyDex == DEX.CURVE) {
            ethAmount = ICurve(curvePool).exchange(0, 1, amount, 0);
        } else if (buyDex == DEX.BALANCER) {
            IBalancerVault.SingleSwap memory swap = IBalancerVault.SingleSwap({
                poolId: 0x00,
                kind: 0,
                assetIn: token,
                assetOut: WETH,
                amount: amount,
                userData: ""
            });

            IBalancerVault.FundManagement memory funds = IBalancerVault.FundManagement({
                sender: address(this),
                fromInternalBalance: false,
                recipient: payable(address(this)),
                toInternalBalance: false
            });

            ethAmount = balancerVault.swap(swap, funds, 0, block.timestamp);
        }

        path = new address[](2);
        path[0] = WETH;
        path[1] = token;

        IERC20(WETH).approve(address(uniswap), ethAmount);
        IERC20(WETH).approve(address(sushiswap), ethAmount);

        uint256 received;

        if (sellDex == DEX.UNISWAP) {
            uint[] memory amountsOut = uniswap.swapExactETHForTokens{value: ethAmount}(0, path, address(this), block.timestamp);
            received = amountsOut[amountsOut.length - 1];
        } else if (sellDex == DEX.SUSHISWAP) {
            uint[] memory amountsOut = sushiswap.swapExactETHForTokens{value: ethAmount}(0, path, address(this), block.timestamp);
            received = amountsOut[amountsOut.length - 1];
        } else if (sellDex == DEX.CURVE) {
            received = ICurve(curvePool).exchange(1, 0, ethAmount, 0);
        } else if (sellDex == DEX.BALANCER) {
            IBalancerVault.SingleSwap memory swapOut = IBalancerVault.SingleSwap({
                poolId: 0x00,
                kind: 0,
                assetIn: WETH,
                assetOut: token,
                amount: ethAmount,
                userData: ""
            });

            IBalancerVault.FundManagement memory funds = IBalancerVault.FundManagement({
                sender: address(this),
                fromInternalBalance: false,
                recipient: payable(address(this)),
                toInternalBalance: false
            });

            received = balancerVault.swap(swapOut, funds, 0, block.timestamp);
        }

        return received;
    }

    receive() external payable {}
}
