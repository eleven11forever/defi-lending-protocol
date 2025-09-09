'use client';

import { useAccount, useConnect, useDisconnect, useBalance } from 'wagmi';
import { useState, useEffect } from 'react';

export function ConnectButton() {
  const { address, isConnected, chain } = useAccount();
  const { connect, connectors, isPending } = useConnect();
  const { disconnect } = useDisconnect();
  const [isDropdownOpen, setIsDropdownOpen] = useState(false);
  const [mounted, setMounted] = useState(false);
  
  // 处理客户端渲染
  useEffect(() => {
    setMounted(true);
  }, []);
  
  // 如果未挂载，返回占位符以避免水合错误
  if (!mounted) return <div className="w-[140px] h-[40px]"></div>;
  
  if (!isConnected) {
    return (
      <button
        onClick={() => connect({ connector: connectors[0] })}
        disabled={isPending}
        type="button"
        className="rounded-full bg-blue-600 px-4 py-2 text-sm font-semibold text-white shadow-sm hover:bg-blue-500 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-blue-600"
      >
        {isPending ? '连接中...' : '连接钱包'}
      </button>
    );
  }
  
  // 已连接状态
  const truncatedAddress = `${address?.slice(0, 6)}...${address?.slice(-4)}`;
  
  return (
    <div className="relative">
      <div className="flex items-center gap-2">
        {chain && chain.id !== 11155111 && ( // 检查是否连接到 Sepolia 测试网络
          <button
            onClick={() => setIsDropdownOpen(!isDropdownOpen)}
            type="button"
            className="rounded-full bg-red-600 px-4 py-2 text-sm font-semibold text-white"
          >
            错误网络
          </button>
        )}

        <button
          onClick={() => setIsDropdownOpen(!isDropdownOpen)}
          type="button"
          className="rounded-full bg-blue-100 dark:bg-blue-900 px-4 py-2 text-sm font-semibold text-blue-900 dark:text-blue-100 flex items-center gap-2"
        >
          <span>{truncatedAddress}</span>
        </button>
        
        {isDropdownOpen && (
          <div className="absolute right-0 mt-2 w-48 bg-white dark:bg-gray-800 rounded-md shadow-lg py-1 z-10 border border-gray-200 dark:border-gray-700">
            <button
              onClick={() => disconnect()}
              className="block w-full text-left px-4 py-2 text-sm text-gray-700 dark:text-gray-200 hover:bg-gray-100 dark:hover:bg-gray-700"
            >
              断开连接
            </button>
          </div>
        )}
      </div>
    </div>
  );
}