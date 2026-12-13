import AgentControlWindowsSupport
import Foundation

@main
struct AgentControlWindowsMain {
    static func main() async throws {
        let invocation = try AgentControlWindowsInvocation.parse(Array(CommandLine.arguments.dropFirst()))
        let output = try await AgentControlWindowsRunner().run(invocation)
        FileHandle.standardOutput.write(Data((output + "\n").utf8))
    }
}
