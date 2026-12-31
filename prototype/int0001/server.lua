-- PROTOTYPE for INT0001, throwaway. MCP server over stdio, run with: nvim -l server.lua
-- Finds the Neovim of the current project and runs one of the fixed tools in remote.lua.
local HERE = vim.fs.dirname(vim.uv.fs_realpath(debug.getinfo(1, "S").source:sub(2)))
local REMOTE = table.concat(vim.fn.readfile(HERE .. "/remote.lua"), "\n")
local PROJECT = vim.uv.fs_realpath(vim.env.CLAUDE_PROJECT_DIR or vim.uv.cwd())

-- This process is a Neovim too. Close its own socket, so other servers don't find it.
if vim.v.servername ~= "" then
  vim.fn.serverstop(vim.v.servername)
end

---------------------------------------------------------------- tools

local function object(properties, required)
  return { type = "object", properties = next(properties) and properties or vim.empty_dict(), required = required }
end
local str = function(description, enum)
  return { type = "string", description = description, enum = enum }
end
local int = function(description)
  return { type = "integer", description = description }
end
local list = function(items)
  return { type = "array", items = items }
end

local LOCATION = {
  file = str("Path, absolute or relative to Neovim's working directory"),
  line = int("First line (1-based)"),
  end_line = int("Last line to highlight"),
  note = str("Short explanation shown under the highlighted lines"),
}

local TOOLS = {
  {
    name = "get_context",
    description = "What the user is looking at in Neovim: open splits, cursor position, surrounding text, enclosing function or class, selection, and diagnostics on the cursor line. Call this whenever the user says 'here', 'this', 'this file', 'this function', 'this error' or is otherwise unclear about what they mean.",
    inputSchema = object({}),
  },
  {
    name = "read_buffer",
    description = "Read a file as it is in Neovim, including unsaved changes. Use it instead of Read when get_context reports unsaved_changes.",
    inputSchema = object({ file = LOCATION.file, first_line = int("First line"), last_line = int("Last line") }, { "file" }),
  },
  {
    name = "show",
    description = "Open a file in the user's Neovim, go to a line and highlight a range, optionally with a note. Use it when the user asks to see something. For a guided tour, call it once per stop with a note, and wait for the user between stops.",
    inputSchema = object({
      file = LOCATION.file,
      line = LOCATION.line,
      end_line = LOCATION.end_line,
      note = LOCATION.note,
      where = str("Where to open it. Default: current", { "current", "vsplit", "split", "tab" }),
    }, { "file" }),
  },
  {
    name = "show_side_by_side",
    description = "Show two or more files next to each other in a new Neovim tab.",
    inputSchema = object({ files = list(object(LOCATION, { "file" })) }, { "files" }),
  },
  {
    name = "annotate",
    description = "Show review comments inline in Neovim without changing any file. Replaces earlier comments.",
    inputSchema = object({
      notes = list(object({ file = LOCATION.file, line = LOCATION.line, text = str("The comment") }, { "file", "line", "text" })),
    }, { "notes" }),
  },
  {
    name = "set_quickfix",
    description = "Fill Neovim's quickfix list, so that the user can step through several places, such as all callers or review findings.",
    inputSchema = object({
      title = str("Title of the list"),
      items = list(object({ file = LOCATION.file, line = LOCATION.line, text = str("What is there") }, { "file", "line", "text" })),
    }, { "items" }),
  },
  {
    name = "go_back",
    description = "Take the user back to where they were before you showed them anything: closes what you opened and removes highlights and notes.",
    inputSchema = object({}),
  },
  {
    name = "inspect",
    description = "Look up Neovim state: 'quickfix' (the user's list, for 'fix these'), 'recent' (jump and edit history, for 'what I was just looking at'), 'messages' (recent messages and errors), 'keymap' (what a key does), 'option' (an option's value).",
    inputSchema = object({
      what = str("What to look up", { "quickfix", "recent", "messages", "keymap", "option" }),
      name = str("The key (such as 'gd' or '<leader>f') or option name"),
    }, { "what" }),
  },
  {
    name = "show_help",
    description = "Open a Neovim :help page for the user.",
    inputSchema = object({ topic = str("Help tag, such as 'jumplist'") }, { "topic" }),
  },
}

local INSTRUCTIONS = [[
These tools connect you to the Neovim instance the user has open next to this session.
- If the user refers to "here", "this" or similar, call get_context before asking what they mean.
- If a file has unsaved_changes, don't edit it on disk: ask the user to save it first.
- If the user asks to see something, show it in Neovim instead of only naming the location.
- Never move the user around in Neovim unless they asked to see something.]]

---------------------------------------------------------------- finding Neovim

local function is_script(pid)
  -- Other `nvim -l` processes never answer and would block us.
  local file = io.open("/proc/" .. pid .. "/cmdline")
  local cmdline = file and file:read("*a") or ""
  if file then
    file:close()
  end
  return cmdline:find("%z%-l%z") ~= nil
