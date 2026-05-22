require("@nomicfoundation/hardhat-toolbox");
require("@vechain/sdk-hardhat-plugin");
require("dotenv").config();

const privateKey = process.env.DEPLOYER_PRIVATE_KEY
  ? `0x${process.env.DEPLOYER_PRIVATE_KEY.replace(/^0x/, "")}`
  : "0x0000000000000000000000000000000000000000000000000000000000000001";

/** @type import('hardhat/config').HardhatUserConfig */
module.exports = {
  solidity: {
    version: "0.8.20",
    settings: {
      optimizer: { enabled: true, runs: 200 },
      evmVersion: "paris"
    }
  },
  networks: {
    vechain_testnet: {
      url: "https://testnet.vechain.org",
      accounts: [privateKey],
      debug: false,
      gas: "auto",
      gasPrice: "auto",
      gasMultiplier: 1,
      timeout: 60000,
      httpHeaders: {}
    },
    vechain_mainnet: {
      url: "https://mainnet.vechain.org",
      accounts: [privateKey],
      debug: false,
      gas: "auto",
      gasPrice: "auto",
      gasMultiplier: 1,
      timeout: 60000,
      httpHeaders: {}
    },
  },
};