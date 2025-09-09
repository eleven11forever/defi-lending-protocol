'use client';

import { useAccount, useBalance, useNetwork, useSwitchNetwork } from 'wagmi';
import { useConnectModal } from '@rainbow-me/rainbowkit';
import { useCallback } from 'react';
import { formatEtherAmount, truncateAddress } from '@/utils/web3';

/**
 * 钱包连接和状态管理的自定义Hook
 */
export function useWallet() {
  const { address, isConnected, isConnecting, isDisconnected } = useAccount();
  const { chain } = useNetwork();
  const { openConnectModal } = useConnectModal();
  const { switchNetwork } = useSwitchNetwork();
  
  // 获取钱包ETH余额
  const { data: balanceData } = useBalance({
    address,
    watch: true,
  });

  // 格式化后的ETH余额
  const formattedBalance = balanceData ? 
    formatEtherAmount(balanceData.value) : 
    '0.0000';

  // 格式化后的地址显示
  const displayAddress = address ? truncateAddress(address) : '';

  // 连接钱包
  const connectWallet = useCallback(() => {
    if (openConnectModal) {
      openConnectModal();
    }
  }, [openConnectModal]);

  // 切换网络
  const changeNetwork = useCallback((chainId: number) => {
    if (switchNetwork) {
      switchNetwork(chainId);
    }
  }, [switchNetwork]);

  return {
    address,
    displayAddress,
    isConnected,
    isConnecting,
    isDisconnected,
    chain,
    balance: balanceData?.value,
    formattedBalance,
    connectWallet,
    changeNetwork,
  };
}