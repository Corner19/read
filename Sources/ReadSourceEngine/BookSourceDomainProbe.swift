import Foundation

#if canImport(Darwin)
import Darwin
#endif

public protocol BookSourceDomainProbing: Sendable {
    func isReachable(sourceURL: String, timeoutMilliseconds: Int) -> Bool
}

public struct SocketBookSourceDomainProbe: BookSourceDomainProbing {
    public var connectTimeoutMilliseconds: Int

    public init(connectTimeoutMilliseconds: Int = 1_600) {
        self.connectTimeoutMilliseconds = connectTimeoutMilliseconds
    }

    public func isReachable(sourceURL: String, timeoutMilliseconds: Int = 2_000) -> Bool {
        guard let endpoint = BookSourceDomainEndpoint(sourceURL: sourceURL) else {
            return false
        }
        let timeout = max(1, min(connectTimeoutMilliseconds, timeoutMilliseconds))
        return socketCanConnect(host: endpoint.host, port: endpoint.port, timeoutMilliseconds: timeout)
    }

    private func socketCanConnect(host: String, port: Int, timeoutMilliseconds: Int) -> Bool {
        #if canImport(Darwin)
        var hints = addrinfo(
            ai_flags: 0,
            ai_family: AF_UNSPEC,
            ai_socktype: SOCK_STREAM,
            ai_protocol: 0,
            ai_addrlen: 0,
            ai_canonname: nil,
            ai_addr: nil,
            ai_next: nil
        )
        var info: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &info) == 0, let info else {
            return false
        }
        defer { freeaddrinfo(info) }

        var cursor: UnsafeMutablePointer<addrinfo>? = info
        while let addressInfo = cursor {
            if connect(addressInfo.pointee, timeoutMilliseconds: timeoutMilliseconds) {
                return true
            }
            cursor = addressInfo.pointee.ai_next
        }
        return false
        #else
        return false
        #endif
    }

    #if canImport(Darwin)
    private func connect(_ addressInfo: addrinfo, timeoutMilliseconds: Int) -> Bool {
        let descriptor = Darwin.socket(addressInfo.ai_family, addressInfo.ai_socktype, addressInfo.ai_protocol)
        guard descriptor >= 0 else {
            return false
        }
        defer { Darwin.close(descriptor) }

        let flags = fcntl(descriptor, F_GETFL, 0)
        guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) >= 0 else {
            return false
        }

        let result = Darwin.connect(descriptor, addressInfo.ai_addr, addressInfo.ai_addrlen)
        if result == 0 {
            return true
        }
        guard errno == EINPROGRESS else {
            return false
        }

        var pollDescriptor = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
        guard Darwin.poll(&pollDescriptor, 1, Int32(timeoutMilliseconds)) > 0 else {
            return false
        }

        var socketError = Int32(0)
        var length = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &socketError, &length) == 0 else {
            return false
        }
        return socketError == 0
    }
    #endif
}

private struct BookSourceDomainEndpoint {
    var host: String
    var port: Int

    init?(sourceURL: String) {
        let urlText = sourceURL
            .split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let urlText,
              let components = URLComponents(string: urlText),
              let scheme = components.scheme?.lowercased(),
              scheme.hasPrefix("http"),
              let host = components.host?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty
        else {
            return nil
        }
        self.host = host
        self.port = components.port ?? 80
    }
}
