import Foundation

public enum QuotaSeverity: String, Equatable, Codable, Sendable {
    case healthy
    case warning
    case critical
    case unknown

    public static func from(remainingFraction: Double?) -> QuotaSeverity {
        guard let remainingFraction else { return .unknown }
        if remainingFraction <= 0.15 { return .critical }
        if remainingFraction <= 0.40 { return .warning }
        return .healthy
    }
}

public struct QuotaBucket: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let groupName: String?
    public let label: String
    public let windowLabel: String
    public let remainingFraction: Double
    public let resetDate: Date?
    public let resetLabel: String?
    public let detail: String?

    public init(
        id: String,
        groupName: String? = nil,
        label: String,
        windowLabel: String,
        remainingFraction: Double,
        resetDate: Date? = nil,
        resetLabel: String? = nil,
        detail: String? = nil
    ) {
        self.id = id
        self.groupName = groupName
        self.label = label
        self.windowLabel = windowLabel
        self.remainingFraction = min(1.0, max(0.0, remainingFraction))
        self.resetDate = resetDate
        self.resetLabel = resetLabel
        self.detail = detail
    }

    public var usedFraction: Double {
        min(1.0, max(0.0, 1.0 - remainingFraction))
    }

    public var remainingPercent: Int {
        Int((remainingFraction * 100.0).rounded())
    }

    public var usedPercent: Int {
        Int((usedFraction * 100.0).rounded())
    }

    public var severity: QuotaSeverity {
        QuotaSeverity.from(remainingFraction: remainingFraction)
    }
}

public struct LocalSessionStats: Equatable, Codable, Sendable {
    public let sessionCount: Int
    public let totalTokens: Int?
    public let estimatedCostUSD: Double?
    public let periodLabel: String

    public init(
        sessionCount: Int,
        totalTokens: Int? = nil,
        estimatedCostUSD: Double? = nil,
        periodLabel: String
    ) {
        self.sessionCount = sessionCount
        self.totalTokens = totalTokens
        self.estimatedCostUSD = estimatedCostUSD
        self.periodLabel = periodLabel
    }
}

public enum AuthStatus: String, Equatable, Codable, Sendable {
    case connected
    case signedOut
    case cliMissing
    case unknown
}

public struct ProviderAuthInfo: Equatable, Codable, Sendable {
    public let status: AuthStatus
    public let accountLabel: String?
    public let planName: String?
    public let cliPath: String?
    public let cliVersion: String?

    public init(
        status: AuthStatus,
        accountLabel: String? = nil,
        planName: String? = nil,
        cliPath: String? = nil,
        cliVersion: String? = nil
    ) {
        self.status = status
        self.accountLabel = accountLabel
        self.planName = planName
        self.cliPath = cliPath
        self.cliVersion = cliVersion
    }
}

public enum UsageDataSource: String, Equatable, Codable, Sendable {
    case liveCLI
    case statusHook
    case ptySnapshot
    case localLogs
    case unavailable

    public var badgeTitle: String {
        switch self {
        case .liveCLI: "Live CLI"
        case .statusHook: "Status Hook"
        case .ptySnapshot: "Live TUI"
        case .localLogs: "Local Logs"
        case .unavailable: "Unavailable"
        }
    }
}

public struct ProviderSnapshot: Equatable, Codable, Sendable {
    public let provider: AIProviderID
    public let auth: ProviderAuthInfo
    public let buckets: [QuotaBucket]
    public let localStats: LocalSessionStats?
    public let source: UsageDataSource
    public let fetchedAt: Date?
    public let errorMessage: String?
    public let notes: [String]

    public init(
        provider: AIProviderID,
        auth: ProviderAuthInfo,
        buckets: [QuotaBucket] = [],
        localStats: LocalSessionStats? = nil,
        source: UsageDataSource = .unavailable,
        fetchedAt: Date? = nil,
        errorMessage: String? = nil,
        notes: [String] = []
    ) {
        self.provider = provider
        self.auth = auth
        self.buckets = buckets
        self.localStats = localStats
        self.source = source
        self.fetchedAt = fetchedAt
        self.errorMessage = errorMessage
        self.notes = notes
    }

    public var lowestRemainingFraction: Double? {
        buckets.map(\.remainingFraction).min()
    }

    public var severity: QuotaSeverity {
        QuotaSeverity.from(remainingFraction: lowestRemainingFraction)
    }

    public static func initial(for provider: AIProviderID) -> ProviderSnapshot {
        ProviderSnapshot(
            provider: provider,
            auth: ProviderAuthInfo(status: .unknown),
            buckets: [],
            localStats: nil,
            source: .unavailable,
            fetchedAt: nil,
            errorMessage: nil,
            notes: []
        )
    }
}

public enum QuotaDisplayMode: String, CaseIterable, Equatable, Codable, Sendable, Identifiable {
    case remaining
    case used

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .remaining: "Remaining %"
        case .used: "Used %"
        }
    }
}

public enum MenuBarBadgeStyle: String, CaseIterable, Equatable, Codable, Sendable, Identifiable {
    case lowestPercent
    case allProviders
    case iconOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .lowestPercent: "Icon + Lowest %"
        case .allProviders: "Icon + All Services"
        case .iconOnly: "Icon Only"
        }
    }
}

public struct AppSettings: Equatable, Codable, Sendable {
    public var enabledProviders: [AIProviderID]
    public var refreshIntervalMinutes: Int
    public var displayMode: QuotaDisplayMode
    public var menuBarStyle: MenuBarBadgeStyle
    public var notificationsEnabled: Bool
    public var lowQuotaThresholdPercent: Int
    public var customCLIPaths: [String: String]
    public var claudeStatusHookEnabled: Bool

    public init(
        enabledProviders: [AIProviderID] = AIProviderID.allCases,
        refreshIntervalMinutes: Int = 5,
        displayMode: QuotaDisplayMode = .remaining,
        menuBarStyle: MenuBarBadgeStyle = .lowestPercent,
        notificationsEnabled: Bool = true,
        lowQuotaThresholdPercent: Int = 20,
        customCLIPaths: [String: String] = [:],
        claudeStatusHookEnabled: Bool = false
    ) {
        self.enabledProviders = enabledProviders
        self.refreshIntervalMinutes = refreshIntervalMinutes
        self.displayMode = displayMode
        self.menuBarStyle = menuBarStyle
        self.notificationsEnabled = notificationsEnabled
        self.lowQuotaThresholdPercent = lowQuotaThresholdPercent
        self.customCLIPaths = customCLIPaths
        self.claudeStatusHookEnabled = claudeStatusHookEnabled
    }

    public func isEnabled(_ provider: AIProviderID) -> Bool {
        enabledProviders.contains(provider)
    }

    public func customPath(for provider: AIProviderID) -> String? {
        guard let value = customCLIPaths[provider.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }
}
