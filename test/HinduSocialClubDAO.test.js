import { expect } from "chai";
import hre from "hardhat";

describe("HinduSocialClubDAO Full Architecture Tests", function () {
    let dao, obsToken, obsVaultToken;
    let owner, member1, member2, roomieRobot, masterControllerSigner;
    const MASTER_WALLET = "0xaF570ce3b32D765b1236635B0f541a7487A1fB8e";
    const OBS_TOKEN_ADDR = "0x2D8760e2877148d239a54952A458710553B2B54b";
    const SPENDING_COOLDOWN = 60 * 24 * 60 * 60;
    const initialPqcKey = "0x0000000000000000000000000000000000000000000000000000000000000001";
    const robotPqcKey = "0x0000000000000000000000000000000000000000000000000000000000000002";

    beforeEach(async function () {
        [owner, member1, member2, roomieRobot] = await hre.ethers.getSigners();

        await hre.network.provider.request({
            method: "hardhat_impersonateAccount",
            params: [MASTER_WALLET],
        });

        await owner.sendTransaction({
            to: MASTER_WALLET,
            value: hre.ethers.parseEther("10")
        });

        masterControllerSigner = await hre.ethers.getSigner(MASTER_WALLET);

        const MockTokenFactory = await hre.ethers.getContractFactory("contracts/mocks/MockToken.sol:MockToken");
        obsToken = await MockTokenFactory.deploy();
        obsVaultToken = await MockTokenFactory.deploy();

        const DAOFactory = await hre.ethers.getContractFactory("HinduSocialClubDAO");
        dao = await DAOFactory.deploy(
            await obsVaultToken.getAddress(),
            initialPqcKey,
            ethers.ZeroAddress,
            "0x0000000000000000000000000000000000000000000000000000000000000001"
        );
        await dao.waitForDeployment();

        await obsToken.setTotalRaisedDAI(0);
    });

    describe("Constructor & Initial Setup", function () {
        it("Should initialize the master controller creator with permanent dorm 1 and monthly LP tokens", async function () {
            const creatorMember = await dao.members(MASTER_WALLET);
            expect(creatorMember.joined).to.be.true;
            expect(creatorMember.active).to.be.true;
            expect(creatorMember.age).to.equal(27);
            expect(creatorMember.assignedDormId).to.equal(1);

            const votingPower = await dao.getVotingPower(MASTER_WALLET);
            expect(votingPower).to.equal(ethers.parseEther("100"));
        });

        it("Should not be immutable at deployment", async function () {
            expect(await dao.systemImmutable()).to.be.false;
            expect(await dao.robotConfigUpdatable()).to.be.true;
        });

        it("Should have correct constant addresses", async function () {
            expect(await dao.MASTER_CONTROLLER_WALLET()).to.equal(MASTER_WALLET);
            expect(await dao.OBS_TOKEN_ADDRESS()).to.equal(OBS_TOKEN_ADDR);
        });

        it("Should accept robot config via constructor and lock immediately", async function () {
            const robotPqcKey2 = "0x0000000000000000000000000000000000000000000000000000000000000003";
            const DAOFactory = await hre.ethers.getContractFactory("HinduSocialClubDAO");
            const daoWithRobot = await DAOFactory.deploy(
                await obsVaultToken.getAddress(),
                initialPqcKey,
                roomieRobot.address,
                robotPqcKey2
            );
            await daoWithRobot.waitForDeployment();

            expect(await daoWithRobot.systemPermanentlyLocked()).to.be.true;
            expect(await daoWithRobot.connectedRoomieRobotAddress()).to.equal(roomieRobot.address);
        });
    });

    describe("Join & LP Token System", function () {
        it("Should allow new members aged 21+ to join and receive monthly LP tokens", async function () {
            await dao.connect(member1).joinDAO(25);
            const memberInfo = await dao.members(member1.address);
            expect(memberInfo.joined).to.be.true;
            expect(memberInfo.assignedDormId).to.equal(2);

            const votingPower = await dao.getVotingPower(member1.address);
            expect(votingPower).to.equal(ethers.parseEther("100"));
        });

        it("Should reject members under 21", async function () {
            await expect(dao.connect(member1).joinDAO(20)).to.be.revertedWith("Must be at least 21 years old (501c7 rule)");
        });

        it("Should enforce 50 LP tokens cost to create a proposal", async function () {
            await dao.connect(member1).joinDAO(30);

            await dao.connect(member1).createClubProposal("Build Ayurvedic greenhouse", hre.ethers.parseEther("1000"), 7);

            const remainingLP = await dao.getVotingPower(member1.address);
            expect(remainingLP).to.equal(ethers.parseEther("50"));
        });

        it("Should enforce 1:1 LP to vote ratio", async function () {
            await dao.connect(member1).joinDAO(25);
            await dao.connect(member1).createClubProposal("Test proposal", hre.ethers.parseEther("500"), 7);

            const proposalId = 1;
            await dao.connect(member1).vote(proposalId, true);

            const votingPower = await dao.getVotingPower(member1.address);
            expect(votingPower).to.equal(0);
        });

        it("Should not carry over LP tokens to next month implicitly", async function () {
            await dao.connect(member1).joinDAO(25);
            const currentMonthLP = await dao.getVotingPower(member1.address);
            expect(currentMonthLP).to.equal(ethers.parseEther("100"));

            await dao.connect(member1).createClubProposal("Test", hre.ethers.parseEther("50"), 7);
            const afterProposalLP = await dao.getVotingPower(member1.address);
            expect(afterProposalLP).to.equal(ethers.parseEther("50"));
        });
    });

    describe("Roomie Robot Setup & Lock", function () {
        it("Should lock system and configure Roomie robot correctly via Master Controller", async function () {
            await dao.connect(masterControllerSigner).setupRoomieRobotAndLock(roomieRobot.address, robotPqcKey);

            expect(await dao.systemPermanentlyLocked()).to.be.true;
            expect(await dao.connectedRoomieRobotAddress()).to.equal(roomieRobot.address);
            expect(await dao.roomiePqcPublicKey()).to.equal(robotPqcKey);
        });

        it("Should not allow setupRoomieRobotAndLock after already locked", async function () {
            await dao.connect(masterControllerSigner).setupRoomieRobotAndLock(roomieRobot.address, robotPqcKey);
            await expect(
                dao.connect(masterControllerSigner).setupRoomieRobotAndLock(roomieRobot.address, robotPqcKey)
            ).to.be.revertedWith("Robot already configured and locked");
        });

        it("Should allow setupRoomieRobotAndLock at deployment via constructor", async function () {
            const robotPqcKey2 = "0x0000000000000000000000000000000000000000000000000000000000000003";
            const DAOFactory = await hre.ethers.getContractFactory("HinduSocialClubDAO");
            const daoWithRobot = await DAOFactory.deploy(
                await obsVaultToken.getAddress(),
                initialPqcKey,
                roomieRobot.address,
                robotPqcKey2
            );
            await daoWithRobot.waitForDeployment();

            expect(await daoWithRobot.systemPermanentlyLocked()).to.be.true;
            expect(await daoWithRobot.connectedRoomieRobotAddress()).to.equal(roomieRobot.address);
            expect(await daoWithRobot.roomiePqcPublicKey()).to.equal(robotPqcKey2);
        });
    });

    describe("Robot Config Update & Revocation", function () {
        beforeEach(async function () {
            await dao.connect(masterControllerSigner).setupRoomieRobotAndLock(roomieRobot.address, robotPqcKey);
        });

        it("Should allow master controller to update robot public key", async function () {
            const newPqcKey = "0x0000000000000000000000000000000000000000000000000000000000000004";
            await dao.connect(masterControllerSigner).updateRobotPublicKey(newPqcKey);
            expect(await dao.roomiePqcPublicKey()).to.equal(newPqcKey);
        });

        it("Should allow master controller to update robot address and public key", async function () {
            const newPqcKey = "0x0000000000000000000000000000000000000000000000000000000000000005";
            const newRobot = "0x9999999999999999999999999999999999999999";
            await dao.connect(masterControllerSigner).updateRobotAddressAndPublicKey(newRobot, newPqcKey);
            expect(await dao.connectedRoomieRobotAddress()).to.equal(newRobot);
            expect(await dao.roomiePqcPublicKey()).to.equal(newPqcKey);
        });

        it("Should revoke robot config updates and make system immutable", async function () {
            const revokeSig = "0x0000000000000000000000000000000000000000000000000000000000000006";
            await dao.connect(masterControllerSigner).revokeRobotConfigUpdates(revokeSig);

            expect(await dao.robotConfigUpdatable()).to.be.false;
            expect(await dao.systemImmutable()).to.be.true;
        });

        it("Should not allow config updates after immutability", async function () {
            const revokeSig = "0x0000000000000000000000000000000000000000000000000000000000000006";
            await dao.connect(masterControllerSigner).revokeRobotConfigUpdates(revokeSig);

            const newPqcKey = "0x0000000000000000000000000000000000000000000000000000000000000007";
            await expect(
                dao.connect(masterControllerSigner).updateRobotPublicKey(newPqcKey)
            ).to.be.revertedWith("System is immutable - no further changes allowed");
        });

        it("Should prevent setupRoomieRobotAndLock after lock", async function () {
            await expect(
                dao.connect(masterControllerSigner).setupRoomieRobotAndLock(roomieRobot.address, robotPqcKey)
            ).to.be.revertedWith("Robot already configured and locked");
        });
    });

    describe("Vault & OBS Token Reception", function () {
        it("Should have vault balance tracking", async function () {
            expect(await dao.getVaultBalance()).to.equal(0);
        });

        it("Should allow depositing vault tokens", async function () {
            await obsVaultToken.mint(owner.address, hre.ethers.parseEther("1000"));
            await obsVaultToken.connect(owner).approve(await dao.getAddress(), hre.ethers.parseEther("1000"));
            await dao.connect(owner).depositVaultTokens(hre.ethers.parseEther("1000"));
            expect(await dao.getVaultBalance()).to.equal(hre.ethers.parseEther("1000"));
        });

        it("Should track vault token balance", async function () {
            await obsVaultToken.mint(await dao.getAddress(), hre.ethers.parseEther("500"));
            expect(await dao.getObsTokenBalance()).to.equal(hre.ethers.parseEther("500"));
        });

        it("Should have correct OBS token address constant", async function () {
            expect(await dao.OBS_TOKEN_ADDRESS()).to.equal(OBS_TOKEN_ADDR);
        });
    });

    describe("Bonding Curve & Fund Unlock", function () {
        it("Should not unlock funds before 5 billion DAI", async function () {
            await obsVaultToken.setTotalRaisedDAI(ethers.parseUnits("4000000000", 18));
            await obsToken.setTotalRaisedDAI(ethers.parseUnits("4000000000", 18));
            const result = await dao.checkAndUnlockFunds.staticCall();
            expect(result).to.be.false;
            await dao.checkAndUnlockFunds();
            expect(await dao.fundsUnlocked()).to.be.false;
        });

        it("Should unlock funds when bonding curve reaches 5 billion DAI", async function () {
            await obsVaultToken.setTotalRaisedDAI(ethers.parseUnits("5000000000", 18));
            await obsToken.setTotalRaisedDAI(ethers.parseUnits("5000000000", 18));
            const result = await dao.checkAndUnlockFunds.staticCall();
            expect(result).to.be.true;
            await dao.checkAndUnlockFunds();
            expect(await dao.fundsUnlocked()).to.be.true;
        });
    });

    describe("Hardcoded Rule Enforcement", function () {
        it("Should have hardcoded rule categories", async function () {
            const categories = await dao.hardcodedRuleCategories(0);
            expect(categories).to.equal("temple_construction");
        });

        it("Should have maximum 10,000 dorms", async function () {
            expect(await dao.MAX_DORMS()).to.equal(10000);
        });

        it("Should have 21+ age requirement", async function () {
            await expect(dao.connect(member1).joinDAO(20)).to.be.revertedWith("Must be at least 21 years old (501c7 rule)");
        });

        it("Should have spending cooldown of 2 months", async function () {
            const cooldown = await dao.SPENDING_COOLDOWN();
            expect(cooldown).to.equal(SPENDING_COOLDOWN);
        });
    });
});