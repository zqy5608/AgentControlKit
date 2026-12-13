import Foundation

enum AppSection: String, CaseIterable, Identifiable {
    case dashboard
    case sessions
    case backups
    case localNetwork
    case telegram
    case logs
    case workspaces

    var id: String { rawValue }

    var title: String {
        AppText(language: .simplifiedChinese).sectionTitle(self)
    }

    var detail: String {
        AppText(language: .simplifiedChinese).sectionDetail(self)
    }

    var systemImage: String {
        switch self {
        case .dashboard:
            return "gauge.with.dots.needle.bottom.50percent"
        case .sessions:
            return "bubble.left.and.bubble.right"
        case .backups:
            return "externaldrive"
        case .localNetwork:
            return "desktopcomputer.and.iphone"
        case .telegram:
            return "paperplane"
        case .logs:
            return "doc.text.magnifyingglass"
        case .workspaces:
            return "folder"
        }
    }
}
