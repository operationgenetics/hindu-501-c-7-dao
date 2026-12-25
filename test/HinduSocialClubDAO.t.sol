// SPDX-License-Identifier: AGPLv3-3.0
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../contracts/HinduSocialClubDAO.sol";

contract MockOBS is IERC20 {
    mapping(address => uint256) public balances;
    mapping(address => mapping(address => uint256)) public allowances;
    uint256 public totalDaiCollected;
    function setTotalDaiCollected(uint256 v) external { totalDaiCollected = v; }
    function mint(address to, uint256 amount) external { balances[to] += amount; }
    function transfer(address recipient, uint256 amount) external returns (bool) {
        require(balances[msg.sender] >= amount, "bal");
        balances[msg.sender] -= amount; balances[recipient] += amount; return true;
    }
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(balances[from] >= amount, "bal");
        require(allowances[from][msg.sender] >= amount, "allow");
        allowances[from][msg.sender] -= amount; balances[from] -= amount; balances[to] += amount; return true;
    }
    function approve(address spender, uint256 amount) external returns (bool) { allowances[msg.sender][spender] = amount; return true; }
    function balanceOf(address account) external view returns (uint256) { return balances[account]; }
}

contract HinduSocialClubDAOTest is Test {
    HinduSocialClubDAO dao;
    MockOBS obs;

    address masterController = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address roomieBot = address(0x999);
    address member1 = address(0x222);
    bytes roomiePqcKey = hex"deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef";
    bytes newRobotPqcKey = hex"cafebabecafebabecafebabecafebabecafebabecafebabecafebabecafebabe";

    function setUp() public {
        vm.chainId(42161);
        dao = new HinduSocialClubDAO();
        obs = new MockOBS();
        vm.etch(0x57f77AeD5605Be539C055A56fB267D38d794Ec4A, address(obs).code);
    }

    function test_ZeroArgConstructorAndConstants() public view {
        assertEq(dao.OBS_TOKEN_ADDRESS(), 0x57f77AeD5605Be539C055A56fB267D38d794Ec4A);
        assertEq(dao.PQC_VERIFIER(), 0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588);
        assertEq(dao.MASTER_CONTROLLER_WALLET(), masterController);
        assertEq(dao.FUNDING_GOAL_DAI(), 5_000_000_000 * 10**18);
    }

    function test_CreatorDormAllocation() public view {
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
        dao.revokeAndUpdatePermissions();
        assertFalse(dao.robotConfigUpdatable());
        assertTrue(dao.systemImmutable());
        vm.stopPrank();
    }

    function test_UpdateRobotPublicKeyAliases() public {
        vm.prank(masterController);
        dao.setupRoomieRobotAndLock(roomieBot, roomiePqcKey);
        vm.prank(masterController);
        dao.updateRoomiePqcKey(newRobotPqcKey);
        assertEq(dao.roomiePqcPublicKey(), newRobotPqcKey);

        bytes memory daoKey = hex"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
        vm.prank(masterController);
        dao.updateDaoPqcPublicKey(daoKey);
        assertEq(dao.daoPqcPublicKey(), daoKey);
    }

    function test_ImmutableAfterRevoke() public {
        vm.prank(masterController);
        dao.setupRoomieRobotAndLock(roomieBot, roomiePqcKey);
        vm.prank(masterController);
        dao.revokeAndUpdatePermissions();
        vm.prank(masterController);
        vm.expectRevert("System is immutable - no further changes allowed");
        dao.updateRoomiePqcKey(newRobotPqcKey);
    }

    function test_VaultReceiveOBS() public {
        MockOBS(0x57f77AeD5605Be539C055A56fB267D38d794Ec4A).mint(address(this), 1000 ether);
        MockOBS(0x57f77AeD5605Be539C055A56fB267D38d794Ec4A).approve(address(dao), 1000 ether);
        dao.depositOBSTokens(1000 ether);
        assertEq(dao.getVaultBalance(), 1000 ether);
    }

    function test_FundUnlockAt5BillionFromObsCurve() public {
        MockOBS(0x57f77AeD5605Be539C055A56fB267D38d794Ec4A).setTotalDaiCollected(5_000_000_000 ether);
        bool result = dao.checkAndUnlockFunds();
        assertTrue(result);
        assertTrue(dao.fundsUnlocked());
    }

    function test_UnlockFailsBelowThreshold() public {
        MockOBS(0x57f77AeD5605Be539C055A56fB267D38d794Ec4A).setTotalDaiCollected(4_999_999_999 ether);
        bool result = dao.checkAndUnlockFunds();
        assertFalse(result);
        assertFalse(dao.fundsUnlocked());
    }
}
