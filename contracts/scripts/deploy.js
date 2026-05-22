const hre = require("hardhat");

async function main() {
  console.log("Deploying PredictChain contract...");
  const PredictChain = await hre.ethers.getContractFactory("PredictChain");
  const contract = await PredictChain.deploy();
  await contract.waitForDeployment();
  const address = await contract.getAddress();
  console.log(`\nPredictChain deployed to: ${address}`);
  console.log(`\nAdd this to your .env files:`);
  console.log(`CONTRACT_ADDRESS=${address}`);
  console.log(`REACT_APP_CONTRACT_ADDRESS=${address}`);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});