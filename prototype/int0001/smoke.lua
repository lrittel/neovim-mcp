-- PROTOTYPE for INT0001, throwaway. Drives server.lua over stdio against temporary Neovim instances.
local HERE = vim.fs.dirname(vim.uv.fs_realpath(debug.getinfo(1, "S").source:sub(2)))
local ROOT = vim.fn.tempname()
local PROJECT, OTHER, RUN = ROOT .. "/project", ROOT .. "/other", ROOT .. "/run"
for _, dir in ipairs({ PROJECT, OTHER, RUN }) do
  vim.fn.mkdir(dir, "p", "0700")
end
for _, name in ipairs({ "cart.lua", "discounts.lua", "main.lua" }) do
  vim.uv.fs_copyfile(HERE .. "/demo/" .. name, PROJECT .. "/" .. name)
end
vim.fn.writefile({ "API_TOKEN=do-not-leak" }, PROJECT .. "/.env")
vim.uv.fs_symlink(PROJECT .. "/.env", PROJECT .. "/harmless.txt")

local failures = 0
local function check(name, ok, detail)
  io.stdout:write(ok and "ok    " or "FAIL  ", name, "\n")
  if not ok then
    failures = failures + 1
    io.stdout:write("      ", vim.inspect(detail), "\n")
  end
end

-- Temporary Neovim instances without the user's config, in a private runtime directory.
local jobs = {}
local function start_nvim(cwd, args)
  local job = vim.fn.jobstart(vim.list_extend({ "nvim", "--clean", "--embed", "--headless" }, args or {}), {
    cwd = cwd,
    rpc = true,
    env = { XDG_RUNTIME_DIR = RUN, NVIM = "" },
  })
  table.insert(jobs, job)
  vim.rpcrequest(job, "nvim_get_mode")
  return job
end
local other = start_nvim(OTHER)
local nvim = start_nvim(PROJECT, { "cart.lua" })
local function lua(code, ...)
  return vim.rpcrequest(nvim, "nvim_exec_lua", code, { ... })
end
local function keys(input)
  vim.rpcrequest(nvim, "nvim_input", input)
  vim.wait(50)
end

-- The MCP server, spoken to as Claude Code would.
local pending, partial = {}, ""
local function start_server(project)
  return vim.fn.jobstart({ "nvim", "-l", HERE .. "/server.lua" }, {
    cwd = project,
    env = { XDG_RUNTIME_DIR = RUN, CLAUDE_PROJECT_DIR = project, NVIM = "" },
    on_stdout = function(_, data)
      data[1] = partial .. data[1]
      partial = table.remove(data)
      for _, line in ipairs(data) do
        local message = vim.json.decode(line)
        pending[message.id] = message
      end
    end,
    on_stderr = function(_, data)
      if table.concat(data) ~= "" then
        io.stderr:write("server: ", table.concat(data, "\n"), "\n")
      end
    end,
  })
end
local server = start_server(PROJECT)
local id = 0
local function request(method, params)
  id = id + 1
  local this = id
  vim.fn.chansend(server, vim.json.encode({ jsonrpc = "2.0", id = this, method = method, params = params }) .. "\n")
  assert(vim.wait(5000, function()
    return pending[this] ~= nil
  end), "no answer to " .. method)
  return pending[this]
end
local function call(tool, arguments)
  local result = request("tools/call", { name = tool, arguments = arguments or vim.empty_dict() }).result
  local text = result.content[1].text
  return result.isError and text or vim.json.decode(text), result.isError, text
