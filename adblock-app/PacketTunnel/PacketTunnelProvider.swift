import Foundation
import Network
import NetworkExtension

/// DNS-only 本地隧道：
/// 只把发往虚拟 DNS 服务器（10.255.0.1 / fd00::1）的流量路由进隧道，
/// 其余流量完全不经过这里。命中拦截名单的查询直接回 0.0.0.0 / ::，
/// 未命中的原样转发到上游 DNS，再把回包拼回 IP 包写回系统。
final class PacketTunnelProvider: NEPacketTunnelProvider {

    private let queue = DispatchQueue(label: "com.muse.adblocktroll.tunnel")
    private var suffixes: [String] = SharedConfig.allSuffixes()
    private var upstream: String = SharedConfig.upstream()
    private var connections: [UUID: NWConnection] = [:]

    // MARK: - 生命周期

    override func startTunnel(options: [String: NSObject]?,
                              completionHandler: @escaping (Error?) -> Void) {
        if let proto = protocolConfiguration as? NETunnelProviderProtocol,
           let config = proto.providerConfiguration {
            if let custom = config["customDomains"] as? [String] {
                suffixes = SharedConfig.builtinSuffixes + custom
            }
            if let up = config["upstream"] as? String, !up.isEmpty {
                upstream = up
            }
        }

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "10.255.0.1")

