import { expect } from "chai";
import hre from "hardhat";

describe("HinduSocialClubDAO Architecture Tests", function () {
    let dao, obsToken, obsVaultToken;
    let owner, member1, roomieRobot;
    let masterControllerSigner;
    const MASTER_WALLET = "0xaF570ce3b32D765b1236635B0f541a7487A1fB8e";
    const initialPqcKey = Buffer.from("mock-dao-pqc-public-key-32bytes-padding!!");

    beforeEach(async function () {
        [owner, member1, roomieRobot] = await hre.ethers.getSigners();

        // Impersonate the hardcoded master controller wallet for local testing
        await hre.network.provider.request({
            method: "hardhat_impersonateAccount",
            params: [MASTER_WALLET],
        });
        
        // Fund the impersonated account with ETH for gas
        await owner.sendTransaction({
            to: MASTER_WALLET,
            value: hre.ethers.parseEther("10")
        });

        masterControllerSigner = await hre.ethers.getSigner(MASTER_WALLET);

        // Deploy Mock Tokens
        const MockTokenFactory = await hre.ethers.getContractFactory("contracts/mocks/MockToken.sol:MockToken");
        obsToken = await MockTokenFactory.deploy();
        obsVaultToken = await MockTokenFactory.deploy();

        // Deploy DAO contract
        const DAOFactory = await hre.ethers.getContractFactory("HinduSocialClubDAO");
        dao = await DAOFactory.deploy(await obsVaultToken.getAddress(), initialPqcKey);
    });

    it("Should initialize the master controller creator with permanent dorm 1 and monthly LP tokens", async function () {
        const creatorMember = await dao.members(MASTER_WALLET);
        expect(creatorMember.joined).to.be.true;
        expect(creatorMember.assignedDormId).to.equal(1);

        const votingPower = await dao.getVotingPower(MASTER_WALLET);
        expect(votingPower).to.equal(hre.ethers.parseEther("100"));
    });

    it("Should allow new members aged 21+ to join and receive monthly LP tokens", async function () {
        await dao.connect(member1).joinDAO(25);
        const memberInfo = await dao.members(member1.address);
        expect(memberInfo.joined).to.be.true;
        expect(memberInfo.assignedDormId).to.equal(2);

        const votingPower = await dao.getVotingPower(member1.address);
        expect(votingPower).to.equal(hre.ethers.parseEther("100"));
    });

    it("Should enforce 50 LP tokens cost to create a proposal", async function () {
        await dao.connect(member1).joinDAO(30);
        
        await dao.connect(member1).createClubProposal("Build Ayurvedic greenhouse", hre.ethers.parseEther("1000"), 7);
        
        const remainingLP = await dao.getVotingPower(member1.address);
        expect(remainingLP).to.equal(hre.ethers.parseEther("50"));
    });

    it("Should lock system and configure Roomie robot correctly via Master Controller", async function () {
        const robotPqcKey = Buffer.from("mock-robot-pqc-public-key-32bytes-padding!!");
        await dao.connect(masterControllerSigner).setupRoomieRobotAndLock(roomieRobot.address, robotPqcKey);

        expect(await dao.systemPermanentlyLocked()).to.be.true;
        expect(await dao.connectedRoomieRobotAddress()).to.equal(roomieRobot.address);
    });
});
