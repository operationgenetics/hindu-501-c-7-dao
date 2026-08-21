// SPDX-License-Identifier: AGPLv3-3.0
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../contracts/HinduSocialClubDAO.sol";

contract MockBindingCurve is IBindingCurveToken {
    uint256 public raisedDAI;

    function setRaisedDAI(uint256 _raisedDAI) external {
        raisedDAI = _raisedDAI;
    }

    function totalRaisedDAI() external view override returns (uint256) {
        return raisedDAI;
    }
}

contract MockERC20Vault is IERC20 {
    mapping(address => uint256) public balances;

    function mint(address to, uint256 amount) external {
        balances[to] += amount;
    }

    function transfer(address recipient, uint256 amount) external override returns (bool) {
        require(balances[msg.sender] >= amount, "Insufficient balance");
        balances[msg.sender] -= amount;
        balances[recipient] += amount;
        return true;
    }

    function balanceOf(address account) external view override returns (uint256) {
        return balances[account];
    }
}

contract HinduSocialClubDAOTest is Test {
    HinduSocialClubDAO dao;
    MockBindingCurve bindingCurve;
    MockERC20Vault vaultToken;

    address masterController = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address roomieBot = address(0x666);
    address clubMember = address(0x222);

    bytes initialDaoPqcKey = hex"feedfacefeedface";
    bytes roomiePqcKey = hex"deadbeefdeadbeef";

    function setUp() public {
        vaultToken = new MockERC20Vault();
        dao = new HinduSocialClubDAO(address(vaultToken), initialDaoPqcKey);
    }

    function test_DeploymentAndCreatorDorm() public view {
        assertEq(dao.MASTER_CONTROLLER_WALLET(), masterController);
        assertEq(dao.OBS_TOKEN_ADDRESS(), 0x2D8760e2877148d239a54952A458710553B2B54b);
        assertEq(dao.FUNDING_GOAL_DAI(), 5_000_000_000 * 10**18);
        
        // Verify creator hardcoded lifetime dorm #1
        (, , , uint256 assignedDormId, , ) = dao.members(masterController);
        assertEq(assignedDormId, 1);
    }

    function test_AgeVerificationAndMemberJoin() public {
        // Underage join attempt should fail
        vm.prank(clubMember);
        vm.expectRevert("Must be at least 21 years old (501c7 rule)");
        dao.joinDAO(20);

        // Valid 21+ member join
        vm.prank(clubMember);
        dao.joinDAO(25);

        assertEq(dao.getVotingPower(clubMember), 100 * 10**18);
        (, , , uint256 assignedDormId, , ) = dao.members(clubMember);
        assertEq(assignedDormId, 2);
    }

    function test_RoomieMeditationVerification() public {
        vm.prank(clubMember);
        dao.joinDAO(30);

        vm.startPrank(masterController);
        dao.setupRoomieRobotAndLock(roomieBot, roomiePqcKey);
        vm.stopPrank();

        // Roomie bot verifies 1 hour meditation
        vm.prank(roomieBot);
        dao.verifyMeditationHallSession(clubMember, 60);
    }

    function test_MasterControllerRobotLockAndRevocation() public {
        vm.startPrank(masterController);
        dao.setupRoomieRobotAndLock(roomieBot, roomiePqcKey);
        assertEq(dao.connectedRoomieRobotAddress(), roomieBot);
        assertTrue(dao.systemPermanentlyLocked());

        dao.revokeRobotConfigUpdates();
        assertFalse(dao.robotConfigUpdatable());
        vm.stopPrank();
    }
}
