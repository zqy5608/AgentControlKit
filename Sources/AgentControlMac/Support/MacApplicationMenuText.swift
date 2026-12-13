public struct MacApplicationMenuText: Equatable {
    public let commandMenuTitle: String
    public let openMainWindow: String
    public let refresh: String
    public let startGateway: String
    public let stopGateway: String

    public init(language: AppLanguage) {
        switch language {
        case .english:
            self.commandMenuTitle = "Control"
            self.openMainWindow = "Open Main Window"
            self.refresh = "Refresh"
            self.startGateway = "Start Mac Bridge"
            self.stopGateway = "Stop Mac Bridge"
        case .simplifiedChinese:
            self.commandMenuTitle = "控制"
            self.openMainWindow = "打开主窗口"
            self.refresh = "刷新"
            self.startGateway = "启动 Mac 本地桥"
            self.stopGateway = "停止 Mac 本地桥"
        }
    }
}
