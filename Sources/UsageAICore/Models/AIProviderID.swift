import Foundation

public enum AIProviderID: String, CaseIterable, Identifiable, Codable, Sendable, Equatable, Hashable {
    case antigravity
    case claude
    case grok

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .antigravity: "Antigravity"
        case .claude: "Claude"
        case .grok: "Grok Build"
        }
    }

    public var shortCode: String {
        switch self {
        case .antigravity: "AGY"
        case .claude: "CL"
        case .grok: "GRK"
        }
    }

    public var vendorSubtitle: String {
        switch self {
        case .antigravity: "Google"
        case .claude: "Anthropic"
        case .grok: "xAI"
        }
    }

    public var cliName: String {
        switch self {
        case .antigravity: "agy"
        case .claude: "claude"
        case .grok: "grok"
        }
    }

    public var symbolName: String {
        switch self {
        case .antigravity: "sparkles"
        case .claude: "brain.head.profile"
        case .grok: "bolt.fill"
        }
    }

    public var billingURL: URL {
        switch self {
        case .antigravity: URL(string: "https://antigravity.google")!
        case .claude: URL(string: "https://claude.ai/settings/usage")!
        case .grok: URL(string: "https://grok.com")!
        }
    }
}
