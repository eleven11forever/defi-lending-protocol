// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/math/SafeMath.sol";

/**
 * @title InsurancePool
 * @dev 为借贷协议提供保险机制的合约
 * 允许用户存入资金作为保险金，在协议出现问题时进行赔付
 */
contract InsurancePool is AccessControl, ReentrancyGuard {
    using SafeERC20 for IERC20;
    using SafeMath for uint256;

    // 角色定义
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant CLAIM_MANAGER_ROLE = keccak256("CLAIM_MANAGER_ROLE");

    // 保险池状态
    enum PoolStatus {
        Active,     // 正常运行
        Paused,     // 暂停（不接受新存款，但可以提取）
        Liquidating // 清算中（处理所有赔付后关闭）
    }

    // 赔付申请状态
    enum ClaimStatus {
        Pending,   // 待处理
        Approved,  // 已批准
        Rejected,  // 已拒绝
        Paid       // 已赔付
    }

    // 赔付申请结构
    struct Claim {
        address claimant;       // 申请人
        address token;          // 赔付代币
        uint256 amount;         // 赔付金额
        string reason;          // 赔付原因
        uint256 submittedTime;  // 提交时间
        uint256 processedTime;  // 处理时间
        ClaimStatus status;     // 状态
    }

    // 保险池信息
    struct PoolInfo {
        uint256 totalStaked;    // 总质押金额
        uint256 totalClaimed;   // 总赔付金额
        uint256 claimableLimit; // 可赔付上限（总质押的百分比）
        PoolStatus status;      // 保险池状态
    }

    // 用户质押信息
    struct StakerInfo {
        uint256 stakedAmount;   // 质押金额
        uint256 rewardDebt;     // 奖励债务（用于计算奖励）
        uint256 lastStakeTime;  // 最后质押时间
    }

    // 保险池代币（通常是稳定币）
    IERC20 public immutable poolToken;

    // 保险池信息
    PoolInfo public poolInfo;

    // 用户地址 => 质押信息
    mapping(address => StakerInfo) public stakers;

    // 赔付ID => 赔付信息
    mapping(uint256 => Claim) public claims;

    // 赔付计数器
    uint256 public claimCounter;

    // 最小质押时间（默认7天）
    uint256 public minStakingPeriod = 7 days;

    // 提前提款罚金比例（默认5%）
    uint256 public earlyWithdrawalFee = 5 * 10**16; // 5% = 0.05 * 10^18

    // 事件
    event Staked(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount, uint256 fee);
    event ClaimSubmitted(uint256 indexed claimId, address indexed claimant, uint256 amount);
    event ClaimProcessed(uint256 indexed claimId, ClaimStatus status);
    event ClaimPaid(uint256 indexed claimId, address indexed claimant, uint256 amount);
    event PoolStatusChanged(PoolStatus oldStatus, PoolStatus newStatus);
    event MinStakingPeriodChanged(uint256 oldPeriod, uint256 newPeriod);
    event EarlyWithdrawalFeeChanged(uint256 oldFee, uint256 newFee);
    event ClaimableLimitChanged(uint256 oldLimit, uint256 newLimit);

    /**
     * @dev 构造函数
     * @param _poolToken 保险池代币地址
     * @param _admin 管理员地址
     */
    constructor(address _poolToken, address _admin) {
        require(_poolToken != address(0), "InsurancePool: Invalid token address");
        require(_admin != address(0), "InsurancePool: Invalid admin address");

        poolToken = IERC20(_poolToken);

        // 设置角色
        _grantRole(DEFAULT_ADMIN_ROLE, _admin);
        _grantRole(ADMIN_ROLE, _admin);

        // 初始化保险池信息
        poolInfo = PoolInfo({
            totalStaked: 0,
            totalClaimed: 0,
            claimableLimit: 80 * 10**16, // 默认80%
            status: PoolStatus.Active
        });
    }

    /**
     * @dev 质押代币到保险池
     * @param amount 质押金额
     */
    function stake(uint256 amount) external nonReentrant {
        require(poolInfo.status == PoolStatus.Active, "InsurancePool: Pool not active");
        require(amount > 0, "InsurancePool: Amount must be positive");

        // 更新质押信息
        StakerInfo storage stakerInfo = stakers[msg.sender];
        stakerInfo.stakedAmount = stakerInfo.stakedAmount.add(amount);
        stakerInfo.lastStakeTime = block.timestamp;

        // 更新保险池总质押金额
        poolInfo.totalStaked = poolInfo.totalStaked.add(amount);

        // 转移代币到合约
        poolToken.safeTransferFrom(msg.sender, address(this), amount);

        emit Staked(msg.sender, amount);
    }

    /**
     * @dev 从保险池提取代币
     * @param amount 提取金额
     */
    function withdraw(uint256 amount) external nonReentrant {
        require(poolInfo.status != PoolStatus.Liquidating, "InsurancePool: Pool is liquidating");
        require(amount > 0, "InsurancePool: Amount must be positive");

        StakerInfo storage stakerInfo = stakers[msg.sender];
        require(stakerInfo.stakedAmount >= amount, "InsurancePool: Insufficient staked amount");

        // 计算提款金额和罚金
        uint256 fee = 0;
        if (block.timestamp < stakerInfo.lastStakeTime.add(minStakingPeriod)) {
            fee = amount.mul(earlyWithdrawalFee).div(10**18);
        }

        uint256 withdrawAmount = amount.sub(fee);

        // 更新质押信息
        stakerInfo.stakedAmount = stakerInfo.stakedAmount.sub(amount);

        // 更新保险池总质押金额
        poolInfo.totalStaked = poolInfo.totalStaked.sub(amount);

        // 转移代币到用户
        poolToken.safeTransfer(msg.sender, withdrawAmount);

        emit Withdrawn(msg.sender, amount, fee);
    }

    /**
     * @dev 提交赔付申请
     * @param amount 赔付金额
     * @param reason 赔付原因
     */
    function submitClaim(uint256 amount, string calldata reason) external nonReentrant {
        require(poolInfo.status != PoolStatus.Liquidating, "InsurancePool: Pool is liquidating");
        require(amount > 0, "InsurancePool: Amount must be positive");
        require(bytes(reason).length > 0, "InsurancePool: Reason cannot be empty");

        // 检查可赔付金额上限
        uint256 maxClaimable = poolInfo.totalStaked.mul(poolInfo.claimableLimit).div(10**18);
        uint256 remainingClaimable = maxClaimable > poolInfo.totalClaimed ? 
                                    maxClaimable.sub(poolInfo.totalClaimed) : 0;
        require(amount <= remainingClaimable, "InsurancePool: Claim amount exceeds limit");

        // 创建赔付申请
        uint256 claimId = claimCounter;
        claims[claimId] = Claim({
            claimant: msg.sender,
            token: address(poolToken),
            amount: amount,
            reason: reason,
            submittedTime: block.timestamp,
            processedTime: 0,
            status: ClaimStatus.Pending
        });

        // 增加计数器
        claimCounter = claimCounter.add(1);

        emit ClaimSubmitted(claimId, msg.sender, amount);
    }

    /**
     * @dev 处理赔付申请
     * @param claimId 赔付ID
     * @param approve 是否批准
     */
    function processClaim(uint256 claimId, bool approve) external nonReentrant onlyRole(CLAIM_MANAGER_ROLE) {
        require(claimId < claimCounter, "InsurancePool: Invalid claim ID");

        Claim storage claim = claims[claimId];
        require(claim.status == ClaimStatus.Pending, "InsurancePool: Claim not pending");

        if (approve) {
            claim.status = ClaimStatus.Approved;
        } else {
            claim.status = ClaimStatus.Rejected;
        }

        claim.processedTime = block.timestamp;

        emit ClaimProcessed(claimId, claim.status);
    }

    /**
     * @dev 支付已批准的赔付
     * @param claimId 赔付ID
     */
    function payClaim(uint256 claimId) external nonReentrant onlyRole(CLAIM_MANAGER_ROLE) {
        require(claimId < claimCounter, "InsurancePool: Invalid claim ID");

        Claim storage claim = claims[claimId];
        require(claim.status == ClaimStatus.Approved, "InsurancePool: Claim not approved");

        // 更新赔付状态
        claim.status = ClaimStatus.Paid;
        claim.processedTime = block.timestamp;

        // 更新保险池总赔付金额
        poolInfo.totalClaimed = poolInfo.totalClaimed.add(claim.amount);

        // 转移代币到申请人
        poolToken.safeTransfer(claim.claimant, claim.amount);

        emit ClaimPaid(claimId, claim.claimant, claim.amount);
    }

    /**
     * @dev 设置保险池状态
     * @param newStatus 新状态
     */
    function setPoolStatus(PoolStatus newStatus) external onlyRole(ADMIN_ROLE) {
        PoolStatus oldStatus = poolInfo.status;
        require(oldStatus != newStatus, "InsurancePool: Status already set");

        poolInfo.status = newStatus;

        emit PoolStatusChanged(oldStatus, newStatus);
    }

    /**
     * @dev 设置最小质押时间
     * @param newPeriod 新的最小质押时间（秒）
     */
    function setMinStakingPeriod(uint256 newPeriod) external onlyRole(ADMIN_ROLE) {
        uint256 oldPeriod = minStakingPeriod;
        minStakingPeriod = newPeriod;

        emit MinStakingPeriodChanged(oldPeriod, newPeriod);
    }

    /**
     * @dev 设置提前提款罚金比例
     * @param newFee 新的罚金比例（以1e18为基数）
     */
    function setEarlyWithdrawalFee(uint256 newFee) external onlyRole(ADMIN_ROLE) {
        require(newFee <= 30 * 10**16, "InsurancePool: Fee too high"); // 最高30%

        uint256 oldFee = earlyWithdrawalFee;
        earlyWithdrawalFee = newFee;

        emit EarlyWithdrawalFeeChanged(oldFee, newFee);
    }

    /**
     * @dev 设置可赔付上限
     * @param newLimit 新的可赔付上限（以1e18为基数）
     */
    function setClaimableLimit(uint256 newLimit) external onlyRole(ADMIN_ROLE) {
        require(newLimit <= 10**18, "InsurancePool: Limit too high"); // 最高100%

        uint256 oldLimit = poolInfo.claimableLimit;
        poolInfo.claimableLimit = newLimit;

        emit ClaimableLimitChanged(oldLimit, newLimit);
    }

    /**
     * @dev 添加赔付管理员
     * @param account 账户地址
     */
    function addClaimManager(address account) external onlyRole(ADMIN_ROLE) {
        grantRole(CLAIM_MANAGER_ROLE, account);
    }

    /**
     * @dev 移除赔付管理员
     * @param account 账户地址
     */
    function removeClaimManager(address account) external onlyRole(ADMIN_ROLE) {
        revokeRole(CLAIM_MANAGER_ROLE, account);
    }

    /**
     * @dev 获取用户质押信息
     * @param user 用户地址
     * @return 质押金额、最后质押时间
     */
    function getStakerInfo(address user) external view returns (uint256, uint256) {
        StakerInfo memory stakerInfo = stakers[user];
        return (stakerInfo.stakedAmount, stakerInfo.lastStakeTime);
    }

    /**
     * @dev 获取赔付信息
     * @param claimId 赔付ID
     * @return 申请人、代币、金额、原因、提交时间、处理时间、状态
     */
    function getClaimInfo(uint256 claimId) external view returns (
        address, address, uint256, string memory, uint256, uint256, ClaimStatus
    ) {
        require(claimId < claimCounter, "InsurancePool: Invalid claim ID");

        Claim memory claim = claims[claimId];
        return (
            claim.claimant,
            claim.token,
            claim.amount,
            claim.reason,
            claim.submittedTime,
            claim.processedTime,
            claim.status
        );
    }

    /**
     * @dev 获取保险池统计信息
     * @return 总质押金额、总赔付金额、可赔付上限、保险池状态
     */
    function getPoolStats() external view returns (uint256, uint256, uint256, PoolStatus) {
        return (
            poolInfo.totalStaked,
            poolInfo.totalClaimed,
            poolInfo.claimableLimit,
            poolInfo.status
        );
    }

    /**
     * @dev 紧急提取代币（仅管理员，用于紧急情况）
     * @param token 代币地址
     * @param to 接收地址
     * @param amount 金额
     */
    function emergencyWithdraw(
        address token,
        address to,
        uint256 amount
    ) external onlyRole(ADMIN_ROLE) {
        require(to != address(0), "InsurancePool: Invalid recipient");
        
        if (token == address(poolToken)) {
            require(
                poolInfo.status == PoolStatus.Liquidating,
                "InsurancePool: Can only withdraw pool token during liquidation"
            );
        }
        
        IERC20(token).safeTransfer(to, amount);
    }
}