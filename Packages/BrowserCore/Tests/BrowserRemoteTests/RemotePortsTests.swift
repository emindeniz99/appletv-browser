import BrowserRemote
import Foundation
import Testing

/// Simulators share the Mac's loopback, so each pool simulator's app gets its own range of the
/// remote's ports (docs/testing.md#the-simulator-pool); the TV, given no base, must keep 47801 to
/// 47803, which its paired phones know.
@Suite struct RemotePortsTests {
    @Test("A port base moves all three ports; none, or one out of range, leaves the TV's 47801 to 47803")
    func portBase() {
        #expect(RemotePorts.ports(base: nil) == [47_801, 47_802, 47_803])
        #expect(RemotePorts.ports(base: 47_811) == [47_811, 47_812, 47_813])
        #expect(RemotePorts.ports(base: 80) == RemotePorts.defaults)
        #expect(RemotePorts.ports(base: 65_534) == RemotePorts.defaults)
        #expect(RemotePorts.ports(base: 65_533) == [65_533, 65_534, 65_535])
        // As UserDefaults reads it: a launch argument is a string, `defaults write -int` a number.
        #expect(RemotePorts.base("47821") == 47_821)
        #expect(RemotePorts.base(NSNumber(value: 47_821)) == 47_821)
        #expect(RemotePorts.base(nil) == nil)
        #expect(RemotePorts.base("YES") == nil)
        #expect(RemotePorts.base(NSNumber(value: true)) == nil)
        #expect(RemotePorts.base("70000") == nil)
        #expect(RemoteServer.defaultPorts == RemotePorts.defaults)
    }
}
