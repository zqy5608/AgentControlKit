using System.ComponentModel;
using System.Diagnostics;

namespace AgentControlWinGui;

internal sealed class MainForm : Form
{
    private readonly TextBox _endpointBox = new();
    private readonly TextBox _tokenBox = new();
    private readonly Button _startServerButton = new();
    private readonly Button _refreshButton = new();
    private readonly Button _loadButton = new();
    private readonly Button _sendButton = new();
    private readonly Button _startTaskButton = new();
    private readonly Button _browseCwdButton = new();
    private readonly DataGridView _sessionsGrid = new();
    private readonly TextBox _detailsBox = new();
    private readonly TextBox _conversationBox = new();
    private readonly TextBox _messageBox = new();
    private readonly TextBox _cwdBox = new();
    private readonly TextBox _promptBox = new();
    private readonly TextBox _modelBox = new();
    private readonly CheckBox _fullAutoBox = new();
    private readonly StatusStrip _statusStrip = new();
    private readonly ToolStripStatusLabel _statusLabel = new();
    private readonly BindingList<SessionRow> _rows = [];

    private IReadOnlyList<AgentThread> _threads = [];
    private AgentThread? _selectedThread;
    private Process? _serverProcess;

    public MainForm()
    {
        Text = "AgentControl Windows";
        MinimumSize = new Size(1080, 720);
        Size = new Size(1320, 860);
        StartPosition = FormStartPosition.CenterScreen;

        BuildLayout();
        WireEvents();
    }

    protected override async void OnShown(EventArgs e)
    {
        base.OnShown(e);
        await RefreshAsync();
    }

