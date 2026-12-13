#if !os(iOS)
@main
struct AgentControlCompanionUnsupportedPlatform {
    static func main() {
        print("AgentControlCompanion is an iOS companion app. Build it with script/build_companion_app.sh.")
    }
}
#endif
