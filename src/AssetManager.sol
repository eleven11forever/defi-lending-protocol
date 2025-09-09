// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";

/**
 * @title AssetManager
 * @dev 管理借贷协议中支持的抵押资产和借贷资产
 */
contract AssetManager is Ownable {
    // 资产信息结构
    struct AssetInfo {
        bool isActive;          // 资产是否激活
        bool canBeCollateral;   // 是否可作为抵押品
        bool canBeBorrowed;     // 是否可被借出
        uint256 collateralFactor; // 抵押因子 (例如: 75% = 7500)
        uint256 borrowFactor;     // 借款因子 (例如: 80% = 8000)
        uint256 liquidationThreshold; // 清算阈值 (例如: 85% = 8500)
        uint256 liquidationBonus;     // 清算奖励 (例如: 5% = 500)
        uint256 interestRate;         // 借款利率 (例如: 3% = 300)
        uint256 utilizationTarget;    // 目标使用率 (例如: 80% = 8000)
        uint256 reserveFactor;        // 储备因子 (例如: 10% = 1000)
        uint256 supplyCap;            // 供应上限
        uint256 borrowCap;            // 借款上限
    }

    // 常量
    uint256 public constant FACTOR_PRECISION = 10000; // 因子精度

    // 资产列表
    address[] public supportedAssets;
    mapping(address => AssetInfo) public assetInfo;
    mapping(address => bool) public isAssetSupported;

    // 事件
    event AssetAdded(address indexed asset, bool canBeCollateral, bool canBeBorrowed);
    event AssetRemoved(address indexed asset);
    event AssetUpdated(address indexed asset, bool isActive, bool canBeCollateral, bool canBeBorrowed);
    event AssetParamsUpdated(
        address indexed asset, 
        uint256 collateralFactor, 
        uint256 borrowFactor, 
        uint256 liquidationThreshold, 
        uint256 liquidationBonus, 
        uint256 interestRate
    );
    event AssetCapsUpdated(address indexed asset, uint256 supplyCap, uint256 borrowCap);

    /**
     * @dev 构造函数
     */
    constructor() {}

    /**
     * @dev 添加新资产
     * @param _asset 资产地址
     * @param _canBeCollateral 是否可作为抵押品
     * @param _canBeBorrowed 是否可被借出
     * @param _collateralFactor 抵押因子
     * @param _borrowFactor 借款因子
     * @param _liquidationThreshold 清算阈值
     * @param _liquidationBonus 清算奖励
     * @param _interestRate 借款利率
     * @param _utilizationTarget 目标使用率
     * @param _reserveFactor 储备因子
     * @param _supplyCap 供应上限
     * @param _borrowCap 借款上限
     */
    function addAsset(
        address _asset,
        bool _canBeCollateral,
        bool _canBeBorrowed,
        uint256 _collateralFactor,
        uint256 _borrowFactor,
        uint256 _liquidationThreshold,
        uint256 _liquidationBonus,
        uint256 _interestRate,
        uint256 _utilizationTarget,
        uint256 _reserveFactor,
        uint256 _supplyCap,
        uint256 _borrowCap
    ) external onlyOwner {
        require(_asset != address(0), "Invalid asset address");
        require(!isAssetSupported[_asset], "Asset already supported");
        require(_collateralFactor <= FACTOR_PRECISION, "Collateral factor exceeds max");
        require(_borrowFactor <= FACTOR_PRECISION, "Borrow factor exceeds max");
        require(_liquidationThreshold <= FACTOR_PRECISION, "Liquidation threshold exceeds max");
        require(_liquidationBonus <= FACTOR_PRECISION / 10, "Liquidation bonus too high"); // 最高10%
        require(_utilizationTarget <= FACTOR_PRECISION, "Utilization target exceeds max");
        require(_reserveFactor <= FACTOR_PRECISION / 2, "Reserve factor too high"); // 最高50%

        // 验证资产是有效的ERC20代币
        require(_isValidERC20(_asset), "Invalid ERC20 token");

        // 添加资产信息
        assetInfo[_asset] = AssetInfo({
            isActive: true,
            canBeCollateral: _canBeCollateral,
            canBeBorrowed: _canBeBorrowed,
            collateralFactor: _collateralFactor,
            borrowFactor: _borrowFactor,
            liquidationThreshold: _liquidationThreshold,
            liquidationBonus: _liquidationBonus,
            interestRate: _interestRate,
            utilizationTarget: _utilizationTarget,
            reserveFactor: _reserveFactor,
            supplyCap: _supplyCap,
            borrowCap: _borrowCap
        });

        // 添加到支持的资产列表
        supportedAssets.push(_asset);
        isAssetSupported[_asset] = true;

        emit AssetAdded(_asset, _canBeCollateral, _canBeBorrowed);
    }

    /**
     * @dev 移除资产
     * @param _asset 资产地址
     */
    function removeAsset(address _asset) external onlyOwner {
        require(isAssetSupported[_asset], "Asset not supported");

        // 首先将资产设置为非活跃
        assetInfo[_asset].isActive = false;

        // 从支持的资产列表中移除
        for (uint256 i = 0; i < supportedAssets.length; i++) {
            if (supportedAssets[i] == _asset) {
                // 将最后一个元素移到当前位置，然后删除最后一个元素
                supportedAssets[i] = supportedAssets[supportedAssets.length - 1];
                supportedAssets.pop();
                break;
            }
        }

        isAssetSupported[_asset] = false;

        emit AssetRemoved(_asset);
    }

    /**
     * @dev 更新资产状态
     * @param _asset 资产地址
     * @param _isActive 是否激活
     * @param _canBeCollateral 是否可作为抵押品
     * @param _canBeBorrowed 是否可被借出
     */
    function updateAssetStatus(
        address _asset,
        bool _isActive,
        bool _canBeCollateral,
        bool _canBeBorrowed
    ) external onlyOwner {
        require(isAssetSupported[_asset], "Asset not supported");

        AssetInfo storage asset = assetInfo[_asset];
        asset.isActive = _isActive;
        asset.canBeCollateral = _canBeCollateral;
        asset.canBeBorrowed = _canBeBorrowed;

        emit AssetUpdated(_asset, _isActive, _canBeCollateral, _canBeBorrowed);
    }

    /**
     * @dev 更新资产参数
     * @param _asset 资产地址
     * @param _collateralFactor 抵押因子
     * @param _borrowFactor 借款因子
     * @param _liquidationThreshold 清算阈值
     * @param _liquidationBonus 清算奖励
     * @param _interestRate 借款利率
     */
    function updateAssetParams(
        address _asset,
        uint256 _collateralFactor,
        uint256 _borrowFactor,
        uint256 _liquidationThreshold,
        uint256 _liquidationBonus,
        uint256 _interestRate
    ) external onlyOwner {
        require(isAssetSupported[_asset], "Asset not supported");
        require(_collateralFactor <= FACTOR_PRECISION, "Collateral factor exceeds max");
        require(_borrowFactor <= FACTOR_PRECISION, "Borrow factor exceeds max");
        require(_liquidationThreshold <= FACTOR_PRECISION, "Liquidation threshold exceeds max");
        require(_liquidationBonus <= FACTOR_PRECISION / 10, "Liquidation bonus too high"); // 最高10%

        AssetInfo storage asset = assetInfo[_asset];
        asset.collateralFactor = _collateralFactor;
        asset.borrowFactor = _borrowFactor;
        asset.liquidationThreshold = _liquidationThreshold;
        asset.liquidationBonus = _liquidationBonus;
        asset.interestRate = _interestRate;

        emit AssetParamsUpdated(
            _asset,
            _collateralFactor,
            _borrowFactor,
            _liquidationThreshold,
            _liquidationBonus,
            _interestRate
        );
    }

    /**
     * @dev 更新资产上限
     * @param _asset 资产地址
     * @param _supplyCap 供应上限
     * @param _borrowCap 借款上限
     */
    function updateAssetCaps(
        address _asset,
        uint256 _supplyCap,
        uint256 _borrowCap
    ) external onlyOwner {
        require(isAssetSupported[_asset], "Asset not supported");

        AssetInfo storage asset = assetInfo[_asset];
        asset.supplyCap = _supplyCap;
        asset.borrowCap = _borrowCap;

        emit AssetCapsUpdated(_asset, _supplyCap, _borrowCap);
    }

    /**
     * @dev 获取所有支持的资产
     * @return 资产地址数组
     */
    function getAllSupportedAssets() external view returns (address[] memory) {
        return supportedAssets;
    }

    /**
     * @dev 获取资产信息
     * @param _asset 资产地址
     * @return 资产信息
     */
    function getAssetInfo(address _asset) external view returns (AssetInfo memory) {
        require(isAssetSupported[_asset], "Asset not supported");
        return assetInfo[_asset];
    }

    /**
     * @dev 检查资产是否可作为抵押品
     * @param _asset 资产地址
     * @return 是否可作为抵押品
     */
    function isValidCollateral(address _asset) external view returns (bool) {
        return isAssetSupported[_asset] && assetInfo[_asset].isActive && assetInfo[_asset].canBeCollateral;
    }

    /**
     * @dev 检查资产是否可被借出
     * @param _asset 资产地址
     * @return 是否可被借出
     */
    function isValidBorrowAsset(address _asset) external view returns (bool) {
        return isAssetSupported[_asset] && assetInfo[_asset].isActive && assetInfo[_asset].canBeBorrowed;
    }

    /**
     * @dev 验证是否为有效的ERC20代币
     * @param _token 代币地址
     * @return 是否为有效的ERC20代币
     */
    function _isValidERC20(address _token) internal view returns (bool) {
        try IERC20Metadata(_token).name() returns (string memory) {
            try IERC20Metadata(_token).symbol() returns (string memory) {
                try IERC20Metadata(_token).decimals() returns (uint8) {
                    return true;
                } catch {
                    return false;
                }
            } catch {
                return false;
            }
        } catch {
            return false;
        }
    }
}