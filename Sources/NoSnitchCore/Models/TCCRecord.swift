import Foundation

public enum TCCScope: String, Codable, Sendable {
    case user
    case system

    public var displayName: String {
        switch self {
        case .user: return "用户级"
        case .system: return "系统级"
        }
    }
}

public enum TCCAuthValue: Int, Codable, Sendable {
    case denied = 0
    case unknown = 1
    case allowed = 2
    case limited = 3

    public var displayName: String {
        switch self {
        case .denied: return "已拒绝"
        case .unknown: return "未决定"
        case .allowed: return "已允许"
        case .limited: return "部分允许"
        }
    }

    public var isGranted: Bool {
        self == .allowed || self == .limited
    }
}

public struct TCCRecord: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: String { "\(scope.rawValue)|\(service)|\(client)|\(indirectObjectIdentifier)" }

    public let scope: TCCScope
    public let service: String
    public let client: String
    public let clientType: Int
    public let authValue: TCCAuthValue
    public let authReason: Int
    public let lastModified: Date?
    public let indirectObjectIdentifier: String

    public var category: PermissionCategory {
        PermissionCategory.fromTCCService(service)
    }

    public init(
        scope: TCCScope,
        service: String,
        client: String,
        clientType: Int = 0,
        authValue: TCCAuthValue,
        authReason: Int = 0,
        lastModified: Date? = nil,
        indirectObjectIdentifier: String = "UNUSED"
    ) {
        self.scope = scope
        self.service = service
        self.client = client
        self.clientType = clientType
        self.authValue = authValue
        self.authReason = authReason
        self.lastModified = lastModified
        self.indirectObjectIdentifier = indirectObjectIdentifier
    }
}

public struct AppPermissionEntry: Identifiable, Sendable, Equatable {
    public var id: String { "\(scope.rawValue)|\(rawService)|\(indirectObject)" }
    public let category: PermissionCategory
    public let rawService: String
    public let scope: TCCScope
    public let authValue: TCCAuthValue
    public let lastModified: Date?
    public let indirectObject: String

    public var isObservedFromLiveEvents: Bool {
        indirectObject == "LIVE_OBSERVED"
    }

    public init(
        category: PermissionCategory,
        rawService: String,
        scope: TCCScope,
        authValue: TCCAuthValue,
        lastModified: Date?,
        indirectObject: String
    ) {
        self.category = category
        self.rawService = rawService
        self.scope = scope
        self.authValue = authValue
        self.lastModified = lastModified
        self.indirectObject = indirectObject
    }
}

public struct AppPermissionSummary: Identifiable, Sendable, Equatable {
    public var id: String { bundleID }
    public let bundleID: String
    public let appName: String
    public let appPath: String?
    public let isSystemProcess: Bool
    public let permissions: [AppPermissionEntry]
    public let lastUsedAt: Date?
    public let totalEventCount: Int

    public var grantedPermissions: [AppPermissionEntry] {
        permissions.filter { $0.authValue.isGranted }
    }

    public var deniedPermissions: [AppPermissionEntry] {
        permissions.filter { $0.authValue == .denied }
    }

    public var grantedCategories: [PermissionCategory] {
        var seen = Set<PermissionCategory>()
        var result: [PermissionCategory] = []
        for entry in grantedPermissions {
            if seen.insert(entry.category).inserted {
                result.append(entry.category)
            }
        }
        return result
    }

    public init(
        bundleID: String,
        appName: String,
        appPath: String?,
        isSystemProcess: Bool,
        permissions: [AppPermissionEntry],
        lastUsedAt: Date?,
        totalEventCount: Int
    ) {
        self.bundleID = bundleID
        self.appName = appName
        self.appPath = appPath
        self.isSystemProcess = isSystemProcess
        self.permissions = permissions
        self.lastUsedAt = lastUsedAt
        self.totalEventCount = totalEventCount
    }
}