        let ipv4 = NEIPv4Settings(addresses: ["10.255.0.2"], subnetMasks: ["255.255.255.0"])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: "10.255.0.1",
                                           subnetMask: "255.255.255.255")]
        settings.ipv4Settings = ipv4

        let ipv6 = NEIPv6Settings(addresses: ["fd00::2"], networkPrefixLengths: [64])
        ipv6.includedRoutes = [NEIPv6Route(destinationAddress: "fd00::1",
                                           networkPrefixLength: 128)]
        settings.ipv6Settings = ipv6

        let dns = NEDNSSettings(servers: ["10.255.0.1", "fd00::1"])
        dns.matchDomains = [""]   // 所有域名都走这里解析
        settings.dnsSettings = dns
        settings.mtu = 1280

        setTunnelNetworkSettings(settings) { [weak self] error in
            completionHandler(error)
            if error == nil {
                self?.readLoop()
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason,
                             completionHandler: @escaping () -> Void) {
        queue.async { [weak self] in
            self?.connections.values.forEach { $0.cancel() }
            self?.connections.removeAll()
        }
        completionHandler()
    }

    /// 宿主 App 修改名单/上游时实时同步过来，不用重启隧道。
    override func handleAppMessage(_ messageData: Data,
                                   completionHandler: ((Data?) -> Void)?) {
        if let obj = try? JSONSerialization.jsonObject(with: messageData) as? [String: Any] {
            queue.async { [weak self] in
                guard let self else { return }
                if let custom = obj["customDomains"] as? [String] {
                    self.suffixes = SharedConfig.builtinSuffixes + custom
                }
                if let up = obj["upstream"] as? String, !up.isEmpty {
                    self.upstream = up
                }
            }
        }
        completionHandler?(Data("ok".utf8))
    }

    // MARK: - 读包

    private func readLoop() {
        packetFlow.readPackets { [weak self] packets, protocols in
            guard let self else { return }
            for (index, packet) in packets.enumerated() {
                let family = index < protocols.count ? protocols[index] : NSNumber(value: AF_INET)
                self.queue.async { self.process(packet: packet, family: family) }
            }
            self.readLoop()
        }
    }

    private struct Flow {
        var family: NSNumber
        var isIPv6: Bool
        var srcIP: [UInt8]
        var dstIP: [UInt8]
        var srcPort: UInt16
        var dstPort: UInt16
    }

    private func process(packet: Data, family: NSNumber) {
        let bytes = [UInt8](packet)
        guard bytes.count >= 20 else { return }
        let version = bytes[0] >> 4
        var flow: Flow
        var payload: [UInt8]

        if version == 4 {
            let ihl = Int(bytes[0] & 0x0F) * 4
            guard ihl >= 20, bytes.count >= ihl + 8, bytes[9] == 17 else { return }
            let udp = ihl
            let srcPort = u16(bytes, udp)
            let dstPort = u16(bytes, udp + 2)
            guard dstPort == 53 else { return }
            flow = Flow(family: family, isIPv6: false,
                        srcIP: Array(bytes[12..<16]), dstIP: Array(bytes[16..<20]),
                        srcPort: srcPort, dstPort: dstPort)
            payload = Array(bytes[(udp + 8)...])
        } else if version == 6 {
            guard bytes.count >= 48, bytes[6] == 17 else { return }
            let udp = 40
            let srcPort = u16(bytes, udp)
            let dstPort = u16(bytes, udp + 2)
            guard dstPort == 53 else { return }
            flow = Flow(family: family, isIPv6: true,
                        srcIP: Array(bytes[8..<24]), dstIP: Array(bytes[24..<40]),
                        srcPort: srcPort, dstPort: dstPort)
            payload = Array(bytes[(udp + 8)...])
        } else {
            return
        }

        guard let question = parseQuestion(payload) else {
            forward(payload: payload, flow: flow)
            return
        }

        if SharedConfig.isBlocked(question.domain, suffixes: suffixes) {
            let response = blockedResponse(query: payload, qtype: question.qtype,
                                           questionEnd: question.end)
            writeBack(payload: response, flow: flow)
            SharedConfig.recordBlocked(domain: question.domain)
        } else {
            forward(payload: payload, flow: flow)
        }
    }

    // MARK: - DNS 解析与拦截回包

    private func parseQuestion(_ dns: [UInt8]) -> (domain: String, qtype: UInt16, end: Int)? {
        guard dns.count >= 12 else { return nil }
        let qdCount = u16(dns, 4)
        guard qdCount >= 1 else { return nil }
        var offset = 12
        var labels: [String] = []
        while offset < dns.count {
            let len = Int(dns[offset])
            if len == 0 {
                offset += 1
                break
            }
            if len & 0xC0 != 0 { return nil }  // 问题区不该有压缩指针
            offset += 1
            guard offset + len <= dns.count else { return nil }
            labels.append(String(bytes: dns[offset..<(offset + len)], encoding: .ascii) ?? "")
            offset += len
        }
        guard offset + 4 <= dns.count, !labels.isEmpty else { return nil }
        let qtype = u16(dns, offset)
        return (labels.joined(separator: "."), qtype, offset + 4)
    }

    private func blockedResponse(query: [UInt8], qtype: UInt16, questionEnd: Int) -> [UInt8] {
        var resp: [UInt8] = []
        resp.reserveCapacity(questionEnd + 28)
        resp.append(contentsOf: query[0..<2])                 // transaction ID
        let rd = query.count > 2 ? (query[2] & 0x01) : 0
        resp.append(0x80 | rd)                                // QR=1, 保留 RD
        resp.append(0x80)                                     // RA=1, rcode=0
        resp.append(contentsOf: [0, 1])                       // QDCOUNT
        let hasAnswer = (qtype == 1 || qtype == 28)           // A / AAAA
        resp.append(contentsOf: [0, hasAnswer ? 1 : 0])       // ANCOUNT
        resp.append(contentsOf: [0, 0, 0, 0])                 // NSCOUNT / ARCOUNT
        resp.append(contentsOf: query[12..<questionEnd])      // 原问题
        if hasAnswer {
            resp.append(contentsOf: [0xC0, 0x0C])             // 名字指针
            resp.append(contentsOf: [UInt8(qtype >> 8), UInt8(qtype & 0xFF)])
            resp.append(contentsOf: [0, 1])                   // CLASS IN
            resp.append(contentsOf: [0, 0, 0, 60])            // TTL 60
            if qtype == 1 {
                resp.append(contentsOf: [0, 4, 0, 0, 0, 0])   // 0.0.0.0
            } else {
                resp.append(contentsOf: [0, 16])              // ::
                resp.append(contentsOf: [UInt8](repeating: 0, count: 16))
            }
        }
        return resp
    }

    // MARK: - 转发上游

    /// 每个查询一条独立 UDP 连接，闭包里带着原始 flow，
    /// 回包只写回它自己的源端口/ID，不会串包。
    private func forward(payload: [UInt8], flow: Flow) {
        let id = UUID()
        let conn = NWConnection(host: NWEndpoint.Host(upstream),
                                port: 53, using: .udp)
        connections[id] = conn

        let cleanup: () -> Void = { [weak self] in
            guard let self, self.connections.removeValue(forKey: id) != nil else { return }
            conn.cancel()
        }
        queue.asyncAfter(deadline: .now() + 5) { cleanup() }

        conn.start(queue: queue)
        conn.send(content: Data(payload),
                  completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            if error != nil { cleanup(); return }
            conn.receiveMessage { [weak self] data, _, _, _ in
                guard let self else { return }
                if let data, !data.isEmpty {
                    self.writeBack(payload: [UInt8](data), flow: flow)
                }
                cleanup()
            }
        })
    }

    // MARK: - 拼回 IP 包

    private func writeBack(payload: [UInt8], flow: Flow) {
        let packet: Data
        if flow.isIPv6 {
            packet = makeIPv6Packet(srcIP: flow.dstIP, dstIP: flow.srcIP,
                                    srcPort: flow.dstPort, dstPort: flow.srcPort,
                                    payload: payload)
        } else {
            packet = makeIPv4Packet(srcIP: flow.dstIP, dstIP: flow.srcIP,
                                    srcPort: flow.dstPort, dstPort: flow.srcPort,
                                    payload: payload)
        }
        packetFlow.writePackets([packet], withProtocols: [flow.family])
    }

    private func makeIPv4Packet(srcIP: [UInt8], dstIP: [UInt8],
                                srcPort: UInt16, dstPort: UInt16,
                                payload: [UInt8]) -> Data {
        let total = 20 + 8 + payload.count
        var p = [UInt8](repeating: 0, count: total)
        p[0] = 0x45
        p[2] = UInt8(total >> 8); p[3] = UInt8(total & 0xFF)
        p[6] = 0x40                       // DF
        p[8] = 64                         // TTL
        p[9] = 17                         // UDP
        p.replaceSubrange(12..<16, with: srcIP)
        p.replaceSubrange(16..<20, with: dstIP)
        let csum = checksum(Array(p[0..<20]))
        p[10] = UInt8(csum >> 8); p[11] = UInt8(csum & 0xFF)
        writeUDP(into: &p, offset: 20, srcPort: srcPort, dstPort: dstPort,
                 payload: payload, udpChecksum: 0)   // IPv4 下 UDP 校验和可为 0
        return Data(p)
    }

    private func makeIPv6Packet(srcIP: [UInt8], dstIP: [UInt8],
                                srcPort: UInt16, dstPort: UInt16,
                                payload: [UInt8]) -> Data {
        let udpLen = 8 + payload.count
        var p = [UInt8](repeating: 0, count: 40 + udpLen)
        p[0] = 0x60
        p[4] = UInt8(udpLen >> 8); p[5] = UInt8(udpLen & 0xFF)
        p[6] = 17                         // UDP
        p[7] = 64                         // Hop limit
        p.replaceSubrange(8..<24, with: srcIP)
        p.replaceSubrange(24..<40, with: dstIP)
        // IPv6 的 UDP 校验和必填，要带伪首部算
        var pseudo = srcIP + dstIP
        pseudo.append(contentsOf: [0, 0, UInt8(udpLen >> 8), UInt8(udpLen & 0xFF),
                                   0, 0, 0, 17])
        var udpSegment = [UInt8](repeating: 0, count: udpLen)
        writeUDP(into: &udpSegment, offset: 0, srcPort: srcPort, dstPort: dstPort,
                 payload: payload, udpChecksum: 0)
        var csum = checksum(pseudo + udpSegment)
        if csum == 0 { csum = 0xFFFF }
        writeUDP(into: &p, offset: 40, srcPort: srcPort, dstPort: dstPort,
                 payload: payload, udpChecksum: csum)
        return Data(p)
    }

    private func writeUDP(into p: inout [UInt8], offset: Int,
                          srcPort: UInt16, dstPort: UInt16,
                          payload: [UInt8], udpChecksum: UInt16) {
        let len = 8 + payload.count
        p[offset] = UInt8(srcPort >> 8); p[offset + 1] = UInt8(srcPort & 0xFF)
        p[offset + 2] = UInt8(dstPort >> 8); p[offset + 3] = UInt8(dstPort & 0xFF)
        p[offset + 4] = UInt8(len >> 8); p[offset + 5] = UInt8(len & 0xFF)
        p[offset + 6] = UInt8(udpChecksum >> 8); p[offset + 7] = UInt8(udpChecksum & 0xFF)
        p.replaceSubrange((offset + 8)..<(offset + 8 + payload.count), with: payload)
    }

    private func checksum(_ data: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var i = 0
        while i + 1 < data.count {
            sum += UInt32(data[i]) << 8 | UInt32(data[i + 1])
            i += 2
        }
        if i < data.count {
            sum += UInt32(data[i]) << 8
        }
        while sum >> 16 != 0 {
            sum = (sum & 0xFFFF) + (sum >> 16)
        }
        return UInt16(~sum & 0xFFFF)
    }

    private func u16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
    }
}
