// MotionReceiver.swift
// Simple IPv4 UDP socket using POSIX — receives motion packets from MousePodsStreamer iOS app.
// Protocol: JSON {"yaw":0.0,"pitch":0.0,"roll":0.0}  at ~60Hz

import Foundation
import Darwin

struct MotionPacket: Codable {
    let yaw: Double
    let pitch: Double
    let roll: Double
}

struct ClickPacket: Codable {
    let click: Bool
}

class MotionReceiver {
    static let port: UInt16 = 8765

    private var socketFD: Int32 = -1
    private var readSource: DispatchSourceRead?

    var onMotionPacket: ((MotionPacket) -> Void)?
    var onClickPacket: (() -> Void)?
    var onClientConnected: ((String) -> Void)?
    var onClientDisconnected: (() -> Void)?

    private var lastSenderIP = ""

    func start() {
        socketFD = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard socketFD >= 0 else {
            NSLog("MousePods: socket() failed: \(String(cString: strerror(errno)))")
            return
        }

        // Allow reuse so we can restart quickly
        var yes: Int32 = 1
        setsockopt(socketFD, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(socketFD, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = Self.port.bigEndian
        addr.sin_addr.s_addr = INADDR_ANY

        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(socketFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        guard bindResult == 0 else {
            NSLog("MousePods: bind() failed: \(String(cString: strerror(errno)))")
            Darwin.close(socketFD)
            socketFD = -1
            return
        }

        NSLog("MousePods: UDP listening on 0.0.0.0:\(Self.port)")

        readSource = DispatchSource.makeReadSource(fileDescriptor: socketFD, queue: .main)
        readSource?.setEventHandler { [weak self] in
            self?.receivePacket()
        }
        readSource?.setCancelHandler { [weak self] in
            guard let self, self.socketFD >= 0 else { return }
            Darwin.close(self.socketFD)
            self.socketFD = -1
        }
        readSource?.resume()
    }

    func stop() {
        readSource?.cancel()
        readSource = nil
    }

    private func receivePacket() {
        var buffer = [UInt8](repeating: 0, count: 512)
        var senderAddr = sockaddr_in()
        var senderLen = socklen_t(MemoryLayout<sockaddr_in>.size)

        let bytesRead = withUnsafeMutablePointer(to: &senderAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                recvfrom(socketFD, &buffer, buffer.count, 0, $0, &senderLen)
            }
        }

        guard bytesRead > 0 else { return }

        // Notify on new sender
        let senderIP = String(cString: inet_ntoa(senderAddr.sin_addr))
        if senderIP != lastSenderIP {
            lastSenderIP = senderIP
            onClientConnected?(senderIP)
        }

        let data = Data(bytes: buffer, count: bytesRead)

        // Check for click packet first
        if let click = try? JSONDecoder().decode(ClickPacket.self, from: data), click.click {
            onClickPacket?()
            return
        }

        guard let packet = try? JSONDecoder().decode(MotionPacket.self, from: data) else { return }
        onMotionPacket?(packet)
    }

    // Returns this Mac's primary WiFi IP
    static func localIPAddress() -> String {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "unknown" }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let iface = current.pointee
            if iface.ifa_addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: iface.ifa_name)
                if name.hasPrefix("en") {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(iface.ifa_addr, socklen_t(iface.ifa_addr.pointee.sa_len),
                                &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST)
                    return String(cString: hostname)
                }
            }
            ptr = iface.ifa_next
        }
        return "unknown"
    }
}
