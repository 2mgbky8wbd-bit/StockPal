import Foundation
import NetworkExtension

final class TunnelManager: ObservableObject {
    @Published var status: NEVPNStatus = .invalid
    @Published var errorMessage: String?

    private var manager: NETunnelProviderManager?
    private var observer: NSObjectProtocol?

    var isOn: Bool { status == .connected || status == .connecting || status == .reasserting }

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let connection = note.object as? NEVPNConnection,
                  connection === self.manager?.connection else { return }
            self.status = connection.status
        }
        loadManager { _ in }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func toggle() {
        if isOn {
            manager?.connection.stopVPNTunnel()
        } else {
            start()
        }
    }

    private func start() {
        loadManager { [weak self] manager in
            guard let self, let manager else { return }
            self.configure(manager)
            manager.saveToPreferences { [weak self] error in
                guard let self else { return }
                if let error {
                    DispatchQueue.main.async { self.errorMessage = "保存 VPN 配置失败：\(error.localizedDescription)" }
                    return
                }
                manager.loadFromPreferences { [weak self] error in
                    guard let self else { return }
                    if let error {
                        DispatchQueue.main.async { self.errorMessage = "读取 VPN 配置失败：\(error.localizedDescription)" }
                        return
                    }
                    do {
                        try manager.connection.startVPNTunnel()
                    } catch {
                        DispatchQueue.main.async { self.errorMessage = "启动失败：\(error.localizedDescription)" }
                    }
                }
            }
        }
    }

    /// 名单/上游变更后，若隧道开着就实时同步过去。
    func syncConfig() {
        guard let session = manager?.connection as? NETunnelProviderSession,
              status == .connected else { return }
        let payload: [String: Any] = [
            "customDomains": SharedConfig.customDomains(),
            "upstream": SharedConfig.upstream()
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload) {
            try? session.sendProviderMessage(data) { _ in }
        }
    }

    private func loadManager(completion: @escaping (NETunnelProviderManager?) -> Void) {
        if let manager {
            completion(manager)
            return
        }
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            guard let self else { completion(nil); return }
            if let error {
                DispatchQueue.main.async { self.errorMessage = "读取 VPN 配置失败：\(error.localizedDescription)" }
                completion(nil)
                return
            }
            let manager = managers?.first ?? NETunnelProviderManager()
            self.manager = manager
            DispatchQueue.main.async { self.status = manager.connection.status }
            completion(manager)
        }
    }

    private func configure(_ manager: NETunnelProviderManager) {
        let proto = (manager.protocolConfiguration as? NETunnelProviderProtocol)
            ?? NETunnelProviderProtocol()
        proto.providerBundleIdentifier = "com.muse.adblocktroll.tunnel"
        proto.serverAddress = "本地 DNS 过滤"
        proto.providerConfiguration = [
            "customDomains": SharedConfig.customDomains(),
            "upstream": SharedConfig.upstream()
        ]
        manager.protocolConfiguration = proto
        manager.localizedDescription = "去广告"
        manager.isEnabled = true
    }
}
