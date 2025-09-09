// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/math/SafeMath.sol";

/**
 * @title LendingProtocol
 * @dev 实现类似MakerDAO的超额抵押借贷协议
 * 允许用户抵押资产并借出稳定币，维持最低抵押率，否则面临清算
 */
contract LendingProtocol is ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;
    using SafeMath for uint256;

    // 系统状态
    bool public emergencyStop;

    // 抵押品配置
    struct CollateralConfig {
        bool isActive;          // 是否激活
        uint256 minCollateralRatio; // 最低抵押率 (例如: 150% = 15000)
        uint256 liquidationRatio;   // 清算阈值 (例如: 125% = 12500)
        uint256 liquidationPenalty; // 清算惩罚 (例如: 10% = 1000)
        uint256 debtCeiling;       // 债务上限
    }

    // 用户金库
    struct Vault {
        uint256 collateralAmount;  // 抵押品数量
        uint256 debtAmount;        // 债务数量
        uint256 lastInterestTime;  // 上次计息时间
    }

    // 全局参数
    uint256 public constant RATIO_PRECISION = 10000; // 比率精度
    uint256 public stabilityFee;  // 稳定费率 (年化)
    uint256 public totalDebt;     // 系统总债务

    // 合约地址
    address public priceOracleAddress;
    address public stablecoinAddress;

    // 映射关系
    mapping(address => CollateralConfig) public collateralConfigs; // 抵押品配置
    mapping(address => mapping(address => Vault)) public vaults;  // 用户金库 (用户地址 => 抵押品地址 => 金库)
    mapping(address => uint256) public totalCollateral;          // 每种抵押品的总量

    // 事件
    event CollateralConfigUpdated(address indexed token, bool isActive, uint256 minCollateralRatio, uint256 liquidationRatio, uint256 liquidationPenalty, uint256 debtCeiling);
    event CollateralDeposited(address indexed user, address indexed token, uint256 amount);
    event CollateralWithdrawn(address indexed user, address indexed token, uint256 amount);
    event DebtCreated(address indexed user, address indexed token, uint256 debtAmount);
    event DebtRepaid(address indexed user, address indexed token, uint256 debtAmount);
    event VaultLiquidated(address indexed user, address indexed token, address indexed liquidator, uint256 collateralLiquidated, uint256 debtCovered);
    event EmergencyShutdown(bool active);

    /**
     * @dev 构造函数
     * @param _priceOracle 价格预言机地址
     * @param _stablecoin 稳定币地址
     */
    constructor(address _priceOracle, address _stablecoin) {
        require(_priceOracle != address(0), "Invalid price oracle address");
        require(_stablecoin != address(0), "Invalid stablecoin address");
        
        priceOracleAddress = _priceOracle;
        stablecoinAddress = _stablecoin;
        stabilityFee = 500; // 5% 年化利率
        emergencyStop = false;
    }

    /**
     * @dev 修改器: 检查系统是否处于紧急停止状态
     */
    modifier whenNotStopped() {
        require(!emergencyStop, "System is in emergency stop");
        _;
    }

    /**
     * @dev 设置紧急停止状态
     * @param _active 是否激活紧急停止
     */
    function setEmergencyStop(bool _active) external onlyOwner {
        emergencyStop = _active;
        emit EmergencyShutdown(_active);
    }

    /**
     * @dev 配置抵押品参数
     * @param _token 抵押品地址
     * @param _isActive 是否激活
     * @param _minCollateralRatio 最低抵押率
     * @param _liquidationRatio 清算阈值
     * @param _liquidationPenalty 清算惩罚
     * @param _debtCeiling 债务上限
     */
    function configureCollateral(
        address _token,
        bool _isActive,
        uint256 _minCollateralRatio,
        uint256 _liquidationRatio,
        uint256 _liquidationPenalty,
        uint256 _debtCeiling
    ) external onlyOwner {
        require(_token != address(0), "Invalid token address");
        require(_minCollateralRatio > RATIO_PRECISION, "Min collateral ratio must be > 100%");
        require(_liquidationRatio > 0 && _liquidationRatio < _minCollateralRatio, "Invalid liquidation ratio");
        require(_liquidationPenalty > 0 && _liquidationPenalty < RATIO_PRECISION, "Invalid liquidation penalty");

        collateralConfigs[_token] = CollateralConfig({
            isActive: _isActive,
            minCollateralRatio: _minCollateralRatio,
            liquidationRatio: _liquidationRatio,
            liquidationPenalty: _liquidationPenalty,
            debtCeiling: _debtCeiling
        });

        emit CollateralConfigUpdated(_token, _isActive, _minCollateralRatio, _liquidationRatio, _liquidationPenalty, _debtCeiling);
    }

    /**
     * @dev 存入抵押品
     * @param _token 抵押品地址
     * @param _amount 存入数量
     */
    function depositCollateral(address _token, uint256 _amount) external nonReentrant whenNotStopped {
        require(_amount > 0, "Amount must be greater than 0");
        require(collateralConfigs[_token].isActive, "Collateral not supported");

        Vault storage vault = vaults[msg.sender][_token];
        vault.collateralAmount = vault.collateralAmount.add(_amount);
        totalCollateral[_token] = totalCollateral[_token].add(_amount);

        // 转移抵押品到合约
        IERC20(_token).safeTransferFrom(msg.sender, address(this), _amount);

        emit CollateralDeposited(msg.sender, _token, _amount);
    }

    /**
     * @dev 提取抵押品
     * @param _token 抵押品地址
     * @param _amount 提取数量
     */
    function withdrawCollateral(address _token, uint256 _amount) external nonReentrant whenNotStopped {
        require(_amount > 0, "Amount must be greater than 0");
        
        Vault storage vault = vaults[msg.sender][_token];
        require(vault.collateralAmount >= _amount, "Insufficient collateral");

        // 更新债务利息
        _updateInterest(msg.sender, _token);

        // 检查提取后的抵押率
        uint256 newCollateralAmount = vault.collateralAmount.sub(_amount);
        if (vault.debtAmount > 0) {
            require(_isValidCollateralRatio(msg.sender, _token, newCollateralAmount, vault.debtAmount), 
                    "Withdrawal would violate minimum collateral ratio");
        }

        // 更新状态
        vault.collateralAmount = newCollateralAmount;
        totalCollateral[_token] = totalCollateral[_token].sub(_amount);

        // 转移抵押品回用户
        IERC20(_token).safeTransfer(msg.sender, _amount);

        emit CollateralWithdrawn(msg.sender, _token, _amount);
    }

    /**
     * @dev 借出稳定币
     * @param _token 抵押品地址
     * @param _debtAmount 借出数量
     */
    function borrow(address _token, uint256 _debtAmount) external nonReentrant whenNotStopped {
        require(_debtAmount > 0, "Debt amount must be greater than 0");
        require(collateralConfigs[_token].isActive, "Collateral not supported");

        // 检查债务上限
        require(totalDebt.add(_debtAmount) <= collateralConfigs[_token].debtCeiling, "Debt ceiling reached");

        Vault storage vault = vaults[msg.sender][_token];
        require(vault.collateralAmount > 0, "No collateral deposited");

        // 更新债务利息
        _updateInterest(msg.sender, _token);

        // 更新债务
        uint256 newDebtAmount = vault.debtAmount.add(_debtAmount);
        
        // 检查抵押率
        require(_isValidCollateralRatio(msg.sender, _token, vault.collateralAmount, newDebtAmount), 
                "Borrow would violate minimum collateral ratio");

        // 更新状态
        vault.debtAmount = newDebtAmount;
        totalDebt = totalDebt.add(_debtAmount);

        // 如果是第一次借款，设置初始计息时间
        if (vault.lastInterestTime == 0) {
            vault.lastInterestTime = block.timestamp;
        }

        // 铸造并转移稳定币给用户
        // 注意：这里假设稳定币合约有一个mint函数，实际实现可能需要调整
        // IStablecoin(stablecoinAddress).mint(msg.sender, _debtAmount);

        emit DebtCreated(msg.sender, _token, _debtAmount);
    }

    /**
     * @dev 偿还债务
     * @param _token 抵押品地址
     * @param _repayAmount 偿还数量
     */
    function repay(address _token, uint256 _repayAmount) external nonReentrant {
        require(_repayAmount > 0, "Repay amount must be greater than 0");

        Vault storage vault = vaults[msg.sender][_token];
        require(vault.debtAmount > 0, "No debt to repay");

        // 更新债务利息
        _updateInterest(msg.sender, _token);

        // 计算实际偿还金额
        uint256 actualRepayAmount = _repayAmount;
        if (actualRepayAmount > vault.debtAmount) {
            actualRepayAmount = vault.debtAmount;
        }

        // 更新状态
        vault.debtAmount = vault.debtAmount.sub(actualRepayAmount);
        totalDebt = totalDebt.sub(actualRepayAmount);

        // 销毁稳定币
        // 注意：这里假设稳定币合约有一个burn函数，实际实现可能需要调整
        // IERC20(stablecoinAddress).safeTransferFrom(msg.sender, address(this), actualRepayAmount);
        // IStablecoin(stablecoinAddress).burn(actualRepayAmount);

        emit DebtRepaid(msg.sender, _token, actualRepayAmount);
    }

    /**
     * @dev 清算不健康的金库
     * @param _user 被清算用户地址
     * @param _token 抵押品地址
     * @param _debtAmount 清算的债务数量
     */
    function liquidate(address _user, address _token, uint256 _debtAmount) external nonReentrant {
        require(_user != address(0), "Invalid user address");
        require(_debtAmount > 0, "Debt amount must be greater than 0");

        Vault storage vault = vaults[_user][_token];
        require(vault.debtAmount > 0, "No debt to liquidate");

        // 更新债务利息
        _updateInterest(_user, _token);

        // 检查金库是否可以被清算
        require(_canLiquidate(_user, _token), "Vault is not eligible for liquidation");

        // 计算实际清算金额
        uint256 actualDebtAmount = _debtAmount;
        if (actualDebtAmount > vault.debtAmount) {
            actualDebtAmount = vault.debtAmount;
        }

        // 计算清算的抵押品数量（包括惩罚）
        uint256 collateralPrice = _getCollateralPrice(_token);
        uint256 stablecoinPrice = _getStablecoinPrice();
        
        uint256 baseCollateralAmount = actualDebtAmount.mul(stablecoinPrice).div(collateralPrice);
        uint256 penaltyAmount = baseCollateralAmount.mul(collateralConfigs[_token].liquidationPenalty).div(RATIO_PRECISION);
        uint256 totalCollateralLiquidated = baseCollateralAmount.add(penaltyAmount);

        // 确保不超过用户的抵押品总量
        if (totalCollateralLiquidated > vault.collateralAmount) {
            totalCollateralLiquidated = vault.collateralAmount;
            actualDebtAmount = totalCollateralLiquidated.mul(collateralPrice).div(stablecoinPrice);
            actualDebtAmount = actualDebtAmount.mul(RATIO_PRECISION).div(RATIO_PRECISION.add(collateralConfigs[_token].liquidationPenalty));
        }

        // 更新状态
        vault.collateralAmount = vault.collateralAmount.sub(totalCollateralLiquidated);
        vault.debtAmount = vault.debtAmount.sub(actualDebtAmount);
        totalCollateral[_token] = totalCollateral[_token].sub(totalCollateralLiquidated);
        totalDebt = totalDebt.sub(actualDebtAmount);

        // 转移稳定币从清算人到合约并销毁
        // IERC20(stablecoinAddress).safeTransferFrom(msg.sender, address(this), actualDebtAmount);
        // IStablecoin(stablecoinAddress).burn(actualDebtAmount);

        // 转移抵押品给清算人
        IERC20(_token).safeTransfer(msg.sender, totalCollateralLiquidated);

        emit VaultLiquidated(_user, _token, msg.sender, totalCollateralLiquidated, actualDebtAmount);
    }

    /**
     * @dev 获取金库信息
     * @param _user 用户地址
     * @param _token 抵押品地址
     * @return collateralAmount 抵押品数量
     * @return debtAmount 债务数量
     * @return collateralRatio 当前抵押率
     */
    function getVaultInfo(address _user, address _token) external view returns (uint256 collateralAmount, uint256 debtAmount, uint256 collateralRatio) {
        Vault storage vault = vaults[_user][_token];
        collateralAmount = vault.collateralAmount;
        debtAmount = vault.debtAmount;
        
        if (debtAmount > 0) {
            collateralRatio = _calculateCollateralRatio(_user, _token);
        } else {
            collateralRatio = type(uint256).max; // 无债务时抵押率为无穷大
        }
    }

    /**
     * @dev 计算当前抵押率
     * @param _user 用户地址
     * @param _token 抵押品地址
     * @return 当前抵押率
     */
    function _calculateCollateralRatio(address _user, address _token) internal view returns (uint256) {
        Vault storage vault = vaults[_user][_token];
        if (vault.debtAmount == 0) return type(uint256).max; // 无债务时抵押率为无穷大

        uint256 collateralValue = vault.collateralAmount.mul(_getCollateralPrice(_token));
        uint256 debtValue = vault.debtAmount.mul(_getStablecoinPrice());

        return collateralValue.mul(RATIO_PRECISION).div(debtValue);
    }

    /**
     * @dev 检查抵押率是否有效
     */
    function _isValidCollateralRatio(address _user, address _token, uint256 _collateralAmount, uint256 _debtAmount) internal view returns (bool) {
        if (_debtAmount == 0) return true; // 无债务时总是有效的

        uint256 collateralValue = _collateralAmount.mul(_getCollateralPrice(_token));
        uint256 debtValue = _debtAmount.mul(_getStablecoinPrice());
        uint256 currentRatio = collateralValue.mul(RATIO_PRECISION).div(debtValue);

        return currentRatio >= collateralConfigs[_token].minCollateralRatio;
    }

    /**
     * @dev 检查金库是否可以被清算
     */
    function _canLiquidate(address _user, address _token) internal view returns (bool) {
        uint256 currentRatio = _calculateCollateralRatio(_user, _token);
        return currentRatio < collateralConfigs[_token].liquidationRatio;
    }

    /**
     * @dev 更新利息
     */
    function _updateInterest(address _user, address _token) internal {
        Vault storage vault = vaults[_user][_token];
        if (vault.debtAmount == 0 || vault.lastInterestTime == 0) return;

        uint256 timeElapsed = block.timestamp - vault.lastInterestTime;
        if (timeElapsed == 0) return;

        // 计算利息 (年化利率 * 时间 / 一年的秒数)
        uint256 interestRate = stabilityFee.mul(timeElapsed).div(365 days);
        uint256 interestAmount = vault.debtAmount.mul(interestRate).div(RATIO_PRECISION);

        if (interestAmount > 0) {
            vault.debtAmount = vault.debtAmount.add(interestAmount);
            totalDebt = totalDebt.add(interestAmount);
        }

        vault.lastInterestTime = block.timestamp;
    }

    /**
     * @dev 获取抵押品价格
     * 注意：这里假设价格预言机有一个getPrice函数，实际实现可能需要调整
     */
    function _getCollateralPrice(address _token) internal view returns (uint256) {
        // 实际实现中应该调用价格预言机
        // return IPriceOracle(priceOracleAddress).getPrice(_token);
        return 1e18; // 临时返回1，实际应从预言机获取
    }

    /**
     * @dev 获取稳定币价格
     * 注意：这里假设稳定币价格为1，实际实现可能需要调整
     */
    function _getStablecoinPrice() internal view returns (uint256) {
        // 实际实现中可能需要从预言机获取
        return 1e18; // 假设稳定币价格为1
    }
}