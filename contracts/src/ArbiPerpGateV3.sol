// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

interface IPonsToken {
    function balanceOf(address who) external view returns (uint256);
    function burn(uint256 amount) external;
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

/// Buys the coin where it trades (for $ARBIPERP: its Uniswap v4 launch pool) and sends it to `to`.
interface IBuyAdapter {
    function buy(address token, uint256 minTokensOut, address to) external payable returns (uint256 tokensOut);
}

/// The gate this one replaces. Its passes keep counting here.
interface IPriorGate {
    function passUntil(address user) external view returns (uint256);
}

/**
 * @title ArbiPerpGateV3
 * @notice Access to ArbiPerp routing. Two ways in, each opens a pass for `passSeconds`:
 *   1. burnPass(): 10,000 $ARBIPERP move from the user to this contract and are burned in the same transaction.
 *   2. ethPass():  0.001 ETH arrives here, buys $ARBIPERP through the buy adapter, and the coin is burned at once.
 * Nothing here can be withdrawn by anyone: ETH only ever buys and burns $ARBIPERP.
 *
 * V3 fixes the coin and the buy adapter at deployment: there is no setToken and no setAdapter, so nobody can
 * point pass ETH anywhere else. Passes bought on the prior gate stay valid here until they run out.
 * The owner keeps two powers only: bounded pass terms (setTerms) and flush(), which can only buy and burn.
 */
contract ArbiPerpGateV3 {
    address constant DEAD = 0x000000000000000000000000000000000000dEaD;

    address public immutable token;
    address public immutable adapter;
    address public immutable prior;

    address public owner;
    address public pendingOwner;

    uint256 public burnAmount = 10_000e18;
    uint256 public ethPrice = 0.001 ether;
    uint256 public passSeconds = 1 days;

    mapping(address => uint256) public ownUntil; // passes opened on this gate

    uint256 public totalTokenBurned; // burned straight from users
    uint256 public totalBoughtBurned; // bought with pass ETH and burned
    uint256 public totalEthIn;
    uint256 public totalEthSpent;
    uint256 public passesBurn;
    uint256 public passesEth;
    bool private _busy;

    event PassBurned(address indexed user, uint256 amount, uint256 until);
    event PassPaid(address indexed user, uint256 ethIn, uint256 until, bool bought);
    event BuybackBurn(uint256 ethIn, uint256 tokensBurned);
    event Held(uint256 amount, bytes reason);
    event TermsSet(uint256 burnAmount, uint256 ethPrice, uint256 passSeconds);
    event OwnershipTransferStarted(address indexed from, address indexed to);
    event OwnershipTransferred(address indexed from, address indexed to);

    error NotOwner();
    error BadToken();
    error BadAdapter();
    error TooLittle();
    error TransferFailed();
    error NothingToSpend();
    error BadTerms();
    error Busy();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(address owner_, address token_, address adapter_, address prior_) {
        if (owner_ == address(0)) revert NotOwner();
        if (token_.code.length == 0) revert BadToken();
        IPonsToken(token_).balanceOf(address(this)); // must answer like an ERC-20
        if (adapter_.code.length == 0) revert BadAdapter();
        token = token_;
        adapter = adapter_;
        prior = prior_;
        owner = owner_;
        emit OwnershipTransferred(address(0), owner_);
    }

    // ================================================================ access

    /// @notice When the user's pass runs out: the later of this gate's pass and the prior gate's pass.
    function passUntil(address user) public view returns (uint256 until) {
        until = ownUntil[user];
        if (prior != address(0)) {
            try IPriorGate(prior).passUntil(user) returns (uint256 p) {
                if (p > until) until = p;
            } catch {}
        }
    }

    function hasPass(address user) external view returns (bool) {
        return passUntil(user) > block.timestamp;
    }

    /// @notice Burn `burnAmount` $ARBIPERP for one pass. Approve this contract for the amount first.
    function burnPass() external returns (uint256 until) {
        uint256 amt = burnAmount;
        (bool ok, bytes memory r) = token.call(abi.encodeWithSelector(IPonsToken.transferFrom.selector, msg.sender, address(this), amt));
        if (!ok || (r.length != 0 && !abi.decode(r, (bool)))) revert TransferFailed();
        _burnHeld();
        totalTokenBurned += amt;
        passesBurn++;
        until = _extend(msg.sender);
        emit PassBurned(msg.sender, amt, until);
    }

    /// @notice Pay `ethPrice` (or more) for one pass. The ETH buys $ARBIPERP and burns it.
    function ethPass() external payable returns (uint256 until) {
        if (_busy) revert Busy();
        if (msg.value < ethPrice) revert TooLittle();
        totalEthIn += msg.value;
        passesEth++;
        until = _extend(msg.sender);
        bool bought = _buyAndBurn(msg.value, 0);
        emit PassPaid(msg.sender, msg.value, until, bought);
    }

    function _extend(address user) internal returns (uint256 until) {
        uint256 cur = passUntil(user);
        uint256 from = cur > block.timestamp ? cur : block.timestamp;
        until = from + passSeconds;
        ownUntil[user] = until;
    }

    // ================================================================ flywheel

    /// @notice ETH waiting to buy and burn (only if a buy failed).
    function pending() external view returns (uint256) {
        return address(this).balance;
    }

    /// @notice Spend waiting ETH (all of it with amount 0) on $ARBIPERP and burn it, with a floor on tokens bought.
    function flush(uint256 amount, uint256 minTokensOut) external onlyOwner returns (bool) {
        if (_busy) revert Busy();
        uint256 bal = address(this).balance;
        if (amount == 0 || amount > bal) amount = bal;
        if (amount == 0) revert NothingToSpend();
        if (!_buyAndBurn(amount, minTokensOut)) revert NothingToSpend();
        return true;
    }

    /// Buys with `amount` wei and burns everything held. Never reverts: a failed buy leaves the ETH and returns false.
    function _buyAndBurn(uint256 amount, uint256 minTokensOut) internal returns (bool) {
        uint256 before = address(this).balance;
        _busy = true;
        bool ok;
        bytes memory reason;
        try IBuyAdapter(adapter).buy{value: amount}(token, minTokensOut, address(this)) returns (uint256) {
            ok = true;
        } catch (bytes memory r) {
            reason = r;
        }
        _busy = false;
        if (!ok) {
            emit Held(amount, reason);
            return false;
        }
        uint256 spent = before - address(this).balance; // an adapter may refund what a thin pool could not take
        uint256 got = _burnHeld();
        totalEthSpent += spent;
        totalBoughtBurned += got;
        emit BuybackBurn(spent, got);
        return true;
    }

    function _burnHeld() internal returns (uint256 got) {
        got = IPonsToken(token).balanceOf(address(this));
        if (got == 0) return 0;
        try IPonsToken(token).burn(got) {}
        catch {
            (bool ok, bytes memory r) = token.call(abi.encodeWithSelector(IPonsToken.transfer.selector, DEAD, got));
            if (!ok || (r.length != 0 && !abi.decode(r, (bool)))) revert TransferFailed();
        }
    }

    // A venue refunding ETH mid-buy: it stays here for the next flush.
    receive() external payable {
        if (!_busy) totalEthIn += msg.value;
    }

    // ================================================================ owner

    /// @notice Pass terms. Burn 1 to 100M tokens, price 0.0001 to 0.1 ETH, pass 1 hour to 30 days.
    function setTerms(uint256 burnAmount_, uint256 ethPrice_, uint256 passSeconds_) external onlyOwner {
        if (burnAmount_ < 1e18 || burnAmount_ > 100_000_000e18) revert BadTerms();
        if (ethPrice_ < 0.0001 ether || ethPrice_ > 0.1 ether) revert BadTerms();
        if (passSeconds_ < 1 hours || passSeconds_ > 30 days) revert BadTerms();
        burnAmount = burnAmount_;
        ethPrice = ethPrice_;
        passSeconds = passSeconds_;
        emit TermsSet(burnAmount_, ethPrice_, passSeconds_);
    }

    function transferOwnership(address to) external onlyOwner {
        pendingOwner = to;
        emit OwnershipTransferStarted(owner, to);
    }

    function acceptOwnership() external {
        if (msg.sender != pendingOwner) revert NotOwner();
        emit OwnershipTransferred(owner, msg.sender);
        owner = msg.sender;
        pendingOwner = address(0);
    }
}
