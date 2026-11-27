import Foundation
import ServiceManagement

public enum LaunchAtLoginStatus: Equatable, Sendable {
    case enabled
    case notRegistered
    case requiresApproval
    case notFound
}

public protocol LaunchAtLoginBackend: Sendable {
    var status: LaunchAtLoginStatus { get }
    func register() throws
    func unregister() throws
    func openSystemSettings()
}

public struct MainAppLaunchAtLoginBackend: LaunchAtLoginBackend {
    public init() {}

    public var status: LaunchAtLoginStatus {
        guard Bundle.main.bundleIdentifier != nil else { return .notFound }
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .notRegistered:
            return .notRegistered
        case .requiresApproval:
            return .requiresApproval
        case .notFound:
            return .notFound
        @unknown default:
            return .notRegistered
        }
    }

    public func register() throws {
        guard Bundle.main.bundleIdentifier != nil else { return }
        try SMAppService.mainApp.register()
    }

    public func unregister() throws {
        guard Bundle.main.bundleIdentifier != nil else { return }
        try SMAppService.mainApp.unregister()
    }

    public func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

public struct LaunchAtLoginController: Sendable {
    public static let shared = LaunchAtLoginController()

    private let backend: any LaunchAtLoginBackend

    public init(backend: any LaunchAtLoginBackend = MainAppLaunchAtLoginBackend()) {
        self.backend = backend
    }

    public var status: LaunchAtLoginStatus {
        backend.status
    }

    public var isEnabled: Bool {
        status == .enabled
    }

    @discardableResult
    public func setEnabled(_ enabled: Bool) throws -> LaunchAtLoginStatus {
        if enabled {
            try backend.register()
        } else {
            try backend.unregister()
        }
        return backend.status
    }

    public func openSystemSettings() {
        backend.openSystemSettings()
    }
}
