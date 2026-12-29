# INT0001: Efficient switching between Neovim and Claude Code

Status: Draft
Author: Lennart Rittel
Date: 2026-12-29
Destination:

## Problem

When working on a codebase, my setup often consists of three shell sessions: a generic shell to run commands, a Claude Code instance, and a Neovim instance. Switching between Claude Code and Neovim is not as efficient as I would like.

## Proposed outcome

Switches between Claude Code and Neovim are more efficient.

### Neovim to Claude Code

- If context in my message is unclear, or I refer to "here", "this file", or similar, Claude gets the current buffer and cursor position through the MCP server.
- "This" also covers my visual selection (or the last one), and the function or class I am in.
- If several splits (windows) are open, they are offered as context too.
- "Fix this error" picks up the diagnostic at the cursor.
- Claude sees what is in the buffer, including unsaved changes, and its edits never silently overwrite my unsaved work.
- Recent context, such as "the function I was just looking at" or "what I just changed", resolves from my jump and edit history.
- "Fix these" reads my quickfix list, for example search results or build errors.
- "Why did that error pop up?" is answered from Neovim's messages.
- Questions about my configuration, such as "What is `gd` mapped to here?", are answered from the running instance (keymaps, options, plugins).
- I can refer to my marks, for example "compare this with mark `a`", and Claude can set marks for me.
- I can send a question about the current code to Claude Code from Neovim, without switching shells.

### Claude Code to Neovim

- When I ask Claude to show me something, it opens the file and navigates to the location. Folds hiding the location are opened.
- Claude can set up splits (windows) and tabs, for example to show two files next to each other.
- Lists of places, such as all callers or review findings, fill the quickfix list.
- "Show me what you changed" opens the diff.
- When Claude explains code, the lines in question are highlighted, so that "walk me through this" becomes a guided tour.
- Review comments appear inline next to the code, without changing the file.
- After Claude takes me somewhere, I can get back to where I was.
- When Claude edits a file I have open without unsaved changes, the buffer updates on its own.
- Neovim tells me which files Claude changed and lets me jump to the changes.
- "Show me the help for this" opens the `:help` page.

### Connection

- Claude connects to the Neovim instance of the current project on its own, even when several are running.
- Opening both in a project is enough. Nothing has to be connected by hand each session.

## Affected users and systems

- Me, as a developer working with Neovim and Claude Code side by side: fewer manual steps between the two.
- Neovim: provides context, and shows what Claude points at.
- Claude Code: reaches Neovim through the MCP server.

## Constraints

- No disruption: showing me something never interrupts my typing or wrecks my window layout. Setting up splits and tabs adds to my layout and does not destroy it.
- Limited access: Claude cannot run arbitrary commands through Neovim, which would bypass Claude Code's permission prompts.
- Private buffers: files such as `.env` are never sent as context, even when they are open in a split.

## Open questions

- How should getting back to where I was work?
- Should I be able to accept or reject Claude's proposed edits in Neovim's diff view before they are applied? This touches Claude Code's own permission flow.
- How will I tell it worked? Which manual steps do I expect to stop doing?
- Which Neovim versions and operating systems must be supported?
