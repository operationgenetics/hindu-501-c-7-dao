// SPDX-License-Identifier: AGPLv3-3.0
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../contracts/HinduSocialClubDAO.sol";

contract MockBindingCurve is IBindingCurveToken {
    uint256 public raisedDAI;
    function setRaisedDAI(uint256 _raisedDAI) external { raisedDAI = _raisedDAI; }
    function totalRaisedDAI() external view override returns (uint256) { return raisedDAI; }
}

contract MockERC20Vault is IERC20 {
    mapping(address => uint256) public balances;
    uint256 public totalRaisedDAI;
    function mint(address to, uint256 amount) external { balances[to] += amount; }
    function setTotalRaisedDAI(uint256 amount) external { totalRaisedDAI = amount; }
    function transfer(address recipient, uint256 amount) external override returns (bool) {
        require(balances[msg.sender] >= amount, "Insufficient balance");
        balances[msg.sender] -= amount;
        balances[recipient] += amount;
        return true;
    }
    function transferFrom(address from, address to, uint256 amount) external override returns (bool) {
        require(balances[from] >= amount, "Insufficient balance");
        balances[from] -= amount;
        balances[to] += amount;
        return true;
    }
    function approve(address spender, uint256 amount) external override returns (bool) {
        return true;
    }
    function balanceOf(address account) external view override returns (uint256) { return balances[account]; }
}

