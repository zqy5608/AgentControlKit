using System.Diagnostics;
using System.Net.Sockets;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace AgentControlWinGui;

internal sealed class CodexAppServerClient
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        WriteIndented = false
    };

    private readonly Uri _endpoint;
    private readonly string? _token;

    public CodexAppServerClient(string endpoint, string? token = null)
    {
        _endpoint = new Uri(endpoint);
        _token = string.IsNullOrWhiteSpace(token) ? null : token.Trim();
    }

    public async Task CheckAsync(CancellationToken cancellationToken)
    {
        await SendAsync("thread/list", new JsonObject
        {
            ["limit"] = 1,
            ["useStateDbOnly"] = true
        }, cancellationToken);
    }

    public async Task<IReadOnlyList<AgentThread>> ListThreadsAsync(int maxThreads, CancellationToken cancellationToken)
    {
        List<AgentThread> threads = [];
        HashSet<string> seenCursors = [];
        string? cursor = null;

        while (threads.Count < maxThreads)
        {
            JsonObject parameters = new()
            {
                ["limit"] = Math.Min(5, maxThreads - threads.Count),
                ["useStateDbOnly"] = true
            };
            if (!string.IsNullOrWhiteSpace(cursor))
            {
                parameters["cursor"] = cursor;
            }

            JsonObject result = await SendAsync("thread/list", parameters, cancellationToken);
            foreach (JsonNode? item in ReadArray(result, "data", "threads", "items"))
            {
                if (item is JsonObject threadObject)
                {
                    threads.Add(ParseThread(threadObject));
                }
            }

            cursor = ReadString(result, "nextCursor", "next_cursor");
            if (string.IsNullOrWhiteSpace(cursor) || !seenCursors.Add(cursor))
            {
                break;
            }
        }

        return threads
            .GroupBy(thread => thread.Id)
            .Select(group => group.First())
            .OrderByDescending(thread => thread.UpdatedAt)
            .ToList();
    }

    public async Task<AgentThread?> ReadThreadAsync(string threadId, CancellationToken cancellationToken)
    {
        JsonObject result = await SendAsync("thread/read", new JsonObject
        {
            ["threadId"] = threadId,
            ["includeTurns"] = true
        }, cancellationToken);

        JsonObject? threadObject = result["thread"] as JsonObject ?? result;
        return threadObject is null ? null : ParseThread(threadObject);
    }

    public async Task<AgentThread> StartThreadAsync(
        string cwd,
        string prompt,
        string? model,
        bool fullAuto,
        CancellationToken cancellationToken)
    {
        JsonObject threadParams = new()
        {
            ["cwd"] = cwd,
            ["approvalPolicy"] = fullAuto ? "never" : "on-request",
            ["sandbox"] = fullAuto ? "danger-full-access" : "workspace-write",
            ["sessionStartSource"] = "appServer"
        };
        if (!string.IsNullOrWhiteSpace(model))
        {
            threadParams["model"] = model.Trim();
        }

        JsonObject threadResult = await SendAsync("thread/start", threadParams, cancellationToken);
        JsonObject threadObject = threadResult["thread"] as JsonObject ?? threadResult;
        AgentThread thread = ParseThread(threadObject);

        await StartTurnAsync(thread.Id, cwd, prompt, fullAuto, cancellationToken);
        return thread with
        {
            Preview = prompt,
            Conversation = [new ConversationLine("user", prompt, DateTimeOffset.Now)]
        };
    }

    public async Task SendMessageAsync(string threadId, string cwd, string message, bool fullAuto, CancellationToken cancellationToken)
    {
        await StartTurnAsync(threadId, cwd, message, fullAuto, cancellationToken);
    }

    private async Task StartTurnAsync(
        string threadId,
        string cwd,
        string text,
        bool fullAuto,
        CancellationToken cancellationToken)
    {
        await SendAsync("turn/start", new JsonObject
        {
            ["threadId"] = threadId,
            ["cwd"] = cwd,
            ["input"] = new JsonArray
            {
                new JsonObject
                {
                    ["type"] = "text",
                    ["text"] = text
                }
            },
            ["approvalPolicy"] = fullAuto ? "never" : "on-request",
            ["sandboxPolicy"] = fullAuto
                ? new JsonObject { ["type"] = "dangerFullAccess" }
                : new JsonObject
                {
                    ["type"] = "workspaceWrite",
                    ["networkAccess"] = false,
                    ["writableRoots"] = new JsonArray()
                }
        }, cancellationToken);
    }

    private async Task<JsonObject> SendAsync(string method, JsonObject? parameters, CancellationToken cancellationToken)
    {
        using ClientWebSocket socket = new();
        if (_token is not null)
        {
            socket.Options.SetRequestHeader("Authorization", $"Bearer {_token}");
        }

        await socket.ConnectAsync(_endpoint, cancellationToken);
        string initId = await SendRequestAsync(socket, "initialize", new JsonObject
        {
            ["clientInfo"] = new JsonObject
            {
                ["name"] = "AgentControlWinGui",
                ["title"] = "AgentControl Windows GUI",
                ["version"] = "0.1.0"
            },
            ["capabilities"] = new JsonObject
            {
                ["experimentalApi"] = true
            }
        }, cancellationToken);
        await ReceiveResponseAsync(socket, initId, cancellationToken);
        await SendNotificationAsync(socket, "initialized", cancellationToken);

        string id = await SendRequestAsync(socket, method, parameters ?? new JsonObject(), cancellationToken);
        JsonObject response = await ReceiveResponseAsync(socket, id, cancellationToken);
        await socket.CloseAsync(WebSocketCloseStatus.NormalClosure, "done", CancellationToken.None);
        return response["result"] as JsonObject ?? new JsonObject();
    }

    private static async Task<string> SendRequestAsync(
        ClientWebSocket socket,
        string method,
        JsonObject parameters,
        CancellationToken cancellationToken)
    {
        string id = Guid.NewGuid().ToString("N");
        JsonObject request = new()
        {
            ["id"] = id,
            ["method"] = method,
            ["params"] = parameters
        };
        await SendJsonAsync(socket, request, cancellationToken);
        return id;
    }

    private static async Task SendNotificationAsync(ClientWebSocket socket, string method, CancellationToken cancellationToken)
    {
        await SendJsonAsync(socket, new JsonObject { ["method"] = method }, cancellationToken);
    }

    private static async Task SendJsonAsync(ClientWebSocket socket, JsonObject payload, CancellationToken cancellationToken)
    {
        byte[] bytes = Encoding.UTF8.GetBytes(payload.ToJsonString(JsonOptions));
        await socket.SendAsync(bytes, WebSocketMessageType.Text, true, cancellationToken);
    }

    private static async Task<JsonObject> ReceiveResponseAsync(
        ClientWebSocket socket,
        string id,
        CancellationToken cancellationToken)
    {
        while (socket.State == WebSocketState.Open)
        {
            JsonObject message = await ReceiveJsonAsync(socket, cancellationToken);
            if (ReadString(message, "id") != id)
            {
                continue;
            }

            if (message["error"] is JsonObject error)
            {
                throw new InvalidOperationException(ReadString(error, "message") ?? "Codex app-server returned an error.");
            }

            return message;
        }

        throw new IOException("Codex app-server closed the connection.");
    }

    private static async Task<JsonObject> ReceiveJsonAsync(ClientWebSocket socket, CancellationToken cancellationToken)
    {
        byte[] buffer = new byte[64 * 1024];
        using MemoryStream stream = new();
        WebSocketReceiveResult result;
        do
        {
            result = await socket.ReceiveAsync(buffer, cancellationToken);
            if (result.MessageType == WebSocketMessageType.Close)
            {
                throw new IOException("Codex app-server closed the connection.");
            }
            stream.Write(buffer, 0, result.Count);
        } while (!result.EndOfMessage);

        string text = Encoding.UTF8.GetString(stream.ToArray());
        return JsonNode.Parse(text)?.AsObject()
            ?? throw new JsonException("Codex app-server returned invalid JSON.");
    }

    private static AgentThread ParseThread(JsonObject json)
    {
        string id = ReadString(json, "id", "threadId", "thread_id") ?? "";
        string cwd = ReadString(json, "cwd", "current_working_directory", "workingDirectory") ?? "";
        string preview = ReadString(json, "preview", "lastMessage", "last_message") ?? "";
        string name = ReadString(json, "name", "title") ?? Shorten(preview, 72);
        string project = ProjectName(cwd);
        string status = ReadStatus(json["status"]);
        DateTimeOffset createdAt = ReadUnixDate(json, "createdAt", "created_at") ?? DateTimeOffset.Now;
        DateTimeOffset updatedAt = ReadUnixDate(json, "updatedAt", "updated_at") ?? createdAt;
        IReadOnlyList<ConversationLine> conversation = ReadConversation(json);

        return new AgentThread(
            id,
            string.IsNullOrWhiteSpace(name) ? id : name,
            preview,
            cwd,
            project,
            status,
            createdAt,
            updatedAt,
            conversation);
    }

    private static IReadOnlyList<ConversationLine> ReadConversation(JsonObject thread)
    {
        List<ConversationLine> lines = [];
        if (thread["turns"] is not JsonArray turns)
        {
            return lines;
        }

        foreach (JsonNode? turnNode in turns)
        {
            if (turnNode is not JsonObject turn)
            {
                continue;
            }

            DateTimeOffset? timestamp = ReadUnixDate(turn, "startedAt", "started_at");
            if (turn["items"] is not JsonArray items)
            {
                continue;
            }

            foreach (JsonNode? itemNode in items)
            {
                if (itemNode is JsonObject item && TryReadConversationLine(item, timestamp) is { } line)
                {
                    lines.Add(line);
                }
            }
        }

        return lines;
    }

    private static ConversationLine? TryReadConversationLine(JsonObject item, DateTimeOffset? timestamp)
    {
        string type = ReadString(item, "type") ?? "";
        return type switch
        {
            "userMessage" => new ConversationLine("user", ReadUserInput(item["content"] as JsonArray), timestamp),
            "agentMessage" => new ConversationLine("assistant", ReadString(item, "text") ?? "", timestamp),
            "reasoning" => new ConversationLine("reasoning", ReadStringArray(item["summary"] as JsonArray), timestamp),
            "plan" => new ConversationLine("plan", ReadString(item, "text") ?? "", timestamp),
            "commandExecution" => new ConversationLine(
                "tool",
                $"{ReadString(item, "command") ?? "command"}{Environment.NewLine}{ReadString(item, "aggregatedOutput") ?? ""}".Trim(),
                timestamp),
            "fileChange" => new ConversationLine("tool", "File change", timestamp),
            "mcpToolCall" => new ConversationLine("tool", ReadString(item, "tool") ?? "MCP tool", timestamp),
            "dynamicToolCall" => new ConversationLine("tool", ReadString(item, "tool") ?? "Tool", timestamp),
            "webSearch" => new ConversationLine("tool", ReadString(item, "query") ?? "Web search", timestamp),
            "imageView" => new ConversationLine("image", ReadString(item, "path") ?? "", timestamp),
            "imageGeneration" => new ConversationLine("image", ReadString(item, "savedPath", "result") ?? "", timestamp),
            _ => null
        };
    }

    private static string ReadUserInput(JsonArray? content)
    {
        if (content is null)
        {
            return "";
        }

        List<string> parts = [];
        foreach (JsonNode? node in content)
        {
            if (node is not JsonObject item)
            {
                continue;
            }

            string? text = ReadString(item, "text", "path", "url", "name");
            if (!string.IsNullOrWhiteSpace(text))
            {
                parts.Add(text);
            }
        }

        return string.Join(Environment.NewLine, parts);
    }

    private static JsonArray ReadArray(JsonObject json, params string[] keys)
    {
        foreach (string key in keys)
        {
            if (json[key] is JsonArray array)
            {
                return array;
            }
        }

        return [];
    }

    private static string? ReadString(JsonObject json, params string[] keys)
    {
        foreach (string key in keys)
        {
            if (json[key] is JsonValue value && value.TryGetValue<string>(out string? text))
            {
                return text;
            }
        }

        return null;
    }

    private static DateTimeOffset? ReadUnixDate(JsonObject json, params string[] keys)
    {
        foreach (string key in keys)
        {
            if (json[key] is not JsonValue value)
            {
                continue;
            }
            if (value.TryGetValue<double>(out double seconds))
            {
                return DateTimeOffset.FromUnixTimeMilliseconds((long)(seconds > 10_000_000_000 ? seconds : seconds * 1000));
            }
            if (value.TryGetValue<string>(out string? text) && DateTimeOffset.TryParse(text, out DateTimeOffset date))
            {
                return date;
            }
        }

        return null;
    }

    private static string ReadStatus(JsonNode? node)
    {
        if (node is JsonValue value && value.TryGetValue<string>(out string? text))
        {
            return text ?? "";
        }
        if (node is JsonObject obj)
        {
            return ReadString(obj, "type") ?? "";
        }

        return "";
    }

    private static string ReadStringArray(JsonArray? array)
    {
        if (array is null)
        {
            return "";
        }

        return string.Join(Environment.NewLine, array
            .OfType<JsonValue>()
            .Select(value => value.TryGetValue<string>(out string? text) ? text : null)
            .Where(text => !string.IsNullOrWhiteSpace(text)));
    }

    private static string ProjectName(string cwd)
    {
        if (string.IsNullOrWhiteSpace(cwd))
        {
            return "-";
        }

        return Path.GetFileName(cwd.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar));
    }

    private static string Shorten(string text, int maxLength)
    {
        text = text.ReplaceLineEndings(" ").Trim();
        return text.Length <= maxLength ? text : text[..Math.Max(0, maxLength - 3)] + "...";
    }
}

