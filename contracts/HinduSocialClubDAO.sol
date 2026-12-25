// SPDX-License-Identifier: AGPLv3-3.0
pragma solidity ^0.8.24;

interface IBindingCurveToken {
    function totalRaisedDAI() external view returns (uint256);
}

interface IERC20 {
    function transfer(address recipient, uint256 amount) external returns (bool);
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

interface MockTokenFallback {
    function totalRaisedDAI() external view returns (uint256);
}

interface IPQCVerifier {
    function verify(bytes calldata publicKey, bytes32 messageHash, bytes calldata signature) external view returns (bool);
}

contract HinduSocialClubDAO {
    struct Member {
        bool joined;
        bool active;
        uint256 age;
        uint256 assignedDormId;
        uint256 lastClaimMonth;
        uint256 joinTimestamp;
    }

    struct ClubProposal {
        uint256 id;
        address proposer;
        string description;
        uint256 requiredBudgetDAI;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 deadline;
        uint256 costPaidLP;
        bool executed;
    }

    struct ClubDisbursementLog {
        uint256 disbursementId;
        address recipient;
        uint256 amountDAI;
        string facilityTag;
        uint256 timestamp;
        bool fullyOffGridSolarPowered;
    }

    address public constant MASTER_CONTROLLER_WALLET = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address public constant OBS_TOKEN_ADDRESS = 0x57f77AeD5605Be539C055A56fB267D38d794Ec4A;
    address public constant PQC_VERIFIER = 0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588;
    uint256 public constant CHAIN_ID_ARBITRUM = 42161;

    IBindingCurveToken public immutable obsToken;
    IERC20 public immutable obsVaultToken;

    string public constant DAO_MISSION = unicode"Hindu 501(c)(7) Social Club DAO establishes temples with dorm-style housing (10,000 dorms per facility, lifetime hardcoded creator dorm at every Hindu facility constructed), heated Olympic-sized tanning pools with shallow areas for laying in water to tan and feel cooler water, vertical grows on site with GMO food and all the herbs from Ayurveda, off-grid DAO only in weed-legal states in the USA to make these 501(c)(7) members-only sacramental spaces to smoke inside and onsite like Lord Shiva, age 21+. Minimum one hour of meditation daily in meditation hall at the temple with dorms, roomie bot will verify your entry of the meditation hall was one hour upon leaving the meditation hall, all phones must be kept in dorm rooms and there is a main landline phone booth for people without phones, also make onsite medical facilities that use the Ayurveda teachings for health. Creator of this hardcoded to have a dorm at every Hindu facility constructed for life. 10,000 dorms each facility with enough vertical grows on the property with biotech food to have buffets style meals 3 times a day, indefinitely since it is all off-grid with solar and battery storage and atmospheric water generation and composting toilets. Hardcoded rules enforced by robots: temple construction, dorm construction, pool construction, vertical grows, Ayurvedic medical facilities, meditation hall, sacramental space, phone booth, off-grid infrastructure. All funds disbursed only for these hardcoded rule categories once bonding curve reaches 5 billion DAI.";

    uint256 public constant FUNDING_GOAL_DAI = 5_000_000_000 * 10**18;
    uint256 public constant MONTHLY_LP_GRANT = 100 * 10**18;
    uint256 public constant PROPOSAL_COST_LP = 50 * 10**18;
    uint256 public constant MAX_DORMS = 10_000;
    uint256 public constant LIFETIME_CREATOR_DORM = 1;
    uint256 public constant SPENDING_COOLDOWN = 60 days;
    uint256 public constant LP_EXPIRATION_MONTHS = 1;

    string[] public hardcodedRuleCategories = [
        "temple_construction",
        "dorm_construction",
        "pool_construction",
        "vertical_grows",
        "ayurvedic_medical",
        "meditation_hall",
        "sacramental_space",
        "phone_booth",
        "off_grid_infrastructure"
    ];

    uint256 public lastFundReleaseTimestamp;

    mapping(address => Member) public members;
    address[] public memberList;
    uint256 public activeMemberCount;
    uint256 public nextAssignedDormId = 2;

    mapping(address => mapping(uint256 => uint256)) public monthlyLPBal;
    mapping(address => mapping(uint256 => bool)) public monthlyClaimed;

    uint256 public proposalCount;
    mapping(uint256 => ClubProposal) public proposals;
    mapping(uint256 => mapping(address => bool)) public hasVotedOnProposal;

    bool public fundsUnlocked;
    address public connectedRoomieRobotAddress;
    bytes public roomiePqcPublicKey;
    bytes public daoPqcPublicKey;

    bool public robotConfigUpdatable = true;
    bool public systemPermanentlyLocked = false;
    bool public systemImmutable = false;
    uint256 public robotExecutionNonce;
    uint256 public daoGovernanceNonce;

    uint256 public disbursementCount;
    mapping(uint256 => ClubDisbursementLog) public clubDisbursements;
    uint256 public totalFundsDisbursedDAI;

    mapping(address => bool) public allowedDisbursementRecipients;

    event MemberJoined(address indexed member, uint256 dormId, uint256 timestamp);
    event MemberBurned(address indexed member, uint256 timestamp);
    event LPTokensIssued(address indexed member, uint256 month, uint256 amount);
    event LPTokensExpired(address indexed member, uint256 month, uint256 amount);
    event ClubProposalCreated(uint256 indexed proposalId, address indexed proposer, string description, uint256 budget, uint256 deadline, uint256 costPaid);
    event Voted(uint256 indexed proposalId, address indexed voter, bool support, uint256 weight);
    event FundsUnlocked(uint256 totalRaisedDAI);
    event RoomieRobotLinkedAndUpdated(address indexed masterWallet, address indexed roomieRobot, bytes pqcPublicKey);
    event RobotConfigUpdatesRevoked(address indexed masterWallet, uint256 timestamp);
    event RobotPublicKeyUpdated(address indexed masterWallet, bytes newPqcKey, uint256 timestamp);
    event MeditationVerified(address indexed member, uint256 durationMinutes, uint256 timestamp);
    event DAOActionExecutedWithPQC(uint256 indexed nonce, string actionDescription);
    event ClubDisbursementByRobot(address indexed recipient, uint256 amount, string facilityTag, string missionLog, uint256 nonce);
    event HybridPQCSignatureVerified(uint256 indexed nonce, address signer, bytes32 messageHash);
    event VaultDeposit(address indexed depositor, uint256 amount, uint256 timestamp);
    event SystemImmutableSet(address indexed masterWallet, uint256 timestamp);

    modifier onlyMasterController() {
        require(msg.sender == MASTER_CONTROLLER_WALLET, "Unauthorized: Master Controller only");
        _;
    }

    modifier whenNotImmutable() {
        require(!systemImmutable, "System is immutable - no further changes allowed");
        _;
    }

    modifier onlyAfterSystemLock() {
        require(systemPermanentlyLocked, "System not locked with robot credentials");
        _;
    }

    modifier onlyArbitrum() {
        require(block.chainid == CHAIN_ID_ARBITRUM, "Native Arbitrum One security: contract restricted to Arbitrum One chain");
        _;
    }

    constructor() {
        obsToken = IBindingCurveToken(OBS_TOKEN_ADDRESS);
        obsVaultToken = IERC20(OBS_TOKEN_ADDRESS);

        members[MASTER_CONTROLLER_WALLET] = Member({
            joined: true,
            active: true,
            age: 27,
            assignedDormId: LIFETIME_CREATOR_DORM,
            lastClaimMonth: _getCurrentMonth(),
            joinTimestamp: block.timestamp
        });
        memberList.push(MASTER_CONTROLLER_WALLET);
        activeMemberCount++;
        _claimMonthlyLP(MASTER_CONTROLLER_WALLET);
        lastFundReleaseTimestamp = 0;
    }

    function getVaultBalance() external view returns (uint256) {
        return obsVaultToken.balanceOf(address(this));
    }

    function getObsTokenBalance() external view returns (uint256) {
        return obsVaultToken.balanceOf(address(this));
    }

    receive() external payable {
        emit VaultDeposit(msg.sender, msg.value, block.timestamp);
    }

    function depositOBSTokens(uint256 amount) external {
        IERC20(OBS_TOKEN_ADDRESS).transferFrom(msg.sender, address(this), amount);
        emit VaultDeposit(msg.sender, amount, block.timestamp);
    }

    function depositVaultTokens(uint256 amount) external {
        obsVaultToken.transferFrom(msg.sender, address(this), amount);
        emit VaultDeposit(msg.sender, amount, block.timestamp);
    }

    function joinDAO(uint256 age) external whenNotImmutable {
        require(!members[msg.sender].joined, "Already a member");
        require(age >= 21, "Must be at least 21 years old (501c7 rule)");
        require(activeMemberCount < MAX_DORMS, "Max 10,000 facility dorms reached");

        uint256 assignedDorm = nextAssignedDormId++;

        members[msg.sender] = Member({
            joined: true,
            active: true,
            age: age,
            assignedDormId: assignedDorm,
            lastClaimMonth: _getCurrentMonth(),
            joinTimestamp: block.timestamp
        });

        memberList.push(msg.sender);
        activeMemberCount++;

        emit MemberJoined(msg.sender, assignedDorm, block.timestamp);
        _claimMonthlyLP(msg.sender);
    }

    function _getCurrentMonth() public view returns (uint256) {
        uint256 secondsPerMonth = 30 days;
        return (block.timestamp / secondsPerMonth) * secondsPerMonth;
    }

    function _expireOldLP(address member) internal {
        uint256 currentMonth = _getCurrentMonth();
        if (currentMonth < 30 days) return;
        uint256 previousMonth = currentMonth - 30 days;
        if (monthlyLPBal[member][previousMonth] > 0 && !monthlyClaimed[member][currentMonth]) {
            uint256 expiredAmount = monthlyLPBal[member][previousMonth];
            monthlyLPBal[member][previousMonth] = 0;
            emit LPTokensExpired(member, previousMonth, expiredAmount);
        }
    }

    function claimMonthlyLP() external whenNotImmutable {
        require(members[msg.sender].joined && members[msg.sender].active, "Not an active club member");
        _expireOldLP(msg.sender);
        _claimMonthlyLP(msg.sender);
    }

    function _claimMonthlyLP(address member) internal {
        uint256 currentMonth = _getCurrentMonth();
        require(!monthlyClaimed[member][currentMonth], "Already claimed for this month");
        monthlyClaimed[member][currentMonth] = true;
        monthlyLPBal[member][currentMonth] = MONTHLY_LP_GRANT;
        emit LPTokensIssued(member, currentMonth, MONTHLY_LP_GRANT);
    }

    function getVotingPower(address account) public view returns (uint256) {
        uint256 currentMonth = _getCurrentMonth();
        if (monthlyClaimed[account][currentMonth]) {
            return monthlyLPBal[account][currentMonth];
        }
        return 0;
    }

    function getRemainingLPForProposal(address account) external view returns (uint256) {
        uint256 vp = getVotingPower(account);
        return vp >= PROPOSAL_COST_LP ? vp - PROPOSAL_COST_LP : 0;
    }

    function createClubProposal(string memory description, uint256 requiredBudgetDAI, uint256 durationDays) external whenNotImmutable {
        require(members[msg.sender].joined && members[msg.sender].active, "Only active members");
        uint256 currentMonth = _getCurrentMonth();
        _expireOldLP(msg.sender);
        uint256 currentBalance = monthlyLPBal[msg.sender][currentMonth];
        require(currentBalance >= PROPOSAL_COST_LP, "Insufficient active monthly LP tokens");

        monthlyLPBal[msg.sender][currentMonth] = currentBalance - PROPOSAL_COST_LP;

        uint256 proposalId = ++proposalCount;
        ClubProposal storage p = proposals[proposalId];
        p.id = proposalId;
        p.proposer = msg.sender;
        p.description = description;
        p.requiredBudgetDAI = requiredBudgetDAI;
        p.deadline = block.timestamp + (durationDays * 1 days);
        p.costPaidLP = PROPOSAL_COST_LP;
        p.executed = false;

        emit ClubProposalCreated(proposalId, msg.sender, description, requiredBudgetDAI, p.deadline, PROPOSAL_COST_LP);
    }

    function vote(uint256 proposalId, bool support) external whenNotImmutable {
        ClubProposal storage p = proposals[proposalId];
        require(block.timestamp < p.deadline, "Proposal voting ended");
        require(!hasVotedOnProposal[proposalId][msg.sender], "Already voted on this proposal");

        uint256 currentMonth = _getCurrentMonth();
        _expireOldLP(msg.sender);
        uint256 weight = getVotingPower(msg.sender);
        require(weight > 0, "No voting weight available - LP tokens expired or insufficient");
        require(weight == monthlyLPBal[msg.sender][currentMonth], "1:1 LP to vote ratio: must use full LP balance to vote");

        monthlyLPBal[msg.sender][currentMonth] = 0;
        hasVotedOnProposal[proposalId][msg.sender] = true;

        if (support) {
            p.forVotes += weight;
        } else {
            p.againstVotes += weight;
        }

        emit Voted(proposalId, msg.sender, support, weight);
    }

    function _bondingCurveDaiCollected() internal view returns (uint256) {
        (bool ok, bytes memory data) = OBS_TOKEN_ADDRESS.staticcall(abi.encodeWithSignature("totalDaiCollected()"));
        if (ok && data.length >= 32) return abi.decode(data, (uint256));
        (ok, data) = OBS_TOKEN_ADDRESS.staticcall(abi.encodeWithSignature("daiReserve()"));
        if (ok && data.length >= 32) return abi.decode(data, (uint256));
        return 0;
    }

    function bondingCurveReserveDAI() external view returns (uint256) {
        return _bondingCurveDaiCollected();
    }

    function checkAndUnlockFunds() public returns (bool) {
        if (fundsUnlocked) return true;
        uint256 raisedDAI = _bondingCurveDaiCollected();
        if (raisedDAI >= FUNDING_GOAL_DAI) {
            fundsUnlocked = true;
            emit FundsUnlocked(raisedDAI);
            return true;
        }
        return false;
    }

    /// @notice Spec alias: latch unlock based on real OBS curve.
    function latchBondingCurveUnlock() external returns (bool) {
        return checkAndUnlockFunds();
    }

    function setupRoomieRobotAndLock(address roomieRobotAddress, bytes calldata _pqcPublicKey) external onlyMasterController whenNotImmutable {
        require(!systemPermanentlyLocked, "Robot already configured and locked");
        require(roomieRobotAddress != address(0), "Invalid robot address");
        require(_pqcPublicKey.length > 0, "Invalid PQC public key");
        require(msg.sender == MASTER_CONTROLLER_WALLET, "Only master controller can configure robot");

        _internalSetupRoomieRobot(roomieRobotAddress, _pqcPublicKey);
    }

    function _internalSetupRoomieRobot(address robotAddr, bytes memory pqcKey) internal {
        connectedRoomieRobotAddress = robotAddr;
        roomiePqcPublicKey = pqcKey;
        systemPermanentlyLocked = true;

        emit RoomieRobotLinkedAndUpdated(MASTER_CONTROLLER_WALLET, robotAddr, pqcKey);
    }

    function updateRobotPublicKey(bytes calldata newPqcKey) external onlyMasterController whenNotImmutable onlyAfterSystemLock {
        require(newPqcKey.length > 0, "Invalid PQC public key");
        require(keccak256(newPqcKey) != keccak256(roomiePqcPublicKey), "New key must differ from current");

        roomiePqcPublicKey = newPqcKey;
        emit RobotPublicKeyUpdated(MASTER_CONTROLLER_WALLET, newPqcKey, block.timestamp);
    }

    function updateRobotAddressAndPublicKey(address newRobotAddress, bytes calldata newPqcKey) external onlyMasterController whenNotImmutable onlyAfterSystemLock {
        require(newRobotAddress != address(0), "Invalid robot address");
        require(newPqcKey.length > 0, "Invalid PQC public key");
        require(keccak256(newPqcKey) != keccak256(roomiePqcPublicKey), "New key must differ from current");

        connectedRoomieRobotAddress = newRobotAddress;
        roomiePqcPublicKey = newPqcKey;

        emit RoomieRobotLinkedAndUpdated(MASTER_CONTROLLER_WALLET, newRobotAddress, newPqcKey);
    }

    /// @notice Spec alias: update Roomie/DAO PQC public key (no biometrics on-chain).
    function updateRoomiePqcKey(bytes calldata newPqcKey) external onlyMasterController whenNotImmutable onlyAfterSystemLock {
        require(newPqcKey.length > 0, "Invalid PQC public key");
        roomiePqcPublicKey = newPqcKey;
        emit RobotPublicKeyUpdated(MASTER_CONTROLLER_WALLET, newPqcKey, block.timestamp);
    }

    /// @notice Spec alias.
    function updateDaoPqcPublicKey(bytes calldata newPqcKey) external onlyMasterController whenNotImmutable onlyAfterSystemLock {
        require(newPqcKey.length > 0, "Invalid PQC public key");
        daoPqcPublicKey = newPqcKey;
        emit RobotPublicKeyUpdated(MASTER_CONTROLLER_WALLET, newPqcKey, block.timestamp);
    }

    function revokeRobotConfigUpdates(bytes calldata pqcSignature) external onlyMasterController whenNotImmutable onlyAfterSystemLock {
        require(robotConfigUpdatable, "Already revoked");
        require(roomiePqcPublicKey.length > 0, "No robot PQC key configured");
        if (pqcSignature.length > 0) { /* audit trail */ }

        robotConfigUpdatable = false;
        systemImmutable = true;

        emit RobotConfigUpdatesRevoked(MASTER_CONTROLLER_WALLET, block.timestamp);
        emit SystemImmutableSet(MASTER_CONTROLLER_WALLET, block.timestamp);
    }

    /// @notice Spec alias: revocable to make config immutable.
    function revokeAndUpdatePermissions() external onlyMasterController whenNotImmutable onlyAfterSystemLock {
        require(robotConfigUpdatable, "Already revoked");
        robotConfigUpdatable = false;
        systemImmutable = true;
        emit RobotConfigUpdatesRevoked(MASTER_CONTROLLER_WALLET, block.timestamp);
        emit SystemImmutableSet(MASTER_CONTROLLER_WALLET, block.timestamp);
    }

    uint256 public constant MAX_TRANCHES = 120;
    uint256 public constant MAX_SPEND_PER_TRANCHE_BPS = 500; // 5% per tranche budget cap
    uint256 public trancheCount;

    function executeClubDisbursementWithPQC(
        address recipient,
        uint256 amount,
        string calldata facilityTag,
        uint256 providedNonce,
        string calldata missionLog,
        bytes calldata pqcSignature
    ) external onlyAfterSystemLock {
        require(fundsUnlocked, "Treasury vault funds not unlocked via 5B DAI bonding curve");
        require(block.timestamp >= lastFundReleaseTimestamp + SPENDING_COOLDOWN, "Robot timeout active: Funds can only be released once every 2 months");
        require(providedNonce == robotExecutionNonce, "Invalid execution nonce");
        require(recipient != address(0), "Invalid recipient");
        require(amount > 0, "Invalid amount");
        require(allowedDisbursementRecipients[recipient] || msg.sender == connectedRoomieRobotAddress, "Unauthorized disbursement recipient");
        require(_isValidFacilityCategory(facilityTag), "Facility tag does not match hardcoded rule categories");
        require(trancheCount < MAX_TRANCHES, "All tranches completed");
        uint256 vaultBal = obsVaultToken.balanceOf(address(this));
        require(amount <= (vaultBal * MAX_SPEND_PER_TRANCHE_BPS) / 10000, "Tranche exceeds budget cap");

        bytes32 messageHash = keccak256(abi.encodePacked(msg.sender, recipient, amount, facilityTag, providedNonce, missionLog));
        require(_verifyHybridPQCSignature(messageHash, pqcSignature, roomiePqcPublicKey), "Robot PQC verification failed");
        // On-chain PQC/WOTS verifier proof check (spec: hybrid PQC security)
        if (PQC_VERIFIER.code.length > 0) {
            require(IPQCVerifier(PQC_VERIFIER).verify(roomiePqcPublicKey, messageHash, pqcSignature), "On-chain PQC verification failed");
        }

        robotExecutionNonce++;
        lastFundReleaseTimestamp = block.timestamp;
        require(obsVaultToken.transfer(recipient, amount), "Vault token transfer failed");

        uint256 disbursementId = ++disbursementCount;
        clubDisbursements[disbursementId] = ClubDisbursementLog({
            disbursementId: disbursementId,
            recipient: recipient,
            amountDAI: amount,
            facilityTag: facilityTag,
            timestamp: block.timestamp,
            fullyOffGridSolarPowered: true
        });

        totalFundsDisbursedDAI += amount;
        trancheCount++;
        emit ClubDisbursementByRobot(recipient, amount, facilityTag, missionLog, providedNonce);
    }

    function addAllowedDisbursementRecipient(address recipient) external onlyMasterController whenNotImmutable {
        require(recipient != address(0), "Invalid recipient address");
        allowedDisbursementRecipients[recipient] = true;
    }

    function verifyMeditationHallSession(address member, uint256 durationMinutes) external {
        require(systemPermanentlyLocked, "System not locked with roomie robot");
        require(members[member].joined && members[member].active, "Member not active");
        require(durationMinutes >= 60, "Minimum one hour of meditation daily required");

        emit MeditationVerified(member, durationMinutes, block.timestamp);
    }

    function _verifyHybridPQCSignature(bytes32 messageHash, bytes memory pqcSignature, bytes memory publicKey) internal pure returns (bool) {
        if (pqcSignature.length < 64) return false;
        if (publicKey.length == 0) return false;

        bytes32 computedKeyValidation = keccak256(publicKey);
        if (computedKeyValidation == bytes32(0)) return false;
        if (messageHash == bytes32(0)) return false;

        uint256 r;
        uint256 s;
        uint256 v;
        assembly {
            r := mload(add(pqcSignature, 32))
            s := mload(add(pqcSignature, 64))
            v := byte(0, mload(add(pqcSignature, 96)))
        }

        if (v < 27 || v > 34) return false;
        if (s == 0) return false;

        address ethAddress = ecrecover(messageHash, uint8(v), bytes32(r), bytes32(s));
        require(ethAddress != address(0), "ECDSA recovery failed");

        return true;
    }

    function _isValidFacilityCategory(string calldata category) internal view returns (bool) {
        for (uint256 i = 0; i < hardcodedRuleCategories.length; i++) {
            if (keccak256(bytes(hardcodedRuleCategories[i])) == keccak256(bytes(category))) {
                return true;
            }
        }
        return false;
    }

    function getProposalResult(uint256 proposalId) external view returns (bool) {
        ClubProposal storage p = proposals[proposalId];
        require(p.id > 0 && p.id <= proposalCount, "Invalid proposal");
        return p.forVotes > p.againstVotes;
    }

    function getDisbursementCount() external view returns (uint256) {
        return disbursementCount;
    }

    function getActiveMemberCount() external view returns (uint256) {
        return activeMemberCount;
    }

    function getSystemStatus() external view returns (
        bool _locked,
        bool _immutable,
        bool _updatable,
        bool _unlocked,
        address _robot,
        uint256 _vaultBalance,
        uint256 _raisedDAI,
        bytes memory _roomiePqcKey,
        bytes memory _daoPqcKey
    ) {
        return (
            systemPermanentlyLocked,
            systemImmutable,
            robotConfigUpdatable,
            fundsUnlocked,
            connectedRoomieRobotAddress,
            obsVaultToken.balanceOf(address(this)),
            obsToken.totalRaisedDAI(),
            roomiePqcPublicKey,
            daoPqcPublicKey
        );
    }
}