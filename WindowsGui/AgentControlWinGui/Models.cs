namespace AgentControlWinGui;

internal sealed record AgentThread(
    string Id,
    string Name,
    string Preview,
    string Cwd,
    string Project,
    string Status,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    IReadOnlyList<ConversationLine> Conversation
);

internal sealed record ConversationLine(
    string Kind,
    string Text,
    DateTimeOffset? Timestamp = null
);
