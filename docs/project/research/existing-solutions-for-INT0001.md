# Existing solutions for INT0001

Research date: 2026-12-29. Measured against [INT0001: Efficient switching between Neovim and Claude Code](../intents/draft/INT0001-switching-between-neovim-and-claude-code.md).

This is input for a planning session, not a decision. The findings come from reading source code and official documentation. No project was installed or run, so "yes" means "the code or docs provide it", not "tested".

## Recommendation

**Combine: build a small MCP server with a fixed set of tools in this repository, and run it beside [coder/claudecode.nvim][ccn] instead of rebuilding that plugin's diff review.**

- **Leave to claudecode.nvim**: accepting or rejecting proposed edits in Neovim, and attaching the selection to each prompt. It already does both with Claude Code in a separate terminal.
- **Build here**: everything Claude reads from or shows in Neovim on request, instance matching, the private-file filter, and hooks that protect unsaved work and report changed files.
- **Decide separately**: how a question gets from Neovim into the running session. Every route has a cost ([question 2](#2-can-neovim-push-a-question-into-a-running-session)).

Why not something simpler:

- **Adopting one project fails on the constraints.** No candidate combines broad coverage with "limited access" and "private buffers". The broadest one, nvim-pilot, exposes arbitrary Lua. None reliably withholds files such as `.env`.
- **claudecode.nvim alone cannot do the "Claude Code to Neovim" half.** Claude Code hides every IDE tool from the model except diagnostics (and code execution in VS Code) ([docs][cc-jetbrains]), so adding tools to that plugin would not help.
- **Extending a Neovim MCP server means removing its core feature.** nvim-pilot and linw1995/nvim-mcp are the natural Rust bases, but `exec_lua` is a central tool in both.

Main trade-offs:

| Cost | Detail |
| --- | --- |
| Two components | Two plugins and two connections to set up. Both must pick the same Neovim instance. |
| Undocumented protocol | Anthropic documents the IDE connection for VS Code and JetBrains only. claudecode.nvim reverse-engineered it, so a Claude Code update can break it. |
| More to build | Extending nvim-pilot would give a faster start, at the price of a very large codebase and a security model that conflicts with the intent. |
| Two privacy filters | `Read` deny rules cover the selection sent by claudecode.nvim. They don't cover what our own MCP server returns, so it needs its own filter. |

If maintaining a server is not wanted, the closest thing to adopt is nvim-pilot with a Claude Code deny rule for `exec_lua`. The private-buffer constraint would then stay unmet.

## Coverage matrix

- **yes**: provided. **partial**: provided with a gap, explained in the solution's section. **no**: not found.
- **exec**: only possible through a tool that runs arbitrary commands, which the intent forbids. Counts as not met.
- **unv.**: not verified.

Claude Code is assumed to run in its own terminal, outside Neovim.

| Intent bullet | claudecode .nvim | nvim-pilot | linw1995 nvim-mcp | paulburgess nvim-mcp | mcphub bridge | aleh-op nvim-mcp | bigcodegen | docent | sidekick (tmux) | claude-ide |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **Neovim to Claude Code** | | | | | | | | | | |
| Buffer and cursor for "here" | partial | yes | yes | yes | yes | yes | yes | yes | partial | no |
| Selection, last selection, enclosing function | partial | partial | exec | partial | partial | no | partial | partial | partial | no |
| Open splits as context | no | partial | exec | yes | partial | no | partial | no | no | no |
| Diagnostic at the cursor | partial | partial | yes | yes | yes | yes | exec | no | partial | no |
| Sees unsaved text, never overwrites it | partial | partial | partial | partial | partial | partial | partial | no | no | no |
| Jump and edit history | no | exec | exec | exec | no | partial | partial | no | no | no |
| Read the quickfix list | no | yes | exec | exec | yes | yes | exec | no | partial | no |
| Neovim's messages | no | yes | exec | exec | no | no | exec | no | no | no |
| Keymaps, options, plugins | no | yes | exec | exec | no | partial | exec | no | no | no |
| Read and set marks | no | exec | exec | partial | partial | partial | yes | no | no | no |
| Send a question from Neovim | partial | no | no | no | no | no | no | no | yes | no |
| **Claude Code to Neovim** | | | | | | | | | | |
| Open file, navigate, open folds | no | partial | partial | exec | partial | partial | partial | partial | no | no |
| Set up splits and tabs | no | partial | exec | exec | no | yes | yes | no | no | no |
| Fill the quickfix list | no | yes | exec | exec | yes | partial | partial | no | no | no |
| "Show me what you changed" | partial | partial | exec | exec | partial | no | exec | no | no | partial |
| Highlights and guided tour | no | partial | exec | yes | no | no | exec | yes | no | no |
| Inline review comments | no | partial | exec | yes | no | no | exec | partial | no | no |
| Get back to where I was | no | exec | exec | exec | no | partial | partial | partial | no | no |
| Clean buffers update by themselves | partial | yes | no | no | partial | no | no | no | yes | yes |
| Shows changed files, jump to changes | no | partial | no | no | no | no | no | no | no | yes |
| Open a `:help` page | no | exec | exec | exec | no | no | exec | no | no | no |
| **Connection** | | | | | | | | | | |
| Finds the project's instance | partial | partial | partial | partial | no | no | no | partial | partial | yes |
| Nothing to connect by hand | partial | yes | yes | partial | no | no | no | yes | partial | yes |
| **Constraints** | | | | | | | | | | |
| No disruption | partial | partial | no | no | no | no | no | no | yes | unv. |
| Limited access | yes | no | no | no | yes | no | no | yes | yes | yes |
| Private buffers never sent | partial | no | no | no | no | partial | no | no | partial | yes |

Two cells need context:

- claude-ide meets "private buffers" because it sends Claude no editor context at all.
- Recent Neovim documentation has `autoread` on by default and driven by file watchers, so clean buffers may update without any plugin ([options][nv-options]). Which release introduced that was not checked.

## Solutions

### coder/claudecode.nvim

[Repository][ccn] · Lua · MIT · v0.4.0 (2026-11-09), last commit 2026-12-14 · Neovim 0.8+

**Connection.** Neovim runs a WebSocket server on localhost and writes a lock file with its workspace folders (current directory plus LSP folders) ([lockfile.lua][ccn-lock]). Claude Code connects to it. With Claude in another terminal, set `terminal.provider = "none"` and start `claude --ide` or type `/ide` ([README][ccn]).

**Covers.**

- Claude Code attaches the selected text and the active file's path to each prompt ([docs][cc-vscs]). The cursor position is not part of that.
- Claude can query diagnostics.
- Proposed edits open as a Neovim diff. `:w` accepts, `:q` rejects, and the proposal can be edited first.
- `:ClaudeCodeSend` puts a file and line reference in Claude's prompt.

**Gaps.**

- It advertises tools for opening files and more, but Claude never sees them ([docs][cc-jetbrains], confirmed by the maintainer in [issue 182][ccn-182]).
- `:ClaudeCodeSendText` submits text only when Claude runs inside Neovim or in a supported terminal pane. The README says the `external` and `none` providers "have no handle on Claude".
- It refuses to open a diff when the file has unsaved changes ([diff.lua][ccn-diff]).

**Constraints.**

- No command or Lua tool.
- The diff opens a view and takes focus, although it can go in a new tab.
- The plugin does not filter selections ([selection.lua][ccn-sel]). Claude Code's `Read` deny rules block selection text and the open-file notice for matching files, including `.env` ([docs][cc-vscs]).

**Building on it.** It has a documented description of the protocol ([PROTOCOL.md][ccn-proto]) and works beside a separate MCP server.

**Related projects.**

- [ThorstenRhau/brygga.nvim][brygga] (BSD-3, Neovim 0.12+, last commit 2026-12-10) is a much smaller implementation of the same protocol. It is the fallback if claudecode.nvim proves too heavy.
- [odiumuniverse/claudecode.nvim][odi] (MIT, last commit 2026-12-28) is a fork that adds review through hooks. The hooks are attached to sessions started from Neovim ([hooks/init.lua][odi-hooks]), so they don't reach an external one.
- [terkelg/nvim-context][terkelg] (Go, last commit 2026-04-01) combines the IDE connection with a one-tool MCP server for active context.

### pittcat/nvim-pilot

[Repository][pilot] · Rust and Lua · Apache-2.0 · last commit 2026-12-28, preparing 0.8.0-rc.1 · Neovim 0.11.3+

The closest match by features. It derives from linw1995/nvim-mcp and became its own repository on 2026-12-22.

**Connection.** Claude Code starts the server, which connects to Neovim's RPC socket. `--connect auto` verifies each candidate's working directory and connects to **all** instances of the project ([core.rs][pilot-core]). Tools take a `connection_id`, so Claude has to choose when there are several.

**Covers** ([tools.md][pilot-tools]).

- Cursor, active selection and enclosing Tree-sitter scopes in one call, plus unsaved text.
- Quickfix reading and publishing, without opening a window.
- Messages, keymaps, options and plugins.
- An optional hook that reloads clean buffers after Claude's edits, leaves modified ones alone, and can mark the changes ([setup.md][pilot-setup]).

**Gaps.**

- The last selection is deliberately ignored, and `get_context` gives diagnostic counts only.
- Review marks show a short severity label at the line. The message itself is in the quickfix list ([review.lua][pilot-review]).
- `navigate` contains no fold handling ([navigate.lua][pilot-nav]).
- No dedicated tool for marks, jump history or help pages.

**Constraints.**

- `exec_lua` runs arbitrary Lua. The only built-in restriction, `--tool-group diagnostics`, also removes navigation, context and quickfix ([core.rs][pilot-core]). A Claude Code deny rule for the tool can block it from the client side ([docs][cc-perm]).
- `show` mode keeps the focus, but may reuse any unmodified file window, including the one the user is in ([navigate.lua][pilot-nav]). The default `switch` mode always replaces the current window's buffer.
- No filter for private files was found.

**Building on it.** Technically suitable, but it also contains sandboxes, a debugger, theme tools and a project generator.

### linw1995/nvim-mcp

[Repository][linw] · Rust and Lua · last commit 2026-12-05, last changelog release v0.7.2 (2025-12-03)

**Licence.** `Cargo.toml` says MIT while the `LICENSE` file is Apache-2.0. Clarify this before copying code.

**Connection.** A Lua plugin opens a socket named after a hash of the Git root, so the server can find it without a registry. `--connect auto` connects to every socket of that project ([discovery.rs][linw-disc], [core.rs][linw-core]).

**Covers.** Navigation, live buffer text, diagnostics and many LSP tools. Users can define their own tools in Lua.

**Constraints.** It exposes `exec_lua`, and no switch to disable it was found ([tools.rs][linw-tools]). Navigation replaces the buffer in the current window. No private-file filter was found.

### paulburgess1357/nvim-mcp

[Repository][pb] · Python · MIT · last commit 2026-10-01 · Linux only, Neovim 0.11+

**Connection.** Needs no Neovim plugin. It scans the usual directories for Neovim sockets and probes each ([discovery.py][pb-disc]). With one instance it connects. With several it returns the list and asks for a choice, without matching the project ([manager.py][pb-mgr]).

**Covers.** The best picture of visible windows, including folds, marks and selections. It has highlights and virtual text above, below or beside a line, which is a complete form of inline comments ([server.py][pb-server]).

**Constraints.** `send_command` and `send_keys` run anything, and the README says so openly: "Anything you can do in Neovim, the agent can too."

### ravitemer/mcphub.nvim

[Repository][hub] · Lua · MIT · 7.2.3 (2026-12-19), last commit 2026-12-23

**It does expose Neovim itself as an MCP server.** Version 7.2.0 added a per-Neovim bridge, documented for `claude` in a separate terminal or tmux pane ([acp.md][hub-acp]).

**Connection.** Claude Code starts a small relay that connects to a private socket in Neovim. The socket name contains the process ID and a random part ([bridge/init.lua][hub-bridge]), and the relay takes that path as its argument ([stdio_relay.lua][hub-relay]). The generated configuration therefore only fits one running Neovim process. This fails both connection bullets for a standalone Claude Code.

**Covers.** Editor state, last selection, unsaved text, diagnostics, LSP queries, quickfix reading and filling, navigation, and an `edit_file` tool with hunk-by-hunk review ([editor.lua][hub-editor]). Claude Code's own Edit tool does not go through that review.

**Constraints.**

- The best tool restriction found. The default preset hides `execute_lua` and `execute_command`, and tools can be allowed or denied by pattern ([configuration.md][hub-conf]).
- Navigation moves the focus to another window ([buffer.lua][hub-buffer]).
- No private-file filter was found.

**Building on it.** Custom Lua tools can be added. It would be a serious base if its bridge gained project discovery, but it is a full MCP manager and would move the work from Rust to Lua.

### aleh-op/nvim-mcp

[Repository][aleh] · Lua · Apache-2.0 · last commit 2026-09-07 · self-described as exploratory

The only candidate with a concept for private buffers and with command execution off by default. Both have holes:

- **Private buffers.** Marking a buffer with `b:mcp_sensitive` redacts its content. It is opt-in per buffer. The documentation suggests the value `1`, but the check for buffer reads requires `true` ([util.lua][aleh-util], [mcp.txt][aleh-doc]). From reading the code, a buffer marked as documented would not be redacted there.
- **Commands.** `vim_command` needs an environment variable. However, `vim_register` can fill a register and `vim_macro` can play it as typed keys, which is another route to arbitrary commands ([register.lua][aleh-reg], [macro.lua][aleh-macro]).

It connects to one socket given by an environment variable, with no project discovery.

### bigcodegen/mcp-neovim-server

[Repository][big] · TypeScript · MIT · v0.5.5, last commit 2025-09-13

It connects to one fixed socket, `/tmp/nvim` by default, so Neovim must be started with `--listen`. It covers marks, registers, windows, tabs, folds and the jump list.

`vim_command` cannot be switched off. `ALLOW_SHELL_COMMANDS` only blocks commands that begin with `!` ([neovim.ts][big-nvim]), which leaves `:lua` available. It has not been updated for over a year.

### KarthikRaju391/docent.nvim

[Repository][docent] · Lua · MIT · last commit 2026-08-25

The best guided tour found: numbered stops with highlights and explanations, sub-tours, and tours that can be saved ([tour.lua][docent-tour]). It has no edit or command tool.

**Connection.** Each Neovim registers its directory and last focus time. The relay picks the most recently focused instance whose directory contains Claude's. If none matches, it falls back to an unrelated instance ([relay.lua][docent-relay]).

**Constraints.** Each stop moves the user's cursor and can replace the current buffer. It returns to earlier stops, not to where the user was before the tour.

### folke/sidekick.nvim

[Repository][side] · Lua · Apache-2.0 · 2.3.0 (2026-03-20), last commit 2026-12-21

It works in the other direction: Neovim sends to Claude. It finds running `claude` processes in tmux panes, prefers those in the same directory, pastes text into the pane and can press Enter ([tmux.lua][side-tmux]). That is a complete "send a question without switching shells", provided Claude runs in tmux or zellij.

Messages can include the position, selection, enclosing function or class, diagnostics and quickfix list ([context/init.lua][side-ctx]). Function and class need `nvim-treesitter-textobjects`. It also watches files and reloads clean buffers. Claude cannot query or control Neovim through it.

### HelpFreedom/claude-ide.nvim

[Repository][cide] · Lua · GPL-3.0 · last commit 2026-12-22

Built for Claude Code in a separate terminal. Hooks write events to a file in the project, and Neovim marks changed files in a tree, highlights new lines and shows removed ones ([README][cide-readme]). It catches changes made through Bash at the end of a turn.

It covers "Neovim tells me which files changed" better than anything else here, but nothing else. Its licence prevents copying code into a non-GPL project, though the design can be learned from.

### Terminal wrappers and ACP plugins

These start or own their Claude process, so they don't connect to a session already running in another shell.

- [greggh/claude-code.nvim][greggh] (MIT, last commit 2026-02-04) runs `claude` in a Neovim terminal and reloads changed files.
- [codecompanion.nvim][codec], [avante.nvim][avante] and [agentic.nvim][agentic] start the `claude-agent-acp` program ([codecompanion adapter][codec-cc], [avante config][avante-conf]). agentic.nvim can load the history of a terminal session, but as its own session.

They solve the problem by replacing the separate shell, which is not the setup the intent describes.

### Smaller MCP servers

- [ColtonKinstley/cc-mcp.nvim][ccmcp] (no licence file, last commit 2026-03-26) matters as evidence: it sends chat from Neovim into Claude Code through a channel ([server.ts][ccmcp-server]). It also reads keymaps, options and plugins. Its Lua and command tools ask for approval in Neovim.
- [beixiyo/vv-mcp.nvim][vv] (Rust, MIT, last commit 2026-12-25) has fixed LSP, editor-reading and rename tools, no arbitrary execution, and routes by file path or instance. It cannot show anything in Neovim.
- [pappasam/nvim-context-mcp][papp] (Rust, MIT, last commit 2026-05-20) is read-only by design, with visible windows, buffers and diagnostics. It connects to the most recently active instance, whatever its project.
- [arismoko/buddy.nvim][buddy] (Lua, MIT, last commit 2026-03-12) runs a server in Neovim with an arbitrary command tool.
- [kcaldas/vim-navigator][vnav] (Python, MIT, last commit 2026-04-06) does walkthroughs with highlights and notes, over one fixed socket and with an arbitrary command tool.
- [BartHageman/nvim-teach][teach] (Lua, no licence file, last commit 2026-05-29) does teaching bubbles and highlights, and has a tool that sends keys.
- [laktek/nvim-mcp-server][laktek] (JavaScript, last commit 2026-01-06) reads and updates buffers for instances in the current directory.

### Building blocks

**Neovim.**

- Neovim opens an RPC socket at startup ([api][nv-api]), so `--listen` is not required. Generated names contain the process ID ([vimfn][nv-vimfn]).
- That socket accepts `nvim_exec_lua`, so anything able to reach it can run code. The restriction to safe tools has to live in our server.
- `nvim --server <address> --remote` opens files from a shell, and `--remote-expr` evaluates expressions ([remote][nv-remote]). Either one, used directly by Claude, would bypass the limited-access constraint.
- `zv` opens folds at the cursor ([options][nv-options]), and `m'` adds a position to the jump list ([motion][nv-motion]). Together they give a simple design for "open folds" and "get back to where I was".

**Claude Code.**

- MCP servers receive `CLAUDE_PROJECT_DIR`, which supports project matching ([mcp][cc-mcp]).
- A `UserPromptSubmit` hook can add context to a prompt. A `PreToolUse` hook can deny an edit, which could protect files with unsaved changes. A `PostToolUse` hook can report changed files ([hooks][cc-hooks]).
- A plugin can bundle the MCP server and the hooks ([plugins][cc-plugins]).

## Answers

### 1. Which outcomes are already met, and by which solution?

**Met by at least one solution:**

| Outcome | Solution |
| --- | --- |
| Buffer and cursor | Most MCP servers |
| Open splits | paulburgess |
| Diagnostic at the cursor | linw1995, paulburgess, mcphub, aleh-op |
| Quickfix, read and fill | nvim-pilot, mcphub |
| Messages; keymaps, options, plugins | nvim-pilot |
| Marks | bigcodegen |
| Question from Neovim | sidekick, only with tmux or zellij |
| Splits and tabs | aleh-op, bigcodegen |
| Highlights and tour | docent, paulburgess |
| Inline comments | paulburgess |
| Clean buffers update | nvim-pilot, sidekick, claude-ide |
| Changed files | claude-ide |
| Project instance, no manual step | claude-ide by project files; docent and nvim-pilot closest among MCP servers |

**Met in full by none:**

- Selection, last selection and enclosing function together, on request from Claude.
- Never overwriting unsaved work. Several tools avoid reloading over it, but none was found that stops Claude Code from writing the file on disk.
- Jump and edit history. Two servers list jumps, and none reads the change list.
- Opening folds as part of navigation.
- "Show me what you changed" on request.
- Getting back to where I was.
- `:help` pages, except through arbitrary commands.
- Reliable exclusion of private buffers, among solutions that send context.

No solution meets the whole intent, and none meets most of it while respecting all three constraints.

### 2. Can Neovim push a question into a running session?

**Yes, but no route is both stable and free of setup.**

| Mechanism | How it works | Limits |
| --- | --- | --- |
| [Channel][cc-channels] | An MCP server sends a notification that arrives in the session. cc-mcp.nvim does this. | Research preview. Custom channels need `--dangerously-load-development-channels` and a confirmation at each start ([reference][cc-chref]). |
| Terminal multiplexer | Paste into the pane and press Enter, as sidekick does. | Claude must run in tmux or zellij. |
| [Mod][cc-mods] | Code in a Claude Code plugin calls `$.prompt.submit`, optionally as the user's own words. | Waits until the session is idle. Mods run unsandboxed. No Neovim plugin using this was found. |
| [Inbox socket][cc-cross] | Each session has a socket that scripts may post to. | Counts as a message from another session, not from the user. The message format is not in the documentation read. |
| IDE connection | `:ClaudeCodeSend` adds a file reference to the prompt. | Doesn't submit a question. |

A mod avoids both the launch flag and the multiplexer, so it is the most promising route to prototype. Anyone building a channel should note that it does not register when the server negotiates MCP revision 2026-07-28 ([channels][cc-channels]).

### 3. Can edits be accepted or rejected in Neovim before they are applied?

**Yes, with Claude Code running externally.** claudecode.nvim and brygga.nvim do it through the IDE connection. Claude Code waits for the answer before writing. Limits:

- The diff appears only when Claude Code would ask. Modes that approve edits automatically, such as `acceptEdits`, skip it.
- Both plugins refuse when the buffer has unsaved changes.
- Files changed through Bash commands don't go through it.

An own alternative would be a `PreToolUse` hook that opens the diff and waits. Its default timeout lets the edit continue unless the hook is configured to block on failure ([hooks][cc-hooks]).

### 4. How do existing solutions find the right instance?

| Approach | Used by | With several instances |
| --- | --- | --- |
| Lock file with workspace folders | claudecode.nvim, brygga | `claude --ide` connects only if exactly one valid instance exists ([CLI reference][cc-cli]). Otherwise `/ide`. |
| Socket name from the Git root | linw1995 | Connects to all of the project |
| Probe sockets, compare directory | nvim-pilot | Connects to all matches, or lists candidates |
| Probe sockets, no comparison | paulburgess | Asks |
| Registry, directory, last focus | docent | Picks the last focused match |
| Registry, file path | vv-mcp | Routes by file |
| Most recently active | nvim-context-mcp | Picks one, ignoring the project |
| Fixed or generated path | bigcodegen, aleh-op, mcphub | Not handled |

For this intent, a combination fits best: match `CLAUDE_PROJECT_DIR` against each instance's directory, break ties by last focus as docent does, and refuse to guess when nothing matches.

Connecting claudecode.nvim without a manual step needs `autoConnectIde` in `~/.claude.json`, which is off by default ([settings][cc-settings]).

### 5. Recommendation

See [Recommendation](#recommendation). Designs worth borrowing, subject to their licences:

- **nvim-pilot**: focus-preserving navigation, publishing findings without opening a window, the reload hook, and refusing to act when a buffer has changed.
- **docent**: tour stops, and last focus as a tie-breaker.
- **paulburgess**: multi-line virtual text for comments.
- **mcphub**: never handing Claude the raw Neovim socket.
- **claude-ide**: comparing the project at the end of a turn to catch changes made through Bash.

For the planning session:

- Is claudecode.nvim an acceptable dependency, or should this project implement the diff itself later?
- Is a prototype of the mod route worthwhile before promising "send a question"?
- Is tmux part of the setup? If so, sidekick already covers that bullet.
- What defines a private file: a fixed list, a pattern setting, or Claude Code's `Read` deny rules?

## Not verified

- **Runtime behaviour.** Nothing was run. Timing, focus changes and compatibility with the installed Claude Code and Neovim versions are untested.
- **`autoConnectIde` with several Neovim instances.** The documentation read does not say which one is chosen.
- **Inbox socket.** The message format, and whether MCP servers receive the socket's address. The documentation names only hooks and Bash commands.
- **Mod route.** That a mod can hold a connection to Neovim and submit prompts is inferred from the documented API.
- **Navigation and folds.** No fold-opening code was found in the candidates' navigation tools. Whether Neovim opens the fold anyway in some configurations was not tested.
- **The two aleh-op weaknesses.** Both come from reading code.
- **"No private-file filter found".** Based on text searches of the source, not a full audit.
- **claude-ide and window layout.** Its effect on an existing layout was not examined.
- **Found but not evaluated:** PieterPel/harnt.nvim, shabaraba/vibing.nvim, cousine/neovim-mcp, kis9a/qf-mcp, e7nd7r/nvim-mcp, genomewalker/prism.nvim, samir-roy/code-bridge.nvim, dansomething/ai-pane.nvim, rashedInt32/claude-sessions.nvim, zach-source/claude-follow-hook.nvim.

## Sources

Source code links are pinned to the commit that was read. Claude Code and Neovim documentation was read on 2026-12-29.

- Claude Code: [channels][cc-channels], [channels reference][cc-chref], [cross-session messaging][cc-cross], [mods API][cc-mods], [hooks][cc-hooks], [MCP][cc-mcp], [permissions][cc-perm], [VS Code settings][cc-vscs], [JetBrains][cc-jetbrains], [settings reference][cc-settings], [CLI reference][cc-cli], [plugins reference][cc-plugins]
- Neovim: [remote][nv-remote], [api][nv-api], [vimfn][nv-vimfn], [options][nv-options], [motion][nv-motion]
- Projects: linked in their sections

[cc-channels]: https://code.claude.com/docs/en/channels
[cc-chref]: https://code.claude.com/docs/en/channels-reference
[cc-cross]: https://code.claude.com/docs/en/cross-session-messaging
[cc-mods]: https://code.claude.com/docs/en/plugins/mods/api
[cc-hooks]: https://code.claude.com/docs/en/hooks
[cc-mcp]: https://code.claude.com/docs/en/mcp
[cc-perm]: https://code.claude.com/docs/en/permissions
[cc-vscs]: https://code.claude.com/docs/en/vs-code-settings
[cc-jetbrains]: https://code.claude.com/docs/en/jetbrains
[cc-settings]: https://code.claude.com/docs/en/settings-reference#autoconnectide
[cc-cli]: https://code.claude.com/docs/en/cli-reference
[cc-plugins]: https://code.claude.com/docs/en/plugins-reference
[nv-remote]: https://neovim.io/doc/user/remote/
[nv-api]: https://neovim.io/doc/user/api/
[nv-vimfn]: https://neovim.io/doc/user/vimfn/
[nv-options]: https://neovim.io/doc/user/options/
[nv-motion]: https://neovim.io/doc/user/motion/
[ccn]: https://github.com/coder/claudecode.nvim/tree/d9ab81b9e21e15f26c6f31bb6b9dae37757a0efe
[ccn-lock]: https://github.com/coder/claudecode.nvim/blob/d9ab81b9e21e15f26c6f31bb6b9dae37757a0efe/lua/claudecode/lockfile.lua
[ccn-diff]: https://github.com/coder/claudecode.nvim/blob/d9ab81b9e21e15f26c6f31bb6b9dae37757a0efe/lua/claudecode/diff.lua#L1835
[ccn-sel]: https://github.com/coder/claudecode.nvim/blob/d9ab81b9e21e15f26c6f31bb6b9dae37757a0efe/lua/claudecode/selection.lua
[ccn-proto]: https://github.com/coder/claudecode.nvim/blob/d9ab81b9e21e15f26c6f31bb6b9dae37757a0efe/PROTOCOL.md
[ccn-182]: https://github.com/coder/claudecode.nvim/issues/182
[brygga]: https://github.com/ThorstenRhau/brygga.nvim/tree/6297ce5499c841dd7ab76f40bf6b96186d80663f
[odi]: https://github.com/odiumuniverse/claudecode.nvim/tree/0003b83ec7fbea3b227d1a101f8a34214e8ce6ec
[odi-hooks]: https://github.com/odiumuniverse/claudecode.nvim/blob/0003b83ec7fbea3b227d1a101f8a34214e8ce6ec/lua/claudecode/hooks/init.lua
[terkelg]: https://github.com/terkelg/nvim-context/tree/9825ecb58278837a8056dd6a2dab993bea3e6203
[pilot]: https://github.com/pittcat/nvim-pilot/tree/b08f6d928c39b38a1acb1d139ed79da13ca661a2
[pilot-core]: https://github.com/pittcat/nvim-pilot/blob/b08f6d928c39b38a1acb1d139ed79da13ca661a2/src/server/core.rs
[pilot-tools]: https://github.com/pittcat/nvim-pilot/blob/b08f6d928c39b38a1acb1d139ed79da13ca661a2/docs/tools.md
[pilot-setup]: https://github.com/pittcat/nvim-pilot/blob/b08f6d928c39b38a1acb1d139ed79da13ca661a2/docs/skills/setup.md
[pilot-review]: https://github.com/pittcat/nvim-pilot/blob/b08f6d928c39b38a1acb1d139ed79da13ca661a2/src/neovim/lua/review.lua
[pilot-nav]: https://github.com/pittcat/nvim-pilot/blob/b08f6d928c39b38a1acb1d139ed79da13ca661a2/src/neovim/lua/navigate.lua#L246
[linw]: https://github.com/linw1995/nvim-mcp/tree/0bec7dc6e1facee6dafc14b17b4a66ae12630f97
[linw-disc]: https://github.com/linw1995/nvim-mcp/blob/0bec7dc6e1facee6dafc14b17b4a66ae12630f97/src/server/discovery.rs
[linw-core]: https://github.com/linw1995/nvim-mcp/blob/0bec7dc6e1facee6dafc14b17b4a66ae12630f97/src/server/core.rs#L262
[linw-tools]: https://github.com/linw1995/nvim-mcp/blob/0bec7dc6e1facee6dafc14b17b4a66ae12630f97/src/server/tools.rs#L610
[pb]: https://github.com/paulburgess1357/nvim-mcp/tree/0db1e7d881657c29a6c74b2f3c7a7d3ab8e9d0f1
[pb-disc]: https://github.com/paulburgess1357/nvim-mcp/blob/0db1e7d881657c29a6c74b2f3c7a7d3ab8e9d0f1/src/nvim_mcp/discovery.py
[pb-mgr]: https://github.com/paulburgess1357/nvim-mcp/blob/0db1e7d881657c29a6c74b2f3c7a7d3ab8e9d0f1/src/nvim_mcp/manager.py
[pb-server]: https://github.com/paulburgess1357/nvim-mcp/blob/0db1e7d881657c29a6c74b2f3c7a7d3ab8e9d0f1/src/nvim_mcp/server.py
[hub]: https://github.com/ravitemer/mcphub.nvim/tree/a0032cdaa93834b0fc95b01387bf7608ce905763
[hub-acp]: https://github.com/ravitemer/mcphub.nvim/blob/a0032cdaa93834b0fc95b01387bf7608ce905763/doc/extensions/acp.md
[hub-bridge]: https://github.com/ravitemer/mcphub.nvim/blob/a0032cdaa93834b0fc95b01387bf7608ce905763/lua/mcphub/bridge/init.lua
[hub-relay]: https://github.com/ravitemer/mcphub.nvim/blob/a0032cdaa93834b0fc95b01387bf7608ce905763/lua/mcphub/bridge/stdio_relay.lua
[hub-editor]: https://github.com/ravitemer/mcphub.nvim/blob/a0032cdaa93834b0fc95b01387bf7608ce905763/lua/mcphub/native/neovim/editor.lua
[hub-conf]: https://github.com/ravitemer/mcphub.nvim/blob/a0032cdaa93834b0fc95b01387bf7608ce905763/doc/configuration.md
[hub-buffer]: https://github.com/ravitemer/mcphub.nvim/blob/a0032cdaa93834b0fc95b01387bf7608ce905763/lua/mcphub/native/neovim/utils/buffer.lua#L194
[aleh]: https://github.com/aleh-op/nvim-mcp/tree/5cef91d5c6ffa97532e9dc5022419206a5ac5150
[aleh-util]: https://github.com/aleh-op/nvim-mcp/blob/5cef91d5c6ffa97532e9dc5022419206a5ac5150/lua/mcp/tools/util.lua#L64
[aleh-doc]: https://github.com/aleh-op/nvim-mcp/blob/5cef91d5c6ffa97532e9dc5022419206a5ac5150/doc/mcp.txt
[aleh-reg]: https://github.com/aleh-op/nvim-mcp/blob/5cef91d5c6ffa97532e9dc5022419206a5ac5150/lua/mcp/tools/register.lua
[aleh-macro]: https://github.com/aleh-op/nvim-mcp/blob/5cef91d5c6ffa97532e9dc5022419206a5ac5150/lua/mcp/tools/macro.lua
[big]: https://github.com/bigcodegen/mcp-neovim-server/tree/9076bbb34a08f44a743ad66c78638ef22da58ab0
[big-nvim]: https://github.com/bigcodegen/mcp-neovim-server/blob/9076bbb34a08f44a743ad66c78638ef22da58ab0/src/neovim.ts#L164
[docent]: https://github.com/KarthikRaju391/docent.nvim/tree/86a8074075e9c9a09296f46479b5b9f348716dd4
[docent-tour]: https://github.com/KarthikRaju391/docent.nvim/blob/86a8074075e9c9a09296f46479b5b9f348716dd4/lua/docent/tour.lua
[docent-relay]: https://github.com/KarthikRaju391/docent.nvim/blob/86a8074075e9c9a09296f46479b5b9f348716dd4/relay/relay.lua#L243
[side]: https://github.com/folke/sidekick.nvim/tree/1766d2d4e34613cfa32c805f4e3a0566e99de387
[side-tmux]: https://github.com/folke/sidekick.nvim/blob/1766d2d4e34613cfa32c805f4e3a0566e99de387/lua/sidekick/cli/session/tmux.lua#L168
[side-ctx]: https://github.com/folke/sidekick.nvim/blob/1766d2d4e34613cfa32c805f4e3a0566e99de387/lua/sidekick/cli/context/init.lua
[cide]: https://github.com/HelpFreedom/claude-ide.nvim/tree/9107a203b75394daf0ccef1d6531b3f5a480e8d4
[cide-readme]: https://github.com/HelpFreedom/claude-ide.nvim/blob/9107a203b75394daf0ccef1d6531b3f5a480e8d4/README.en.md
[greggh]: https://github.com/greggh/claude-code.nvim/tree/55c0cb59828fbc3bec744288286a46f5d5750b83
[codec]: https://github.com/olimorris/codecompanion.nvim/tree/e4a7dd33519b6fc379f62fc16d794dbb9113e4db
[codec-cc]: https://github.com/olimorris/codecompanion.nvim/blob/e4a7dd33519b6fc379f62fc16d794dbb9113e4db/lua/codecompanion/adapters/acp/claude_code.lua
[avante]: https://github.com/yetone/avante.nvim/tree/cb3b84fb0ab7510ad53534efab3927a63a37c56d
[avante-conf]: https://github.com/yetone/avante.nvim/blob/cb3b84fb0ab7510ad53534efab3927a63a37c56d/lua/avante/config.lua#L427
[agentic]: https://github.com/carlos-algms/agentic.nvim/tree/cbc1fc974aca2891fe3e50c37e0f9458de3bef79
[ccmcp]: https://github.com/ColtonKinstley/cc-mcp.nvim/tree/02b0081f8af66cb4ed017e44d04852cd6cdeef86
[ccmcp-server]: https://github.com/ColtonKinstley/cc-mcp.nvim/blob/02b0081f8af66cb4ed017e44d04852cd6cdeef86/channel/server.ts
[vv]: https://github.com/beixiyo/vv-mcp.nvim/tree/380cfea4c6f9a4bd116a046b318c0a8f8333388e
[papp]: https://github.com/pappasam/nvim-context-mcp/tree/02aff44b336c987efcd456753fb9ae891cfcc7c3
[buddy]: https://github.com/arismoko/buddy.nvim/tree/cc79e1bc2a9270bba0bc5473c5b1587049a7182f
[vnav]: https://github.com/kcaldas/vim-navigator/tree/5d9620fdac7e047350f387ca9111424681b1f2b5
[teach]: https://github.com/BartHageman/nvim-teach/tree/5f3a6eb6d3d54c7d14adb0f4e627e9f8c1a2a9a8
[laktek]: https://github.com/laktek/nvim-mcp-server/tree/675dd21d951a39c9d5a1ad2cc621c24e4af674ea
