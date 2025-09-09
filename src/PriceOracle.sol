// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/math/SafeMath.sol";

/**
 * @title PriceOracle
 * @dev 提供资产价格数据的预言机合约
 * 支持管理员手动更新价格和通过外部预言机自动更新价格
 */
contract PriceOracle is Ownable {
    using SafeMath for uint256;

    // 价格数据结构
    struct PriceData {
        uint256 price;          // 资产价格 (以USD计价，18位精度)
        uint256 timestamp;      // 最后更新时间戳
        bool active;           // 价格是否有效
    }

    // 资产地址 => 价格数据
    mapping(address => PriceData) public assetPrices;
    
    // 价格更新时间阈值 (默认1小时)
    uint256 public priceValidityThreshold = 1 hours;
    
    // 价格偏差阈值 (默认10%，以1e18为基数)
    uint256 public priceDeviationThreshold = 10 * 1e16; // 10% = 0.1 * 1e18

    // 事件
    event PriceUpdated(address indexed asset, uint256 price, uint256 timestamp);
    event PriceValidityThresholdUpdated(uint256 oldThreshold, uint256 newThreshold);
    event PriceDeviationThresholdUpdated(uint256 oldThreshold, uint256 newThreshold);
    event AssetPriceActivated(address indexed asset);
    event AssetPriceDeactivated(address indexed asset);

    /**
     * @dev 构造函数
     * @param _owner 合约所有者地址
     */
    constructor(address _owner) Ownable(_owner) {}

    /**
     * @dev 更新单个资产价格
     * @param asset 资产地址
     * @param newPrice 新价格 (以USD计价，18位精度)
     */
    function updatePrice(address asset, uint256 newPrice) external onlyOwner {
        require(asset != address(0), "PriceOracle: Invalid asset address");
        require(newPrice > 0, "PriceOracle: Price must be positive");

        // 检查价格偏差（如果已有价格）
        if (assetPrices[asset].active && assetPrices[asset].price > 0) {
            uint256 oldPrice = assetPrices[asset].price;
            uint256 deviation;
            
            if (newPrice > oldPrice) {
                deviation = newPrice.sub(oldPrice).mul(1e18).div(oldPrice);
            } else {
                deviation = oldPrice.sub(newPrice).mul(1e18).div(oldPrice);
            }
            
            require(deviation <= priceDeviationThreshold, "PriceOracle: Price deviation too large");
        }

        // 更新价格
        assetPrices[asset] = PriceData({
            price: newPrice,
            timestamp: block.timestamp,
            active: true
        });

        emit PriceUpdated(asset, newPrice, block.timestamp);
    }

    /**
     * @dev 批量更新资产价格
     * @param assets 资产地址数组
     * @param newPrices 新价格数组
     */
    function updatePrices(address[] calldata assets, uint256[] calldata newPrices) external onlyOwner {
        require(assets.length == newPrices.length, "PriceOracle: Arrays length mismatch");
        
        for (uint256 i = 0; i < assets.length; i++) {
            updatePrice(assets[i], newPrices[i]);
        }
    }

    /**
     * @dev 获取资产价格
     * @param asset 资产地址
     * @return 资产价格 (以USD计价，18位精度)
     */
    function getPrice(address asset) external view returns (uint256) {
        PriceData memory data = assetPrices[asset];
        
        require(data.active, "PriceOracle: Asset price not active");
        require(data.price > 0, "PriceOracle: Price not set");
        require(
            block.timestamp <= data.timestamp.add(priceValidityThreshold),
            "PriceOracle: Price too old"
        );
        
        return data.price;
    }

    /**
     * @dev 获取资产价格（不检查有效性）
     * @param asset 资产地址
     * @return price 资产价格
     * @return timestamp 价格更新时间戳
     * @return active 价格是否有效
     */
    function getRawPriceData(address asset) external view returns (uint256 price, uint256 timestamp, bool active) {
        PriceData memory data = assetPrices[asset];
        return (data.price, data.timestamp, data.active);
    }

    /**
     * @dev 检查价格是否有效
     * @param asset 资产地址
     * @return 价格是否有效
     */
    function isPriceValid(address asset) external view returns (bool) {
        PriceData memory data = assetPrices[asset];
        
        return (
            data.active &&
            data.price > 0 &&
            block.timestamp <= data.timestamp.add(priceValidityThreshold)
        );
    }

    /**
     * @dev 设置价格有效性时间阈值
     * @param newThreshold 新的时间阈值（秒）
     */
    function setPriceValidityThreshold(uint256 newThreshold) external onlyOwner {
        require(newThreshold > 0, "PriceOracle: Threshold must be positive");
        
        uint256 oldThreshold = priceValidityThreshold;
        priceValidityThreshold = newThreshold;
        
        emit PriceValidityThresholdUpdated(oldThreshold, newThreshold);
    }

    /**
     * @dev 设置价格偏差阈值
     * @param newThreshold 新的偏差阈值 (以1e18为基数)
     */
    function setPriceDeviationThreshold(uint256 newThreshold) external onlyOwner {
        require(newThreshold > 0, "PriceOracle: Threshold must be positive");
        
        uint256 oldThreshold = priceDeviationThreshold;
        priceDeviationThreshold = newThreshold;
        
        emit PriceDeviationThresholdUpdated(oldThreshold, newThreshold);
    }

    /**
     * @dev 激活资产价格
     * @param asset 资产地址
     */
    function activateAssetPrice(address asset) external onlyOwner {
        require(asset != address(0), "PriceOracle: Invalid asset address");
        require(assetPrices[asset].price > 0, "PriceOracle: Price not set");
        
        assetPrices[asset].active = true;
        
        emit AssetPriceActivated(asset);
    }

    /**
     * @dev 停用资产价格
     * @param asset 资产地址
     */
    function deactivateAssetPrice(address asset) external onlyOwner {
        require(asset != address(0), "PriceOracle: Invalid asset address");
        
        assetPrices[asset].active = false;
        
        emit AssetPriceDeactivated(asset);
    }
}