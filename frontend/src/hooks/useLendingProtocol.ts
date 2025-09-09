'use client';

import { useCallback } from 'react';
// 从wagmi中导入hooks
import { useAccount, useContractRead, useContractWrite, useNetwork } from 'wagmi';
import { LendingProtocolABI, contractAddresses } from '@/config/contracts';
import { parseEtherInput, parseTokenInput } from '@/utils/web3';

/**
 * 借贷协议合约交互的自定义Hook
 */
export function useLendingProtocol() {
  const { address } = useAccount();
  const { chain } = useNetwork();
  
  // 获取合约地址
  const getLendingProtocolAddress = useCallback(() => {
    if (!chain) return null;
    
    const networkName = chain.name?.toLowerCase() || '';
    // 使用类型守卫代替类型断言
    if (networkName && networkName in contractAddresses) {
      return contractAddresses[networkName]?.lendingProtocol;
    }
    return null;
  }, [chain]);

  const contractAddress = getLendingProtocolAddress();

  // 获取用户健康因子
  const { data: healthFactor, refetch: refetchHealthFactor } = useContractRead({
    address: contractAddress ? contractAddress as `0x${string}` : undefined,
    abi: LendingProtocolABI,
    functionName: 'getHealthFactor',
    args: [address],
    enabled: Boolean(address && contractAddress),
  });

  // 获取用户抵押品价值
  const { data: collateralValue, refetch: refetchCollateralValue } = useContractRead({
    address: contractAddress ? contractAddress as `0x${string}` : undefined,
    abi: LendingProtocolABI,
    functionName: 'getTotalCollateralValueInUSD',
    args: [address],
    enabled: !!address && !!contractAddress,
  });

  // 获取用户债务价值
  const { data: debtValue, refetch: refetchDebtValue } = useContractRead({
    address: contractAddress ? contractAddress as `0x${string}` : undefined,
    abi: LendingProtocolABI,
    functionName: 'getTotalDebtInUSD',
    args: [address],
    enabled: !!address && !!contractAddress,
  });

  // 存入抵押品
  const { writeAsync: depositCollateral } = useContractWrite({
    address: contractAddress ? contractAddress as `0x${string}` : undefined,
    abi: LendingProtocolABI,
    functionName: 'depositCollateral',
  });

  // 提取抵押品
  const { writeAsync: withdrawCollateral } = useContractWrite({
    address: contractAddress ? contractAddress as `0x${string}` : undefined,
    abi: LendingProtocolABI,
    functionName: 'withdrawCollateral',
  });

  // 借入稳定币
  const { writeAsync: borrowStablecoin } = useContractWrite({
    address: contractAddress ? contractAddress as `0x${string}` : undefined,
    abi: LendingProtocolABI,
    functionName: 'borrow',
  });

  // 偿还债务
  const { writeAsync: repayDebt } = useContractWrite({
    address: contractAddress ? contractAddress as `0x${string}` : undefined,
    abi: LendingProtocolABI,
    functionName: 'repay',
  });

  // 存入抵押品函数
  const handleDepositCollateral = useCallback(
    async (assetAddress: string, amount: string) => {
      if (!depositCollateral || !address) return;
      
      try {
        const parsedAmount = parseTokenInput(amount);
        const tx = await depositCollateral({
          args: [assetAddress, parsedAmount],
        });
        return tx;
      } catch (error) {
        console.error('Error depositing collateral:', error);
        throw error;
      }
    },
    [depositCollateral, address]
  );

  // 提取抵押品函数
  const handleWithdrawCollateral = useCallback(
    async (assetAddress: string, amount: string) => {
      if (!withdrawCollateral || !address) return;
      
      try {
        const parsedAmount = parseTokenInput(amount);
        const tx = await withdrawCollateral({
          args: [assetAddress, parsedAmount],
        });
        return tx;
      } catch (error) {
        console.error('Error withdrawing collateral:', error);
        throw error;
      }
    },
    [withdrawCollateral, address]
  );

  // 借入稳定币函数
  const handleBorrow = useCallback(
    async (amount: string) => {
      if (!borrowStablecoin || !address) return;
      
      try {
        const parsedAmount = parseTokenInput(amount);
        const tx = await borrowStablecoin({
          args: [parsedAmount],
        });
        return tx;
      } catch (error) {
        console.error('Error borrowing stablecoin:', error);
        throw error;
      }
    },
    [borrowStablecoin, address]
  );

  // 偿还债务函数
  const handleRepay = useCallback(
    async (amount: string) => {
      if (!repayDebt || !address) return;
      
      try {
        const parsedAmount = parseTokenInput(amount);
        const tx = await repayDebt({
          args: [parsedAmount],
        });
        return tx;
      } catch (error) {
        console.error('Error repaying debt:', error);
        throw error;
      }
    },
    [repayDebt, address]
  );

  // 刷新所有数据
  const refreshData = useCallback(() => {
    refetchHealthFactor();
    refetchCollateralValue();
    refetchDebtValue();
  }, [refetchHealthFactor, refetchCollateralValue, refetchDebtValue]);

  return {
    healthFactor,
    collateralValue,
    debtValue,
    depositCollateral: handleDepositCollateral,
    withdrawCollateral: handleWithdrawCollateral,
    borrow: handleBorrow,
    repay: handleRepay,
    refreshData,
    isContractAvailable: !!contractAddress,
  };
}