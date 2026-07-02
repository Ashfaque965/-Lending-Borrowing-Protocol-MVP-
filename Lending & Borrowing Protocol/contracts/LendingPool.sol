// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

interface IPriceOracle {
    // Returns price in 1e18 for 1 token unit.
    function getPrice(address token) external view returns (uint256);
}

contract ReentrancyGuard {
    uint256 private _status = 1;

    modifier nonReentrant() {
        require(_status == 1, "REENTRANCY");
        _status = 2;
        _;
        _status = 1;
    }
}

contract LendingPool is ReentrancyGuard {
    uint256 public constant BPS = 10_000;

    IERC20 public immutable collateralToken;
    IERC20 public immutable borrowToken;
    IPriceOracle public oracle;
    address public owner;

    uint256 public collateralFactorBps = 7_500; // 75%
    uint256 public liquidationThresholdBps = 8_500; // 85% (unused until liquidation is added)

    mapping(address => uint256) public collateralBalance;
    mapping(address => uint256) public borrowBalance;

    event Deposit(address indexed user, uint256 amount);
    event Withdraw(address indexed user, uint256 amount);
    event Borrow(address indexed user, uint256 amount);
    event Repay(address indexed user, uint256 amount);
    event OracleUpdated(address indexed newOracle);
    event RiskParamsUpdated(uint256 collateralFactorBps, uint256 liquidationThresholdBps);

    modifier onlyOwner() {
        require(msg.sender == owner, "NOT_OWNER");
        _;
    }

    constructor(address _collateralToken, address _borrowToken, address _oracle) {
        require(_collateralToken != address(0) && _borrowToken != address(0), "ZERO_TOKEN");
        require(_oracle != address(0), "ZERO_ORACLE");
        collateralToken = IERC20(_collateralToken);
        borrowToken = IERC20(_borrowToken);
        oracle = IPriceOracle(_oracle);
        owner = msg.sender;
    }

    function setOracle(address newOracle) external onlyOwner {
        require(newOracle != address(0), "ZERO_ORACLE");
        oracle = IPriceOracle(newOracle);
        emit OracleUpdated(newOracle);
    }

    function setRiskParams(uint256 _collateralFactorBps, uint256 _liquidationThresholdBps) external onlyOwner {
        require(_collateralFactorBps <= BPS, "BAD_CF");
        require(_liquidationThresholdBps <= BPS, "BAD_LT");
        require(_collateralFactorBps <= _liquidationThresholdBps, "CF_GT_LT");
        collateralFactorBps = _collateralFactorBps;
        liquidationThresholdBps = _liquidationThresholdBps;
        emit RiskParamsUpdated(_collateralFactorBps, _liquidationThresholdBps);
    }

    function depositCollateral(uint256 amount) external nonReentrant {
        require(amount > 0, "ZERO_AMOUNT");
        collateralBalance[msg.sender] += amount;
        _safeTransferFrom(collateralToken, msg.sender, address(this), amount);
        emit Deposit(msg.sender, amount);
    }

    function withdrawCollateral(uint256 amount) external nonReentrant {
        require(amount > 0, "ZERO_AMOUNT");
        require(collateralBalance[msg.sender] >= amount, "INSUFFICIENT_COLLATERAL");

        collateralBalance[msg.sender] -= amount;
        require(_isHealthy(msg.sender), "HEALTH_FACTOR_LOW");

        _safeTransfer(collateralToken, msg.sender, amount);
        emit Withdraw(msg.sender, amount);
    }

    function borrow(uint256 amount) external nonReentrant {
        require(amount > 0, "ZERO_AMOUNT");

        borrowBalance[msg.sender] += amount;
        require(_isHealthy(msg.sender), "HEALTH_FACTOR_LOW");

        _safeTransfer(borrowToken, msg.sender, amount);
        emit Borrow(msg.sender, amount);
    }

    function repay(uint256 amount) external nonReentrant {
        require(amount > 0, "ZERO_AMOUNT");
        require(borrowBalance[msg.sender] >= amount, "OVERPAY");

        borrowBalance[msg.sender] -= amount;
        _safeTransferFrom(borrowToken, msg.sender, address(this), amount);
        emit Repay(msg.sender, amount);
    }

    function getAccountLiquidity(address user) external view returns (uint256 collateralValue, uint256 debtValue, uint256 maxBorrowValue) {
        collateralValue = _collateralValue(user);
        debtValue = _debtValue(user);
        maxBorrowValue = (collateralValue * collateralFactorBps) / BPS;
    }

    function _isHealthy(address user) internal view returns (bool) {
        uint256 collateralValue = _collateralValue(user);
        uint256 debtValue = _debtValue(user);
        uint256 maxBorrowValue = (collateralValue * collateralFactorBps) / BPS;
        return debtValue <= maxBorrowValue;
    }

    function _collateralValue(address user) internal view returns (uint256) {
        uint256 price = oracle.getPrice(address(collateralToken));
        return (collateralBalance[user] * price) / 1e18;
    }

    function _debtValue(address user) internal view returns (uint256) {
        uint256 price = oracle.getPrice(address(borrowToken));
        return (borrowBalance[user] * price) / 1e18;
    }

    function _safeTransfer(IERC20 token, address to, uint256 amount) internal {
        (bool success, bytes memory data) = address(token).call(
            abi.encodeWithSelector(token.transfer.selector, to, amount)
        );
        require(success && (data.length == 0 || abi.decode(data, (bool))), "TRANSFER_FAILED");
    }

    function _safeTransferFrom(IERC20 token, address from, address to, uint256 amount) internal {
        (bool success, bytes memory data) = address(token).call(
            abi.encodeWithSelector(token.transferFrom.selector, from, to, amount)
        );
        require(success && (data.length == 0 || abi.decode(data, (bool))), "TRANSFER_FROM_FAILED");
    }
}

contract PriceOracleMock is IPriceOracle {
    address public owner;
    mapping(address => uint256) public prices;

    event PriceUpdated(address indexed token, uint256 price);

    modifier onlyOwner() {
        require(msg.sender == owner, "NOT_OWNER");
        _;
    }

    constructor() {
        owner = msg.sender;
    }

    function setPrice(address token, uint256 price) external onlyOwner {
        require(token != address(0), "ZERO_TOKEN");
        require(price > 0, "ZERO_PRICE");
        prices[token] = price;
        emit PriceUpdated(token, price);
    }

    function getPrice(address token) external view returns (uint256) {
        uint256 price = prices[token];
        require(price > 0, "NO_PRICE");
        return price;
    }
}
