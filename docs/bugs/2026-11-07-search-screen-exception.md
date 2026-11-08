# The search screen threw an exception as it opened

Status: closed

Found in the TV's crash reports by `scripts/device/crashes.sh`, not seen by
the owner: at 19:20:52 the app stopped with an `NSException` raised in
`-[UISearchController initWithSearchResultsController:]`, called from
`AddressSearchController.init` when the menu's Search ran `presentSearch()`.
The accessibility runtime was on, so it was an agent's run (agent access or
the phone's screen list). The report holds no exception message. In the
tvOS 27.2 simulator's UIKit (24K150; the TV runs 24K122) the method's only
raise is for a nil results controller, and `AddressSearchController` always
passes a new `UIHostingController`. The build's commit is unknown (binary
`c4915d74`, launched 19:17); `install.sh` now records every build's UUID so
the next report names its commit. Open: try the menu's Search with agent
access on in the simulator, several times and right after another panel
closes.

Explained (coordinator, 2026-11-07): that build was the coordinator's
typing experiment, not a product build. Its fourth search-screen variant
("bare") passed a nil results controller to see whether the iPhone
keyboard's echo came from the results; tvOS refuses nil there, which is
the raise above. The experiment was never committed, and the shipped code
always passes a results controller. Closed.