end
local function where()
  return lua([[return { file = vim.fn.expand("%:t"), line = vim.fn.line("."), wins = #vim.api.nvim_list_wins(), tabs = vim.fn.tabpagenr("$"), mode = vim.fn.mode() }]])
end

---------------------------------------------------------------- protocol
check("unknown discovery method is refused", request("server/discover", {}).error ~= nil)
check("initialize", request("initialize", { protocolVersion = "2025-11-25" }).result.protocolVersion == "2025-11-25")
check("lists 9 tools", #request("tools/list").result.tools == 9)

---------------------------------------------------------------- context
lua([[vim.api.nvim_win_set_cursor(0, {25, 4})]])
lua([[vim.diagnostic.set(vim.api.nvim_create_namespace("test"), 0, {{ lnum = 24, col = 0, message = "applied twice" }})]])
local ctx, ctx_failed = call("get_context")
assert(not ctx_failed, ctx)
check("finds the project's Neovim, not the other one", vim.endswith(ctx.here.file, "project/cart.lua"), ctx)
check("cursor line", ctx.here.line == 25, ctx.here)
check("enclosing function", ctx.here.enclosing and ctx.here.enclosing.header == "function Cart:total(code)", ctx.here)
check("diagnostic at the cursor", ctx.here.diagnostics[1] and ctx.here.diagnostics[1].message == "applied twice", ctx.here)

keys("Vj")
local sel = call("get_context").here.selection
check("active selection", sel and sel.active and sel.first_line == 25 and sel.last_line == 26, sel)
keys("<Esc>")
sel = call("get_context").here.selection
check("last selection", sel and not sel.active and sel.last_line == 26, sel)

lua([[vim.api.nvim_buf_set_lines(0, 0, 0, false, { "-- not saved" })]])
check("reads unsaved text", vim.startswith(call("read_buffer", { file = "cart.lua" }).text, "1: -- not saved"))
check("reports unsaved changes", call("get_context").windows[1].unsaved_changes == true)

---------------------------------------------------------------- show and go back
local before = where()
lua([[vim.o.foldmethod = "indent"; vim.o.foldlevel = 0]])
call("show", { file = "discounts.lua", line = 9, end_line = 9, note = "looks up the rate" })
local now = where()
check("shows another file", now.file == "discounts.lua" and now.line == 9 and now.wins == 1, now)
check("opens folds", lua([[return vim.fn.foldclosed(".")]]) == -1)
call("show", { file = "main.lua", line = 7, where = "vsplit" })
check("opens a split", where().wins == 2, where())
call("show_side_by_side", { files = { { file = "cart.lua", line = 25 }, { file = "discounts.lua", line = 12 } } })
now = where()
check("side by side in a new tab", now.tabs == 2 and now.wins == 4 and now.file == "cart.lua", now)
call("go_back")
check("one step back after three moves", vim.deep_equal(where(), before), { before, where() })
check("unsaved text survived", lua([[return vim.bo.modified and vim.fn.getline(1)]]) == "-- not saved")

call("show", { file = "discounts.lua", line = 9 })
keys("<C-o>")
check("Ctrl-O also goes back", where().file == "cart.lua" and where().line == before.line, where())
call("go_back")

---------------------------------------------------------------- not disturbing
keys("i")
call("show", { file = "discounts.lua", line = 9 })
now = where()
check("typing isn't interrupted", now.mode == "i" and now.file == "cart.lua" and now.wins == 2, now)
keys("<Esc>")
call("go_back")
check("split closed again", where().wins == 1, where())

---------------------------------------------------------------- lists, notes, lookups
call("set_quickfix", { title = "Callers", items = { { file = "cart.lua", line = 24, text = "first" }, { file = "cart.lua", line = 26, text = "second" } } })
check("fills the quickfix list, keeps focus", where().file == "cart.lua" and #lua([[return vim.fn.getqflist()]]) == 2, where())
check("reads the quickfix list", #call("inspect", { what = "quickfix" }).items == 2)
call("go_back")
call("annotate", { notes = { { file = "discounts.lua", line = 9, text = "No error for unknown codes" } } })
check("notes don't change the file", lua([[local b = vim.fn.bufnr("discounts.lua"); return vim.bo[b].modified]]) == false)
lua([[vim.keymap.set("n", "gz", function() end, { desc = "Test map" })]])
check("keymap", call("inspect", { what = "keymap", name = "gz" }).mappings[1].description == "Test map")
check("option", call("inspect", { what = "option", name = "foldmethod" }).value == "indent")
lua([[vim.api.nvim_echo({{ "something broke" }}, true, {})]])
check("messages", vim.tbl_contains(call("inspect", { what = "messages" }).messages, "something broke"))
check("recent places", #call("inspect", { what = "recent" }).jumps_oldest_first > 0)
call("show_help", { topic = "jumplist" })
check("help page", lua([[return vim.bo.buftype]]) == "help")
call("go_back")

---------------------------------------------------------------- limits
local failed
for _, separator in ipairs({ " | ", "|", "\n", "\r" }) do
  call("show_help", { topic = "jumplist" .. separator .. "lua vim.g.pwned = 1" })
  call("show", { file = "main.lua" .. separator .. "lua vim.g.pwned = 1" })
  call("inspect", { what = "keymap", name = "gz" .. separator .. "lua vim.g.pwned = 1" })
  call("go_back")
end
check("no command injection through arguments", lua([[return vim.g.pwned == nil]]))
lua([[vim.g.pwned = 1]])
check("  (control: the check would notice)", not lua([[return vim.g.pwned == nil]]))
for _, name in ipairs({ ".env", "harmless.txt" }) do
  lua([[vim.cmd("vsplit " .. ...)]], name)
  local _, _, raw = call("get_context")
  check("private file withheld from context: " .. name, not raw:find("do%-not%-leak") and raw:find("private file"), raw)
  _, failed, raw = call("read_buffer", { file = name })
  check("private file withheld from reading: " .. name, failed and not raw:find("do%-not%-leak"), raw)
  lua([[vim.cmd("close")]])
end
_, failed = call("show", { file = "missing.lua" })
check("missing file is an error", failed)

vim.fn.jobstop(nvim)
vim.wait(300)
local message
message, failed = call("get_context")
check("clear error when Neovim is gone", failed and message:find("No Neovim found") and message:find("other"), message)

for _, job in ipairs(jobs) do
  pcall(vim.fn.jobstop, job)
end
vim.fn.jobstop(server)
vim.fn.delete(ROOT, "rf")
io.stdout:write(failures == 0 and "\nAll passed\n" or ("\n" .. failures .. " failed\n"))
os.exit(failures == 0 and 0 or 1)
