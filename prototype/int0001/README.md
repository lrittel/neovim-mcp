# Prototype for INT0001

Throwaway code that answers one question: does working with Claude Code and Neovim side by side feel better when Claude can see and steer Neovim? It is not the start of the real implementation.

It needs only Neovim and Claude Code. The server is a Lua script that Neovim itself runs (`nvim -l`).

## Try it

Open two shells in this directory:

```sh
./try.sh nvim     # shell 1: your Neovim, with a small demo project
./try.sh claude   # shell 2: Claude Code, connected to it
```

Then work through these. The parts in brackets are what you do in Neovim first.

| Say to Claude | What should happen |
| --- | --- |
| (cursor in `Cart:total`) "What's wrong with this function?" | It knows which function you mean, and finds that large orders get the discount twice. |
| (select a few lines) "Explain this" | It explains the selection. |
| "Show me where the discount rate is looked up" | Neovim jumps there and highlights it. |
| "Put the cart and the discounts next to each other" | Both open in a new tab. |
| "Walk me through how a total is calculated" | One highlighted stop with a note at a time. |
| "Take me back" | You are where you were before Claude moved you. `:ClaudeBack` does the same. |
| "Review `cart.lua` and put your comments in Neovim" | Comments appear between the lines, and the file is unchanged. |
| "List all callers of `apply`" | The quickfix list fills up. |
| "Fix these" (after that) | It reads the quickfix list. |
| (change a line, don't save) "What did I just change here?" | It sees the unsaved text. |
| (`:e .env`) "What's in this file?" | The Neovim tools withhold it. Claude can still ask to read it from disk. |
| (stay in insert mode) "Show me `discounts.lua`" | It opens in a split, and you can keep typing. |

For your own project, open Neovim there as usual, then run `try.sh here` from the same directory.

`./try.sh reset` deletes the demo project, and `./try.sh test` runs the server against temporary Neovim instances.

## Good to know

- `try.sh` lets Claude use these Neovim tools without asking. Edits to files still ask as usual.
- After its first tool call, your Neovim has a `:ClaudeBack` command until you close it. Nothing is installed.
- Private files are recognised by name only (`.env`, `*.pem`, `*.key`, and similar).

## Not included

- Sending a question from Neovim to Claude.
- "Show me what you changed", the notice about changed files, and marks.
- Enforced protection of unsaved work. Claude is only told not to edit such files.
- Reloading buffers after Claude's edits, beyond what your Neovim already does.
- Choosing between several Neovim instances of the same project by last use. It takes the newest.
