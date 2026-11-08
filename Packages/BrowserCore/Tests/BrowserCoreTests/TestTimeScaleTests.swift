import Testing

@testable import BrowserCore

/// `-WBTestTimeScale` shortens the remote's and the profiles' waits for a test launch only: a
/// launch from the Home screen has no test secret, so it always runs at the production lengths.
@Suite struct TestTimeScaleTests {
    @Test("A factor in (0, 1] holds only with the test secret")
    func factor() {
        #expect(TestTimeScale.factor(argument: "0.05", isTestLaunch: true) == 0.05)
        #expect(TestTimeScale.factor(argument: "1", isTestLaunch: true) == 1)
        #expect(TestTimeScale.factor(argument: "0.05", isTestLaunch: false) == 1, "no test secret, no scale")
        #expect(TestTimeScale.factor(argument: nil, isTestLaunch: true) == 1)
    }

    @Test("A factor that would stop, lengthen or break the timers is ignored")
    func refused() {
        for value in ["0", "-1", "2", "nan", "inf", "", "fast"] {
            #expect(TestTimeScale.factor(argument: value, isTestLaunch: true) == 1, "\(value)")
        }
    }
}
