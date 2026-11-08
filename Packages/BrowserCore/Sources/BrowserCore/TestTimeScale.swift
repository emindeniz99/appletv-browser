//
//  TestTimeScale.swift
//  BrowserCore
//
//  `-WBTestTimeScale <factor>` (docs/testing.md, Launch flags): a test launch runs the waits the
//  end-to-end checks would otherwise sit through at a fraction of their length, all by the same
//  factor, so the checks prove the same order of events in seconds instead of minutes. It scales
//  the pairing code's rotation and its two graces (`CodeSchedule`), a shared link's question and
//  queue (`ShareQueue`), the typed code's approval (`RemoteServer.approvalTimeout`), the PIN
//  pad's waits (`PINBackoff`), Lock After (`ProfileLock`) and the test launch's own five-second
//  auto-answers (`-WBPhoneRemoteAutoApprove`, `-WBPhoneRemoteAutoShare`). The constants stay the
//  production values, and every type takes the factor as a parameter that is 1 unless the app
//  passes one.
//
//  Not scaled: the sockets' idle timeouts and the request limits (a scaled 45 s idle timeout
//  would close the test's own connections, which send no keepalive) and the transfer secret's
//  lifetime (`-WBPhoneRemoteTransferSeconds` sets it). A check that reads a code off the screen
//  and then uses it needs the code to outlive that: at 0.25 the code still rotates only every
//  15 s.
//

import Foundation

public enum TestTimeScale {
    /// The factor for a launch: `argument` (the flag's value) when the launch is a test launch
    /// (`-WBPhoneRemoteSecret` with a valid secret) and the value is a number in (0, 1]; 1 in
    /// every other case, so the flag can only shorten waits, and only together with the test
    /// secret, never in a launch from the Home screen.
    public static func factor(argument: String?, isTestLaunch: Bool) -> Double {
        guard isTestLaunch, let argument, let value = Double(argument), value.isFinite, value > 0, value <= 1 else {
            return 1
        }
        return value
    }
}
