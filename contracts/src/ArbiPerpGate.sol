// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

interface IPonsToken {
    function curve() external view returns (address);
    function balanceOf(address who) external view returns (uint256);
    function burn(uint256 amount) external;
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

/// The ponsfamily launchpad curve a coin is sold from until it graduates.
interface IPonsCurve {
    function buy(uint256 quoteIn, uint256 minTokensOut, address to) external payable returns (uint256 tokensOut);
    function token() external view returns (address);
    function graduated() external view returns (bool);
    function isNativeQuote() external view returns (bool);
    function currentSnipeTaxBps(address buyer) external view returns (uint256);
}

/// After graduation the coin trades elsewhere; an adapter set by the owner buys it there and sends it back here.
interface IBuyAdapter {
    function buy(address token, uint256 minTokensOut, address to) external payable returns (uint256 tokensOut);
}

/**
 * @title ArbiPerpGate
 * @notice Access to ArbiPerp routing. Two ways in, each opens a pass for `passSeconds`:
 *   1. burnPass(): 10,000 $ARBIPERP move from the user to this contract and are burned in the same transaction.
 *   2. ethPass():  0.001 ETH arrives here and buys $ARBIPERP on its launch curve, which is burned at once.
 * Nothing here can be withdrawn by anyone: ETH only ever buys and burns $ARBIPERP.
 *
 * Before the coin exists the token is unset: burnPass is closed and ethPass ETH waits here until setToken,
 * after which the owner spends it with flush(amount, minOut). ETH that cannot buy at once (launch snipe-tax
 * window, a graduated curve with no adapter, a failed buy) also waits for flush. The pass is granted either way.
 */
contract ArbiPerpGate {
    address constant DEAD = 0x000000000000000000000000000000000000dEaD;

    address public owner;
    address public pendingOwner;
    address public token;
    address public curve;
    address public adapter;

    uint256 public burnAmount = 10_000e18;
    uint256 public ethPrice = 0.001 ether;
    uint256 public passSeconds = 1 days;

    mapping(address => uint256) public passUntil;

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
    event TokenSet(address token, address curve);
    event AdapterSet(address adapter);
    event TermsSet(uint256 burnAmount, uint256 ethPrice, uint256 passSeconds);
    event OwnershipTransferStarted(address indexed from, address indexed to);
    event OwnershipTransferred(address indexed from, address indexed to);

    error NotOwner();
    error NoToken();
    error TokenAlreadySet();
    error BadToken();
    error TooLittle();
    error TransferFailed();
    error NothingToSpend();
    error BadTerms();
    error Busy();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(address owner_) {
        if (owner_ == address(0)) revert NotOwner();
        owner = owner_;
        emit OwnershipTransferred(address(0), owner_);
    }

    // ================================================================ access

    function hasPass(address user) external view returns (bool) {
        return passUntil[user] > block.timestamp;
    }

    /// @notice Burn `burnAmount` $ARBIPERP for one pass. Approve this contract for the amount first.
    function burnPass() external returns (uint256 until) {
        address t = token;
        if (t == address(0)) revert NoToken();
        uint256 amt = burnAmount;
        (bool ok, bytes memory r) = t.call(abi.encodeWithSelector(IPonsToken.transferFrom.selector, msg.sender, address(this), amt));
        if (!ok || (r.length != 0 && !abi.decode(r, (bool)))) revert TransferFailed();
        _burnHeld(t);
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
        bool bought = token != address(0) && _buyAndBurn(msg.value, 0);
        emit PassPaid(msg.sender, msg.value, until, bought);
    }

    function _extend(address user) internal returns (uint256 until) {
        uint256 from = passUntil[user] > block.timestamp ? passUntil[user] : block.timestamp;
        until = from + passSeconds;
        passUntil[user] = until;
    }

    // ================================================================ flywheel

    /// @notice ETH waiting to buy and burn.
    function pending() external view returns (uint256) {
        return address(this).balance;
    }

    /// @notice Spend waiting ETH (all of it with amount 0) on $ARBIPERP and burn it, with a floor on tokens bought.
    function flush(uint256 amount, uint256 minTokensOut) external onlyOwner returns (bool) {
        if (_busy) revert Busy();
        if (token == address(0)) revert NoToken();
        uint256 bal = address(this).balance;
        if (amount == 0 || amount > bal) amount = bal;
        if (amount == 0) revert NothingToSpend();
        if (!_buyAndBurn(amount, minTokensOut)) revert NothingToSpend();
        return true;
    }

    /// @notice Where a buy goes right now: 0 none, 1 launch curve, 2 adapter.
    function route() public view returns (uint8 venue, uint256 snipeTaxBps) {
        if (curve == address(0)) return (0, 0);
        if (!IPonsCurve(curve).graduated()) {
            snipeTaxBps = IPonsCurve(curve).currentSnipeTaxBps(address(this));
            return (snipeTaxBps == 0 ? 1 : 0, snipeTaxBps);
        }
        return (adapter == address(0) ? 0 : 2, 0);
    }

    /// Buys with `amount` wei and burns everything held. Never reverts: a failed buy leaves the ETH and returns false.
    function _buyAndBurn(uint256 amount, uint256 minTokensOut) internal returns (bool) {
        uint8 venue;
        try this.route() returns (uint8 v, uint256) {
            venue = v;
        } catch {}
        if (venue == 0) {
            emit Held(amount, "no venue now");
            return false;
        }
        _busy = true;
        bool ok;
        bytes memory reason;
        if (venue == 1) {
            try IPonsCurve(curve).buy{value: amount}(amount, minTokensOut, address(this)) returns (uint256) {
                ok = true;
            } catch (bytes memory r) {
                reason = r;
            }
        } else {
            try IBuyAdapter(adapter).buy{value: amount}(token, minTokensOut, address(this)) returns (uint256) {
                ok = true;
            } catch (bytes memory r) {
                reason = r;
            }
        }
        _busy = false;
        if (!ok) {
            emit Held(amount, reason);
            return false;
        }
        uint256 got = _burnHeld(token);
        totalEthSpent += amount;
        totalBoughtBurned += got;
        emit BuybackBurn(amount, got);
        return true;
    }

    function _burnHeld(address t) internal returns (uint256 got) {
        got = IPonsToken(t).balanceOf(address(this));
        if (got == 0) return 0;
        try IPonsToken(t).burn(got) {}
        catch {
            (bool ok, bytes memory r) = t.call(abi.encodeWithSelector(IPonsToken.transfer.selector, DEAD, got));
            if (!ok || (r.length != 0 && !abi.decode(r, (bool)))) revert TransferFailed();
        }
    }

    // A venue refunding ETH mid-buy: it stays here for the next flush.
    receive() external payable {
        if (!_busy) totalEthIn += msg.value;
    }

    // ================================================================ owner

    /// @notice Set the $ARBIPERP coin once it exists. One time only; it must be a ponsfamily coin priced in ETH.
    function setToken(address token_) external onlyOwner {
        if (token != address(0)) revert TokenAlreadySet();
        if (token_ == address(0)) revert BadToken();
        address c = IPonsToken(token_).curve();
        if (c == address(0) || IPonsCurve(c).token() != token_ || !IPonsCurve(c).isNativeQuote()) revert BadToken();
        token = token_;
        curve = c;
        emit TokenSet(token_, c);
    }

    function setAdapter(address adapter_) external onlyOwner {
        adapter = adapter_;
        emit AdapterSet(adapter_);
    }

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
