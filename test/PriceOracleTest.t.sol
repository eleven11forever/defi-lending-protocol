// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/PriceOracle.sol";

contract PriceOracleTest is Test {
    // 合约实例
    PriceOracle priceOracle;
    
    // 测试账户
    address admin = address(1);
    address user = address(2);
    address nonAdmin = address(3);
    
    // 模拟资产地址
    address mockAsset1 = address(0x1111);
    address mockAsset2 = address(0x2222);
    
    // 常量
    uint256 constant INITIAL_PRICE = 100 * 10**18; // $100
    uint256 constant UPDATED_PRICE = 120 * 10**18; // $120
    
    function setUp() public {
        // 部署合约
        vm.startPrank(admin);
        priceOracle = new PriceOracle(admin);
        vm.stopPrank();
    }
    
    // 测试更新价格
    function testUpdatePrice() public {
        vm.prank(admin);
        priceOracle.updatePrice(mockAsset1, INITIAL_PRICE);
        
        // 验证价格是否被正确设置
        (uint256 price, uint256 timestamp, bool active) = priceOracle.getRawPriceData(mockAsset1);
        
        assertEq(price, INITIAL_PRICE, "Price should match");
        assertEq(timestamp, block.timestamp, "Timestamp should match current block");
        assertTrue(active, "Price should be active");
    }
    
    // 测试非管理员更新价格（应该失败）
    function testFailNonAdminUpdatePrice() public {
        vm.prank(nonAdmin);
        priceOracle.updatePrice(mockAsset1, INITIAL_PRICE);
    }
    
    // 测试批量更新价格
    function testUpdatePrices() public {
        address[] memory assets = new address[](2);
        assets[0] = mockAsset1;
        assets[1] = mockAsset2;
        
        uint256[] memory prices = new uint256[](2);
        prices[0] = INITIAL_PRICE;
        prices[1] = UPDATED_PRICE;
        
        vm.prank(admin);
        priceOracle.updatePrices(assets, prices);
        
        // 验证价格是否被正确设置
        (uint256 price1, , ) = priceOracle.getRawPriceData(mockAsset1);
        (uint256 price2, , ) = priceOracle.getRawPriceData(mockAsset2);
        
        assertEq(price1, INITIAL_PRICE, "First asset price should match");
        assertEq(price2, UPDATED_PRICE, "Second asset price should match");
    }
    
    // 测试获取价格
    function testGetPrice() public {
        // 设置价格
        vm.prank(admin);
        priceOracle.updatePrice(mockAsset1, INITIAL_PRICE);
        
        // 获取价格
        uint256 price = priceOracle.getPrice(mockAsset1);
        
        // 验证价格
        assertEq(price, INITIAL_PRICE, "Retrieved price should match set price");
    }
    
    // 测试获取未设置的价格（应该失败）
    function testFailGetUnsetPrice() public {
        priceOracle.getPrice(mockAsset2); // 未设置价格，应该失败
    }
    
    // 测试价格有效性检查
    function testIsPriceValid() public {
        // 设置价格
        vm.prank(admin);
        priceOracle.updatePrice(mockAsset1, INITIAL_PRICE);
        
        // 验证价格有效性
        assertTrue(priceOracle.isPriceValid(mockAsset1), "Price should be valid");
        
        // 未设置的价格应该无效
        assertFalse(priceOracle.isPriceValid(mockAsset2), "Unset price should be invalid");
        
        // 时间前进超过有效期
        uint256 priceValidityThreshold = priceOracle.priceValidityThreshold();
        vm.warp(block.timestamp + priceValidityThreshold + 1);
        
        // 验证价格现在无效
        assertFalse(priceOracle.isPriceValid(mockAsset1), "Price should be invalid after threshold");
    }
    
    // 测试设置价格有效性阈值
    function testSetPriceValidityThreshold() public {
        uint256 newThreshold = 2 hours;
        
        vm.prank(admin);
        priceOracle.setPriceValidityThreshold(newThreshold);
        
        // 验证阈值是否被正确设置
        assertEq(priceOracle.priceValidityThreshold(), newThreshold, "Threshold should be updated");
    }
    
    // 测试设置价格偏差阈值
    function testSetPriceDeviationThreshold() public {
        uint256 newThreshold = 20 * 10**16; // 20%
        
        vm.prank(admin);
        priceOracle.setPriceDeviationThreshold(newThreshold);
        
        // 验证阈值是否被正确设置
        assertEq(priceOracle.priceDeviationThreshold(), newThreshold, "Threshold should be updated");
    }
    
    // 测试价格偏差检查
    function testPriceDeviationCheck() public {
        // 设置初始价格
        vm.startPrank(admin);
        priceOracle.updatePrice(mockAsset1, INITIAL_PRICE);
        
        // 设置较小的偏差阈值
        uint256 smallDeviationThreshold = 5 * 10**16; // 5%
        priceOracle.setPriceDeviationThreshold(smallDeviationThreshold);
        
        // 尝试更新价格，偏差太大（10%）
        uint256 bigDeviation = INITIAL_PRICE * 110 / 100; // 10% increase
        
        vm.expectRevert("PriceOracle: Price deviation too large");
        priceOracle.updatePrice(mockAsset1, bigDeviation);
        
        // 设置较大的偏差阈值
        uint256 largeDeviationThreshold = 15 * 10**16; // 15%
        priceOracle.setPriceDeviationThreshold(largeDeviationThreshold);
        
        // 现在应该可以更新价格
        priceOracle.updatePrice(mockAsset1, bigDeviation);
        vm.stopPrank();
        
        // 验证价格是否被更新
        (uint256 price, , ) = priceOracle.getRawPriceData(mockAsset1);
        assertEq(price, bigDeviation, "Price should be updated with larger threshold");
    }
    
    // 测试停用和激活资产价格
    function testDeactivateAndActivateAssetPrice() public {
        // 设置价格
        vm.startPrank(admin);
        priceOracle.updatePrice(mockAsset1, INITIAL_PRICE);
        
        // 停用价格
        priceOracle.deactivateAssetPrice(mockAsset1);
        vm.stopPrank();
        
        // 验证价格状态
        (uint256 price, uint256 timestamp, bool active) = priceOracle.getRawPriceData(mockAsset1);
        assertEq(price, INITIAL_PRICE, "Price should remain unchanged");
        assertFalse(active, "Price should be inactive");
        
        // 尝试获取已停用的价格（应该失败）
        vm.expectRevert("PriceOracle: Asset price not active");
        priceOracle.getPrice(mockAsset1);
        
        // 重新激活价格
        vm.prank(admin);
        priceOracle.activateAssetPrice(mockAsset1);
        
        // 验证价格状态
        (price, timestamp, active) = priceOracle.getRawPriceData(mockAsset1);
        assertTrue(active, "Price should be active again");
        
        // 现在应该可以获取价格
        uint256 retrievedPrice = priceOracle.getPrice(mockAsset1);
        assertEq(retrievedPrice, INITIAL_PRICE, "Should be able to get price after reactivation");
    }
}