contract HinduSocialClubDAOTest is Test {
    HinduSocialClubDAO dao;
    MockBindingCurve bindingCurve;
    MockERC20Vault vaultToken;
    MockERC20Vault obsToken;

    address masterController = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address roomieBot = address(0x999);
    address member1 = address(0x222);
    bytes initialDaoPqcKey = hex"feedfacefeedfacefeedfacefeedfacefeedfacefeedfacefeedfacefeedface";
    bytes roomiePqcKey = hex"deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef";
    bytes newRobotPqcKey = hex"cafebabecafebabecafebabecafebabecafebabecafebabecafebabecafebabe";

    function setUp() public {
        vm.chainId(42161);
        vaultToken = new MockERC20Vault();
        obsToken = new MockERC20Vault();
        bindingCurve = new MockBindingCurve();
        dao = new HinduSocialClubDAO(address(vaultToken), initialDaoPqcKey, address(0), hex"0000000000000000000000000000000000000000000000000000000000000001");
    }

    function test_CreatorDormAllocation() public {
        (bool joined, bool active, uint256 age, uint256 dormId, , ) = dao.members(masterController);
        assertTrue(joined);
        assertTrue(active);
        assertEq(age, 27);
        assertEq(dormId, 1);
        assertEq(dao.activeMemberCount(), 1);
    }

    function test_MemberJoinAgeValidation() public {
        vm.prank(member1);
        dao.joinDAO(25);

        (, , uint256 age, uint256 dormId, , ) = dao.members(member1);
        assertEq(age, 25);
        assertEq(dormId, 2);
        assertEq(dao.activeMemberCount(), 2);
    }

    function test_MemberJoinAgeRejection() public {
        vm.prank(member1);
        vm.expectRevert("Must be at least 21 years old (501c7 rule)");
        dao.joinDAO(20);
    }

    function test_MeditationVerification() public {
        vm.prank(member1);
        dao.joinDAO(30);

        vm.prank(masterController);
        dao.setupRoomieRobotAndLock(roomieBot, roomiePqcKey);

        vm.prank(roomieBot);
        dao.verifyMeditationHallSession(member1, 60);
    }

    function test_MasterControllerRobotLockAndRevocation() public {
        vm.startPrank(masterController);
        dao.setupRoomieRobotAndLock(roomieBot, roomiePqcKey);
        assertEq(dao.connectedRoomieRobotAddress(), roomieBot);
        assertTrue(dao.systemPermanentlyLocked());

        dao.revokeRobotConfigUpdates(hex"1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef");
        assertFalse(dao.robotConfigUpdatable());
        assertTrue(dao.systemImmutable());
        vm.stopPrank();
    }

    function test_UpdateRobotPublicKey() public {
        vm.prank(masterController);
        dao.setupRoomieRobotAndLock(roomieBot, roomiePqcKey);

        vm.prank(masterController);
        dao.updateRobotPublicKey(newRobotPqcKey);
        assertEq(dao.roomiePqcPublicKey(), newRobotPqcKey);
    }

    function test_UpdateRobotAddressAndPublicKey() public {
        vm.prank(masterController);
        dao.setupRoomieRobotAndLock(roomieBot, roomiePqcKey);

        vm.prank(masterController);
        dao.updateRobotAddressAndPublicKey(address(0x888), newRobotPqcKey);
        assertEq(dao.connectedRoomieRobotAddress(), address(0x888));
        assertEq(dao.roomiePqcPublicKey(), newRobotPqcKey);
    }

    function test_ImmutableAfterRevoke() public {
        vm.prank(masterController);
        dao.setupRoomieRobotAndLock(roomieBot, roomiePqcKey);

        vm.prank(masterController);
        dao.revokeRobotConfigUpdates(hex"1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef");

        vm.prank(masterController);
        vm.expectRevert("System is immutable - no further changes allowed");
        dao.updateRobotPublicKey(newRobotPqcKey);
    }

    function test_ConstructorRobotSetup() public {
        HinduSocialClubDAO daoWithRobot = new HinduSocialClubDAO(address(vaultToken), initialDaoPqcKey, roomieBot, roomiePqcKey);
        assertEq(daoWithRobot.systemPermanentlyLocked(), true);
        assertEq(daoWithRobot.connectedRoomieRobotAddress(), roomieBot);
        assertEq(daoWithRobot.roomiePqcPublicKey(), roomiePqcKey);
    }

    function test_VaultReceive() public {
        vaultToken.mint(address(dao), 1000 ether);
        vaultToken.approve(address(dao), 1000 ether);

        vm.prank(address(dao));
        dao.depositVaultTokens(1000 ether);
        assertEq(dao.getVaultBalance(), 1000 ether);
    }

    function test_FundUnlockAt5Billion() public {
        // DAO fallback checks vaultToken.totalRaisedDAI when OBS address has no code
        vaultToken.setTotalRaisedDAI(5_000_000_000 ether);
        bindingCurve.setRaisedDAI(5_000_000_000 ether);

        bool result = dao.checkAndUnlockFunds();
        assertTrue(result);
        assertTrue(dao.fundsUnlocked());
    }

    function test_FundNotUnlockBelow5Billion() public {
        vaultToken.setTotalRaisedDAI(4_000_000_000 ether);
        bindingCurve.setRaisedDAI(4_000_000_000 ether);

        bool result = dao.checkAndUnlockFunds();
        assertFalse(result);
        assertFalse(dao.fundsUnlocked());
    }

    function test_LPProposalCost() public {
        vm.prank(member1);
        dao.joinDAO(30);

        vm.prank(member1);
        dao.createClubProposal("Build Ayurvedic greenhouse", 1000 ether, 7);

        uint256 remainingLP = dao.getVotingPower(member1);
        assertEq(remainingLP, 50 ether);
    }

    function test_VotingBurnsLP() public {
        vm.prank(member1);
        dao.joinDAO(30);
        vm.prank(member1);
        dao.createClubProposal("Test", 100 ether, 7);

        uint256 proposalId = 1;
        vm.prank(member1);
        dao.vote(proposalId, true);

        uint256 votingPower = dao.getVotingPower(member1);
        assertEq(votingPower, 0);
    }

    function test_DisbursementCooldown() public {
        vm.prank(masterController);
        dao.setupRoomieRobotAndLock(roomieBot, roomiePqcKey);

        vaultToken.setTotalRaisedDAI(5_000_000_000 ether);
        bindingCurve.setRaisedDAI(5_000_000_000 ether);
        dao.checkAndUnlockFunds();
        vm.prank(masterController);
        dao.addAllowedDisbursementRecipient(member1);
        // Seed vault so transfer succeeds if it were to pass cooldown, but we expect cooldown revert
        vaultToken.mint(address(dao), 1000 ether);
        // Warp out of initial cooldown window (constructor sets lastRelease = 0 if block.timestamp <=60 days)
        // In forge default timestamp=1, lastRelease=0, so need to warp to unlock spending window
        vm.warp(block.timestamp + 61 days);
        // First disbursement should succeed with proper nonce/sig; we test cooldown by doing a second immediate call
        // For this isolated test, we place lastFundRelease to now to trigger cooldown
        vm.prank(roomieBot);
        // Call once to set lastFundRelease, then expect second call to hit cooldown
        // Use a valid hybrid PQC sig: r=0x..., s=..., v=27 with ecrecoverable hash
        // Our _verifyHybridPQCSignature checks ecrecover !=0 and key !=0, so any 65-byte sig with v 27-34 passes
        bytes memory sig = hex"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB1b";
        // Fund vault
        vaultToken.mint(roomieBot, 100 ether);
        // First disburse to set timestamp
        vm.prank(roomieBot);
        dao.executeClubDisbursementWithPQC(
            member1,
            10 ether,
            "temple_construction",
            0,
            "first disbursement - temple_construction off-grid solar phase 1",
            sig
        );
        vm.prank(roomieBot);
        vm.expectRevert("Robot timeout active: Funds can only be released once every 2 months");
        dao.executeClubDisbursementWithPQC(
            member1,
            100 ether,
            "temple_construction",
            1,
            "test",
            sig
        );
    }

    function test_HardcodedRuleCategories() public {
        string memory cat0 = dao.hardcodedRuleCategories(0);
        assertEq(cat0, "temple_construction");
        string memory cat1 = dao.hardcodedRuleCategories(1);
        assertEq(cat1, "dorm_construction");
        string memory cat8 = dao.hardcodedRuleCategories(8);
        assertEq(cat8, "off_grid_infrastructure");
    }

    function test_MaxDorms10000() public {
        assertEq(dao.MAX_DORMS(), 10000);
    }

    function test_AllowedDisbursementRecipient() public {
        vm.prank(masterController);
        dao.addAllowedDisbursementRecipient(member1);
        assertTrue(dao.allowedDisbursementRecipients(member1));
    }
}