    private void BuildLayout()
    {
        Font = new Font("Segoe UI", 9F);

        _endpointBox.Text = "ws://127.0.0.1:1455";
        _tokenBox.UseSystemPasswordChar = true;
        _modelBox.Text = "gpt-5.5";
        _cwdBox.Text = Environment.CurrentDirectory;
        _fullAutoBox.Text = "Full auto";
        _fullAutoBox.Checked = true;
        _fullAutoBox.AutoSize = true;

        _startServerButton.Text = "Start Server";
        _refreshButton.Text = "Refresh";
        _loadButton.Text = "Open";
        _sendButton.Text = "Send";
        _startTaskButton.Text = "Start";
        _browseCwdButton.Text = "...";
        _browseCwdButton.Width = 36;

        TableLayoutPanel root = new()
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 3,
            Padding = new Padding(10)
        };
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 42));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 168));

        root.Controls.Add(BuildTopBar(), 0, 0);
        root.Controls.Add(BuildMainArea(), 0, 1);
        root.Controls.Add(BuildActionArea(), 0, 2);

        _statusStrip.Items.Add(_statusLabel);
        _statusLabel.Text = "Ready";

        Controls.Add(root);
        Controls.Add(_statusStrip);
    }

    private Control BuildTopBar()
    {
        TableLayoutPanel bar = new()
        {
            Dock = DockStyle.Fill,
            ColumnCount = 7,
            RowCount = 1
        };
        bar.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 62));
        bar.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 64));
        bar.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 46));
        bar.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 36));
        bar.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 112));
        bar.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 88));
        bar.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 76));

        bar.Controls.Add(MakeLabel("Endpoint"), 0, 0);
        bar.Controls.Add(_endpointBox, 1, 0);
        bar.Controls.Add(MakeLabel("Token"), 2, 0);
        bar.Controls.Add(_tokenBox, 3, 0);
        bar.Controls.Add(_startServerButton, 4, 0);
        bar.Controls.Add(_refreshButton, 5, 0);
        bar.Controls.Add(_loadButton, 6, 0);

        return bar;
    }

    private Control BuildMainArea()
    {
        SplitContainer split = new()
        {
            Dock = DockStyle.Fill,
            SplitterDistance = 470,
            FixedPanel = FixedPanel.None
        };

        _sessionsGrid.Dock = DockStyle.Fill;
        _sessionsGrid.AutoGenerateColumns = false;
        _sessionsGrid.AllowUserToAddRows = false;
        _sessionsGrid.AllowUserToDeleteRows = false;
        _sessionsGrid.AllowUserToResizeRows = false;
        _sessionsGrid.ReadOnly = true;
        _sessionsGrid.MultiSelect = false;
        _sessionsGrid.RowHeadersVisible = false;
        _sessionsGrid.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
        _sessionsGrid.BackgroundColor = SystemColors.Window;
        _sessionsGrid.DataSource = _rows;
        AddColumn("Name", nameof(SessionRow.Name), 170);
        AddColumn("Project", nameof(SessionRow.Project), 110);
        AddColumn("Status", nameof(SessionRow.Status), 92);
        AddColumn("Updated", nameof(SessionRow.Updated), 120);

        _detailsBox.Dock = DockStyle.Top;
        _detailsBox.Height = 118;
        _detailsBox.ReadOnly = true;
        _detailsBox.Multiline = true;
        _detailsBox.ScrollBars = ScrollBars.Vertical;

        _conversationBox.Dock = DockStyle.Fill;
        _conversationBox.ReadOnly = true;
        _conversationBox.Multiline = true;
        _conversationBox.ScrollBars = ScrollBars.Both;
        _conversationBox.WordWrap = true;
        _conversationBox.Font = new Font("Consolas", 9F);

        Panel detailPanel = new() { Dock = DockStyle.Fill };
        detailPanel.Controls.Add(_conversationBox);
        detailPanel.Controls.Add(_detailsBox);

        split.Panel1.Controls.Add(_sessionsGrid);
        split.Panel2.Controls.Add(detailPanel);
        return split;
    }

    private Control BuildActionArea()
    {
        SplitContainer split = new()
        {
            Dock = DockStyle.Fill,
            SplitterDistance = 520,
            FixedPanel = FixedPanel.Panel1
        };

        GroupBox sendGroup = new() { Text = "Send", Dock = DockStyle.Fill };
        TableLayoutPanel sendLayout = new()
        {
            Dock = DockStyle.Fill,
            ColumnCount = 2,
            RowCount = 1,
            Padding = new Padding(8)
        };
        sendLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        sendLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 78));
        _messageBox.Multiline = true;
        _messageBox.ScrollBars = ScrollBars.Vertical;
        _messageBox.Dock = DockStyle.Fill;
        sendLayout.Controls.Add(_messageBox, 0, 0);
        sendLayout.Controls.Add(_sendButton, 1, 0);
        sendGroup.Controls.Add(sendLayout);

        GroupBox startGroup = new() { Text = "New Task", Dock = DockStyle.Fill };
        TableLayoutPanel startLayout = new()
        {
            Dock = DockStyle.Fill,
            ColumnCount = 5,
            RowCount = 3,
            Padding = new Padding(8)
        };
        startLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 48));
        startLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        startLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 42));
        startLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 96));
        startLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 72));
        startLayout.RowStyles.Add(new RowStyle(SizeType.Absolute, 32));
        startLayout.RowStyles.Add(new RowStyle(SizeType.Absolute, 32));
        startLayout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));

        _promptBox.Multiline = true;
        _promptBox.ScrollBars = ScrollBars.Vertical;
        _promptBox.Dock = DockStyle.Fill;
        startLayout.Controls.Add(MakeLabel("CWD"), 0, 0);
        startLayout.Controls.Add(_cwdBox, 1, 0);
        startLayout.Controls.Add(_browseCwdButton, 2, 0);
        startLayout.Controls.Add(_fullAutoBox, 3, 0);
        startLayout.Controls.Add(_startTaskButton, 4, 0);
        startLayout.Controls.Add(MakeLabel("Model"), 0, 1);
        startLayout.Controls.Add(_modelBox, 1, 1);
        startLayout.SetColumnSpan(_modelBox, 4);
        startLayout.Controls.Add(MakeLabel("Prompt"), 0, 2);
        startLayout.Controls.Add(_promptBox, 1, 2);
        startLayout.SetColumnSpan(_promptBox, 4);
        startGroup.Controls.Add(startLayout);

        split.Panel1.Controls.Add(sendGroup);
        split.Panel2.Controls.Add(startGroup);
        return split;
    }

    private void AddColumn(string header, string property, int width)
    {
        _sessionsGrid.Columns.Add(new DataGridViewTextBoxColumn
        {
            HeaderText = header,
            DataPropertyName = property,
            Width = width,
            AutoSizeMode = DataGridViewAutoSizeColumnMode.None
        });
    }

    private static Label MakeLabel(string text) => new()
    {
        Text = text,
        TextAlign = ContentAlignment.MiddleLeft,
        Dock = DockStyle.Fill,
        AutoSize = false
    };

    private void WireEvents()
    {
        _refreshButton.Click += async (_, _) => await RefreshAsync();
        _loadButton.Click += async (_, _) => await LoadSelectedThreadAsync();
        _sendButton.Click += async (_, _) => await SendMessageAsync();
        _startTaskButton.Click += async (_, _) => await StartTaskAsync();
        _startServerButton.Click += async (_, _) => await StartServerAsync();
        _browseCwdButton.Click += (_, _) => BrowseCwd();
        _sessionsGrid.SelectionChanged += (_, _) => RenderSelectedSummary();
        _sessionsGrid.CellDoubleClick += async (_, _) => await LoadSelectedThreadAsync();
    }

    private CodexAppServerClient CreateClient()
    {
        return new CodexAppServerClient(_endpointBox.Text.Trim(), _tokenBox.Text);
    }

    private async Task RefreshAsync()
    {
        await RunUiAsync("Refreshing", async token =>
        {
            CodexAppServerClient client = CreateClient();
            await client.CheckAsync(token);
            _threads = await client.ListThreadsAsync(25, token);
            _rows.Clear();
            foreach (AgentThread thread in _threads)
            {
                _rows.Add(SessionRow.From(thread));
            }

            if (_rows.Count > 0)
            {
                _sessionsGrid.Rows[0].Selected = true;
            }
            RenderSelectedSummary();
            SetStatus($"Loaded {_rows.Count} sessions.");
        });
    }

    private async Task LoadSelectedThreadAsync()
    {
        AgentThread? selected = SelectedThread();
        if (selected is null)
        {
            SetStatus("No session selected.");
            return;
        }

        await RunUiAsync("Opening", async token =>
        {
            AgentThread? full = await CreateClient().ReadThreadAsync(selected.Id, token);
            if (full is null)
            {
                SetStatus("Session not found.");
                return;
            }

            _selectedThread = full;
            ReplaceThread(full);
            RenderThread(full);
            SetStatus($"Opened {ShortId(full.Id)}.");
        });
    }

    private async Task SendMessageAsync()
    {
        AgentThread? selected = _selectedThread ?? SelectedThread();
        string message = _messageBox.Text.Trim();
        if (selected is null)
        {
            SetStatus("No session selected.");
            return;
        }
        if (string.IsNullOrWhiteSpace(message))
        {
            SetStatus("Message is empty.");
            return;
        }

        await RunUiAsync("Sending", async token =>
        {
            await CreateClient().SendMessageAsync(selected.Id, selected.Cwd, message, _fullAutoBox.Checked, token);
            _messageBox.Clear();
            SetStatus($"Sent to {ShortId(selected.Id)}.");
            await LoadSelectedThreadAsync();
        });
    }

    private async Task StartTaskAsync()
    {
        string cwd = _cwdBox.Text.Trim();
        string prompt = _promptBox.Text.Trim();
        if (string.IsNullOrWhiteSpace(cwd) || !Directory.Exists(cwd))
        {
            SetStatus("CWD does not exist.");
            return;
        }
        if (string.IsNullOrWhiteSpace(prompt))
        {
            SetStatus("Prompt is empty.");
            return;
        }

        await RunUiAsync("Starting", async token =>
        {
            AgentThread thread = await CreateClient().StartThreadAsync(
                cwd,
                prompt,
                _modelBox.Text,
                _fullAutoBox.Checked,
                token);
            _promptBox.Clear();
            await RefreshAsync();
            SelectThread(thread.Id);
            SetStatus($"Started {ShortId(thread.Id)}.");
        });
    }

    private async Task StartServerAsync()
    {
        await RunUiAsync("Starting server", async token =>
        {
            Uri endpoint = new(_endpointBox.Text.Trim());
            if (await CodexAppServerLauncher.IsListeningAsync(endpoint, token))
            {
                SetStatus("Server is already listening.");
                return;
            }

            _serverProcess = CodexAppServerLauncher.StartLocalServer(_endpointBox.Text.Trim());
            await Task.Delay(1800, token);
            bool ready = await CodexAppServerLauncher.IsListeningAsync(endpoint, token);
            SetStatus(ready ? "Server started." : "Server process launched.");
        });
    }

    private async Task RunUiAsync(string action, Func<CancellationToken, Task> work)
    {
        SetBusy(true);
        SetStatus($"{action}...");
        using CancellationTokenSource cts = new(TimeSpan.FromSeconds(45));
        try
        {
            await work(cts.Token);
        }
        catch (OperationCanceledException)
        {
            SetStatus($"{action} timed out.");
        }
        catch (Exception ex)
        {
            SetStatus(ex.Message);
            MessageBox.Show(this, ex.Message, "AgentControl Windows", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        finally
        {
            SetBusy(false);
        }
    }

    private void SetBusy(bool busy)
    {
        Cursor = busy ? Cursors.WaitCursor : Cursors.Default;
        _refreshButton.Enabled = !busy;
        _loadButton.Enabled = !busy;
        _sendButton.Enabled = !busy;
        _startTaskButton.Enabled = !busy;
        _startServerButton.Enabled = !busy;
    }

    private void RenderSelectedSummary()
    {
        AgentThread? thread = SelectedThread();
        _selectedThread = thread;
        if (thread is null)
        {
            _detailsBox.Clear();
            _conversationBox.Clear();
            return;
        }

        RenderThread(thread);
    }

    private void RenderThread(AgentThread thread)
    {
        _detailsBox.Text = string.Join(Environment.NewLine, new[]
        {
            $"ID: {thread.Id}",
            $"Project: {thread.Project}",
            $"CWD: {thread.Cwd}",
            $"Status: {thread.Status}",
            $"Updated: {thread.UpdatedAt.LocalDateTime:G}",
            $"Preview: {thread.Preview.ReplaceLineEndings(" ")}"
        });

        _conversationBox.Text = FormatConversation(thread);
    }

    private AgentThread? SelectedThread()
    {
        if (_sessionsGrid.CurrentRow?.DataBoundItem is not SessionRow row)
        {
            return null;
        }

        return _threads.FirstOrDefault(thread => thread.Id == row.Id);
    }

    private void ReplaceThread(AgentThread updated)
    {
        _threads = _threads.Select(thread => thread.Id == updated.Id ? updated : thread).ToList();
        for (int index = 0; index < _rows.Count; index++)
        {
            if (_rows[index].Id == updated.Id)
            {
                _rows[index] = SessionRow.From(updated);
                break;
            }
        }
    }

    private void SelectThread(string id)
    {
        foreach (DataGridViewRow row in _sessionsGrid.Rows)
        {
            if (row.DataBoundItem is SessionRow session && session.Id == id)
            {
                row.Selected = true;
                _sessionsGrid.CurrentCell = row.Cells[0];
                break;
            }
        }
    }

    private void BrowseCwd()
    {
        using FolderBrowserDialog dialog = new()
        {
            SelectedPath = Directory.Exists(_cwdBox.Text) ? _cwdBox.Text : Environment.CurrentDirectory,
            ShowNewFolderButton = false
        };
        if (dialog.ShowDialog(this) == DialogResult.OK)
        {
            _cwdBox.Text = dialog.SelectedPath;
        }
    }

    private void SetStatus(string text)
    {
        _statusLabel.Text = text;
    }

    private static string FormatConversation(AgentThread thread)
    {
        if (thread.Conversation.Count == 0)
        {
            return thread.Preview;
        }

        return string.Join(
            Environment.NewLine + Environment.NewLine,
            thread.Conversation
                .Where(line => !string.IsNullOrWhiteSpace(line.Text))
                .Select(line =>
                {
                    string stamp = line.Timestamp is null ? "" : $" {line.Timestamp.Value.LocalDateTime:g}";
                    return $"[{line.Kind}{stamp}]{Environment.NewLine}{line.Text.Trim()}";
                }));
    }

    private static string ShortId(string id)
    {
        return id.Length <= 8 ? id : id[..8];
    }

    private sealed class SessionRow
    {
        public required string Id { get; init; }
        public required string Name { get; init; }
        public required string Project { get; init; }
        public required string Status { get; init; }
        public required string Updated { get; init; }

        public static SessionRow From(AgentThread thread)
        {
            return new SessionRow
            {
                Id = thread.Id,
                Name = thread.Name,
                Project = thread.Project,
                Status = thread.Status,
                Updated = thread.UpdatedAt.LocalDateTime.ToString("g")
            };
        }
    }
}
