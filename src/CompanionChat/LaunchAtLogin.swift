import CoreServices
import Foundation
import ServiceManagement

@MainActor
enum LaunchAtLogin {
    enum Status {
        case disabled, enabled, requiresApproval, unavailable
    }

    static var status: Status {
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        default:
            guard let list = loginItems, let items = entries(in: list) else { return .unavailable }
            return items.isEmpty ? .disabled : .enabled
        }
    }

    static func setEnabled(_ enabled: Bool) async throws {
        let service = SMAppService.mainApp
        if enabled {
            guard status == .disabled || status == .unavailable else { return }
            do {
                try service.register()
            } catch {
                if service.status == .requiresApproval || service.status == .enabled { return }
                let code = (error as NSError).code
                // Ad hoc builds can be rejected by SMAppService. The user can
                // still add the app to the regular Open at Login list.
                guard code == Int(EPERM) || code == kSMErrorInvalidSignature else { throw error }
                try insertLoginItem()
            }
        } else {
            if service.status == .enabled || service.status == .requiresApproval {
                try await service.unregister()
            }
            try removeLoginItems()
        }
    }

    private static let bundlePath = Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL.path

    private static var loginItems: LSSharedFileList? {
        LSSharedFileListCreate(nil, kLSSharedFileListSessionLoginItems.takeUnretainedValue(), nil)?.takeRetainedValue()
    }

    private static func entries(in list: LSSharedFileList) -> [LSSharedFileListItem]? {
        let flags = UInt32(kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes)
        let items = LSSharedFileListCopySnapshot(list, nil)?.takeRetainedValue() as? [LSSharedFileListItem]
        return items?.filter { item in
            guard let url = LSSharedFileListItemCopyResolvedURL(item, flags, nil)?.takeRetainedValue() as URL? else {
                return false
            }
            return url.resolvingSymlinksInPath().standardizedFileURL.path == bundlePath
        }
    }

    private static func insertLoginItem() throws {
        guard let list = loginItems else { throw CocoaError(.featureUnsupported) }
        let item = LSSharedFileListInsertItemURL(
            list, kLSSharedFileListItemLast.takeUnretainedValue(), nil, nil, Bundle.main.bundleURL as CFURL, nil, nil
        )
        guard item != nil, let items = entries(in: list), !items.isEmpty else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    private static func removeLoginItems() throws {
        guard let list = loginItems, let items = entries(in: list) else { throw CocoaError(.featureUnsupported) }
        for item in items {
            let result = LSSharedFileListItemRemove(list, item)
            if result != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(result)) }
        }
    }
}
