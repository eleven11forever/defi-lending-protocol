import Image from "next/image";
import { ConnectButton } from "@/components/ConnectButton";

export default function Home() {
  return (
    <div className="font-sans min-h-screen p-8 pb-20 sm:p-20">
      <header className="flex justify-between items-center mb-12">
        <h1 className="text-2xl font-bold">DeFi 借贷协议</h1>
        <ConnectButton />
      </header>
      
      <main className="flex flex-col gap-8">
        <section className="bg-white dark:bg-gray-800 p-6 rounded-lg shadow-md">
          <h2 className="text-xl font-semibold mb-4">超额抵押借贷平台</h2>
          <p className="text-gray-600 dark:text-gray-300 mb-4">
            欢迎使用我们的去中心化借贷协议，通过超额抵押机制，安全地借入稳定币。
          </p>
          <div className="grid grid-cols-1 md:grid-cols-3 gap-4 mt-6">
            <div className="bg-blue-50 dark:bg-blue-900/30 p-4 rounded-md">
              <h3 className="font-medium mb-2">存入抵押品</h3>
              <p className="text-sm text-gray-600 dark:text-gray-300">存入您的加密资产作为抵押品，获得借款额度。</p>
            </div>
            <div className="bg-green-50 dark:bg-green-900/30 p-4 rounded-md">
              <h3 className="font-medium mb-2">借入稳定币</h3>
              <p className="text-sm text-gray-600 dark:text-gray-300">基于您的抵押品价值，借入稳定币用于各种用途。</p>
            </div>
            <div className="bg-purple-50 dark:bg-purple-900/30 p-4 rounded-md">
              <h3 className="font-medium mb-2">保险保障</h3>
              <p className="text-sm text-gray-600 dark:text-gray-300">我们的保险池机制为您的资产提供额外安全保障。</p>
            </div>
          </div>
        </section>

        <section className="mt-8">
          <div className="bg-white dark:bg-gray-800 p-6 rounded-lg shadow-md">
            <h2 className="text-xl font-semibold mb-4">开始使用</h2>
            <p className="text-gray-600 dark:text-gray-300 mb-6">连接您的钱包，开始使用我们的DeFi借贷协议。</p>
            
            <div className="flex gap-4 items-center flex-col sm:flex-row">
              <button
                className="rounded-md bg-blue-600 px-4 py-2 text-white font-medium hover:bg-blue-700 transition-colors w-full sm:w-auto disabled:opacity-50 disabled:cursor-not-allowed"
                disabled
              >
                存入资产
              </button>
                <button
                  className="rounded-md bg-green-600 px-4 py-2 text-white font-medium hover:bg-green-700 transition-colors w-full sm:w-auto disabled:opacity-50 disabled:cursor-not-allowed"
                  disabled
                >
                  借入稳定币
                </button>
              </div>
            </div>
          </section>
        </main>
      <footer className="mt-12 flex gap-[24px] flex-wrap items-center justify-center">
        <a
          className="flex items-center gap-2 hover:underline hover:underline-offset-4"
          href="https://nextjs.org/learn?utm_source=create-next-app&utm_medium=appdir-template-tw&utm_campaign=create-next-app"
          target="_blank"
          rel="noopener noreferrer"
        >
          <Image
            aria-hidden
            src="/file.svg"
            alt="File icon"
            width={16}
            height={16}
          />
          Learn
        </a>
        <a
          className="flex items-center gap-2 hover:underline hover:underline-offset-4"
          href="https://vercel.com/templates?framework=next.js&utm_source=create-next-app&utm_medium=appdir-template-tw&utm_campaign=create-next-app"
          target="_blank"
          rel="noopener noreferrer"
        >
          <Image
            aria-hidden
            src="/window.svg"
            alt="Window icon"
            width={16}
            height={16}
          />
          Examples
        </a>
        <a
          className="flex items-center gap-2 hover:underline hover:underline-offset-4"
          href="https://nextjs.org?utm_source=create-next-app&utm_medium=appdir-template-tw&utm_campaign=create-next-app"
          target="_blank"
          rel="noopener noreferrer"
        >
          <Image
            aria-hidden
            src="/globe.svg"
            alt="Globe icon"
            width={16}
            height={16}
          />
          项目文档
        </a>
      </footer>
    </div>
  );
}
