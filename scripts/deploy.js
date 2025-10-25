const hre = require("hardhat");

async function main() {
  const FlashLoanArbitrage = await hre.ethers.getContractFactory("FlashLoanArbitrage");
  const contract = await FlashLoanArbitrage.deploy(
    process.env.AAVE_POOL,
    process.env.WETH,
    process.env.UNISWAP_ROUTER,
    process.env.SUSHISWAP_ROUTER,
    process.env.CURVE_POOL,
    process.env.BALANCER_VAULT
  );

  await contract.deployed();
  console.log("FlashLoanArbitrage deployed to:", contract.address);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