internal static class CodexAppServerLauncher
{
    public static async Task<bool> IsListeningAsync(Uri endpoint, CancellationToken cancellationToken)
    {
        using TcpClient client = new();
        try
        {
            await client.ConnectAsync(endpoint.Host, endpoint.Port, cancellationToken);
            return true;
        }
        catch
        {
            return false;
        }
    }

    public static Process StartLocalServer(string endpoint)
    {
        string codex = FindCodexExecutable()
            ?? throw new FileNotFoundException("Could not find codex.exe under the local Codex installation.");

        ProcessStartInfo info = new()
        {
            FileName = codex,
            Arguments = $"app-server --listen {endpoint}",
            UseShellExecute = false,
            CreateNoWindow = true
        };
        return Process.Start(info)
            ?? throw new InvalidOperationException("Could not start codex app-server.");
    }

    private static string? FindCodexExecutable()
    {
        string local = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "OpenAI",
            "Codex",
            "bin");

        if (Directory.Exists(local))
        {
            string? bundled = Directory
                .EnumerateFiles(local, "codex.exe", SearchOption.AllDirectories)
                .OrderByDescending(File.GetLastWriteTimeUtc)
                .FirstOrDefault();
            if (bundled is not null)
            {
                return bundled;
            }
        }

        string? path = Environment.GetEnvironmentVariable("PATH");
        if (path is null)
        {
            return null;
        }

        foreach (string directory in path.Split(Path.PathSeparator))
        {
            string candidate = Path.Combine(directory.Trim(), "codex.exe");
            if (File.Exists(candidate))
            {
                return candidate;
            }
        }

        return null;
    }
}
