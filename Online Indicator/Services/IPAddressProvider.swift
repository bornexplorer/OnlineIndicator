import Foundation
import Darwin

struct IPAddressProvider {

    struct Addresses {
        var ipv4: String?
        var ipv6: String?
    }

    /// Reads the current IPv4 and IPv6 addresses from the active primary network interface.
    /// Prefers en0 (Wi-Fi) then en1/en2 (Ethernet). Strips the scope-ID suffix from IPv6.
    /// If `activeInterfaceName` is given (e.g. from NWPath), that interface is tried first.
    static func current(activeInterfaceName: String? = nil) -> Addresses {
        if let name = activeInterfaceName {
            let result = read(from: [name])
            if result.ipv4 != nil || result.ipv6 != nil { return result }
        }
        return read(from: ["en0", "en1", "en2", "en3"])
    }

    private static func read(from preferred: [String]) -> Addresses {
        var result = Addresses()

        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return result }
        defer { freeifaddrs(ifaddr) }

        var ptr = ifaddr
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }

            let name = String(cString: current.pointee.ifa_name)
            guard preferred.contains(name),
                  let addr = current.pointee.ifa_addr else { continue }

            let family = addr.pointee.sa_family
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))

            if family == UInt8(AF_INET), result.ipv4 == nil {
                guard getnameinfo(addr,
                                  socklen_t(addr.pointee.sa_len),
                                  &hostname, socklen_t(hostname.count),
                                  nil, 0, NI_NUMERICHOST) == 0 else { continue }
                result.ipv4 = String(cString: hostname)
            }

            if family == UInt8(AF_INET6), result.ipv6 == nil {
                guard getnameinfo(addr,
                                  socklen_t(addr.pointee.sa_len),
                                  &hostname, socklen_t(hostname.count),
                                  nil, 0, NI_NUMERICHOST) == 0 else { continue }
                var address = String(cString: hostname)
                if let percent = address.firstIndex(of: "%") {
                    address = String(address[..<percent])
                }
                result.ipv6 = address
            }
        }

        return result
    }
}
