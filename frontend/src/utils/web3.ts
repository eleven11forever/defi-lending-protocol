import { formatEther, formatUnits, parseEther, parseUnits } from 'viem';

/**
 * 格式化以太币金额为可读格式
 * @param value 以wei为单位的金额
 * @param decimals 小数位数
 * @returns 格式化后的金额字符串
 */
export function formatEtherAmount(value: bigint | string, decimals: number = 4): string {
  try {
    const formattedValue = typeof value === 'string' ? value : formatEther(value);
    const floatValue = parseFloat(formattedValue);
    return floatValue.toFixed(decimals);
  } catch (error) {
    console.error('Error formatting ether amount:', error);
    return '0.0000';
  }
}

/**
 * 格式化代币金额为可读格式
 * @param value 代币金额（以最小单位表示）
 * @param decimals 代币小数位数
 * @param displayDecimals 显示的小数位数
 * @returns 格式化后的金额字符串
 */
export function formatTokenAmount(
  value: bigint | string,
  decimals: number = 18,
  displayDecimals: number = 4
): string {
  try {
    const formattedValue = typeof value === 'string' 
      ? value 
      : formatUnits(value, decimals);
    const floatValue = parseFloat(formattedValue);
    return floatValue.toFixed(displayDecimals);
  } catch (error) {
    console.error('Error formatting token amount:', error);
    return '0.0000';
  }
}

/**
 * 将用户输入的以太币金额转换为wei
 * @param amount 用户输入的金额
 * @returns 以wei为单位的金额
 */
export function parseEtherInput(amount: string): bigint {
  try {
    return parseEther(amount);
  } catch (error) {
    console.error('Error parsing ether input:', error);
    return 0n;
  }
}

/**
 * 将用户输入的代币金额转换为最小单位
 * @param amount 用户输入的金额
 * @param decimals 代币小数位数
 * @returns 以最小单位表示的代币金额
 */
export function parseTokenInput(amount: string, decimals: number = 18): bigint {
  try {
    return parseUnits(amount, decimals);
  } catch (error) {
    console.error('Error parsing token input:', error);
    return 0n;
  }
}

/**
 * 截断地址显示
 * @param address 完整的以太坊地址
 * @param startLength 开头保留的字符数
 * @param endLength 结尾保留的字符数
 * @returns 截断后的地址字符串
 */
export function truncateAddress(
  address: string,
  startLength: number = 6,
  endLength: number = 4
): string {
  if (!address) return '';
  if (address.length <= startLength + endLength) return address;
  
  return `${address.slice(0, startLength)}...${address.slice(-endLength)}`;
}