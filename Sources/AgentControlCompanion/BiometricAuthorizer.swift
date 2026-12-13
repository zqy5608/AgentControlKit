#if os(iOS)
import LocalAuthentication

struct BiometricAuthorizer {
    func authorize(reason: String) async throws {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            throw error ?? BiometricAuthorizerError.unavailable
        }

        try await context.evaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            localizedReason: reason
        )
    }
}

enum BiometricAuthorizerError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        "Face ID or Touch ID is not available."
    }
}
#endif