end

local function sockets()
  local user = vim.env.USER or ""
  local found = {}
  for _, pattern in ipairs({
    (vim.env.XDG_RUNTIME_DIR or "/nonexistent") .. "/nvim.*.*",
    "/tmp/nvim." .. user .. "/*/nvim.*.*",
    (vim.env.TMPDIR or "/tmp") .. "/nvim." .. user .. "/*/nvim.*.*",
  }) do
    for _, path in ipairs(vim.fn.glob(pattern, true, true)) do
      local pid = path:match("nvim%.(%d+)%.%d+$")
      if pid and not is_script(pid) then
        found[path] = true
      end
    end
  end
  return vim.tbl_keys(found)
end

local function contains(parent, child)
  return child == parent or vim.startswith(child, parent == "/" and "/" or parent .. "/")
end

local function connect(path)
  local ok, chan = pcall(vim.fn.sockconnect, "pipe", path, { rpc = true })
  return ok and chan > 0 and chan or nil
end

local channel

local function find_neovim()
  if (vim.env.NVIM or "") ~= "" then -- Claude Code runs in a Neovim terminal
    return connect(vim.env.NVIM)
  end
  local best, others = nil, {}
  for _, path in ipairs(sockets()) do
    local chan = connect(path)
    if chan then
      local ok, info = pcall(function()
        if vim.rpcrequest(chan, "nvim_get_mode").blocking then
          return nil
        end
        local cwd = vim.rpcrequest(chan, "nvim_call_function", "getcwd", { -1, -1 })
        return {
          cwd = vim.uv.fs_realpath(cwd) or cwd,
          has_ui = #vim.rpcrequest(chan, "nvim_list_uis") > 0 and 1 or 0,
          started = vim.uv.fs_stat(path).mtime.sec,
        }
      end)
      local keep = false
      if ok and info then
        if contains(info.cwd, PROJECT) or contains(PROJECT, info.cwd) then
          -- An exact match wins, then one with a visible UI, then the newest.
          info.rank = { info.cwd == PROJECT and 1 or 0, info.has_ui, info.started }
          local better = best == nil
          for i = 1, 3 do
            if best and info.rank[i] ~= best.rank[i] then
              better = info.rank[i] > best.rank[i]
              break
            end
          end
          if better then
            if best then
              vim.fn.chanclose(best.chan)
            end
            info.chan, best, keep = chan, info, true
          end
        else
          table.insert(others, info.cwd)
        end
      end
      if not keep then
        vim.fn.chanclose(chan)
      end
    end
  end
  if best then
    return best.chan
  end
  local hint = #others > 0 and " Neovim is running in: " .. table.concat(others, ", ") .. "." or ""
  error("No Neovim found for " .. PROJECT .. "." .. hint .. " Ask the user to open Neovim in the project directory.", 0)
end

local function call(tool, arguments)
  if channel and not pcall(vim.rpcrequest, channel, "nvim_get_mode") then
    channel = nil
  end
  channel = channel or find_neovim()
  if not channel then
    error("Could not connect to Neovim.", 0)
  end
  if vim.rpcrequest(channel, "nvim_get_mode").blocking then
    error("Neovim is waiting for a key press. Ask the user to finish that first.", 0)
  end
  return vim.rpcrequest(channel, "nvim_exec_lua", REMOTE, { tool, arguments })
end

---------------------------------------------------------------- MCP

local function respond(id, body)
  body.jsonrpc, body.id = "2.0", id
  io.stdout:write(vim.json.encode(body), "\n")
  io.stdout:flush()
end

local LEGACY = { ["2024-11-05"] = true, ["2025-03-26"] = true, ["2025-06-18"] = true, ["2025-11-25"] = true }

for line in io.stdin:lines() do
  local ok, request = pcall(vim.json.decode, line, { luanil = { object = true, array = true } })
  if ok and type(request) == "table" and request.id ~= nil then
    local params = request.params or {}
    if request.method == "initialize" then
      respond(request.id, {
        result = {
          protocolVersion = LEGACY[params.protocolVersion] and params.protocolVersion or "2025-11-25",
          capabilities = { tools = vim.empty_dict() },
          serverInfo = { name = "nvim-prototype", version = "0.0.0" },
          instructions = INSTRUCTIONS,
        },
      })
    elseif request.method == "ping" then
      respond(request.id, { result = vim.empty_dict() })
    elseif request.method == "tools/list" then
      respond(request.id, { result = { tools = TOOLS } })
    elseif request.method == "tools/call" then
      local arguments = params.arguments
      if type(arguments) ~= "table" or next(arguments) == nil then
        arguments = vim.empty_dict()
      end
      local success, result = pcall(call, params.name, arguments)
      respond(request.id, {
        result = {
          content = { { type = "text", text = success and vim.json.encode(result) or tostring(result) } },
          isError = not success,
        },
      })
    else
      respond(request.id, { error = { code = -32601, message = "Method not found" } })
    end
  end
end
