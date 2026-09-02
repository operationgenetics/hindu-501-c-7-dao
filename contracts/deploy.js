const { ethers } = require("ethers");
const { EthereumProvider } = require("@walletconnect/ethereum-provider");
const QRCode = require("qrcode-terminal");
const fs = require("fs");
const path = require("path");

const ARBITRUM_RPC = "https://arb1.arbitrum.io/rpc";
const contractArtifactPath = path.join(__dirname, "../out/HinduSocialClubDAO.sol/HinduSocialClubDAO.json");

if (!fs.existsSync(contractArtifactPath)) {
    console.error("Error: Contract artifact not found. Please run 'forge build' first.");
    process.exit(1);
}
const contractArtifact = JSON.parse(fs.readFileSync(contractArtifactPath, "utf8"));

async function waitForReceiptWithRetry(txHash, provider, maxRetries = 40, intervalMs = 3000) {
    console.log(`Polling Arbitrum RPC for receipt (Hash: ${txHash})...`);
    for (let i = 0; i < maxRetries; i++) {
        try {
            const receipt = await provider.getTransactionReceipt(txHash);
            if (receipt) return receipt;
        } catch (err) {}
        await new Promise((resolve) => setTimeout(resolve, intervalMs));
    }
    throw new Error(`Transaction receipt not found after timeout.`);
}

async function main() {
    console.log("Initializing WalletConnect session for Arbitrum One (Chain ID: 42161)...");

    const wcProvider = await EthereumProvider.init({
        projectId: "3a8170812b534d0ff9d794f19a901d64",
        chains: [42161],
        rpcMap: { 42161: ARBITRUM_RPC },
        metadata: {
            name: "Hindu 501(c)(7) Social Club DAO",
            description: "Off-Grid PQC Social Club DAO Deployment on Arbitrum One",
            url: "https://obscura.network",
            icons: ["https://avatars.githubusercontent.com/u/37784886"]
        },
        showQrModal: false
    });

    wcProvider.on("display_uri", (uri) => {
        console.log("\n==================================================================");
        console.log("SCAN THIS QR CODE IN METAMASK MOBILE (Ensure network is Arbitrum One)");
        console.log("==================================================================\n");
        QRCode.generate(uri, { small: true }, (qr) => console.log(qr));
        console.log(`\nDirect WalletConnect URI Link:\n${uri}\n`);
    });

    console.log("Connecting to WalletConnect relay network...");
    await wcProvider.connect();

    const wcBrowserProvider = new ethers.BrowserProvider(wcProvider, "any");
    const staticArbProvider = new ethers.JsonRpcProvider(ARBITRUM_RPC);
    const signer = await wcBrowserProvider.getSigner();
    const deployerAddress = await signer.getAddress();

    console.log(`\nSuccessfully Connected Wallet: ${deployerAddress}`);

    const factory = new ethers.ContractFactory(
        contractArtifact.abi,
        contractArtifact.bytecode.object,
        signer
    );

    const obsVaultTokenAddress = "0x2D8760e2877148d239a54952A458710553B2B54b";
    const initialDaoPqcKey = "0x0000000000000000000000000000000000000000000000000000000000000001";
    const initialRobotAddress = "0x0000000000000000000000000000000000000000";
    const initialRobotPqcKey = "0x0000000000000000000000000000000000000000000000000000000000000001";

    console.log("Preparing deployment transaction...");
    console.log(`Vault/Bonding-curve token (OBS): ${obsVaultTokenAddress}`);
    console.log("Off-grid PQC: daoPqcPublicKey + roomiePqcPublicKey will be stored on-chain;");
    console.log("biometric templates remain hard-locked on Roomie MCU (never on-chain).");
    
    const deployTx = await factory.getDeployTransaction(obsVaultTokenAddress, initialDaoPqcKey, initialRobotAddress, initialRobotPqcKey);

    console.log("Sending deployment transaction to MetaMask mobile... Please check your app and approve.");

    let txResponse;
    try {
        txResponse = await signer.sendTransaction(deployTx);
    } catch (err) {
        if (err.code === "ACTION_REJECTED" || err.message?.includes("User denied")) {
            console.error("\n[!] Transaction was rejected in MetaMask. Please try again and accept the prompt.");
        } else {
            console.error("\n[!] Transaction error:", err);
        }
        process.exit(1);
    }

    const txHash = txResponse.hash;
    console.log(`\nTransaction Broadcasted! Hash: ${txHash}`);
    
    const receipt = await waitForReceiptWithRetry(txHash, staticArbProvider);

    console.log(`\n==========================================`);
    console.log(`Deployment Successful on Arbitrum One!`);
    console.log(`HinduSocialClubDAO Address: ${receipt.contractAddress}`);
    console.log(`==========================================\n`);

    try { await wcProvider.disconnect(); } catch (e) {}
    process.exit(0);
}

main().catch((error) => {
    console.error("\nDeployment failed:", error);
    process.exit(1);
});
