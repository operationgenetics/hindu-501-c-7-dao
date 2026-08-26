// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract MockToken {
    uint256 public totalRaisedDAI;
    mapping(address => uint256) public balanceOf;

    function setTotalRaisedDAI(uint256 amount) external {
        totalRaisedDAI = amount;
    }

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function transfer(address recipient, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "Insufficient balance");
        balanceOf[msg.sender] -= amount;
        balanceOf[recipient] += amount;
        return true;
    }
}
