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
    function mint(address to, uint256 amount) external { balances[to] += amount; }
    function transfer(address recipient, uint256 amount) external override returns (bool) {
        require(balances[msg.sender] >= amount, "Insufficient balance");
        balances[msg.sender] -= amount;
        balances[recipient] += amount;
        return true;
    }
    function balanceOf(address account) external view override returns (uint256) { return balances[account]; }
}

contract HinduSocialClubDAOTest is Test {
    HinduSocialClubDAO dao;
    MockBindingCurve bindingCurve;
    MockERC20Vault vaultToken;

    address masterController = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address roomieBot = address(0x999);
    bytes initialDaoPqcKey = hex"feedfacefeedface";
    bytes roomiePqcKey = hex"deadbeefdeadbeef";

    function setUp() public {
        vaultToken = new MockERC20Vault();
        bindingCurve = new MockBindingCurve();
        dao = new HinduSocialClubDAO(address(vaultToken), initialDaoPqcKey);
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
        address memberValid = address(0x222);
        vm.prank(memberValid);
        dao.joinDAO(25);

        (, , uint256 age, uint256 dormId, , ) = dao.members(memberValid);
        assertEq(age, 25);
        assertEq(dormId, 2);
        assertEq(dao.activeMemberCount(), 2);
    }

    function test_MeditationVerification() public {
        address memberValid = address(0x222);
        vm.prank(memberValid);
        dao.joinDAO(30);

        vm.prank(masterController);
        dao.setupRoomieRobotAndLock(roomieBot, roomiePqcKey);

        vm.prank(roomieBot);
        dao.verifyMeditationHallSession(memberValid, 60);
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
