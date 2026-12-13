#if os(iOS)
import SwiftUI

struct SessionInterventionView: View {
    let session: CompanionSession
    let isWorking: Bool
    let onApprove: (Bool) -> Void
    let onDeny: () -> Void
    let onAnswer: ([String: [String]]) -> Void

    @State private var answers: [String: [String]] = [:]
    @State private var otherAnswers: [String: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            if session.needsApprovalResponse {
                approvalActions
            } else if let intervention = session.intervention, session.needsQuestionResponse {
                questionForm(intervention)
            }
        }
        .padding(.vertical, 4)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(session.intervention?.title ?? session.activePermission?.toolName ?? "需要确认")
                .font(.headline)

            if let message = session.intervention?.message ?? session.activePermission?.formattedInput {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private var approvalActions: some View {
        VStack(spacing: 10) {
            Button {
                onApprove(false)
            } label: {
                Label("允许一次", systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isWorking)

            if session.supportsSessionScopedApproval {
                Button {
                    onApprove(true)
                } label: {
                    Label("允许本会话", systemImage: "checkmark.seal.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(isWorking)
            }

            Button(role: .destructive) {
                onDeny()
            } label: {
                Label("拒绝", systemImage: "xmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isWorking)
        }
    }

    private func questionForm(_ intervention: CompanionIntervention) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(intervention.questions) { question in
                questionBlock(question)
            }

            Button {
                onAnswer(submissionPayload(for: intervention.questions))
            } label: {
                Label("提交回答", systemImage: "arrow.up.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isWorking || !canSubmit(intervention.questions))
        }
    }

    private func questionBlock(_ question: CompanionInterventionQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(question.header)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if question.allowsMultiple {
                    Text("多选")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.orange.opacity(0.12), in: Capsule())
                        .foregroundStyle(.orange)
                }
            }

            Text(question.prompt)
                .font(.subheadline.weight(.semibold))

            if let detail = question.detail, !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            questionInput(question)
        }
    }

    @ViewBuilder
    private func questionInput(_ question: CompanionInterventionQuestion) -> some View {
        if !question.options.isEmpty {
            VStack(spacing: 8) {
                ForEach(question.options) { option in
                    Button {
                        toggle(option.title, for: question)
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: isSelected(option.title, for: question) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isSelected(option.title, for: question) ? Color.accentColor : Color.secondary)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(option.title)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)

                                if let detail = option.detail, !detail.isEmpty {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isWorking)
                }
            }

            if question.allowsOther {
                TextField("其他答案", text: Binding(
                    get: { otherAnswers[question.id] ?? "" },
                    set: { otherAnswers[question.id] = $0 }
                ))
                .disabled(isWorking)
            }
        } else if question.isSecret {
            SecureField("答案", text: Binding(
                get: { answers[question.id]?.first ?? "" },
                set: { answers[question.id] = normalizedAnswers(from: $0) }
            ))
            .disabled(isWorking)
        } else {
            TextField("答案", text: Binding(
                get: { answers[question.id]?.first ?? "" },
                set: { answers[question.id] = normalizedAnswers(from: $0) }
            ), axis: .vertical)
            .lineLimit(2...5)
            .disabled(isWorking)
        }
    }

    private func toggle(_ title: String, for question: CompanionInterventionQuestion) {
        if question.allowsMultiple {
            var current = answers[question.id, default: []]
            if current.contains(title) {
                current.removeAll { $0 == title }
            } else {
                current.append(title)
            }
            answers[question.id] = current
        } else {
            answers[question.id] = [title]
        }
    }

    private func isSelected(_ title: String, for question: CompanionInterventionQuestion) -> Bool {
        answers[question.id, default: []].contains(title)
    }

    private func canSubmit(_ questions: [CompanionInterventionQuestion]) -> Bool {
        !questions.isEmpty && !questions.contains { finalAnswers(for: $0).isEmpty }
    }

    private func finalAnswers(for question: CompanionInterventionQuestion) -> [String] {
        var values = answers[question.id, default: []]
        let other = otherAnswers[question.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !other.isEmpty {
            values.append(other)
        }
        return values.filter { !$0.isEmpty }
    }

    private func submissionPayload(for questions: [CompanionInterventionQuestion]) -> [String: [String]] {
        questions.reduce(into: [String: [String]]()) { payload, question in
            let values = finalAnswers(for: question)
            if !values.isEmpty {
                payload[question.id] = values
            }
        }
    }

    private func normalizedAnswers(from value: String) -> [String] {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? [] : [trimmed]
    }
}
#endif
