// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/LendingProtocol.sol";
import "../src/AssetManager.sol";
import "../src/PriceOracle.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

// 模拟ERC20代币用于测试
contract MockERC20 is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {}
    
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract LendingProtocolTest is Test {
    // 合约实例
    LendingProtocol lendingProtocol;
    AssetManager assetManager;
    PriceOracle priceOracle;
    
    // 测试代币
    MockERC20 collateralToken; // 抵押品代币
    MockERC20 stablecoin;      // 稳定币
    
    // 测试账户
    address admin = address(1);
    address user1 = address(2);
    address user2 = address(3);
    address liquidator = address(4);
    
    // 常量
    uint256 constant INITIAL_BALANCE = 1000 ether;
    uint256 constant COLLATERAL_PRICE = 100 * 10**18; // $100
    uint256 constant COLLATERAL_RATIO = 150 * 10**16; // 150%
    uint256 constant LIQUIDATION_THRESHOLD = 125 * 10**16; // 125%
    uint256 constant LIQUIDATION_BONUS = 10 * 10**16; // 10%
    
    function setUp() public {
        // 部署合约
        vm.startPrank(admin);
        
        // 部署代币
        collateralToken = new MockERC20("Test Collateral", "TCOL");
        stablecoin = new MockERC20("Test Stablecoin", "TSTABLE");
        
        // 部署预言机
        priceOracle = new PriceOracle(admin);
        
        // 部署资产管理器
        assetManager = new AssetManager(admin);
        
        // 部署借贷协议
        lendingProtocol = new LendingProtocol(
            address(assetManager),
            address(priceOracle),
            address(stablecoin),
            admin
        );
        
        // 设置资产参数
        assetManager.addAsset(
            address(collateralToken),
            COLLATERAL_RATIO,
            LIQUIDATION_THRESHOLD,
            LIQUIDATION_BONUS,
            true
        );
        
        // 设置价格
        priceOracle.updatePrice(address(collateralToken), COLLATERAL_PRICE);
        
        // 铸造代币给测试用户
        collateralToken.mint(user1, INITIAL_BALANCE);
        collateralToken.mint(user2, INITIAL_BALANCE);
        collateralToken.mint(liquidator, INITIAL_BALANCE);
        stablecoin.mint(address(lendingProtocol), INITIAL_BALANCE * 10); // 协议有足够的稳定币
        
        vm.stopPrank();
    }
    
    // 测试存入抵押品
    function testDepositCollateral() public {
        uint256 depositAmount = 10 ether;
        
        vm.startPrank(user1);
        collateralToken.approve(address(lendingProtocol), depositAmount);
        lendingProtocol.depositCollateral(address(collateralToken), depositAmount);
        vm.stopPrank();
        
        // 验证用户金库状态
        (uint256 collateralBalance, uint256 debtBalance) = lendingProtocol.getUserVault(user1, address(collateralToken));
        assertEq(collateralBalance, depositAmount, "Collateral balance should match deposit amount");
        assertEq(debtBalance, 0, "Debt balance should be zero");
        
        // 验证代币转移
        assertEq(collateralToken.balanceOf(address(lendingProtocol)), depositAmount, "Protocol should have received collateral");
    }
    
    // 测试借出稳定币
    function testBorrowStablecoin() public {
        uint256 depositAmount = 10 ether;
        uint256 borrowAmount = 500 ether; // $500 (抵押品价值 = 10 ETH * $100 = $1000，可借 = $1000 * 100 / 150 = $666.67)
        
        // 先存入抵押品
        vm.startPrank(user1);
        collateralToken.approve(address(lendingProtocol), depositAmount);
        lendingProtocol.depositCollateral(address(collateralToken), depositAmount);
        
        // 借出稳定币
        lendingProtocol.borrowStablecoin(address(collateralToken), borrowAmount);
        vm.stopPrank();
        
        // 验证用户金库状态
        (uint256 collateralBalance, uint256 debtBalance) = lendingProtocol.getUserVault(user1, address(collateralToken));
        assertEq(collateralBalance, depositAmount, "Collateral balance should remain unchanged");
        assertEq(debtBalance, borrowAmount, "Debt balance should match borrow amount");
        
        // 验证代币转移
        assertEq(stablecoin.balanceOf(user1), borrowAmount, "User should have received stablecoin");
    }
    
    // 测试超额借款（应该失败）
    function testFailBorrowTooMuch() public {
        uint256 depositAmount = 10 ether;
        uint256 borrowAmount = 700 ether; // $700 (超过最大可借额度 $666.67)
        
        // 先存入抵押品
        vm.startPrank(user1);
        collateralToken.approve(address(lendingProtocol), depositAmount);
        lendingProtocol.depositCollateral(address(collateralToken), depositAmount);
        
        // 尝试借出过多稳定币（应该失败）
        lendingProtocol.borrowStablecoin(address(collateralToken), borrowAmount);
        vm.stopPrank();
    }
    
    // 测试偿还债务
    function testRepayDebt() public {
        uint256 depositAmount = 10 ether;
        uint256 borrowAmount = 500 ether;
        uint256 repayAmount = 300 ether;
        
        // 存入抵押品并借出稳定币
        vm.startPrank(user1);
        collateralToken.approve(address(lendingProtocol), depositAmount);
        lendingProtocol.depositCollateral(address(collateralToken), depositAmount);
        lendingProtocol.borrowStablecoin(address(collateralToken), borrowAmount);
        
        // 偿还部分债务
        stablecoin.approve(address(lendingProtocol), repayAmount);
        lendingProtocol.repayDebt(address(collateralToken), repayAmount);
        vm.stopPrank();
        
        // 验证用户金库状态
        (uint256 collateralBalance, uint256 debtBalance) = lendingProtocol.getUserVault(user1, address(collateralToken));
        assertEq(collateralBalance, depositAmount, "Collateral balance should remain unchanged");
        assertEq(debtBalance, borrowAmount - repayAmount, "Debt balance should be reduced by repay amount");
    }
    
    // 测试提取抵押品
    function testWithdrawCollateral() public {
        uint256 depositAmount = 10 ether;
        uint256 borrowAmount = 300 ether;
        uint256 withdrawAmount = 4 ether; // 提取后剩余 6 ETH，价值 $600，债务 $300，健康因子 = 600/300 = 2 > 1.5
        
        // 存入抵押品并借出稳定币
        vm.startPrank(user1);
        collateralToken.approve(address(lendingProtocol), depositAmount);
        lendingProtocol.depositCollateral(address(collateralToken), depositAmount);
        lendingProtocol.borrowStablecoin(address(collateralToken), borrowAmount);
        
        // 提取部分抵押品
        lendingProtocol.withdrawCollateral(address(collateralToken), withdrawAmount);
        vm.stopPrank();
        
        // 验证用户金库状态
        (uint256 collateralBalance, uint256 debtBalance) = lendingProtocol.getUserVault(user1, address(collateralToken));
        assertEq(collateralBalance, depositAmount - withdrawAmount, "Collateral balance should be reduced");
        assertEq(debtBalance, borrowAmount, "Debt balance should remain unchanged");
        
        // 验证代币转移
        assertEq(collateralToken.balanceOf(user1), INITIAL_BALANCE - depositAmount + withdrawAmount, "User should have received withdrawn collateral");
    }
    
    // 测试过度提取抵押品（应该失败）
    function testFailWithdrawTooMuch() public {
        uint256 depositAmount = 10 ether;
        uint256 borrowAmount = 300 ether;
        uint256 withdrawAmount = 6 ether; // 提取后剩余 4 ETH，价值 $400，债务 $300，健康因子 = 400/300 = 1.33 < 1.5
        
        // 存入抵押品并借出稳定币
        vm.startPrank(user1);
        collateralToken.approve(address(lendingProtocol), depositAmount);
        lendingProtocol.depositCollateral(address(collateralToken), depositAmount);
        lendingProtocol.borrowStablecoin(address(collateralToken), borrowAmount);
        
        // 尝试提取过多抵押品（应该失败）
        lendingProtocol.withdrawCollateral(address(collateralToken), withdrawAmount);
        vm.stopPrank();
    }
    
    // 测试清算
    function testLiquidation() public {
        uint256 depositAmount = 10 ether;
        uint256 borrowAmount = 600 ether; // 接近最大可借额度
        
        // 用户1存入抵押品并借出稳定币
        vm.startPrank(user1);
        collateralToken.approve(address(lendingProtocol), depositAmount);
        lendingProtocol.depositCollateral(address(collateralToken), depositAmount);
        lendingProtocol.borrowStablecoin(address(collateralToken), borrowAmount);
        vm.stopPrank();
        
        // 抵押品价格下跌50%，使健康因子低于清算阈值
        vm.prank(admin);
        priceOracle.updatePrice(address(collateralToken), COLLATERAL_PRICE / 2); // $50
        
        // 清算人准备清算
        uint256 debtToRepay = 300 ether; // 偿还一半债务
        
        vm.startPrank(liquidator);
        stablecoin.approve(address(lendingProtocol), debtToRepay);
        
        // 记录清算前的余额
        uint256 liquidatorCollateralBefore = collateralToken.balanceOf(liquidator);
        
        // 执行清算
        lendingProtocol.liquidate(user1, address(collateralToken), debtToRepay);
        vm.stopPrank();
        
        // 验证用户金库状态
        (uint256 collateralBalance, uint256 debtBalance) = lendingProtocol.getUserVault(user1, address(collateralToken));
        assertEq(debtBalance, borrowAmount - debtToRepay, "Debt should be reduced by repaid amount");
        
        // 计算应该获得的抵押品数量（包括清算奖励）
        // 偿还300美元债务，按照新价格$50，相当于6 ETH，再加上10%奖励，总共6.6 ETH
        uint256 expectedCollateralReceived = (debtToRepay * 1e18 / (COLLATERAL_PRICE / 2)) * (1e18 + LIQUIDATION_BONUS) / 1e18;
        
        // 验证清算人获得的抵押品
        uint256 liquidatorCollateralAfter = collateralToken.balanceOf(liquidator);
        assertEq(liquidatorCollateralAfter - liquidatorCollateralBefore, expectedCollateralReceived, "Liquidator should receive correct collateral amount");
    }
    
    // 测试健康因子计算
    function testHealthFactor() public {
        uint256 depositAmount = 10 ether;
        uint256 borrowAmount = 500 ether;
        
        // 存入抵押品并借出稳定币
        vm.startPrank(user1);
        collateralToken.approve(address(lendingProtocol), depositAmount);
        lendingProtocol.depositCollateral(address(collateralToken), depositAmount);
        lendingProtocol.borrowStablecoin(address(collateralToken), borrowAmount);
        vm.stopPrank();
        
        // 计算预期健康因子
        // 抵押品价值 = 10 ETH * $100 = $1000
        // 债务价值 = $500
        // 抵押率 = 150%
        // 健康因子 = (1000 * 100) / (500 * 150) = 1.33
        uint256 expectedHealthFactor = (depositAmount * COLLATERAL_PRICE * 100) / (borrowAmount * COLLATERAL_RATIO);
        
        // 获取实际健康因子
        uint256 actualHealthFactor = lendingProtocol.calculateHealthFactor(user1, address(collateralToken));
        
        // 验证健康因子
        assertEq(actualHealthFactor, expectedHealthFactor, "Health factor calculation should be correct");
    }
}