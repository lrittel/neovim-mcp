-- PROTOTYPE for INT0001, throwaway. Runs inside the user's Neovim.
-- The server sends this fixed file plus a tool name and data, never code from Claude.
local tool, args = ...
local api, fn = vim.api, vim.fn

local S = _G.__int0001 or { opened = {}, touched = {} }
_G.__int0001 = S
local ns = api.nvim_create_namespace("int0001")
local T = {}

---------------------------------------------------------------- helpers

local PRIVATE = { "^%.env$", "^%.env%.", "%.pem$", "%.key$", "^id_rsa", "^id_ed25519", "^credentials", "^secrets?%." }

local function is_private(path)
  local name = vim.fs.basename(path):lower()
  for _, pattern in ipairs(PRIVATE) do
    if name:find(pattern) then
      return true
    end
  end
  return false
end

local function path_of(buf)
  return api.nvim_buf_get_name(buf)
end

local function is_file(buf)
  return vim.bo[buf].buftype == "" and path_of(buf) ~= ""
end

local function private_buf(buf)
  -- Resolve symlinks too, so a harmless name can't point at a private file.
  local path = path_of(buf)
  return is_private(path) or is_private(vim.uv.fs_realpath(path) or path)
end

local function find_buf(file)
  local path = fn.fnamemodify(file, ":p")
  local real = vim.uv.fs_realpath(path) or path
  for _, buf in ipairs(api.nvim_list_bufs()) do
    local name = path_of(buf)
    if name ~= "" and (name == path or (vim.uv.fs_realpath(name) or name) == real) then
      return buf
    end
  end
  if not vim.uv.fs_stat(path) then
    error("No such file: " .. path, 0)
  end
  local buf = fn.bufadd(path)
  vim.bo[buf].buflisted = true
  return buf
end

local function numbered(buf, first, last)
  local out = {}
  for i, text in ipairs(api.nvim_buf_get_lines(buf, first - 1, last, false)) do
    out[i] = (first + i - 1) .. ": " .. text
  end
  return table.concat(out, "\n")
end

-- Insert, replace, command-line and terminal mode: the user is typing.
local function is_typing()
  return api.nvim_get_mode().mode:find("^[iRct]") ~= nil
end

local function leave_visual()
  if api.nvim_get_mode().mode:find("^[vV\22]") then
    vim.cmd("normal! \27")
  end
end

---------------------------------------------------------------- going back

local function remember_origin()
  if not S.origin then
    S.origin = { win = api.nvim_get_current_win() }
  end
end

local function remember_window(win)
  if not S.touched[win] and not vim.tbl_contains(S.opened, win) then
    S.touched[win] = { buf = api.nvim_win_get_buf(win), view = api.nvim_win_call(win, fn.winsaveview) }
  end
end

local function clear_marks()
  for _, buf in ipairs(api.nvim_list_bufs()) do
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  end
end

function T.go_back()
  clear_marks()
  if not S.origin then
    return { result = "Nothing to go back from." }
  end
  leave_visual()
  for win, saved in pairs(S.touched) do
    if api.nvim_win_is_valid(win) and api.nvim_buf_is_valid(saved.buf) then
      api.nvim_win_set_buf(win, saved.buf)
      api.nvim_win_call(win, function()
        fn.winrestview(saved.view)
      end)
    end
  end
  if not is_typing() and api.nvim_win_is_valid(S.origin.win) then
    api.nvim_set_current_win(S.origin.win)
  end
  for _, win in ipairs(S.opened) do
    if api.nvim_win_is_valid(win) then
      pcall(api.nvim_win_close, win, false)
    end
  end
  S.origin, S.opened, S.touched = nil, {}, {}
  return { result = "Back where the user was." }
end

api.nvim_create_user_command("ClaudeBack", function()
  T.go_back()
end, { force = true, desc = "Return to where you were before Claude showed you something" })

---------------------------------------------------------------- reading

local SCOPES = { "function", "method", "class", "struct", "impl", "interface", "trait" }

local function enclosing_scope(buf, pos)
  local ok, node = pcall(function()
    local parser = vim.treesitter.get_parser(buf, nil, { error = false })
    if not parser then
      return nil
    end
    parser:parse()
    return vim.treesitter.get_node({ bufnr = buf, pos = { pos[1] - 1, pos[2] } })
  end)
  while ok and node do
    local first, _, last = node:range()
    for _, kind in ipairs(SCOPES) do
      -- Longer than one line, so a call or a keyword doesn't count.
      if node:named() and node:type():find(kind) and last > first then
        return {
          kind = node:type(),
          first_line = first + 1,
          last_line = last + 1,
          header = vim.trim(api.nvim_buf_get_lines(buf, first, first + 1, false)[1]),
        }
      end
    end
    node = node:parent()
  end
end

local function selection(buf)
  local mode = api.nvim_get_mode().mode:sub(1, 1)
  local active = mode:find("[vV\22]") ~= nil
  local from, to, kind
  if active then
    from, to, kind = fn.getpos("v"), fn.getpos("."), mode
  else
    from, to, kind = fn.getpos("'<"), fn.getpos("'>"), fn.visualmode()
    if from[2] == 0 or kind == "" or to[2] > api.nvim_buf_line_count(buf) then
      return nil
    end
  end
  local ok, text = pcall(fn.getregion, from, to, { type = kind })
  if not ok then
    return nil
  end
  return {
    active = active,
    first_line = math.min(from[2], to[2]),
    last_line = math.max(from[2], to[2]),
    text = table.concat(text, "\n"),
  }
end

function T.get_context()
  local current = api.nvim_get_current_win()
  local out = { mode = api.nvim_get_mode().mode, cwd = fn.getcwd(), windows = {} }
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local buf = api.nvim_win_get_buf(win)
    if api.nvim_win_get_config(win).relative == "" then
      local entry = { focused = win == current }
      if not is_file(buf) then
        entry.kind = vim.bo[buf].buftype ~= "" and vim.bo[buf].buftype or "unnamed"
      elseif private_buf(buf) then
        entry.withheld = "private file"
      else
        entry.file = path_of(buf)
        entry.cursor_line = api.nvim_win_get_cursor(win)[1]
        entry.visible_lines = { fn.line("w0", win), fn.line("w$", win) }
        entry.unsaved_changes = vim.bo[buf].modified
      end
      table.insert(out.windows, entry)
    end
  end

  local buf = api.nvim_get_current_buf()
  if is_file(buf) and not private_buf(buf) then
    local pos = api.nvim_win_get_cursor(0)
    out.here = {
      file = path_of(buf),
      line = pos[1],
      column = pos[2] + 1,
      text = numbered(buf, math.max(1, pos[1] - 10), pos[1] + 10),
      enclosing = enclosing_scope(buf, pos),
      selection = selection(buf),
      diagnostics = vim.tbl_map(function(d)
        return { severity = vim.diagnostic.severity[d.severity], message = d.message, source = d.source }
      end, vim.diagnostic.get(buf, { lnum = pos[1] - 1 })),
    }
  end
  return out
end

function T.read_buffer()
  local buf = find_buf(args.file)
  if is_private(args.file) or private_buf(buf) then
    error("Withheld: private file.", 0)
  end
  if not api.nvim_buf_is_loaded(buf) then
    error("Not open in Neovim. Read it from disk instead.", 0)
  end
  return {
    unsaved_changes = vim.bo[buf].modified,
    text = numbered(buf, args.first_line or 1, args.last_line or api.nvim_buf_line_count(buf)),
  }
end

local function locations(items)
  local out = {}
  for _, item in ipairs(items) do
    if item.bufnr and item.bufnr > 0 and api.nvim_buf_is_valid(item.bufnr) and is_file(item.bufnr) then
      if not private_buf(item.bufnr) then
        table.insert(out, { file = path_of(item.bufnr), line = item.lnum, text = item.text })
      end
    end
  end
  return out
end

function T.inspect()
  if args.what == "quickfix" then
    return { title = fn.getqflist({ title = 0 }).title, items = locations(fn.getqflist()) }
  elseif args.what == "recent" then
    local jumps = vim.list_slice(fn.getjumplist()[1], math.max(1, #fn.getjumplist()[1] - 14))
    local edits = {}
    if is_file(0) and not private_buf(0) then
      for _, change in ipairs(fn.getchangelist()[1]) do
        table.insert(edits, change.lnum)
      end
    end
    return {
      jumps_oldest_first = locations(jumps),
      edited_lines_in_current_file = vim.list_slice(edits, math.max(1, #edits - 14)),
    }
  elseif args.what == "messages" then
    local lines = vim.split(api.nvim_exec2("messages", { output = true }).output, "\n")
    return { messages = vim.list_slice(lines, math.max(1, #lines - 39)) }
  elseif args.what == "keymap" then
    local out = {}
    for _, mode in ipairs({ "n", "x", "i" }) do
      local map = fn.maparg(args.name or "", mode, false, true)
      if not vim.tbl_isempty(map) then
        local source = map.callback and debug.getinfo(map.callback, "S")
        table.insert(out, {
          mode = mode,
          rhs = map.rhs,
          description = map.desc,
          buffer_local = map.buffer == 1,
          defined_at = source and (source.source .. ":" .. source.linedefined) or nil,
        })
      end
    end
    return #out > 0 and { mappings = out } or { result = "Not mapped, so Neovim's built-in behaviour applies." }
  elseif args.what == "option" then
    return { value = api.nvim_get_option_value(args.name or "", {}) }
  end
  error("Unknown 'what': " .. tostring(args.what), 0)
end

---------------------------------------------------------------- showing

local function usable(win)
  return api.nvim_win_get_config(win).relative == ""
    and vim.bo[api.nvim_win_get_buf(win)].buftype == ""
    and not vim.wo[win].winfixbuf
end

local function open_window(buf, where, enter)
  local win
  if where == "tab" then
    local before = api.nvim_get_current_win()
    vim.cmd("tab split")
    win = api.nvim_get_current_win()
    api.nvim_win_set_buf(win, buf)
    if not enter then
      api.nvim_set_current_win(before)
    end
  else
    win = api.nvim_open_win(buf, enter, { split = where == "split" and "below" or "right", win = 0 })
  end
  table.insert(S.opened, win)
  return win
end

local function pick_window(buf)
  local wins = api.nvim_tabpage_list_wins(0)
  local current = api.nvim_get_current_win()
  if api.nvim_win_get_buf(current) == buf then
    return current
  end
  for _, win in ipairs(wins) do
    if usable(win) and api.nvim_win_get_buf(win) == buf then
      return win
    end
  end
  if usable(current) then
    return current
  end
  for _, win in ipairs(wins) do
    if usable(win) then
      return win
    end
  end
end

local function place_cursor(win, line)
  local buf = api.nvim_win_get_buf(win)
  line = math.max(1, math.min(line, api.nvim_buf_line_count(buf)))
  api.nvim_win_call(win, function()
    api.nvim_win_set_cursor(win, { line, 0 })
    pcall(vim.cmd, "silent! " .. line .. "foldopen!")
    fn.winrestview({ topline = math.max(1, line - math.floor(api.nvim_win_get_height(win) / 3)) })
  end)
  return line
end

local function add_note(buf, line, text)
  local lines = {}
  for _, part in ipairs(vim.split(text, "\n")) do
    while fn.strchars(part) > 90 do
      local cut = fn.strcharpart(part, 0, 90)
      local head = cut:match("^(.*)%s") or cut
      table.insert(lines, { { "  ▎ " .. head, "DiagnosticInfo" } })
      part = vim.trim(part:sub(#head + 1))
    end
    table.insert(lines, { { "  ▎ " .. part, "DiagnosticInfo" } })
  end
  api.nvim_buf_set_extmark(buf, ns, line - 1, 0, { virt_lines = lines })
end

local function decorate(buf, first, last, note)
  last = math.max(first, math.min(last or first, api.nvim_buf_line_count(buf)))
  for line = first, last do
    api.nvim_buf_set_extmark(buf, ns, line - 1, 0, { line_hl_group = "Visual" })
  end
  if note then
    add_note(buf, last, note)
  end
end

function T.show()
  local buf = find_buf(args.file)
  local typing = is_typing()
  remember_origin()
  leave_visual()
  clear_marks()

  local where = args.where or "current"
  local win
  if where == "current" and not typing then
    win = pick_window(buf)
  end
  if win then
    remember_window(win)
    api.nvim_win_call(win, function()
      vim.cmd("mark '") -- Ctrl-O works as well
    end)
    if api.nvim_win_get_buf(win) ~= buf then
      api.nvim_win_set_buf(win, buf)
    end
    api.nvim_set_current_win(win)
  else
    win = open_window(buf, where == "current" and "vsplit" or where, not typing)
  end

  local line = place_cursor(win, args.line or 1)
  if args.line then
    decorate(buf, line, args.end_line, args.note)
  end
  return { result = typing and "Shown in a split without taking focus: the user is typing." or "Shown." }
end

function T.show_side_by_side()
  if #args.files < 2 then
    error("Needs at least two files.", 0)
  end
  local bufs = {}
  for i, item in ipairs(args.files) do
    bufs[i] = find_buf(item.file)
  end
  if is_typing() then
    error("The user is typing in Neovim. Ask them to leave insert mode first.", 0)
  end
  remember_origin()
  leave_visual()
  clear_marks()
  -- A new tab, so the user's own layout stays untouched.
  local first
  for i, item in ipairs(args.files) do
    local win = open_window(bufs[i], i == 1 and "tab" or "vsplit", true)
    first = first or win
    local line = place_cursor(win, item.line or 1)
    if item.line then
      decorate(bufs[i], line, item.end_line, item.note)
    end
  end
  api.nvim_set_current_win(first)
  return { result = "Shown in a new tab." }
end

function T.annotate()
  clear_marks()
  for _, note in ipairs(args.notes) do
    local buf = find_buf(note.file)
    fn.bufload(buf)
    add_note(buf, math.max(1, math.min(note.line, api.nvim_buf_line_count(buf))), note.text)
  end
  return { result = #args.notes .. " notes added. The files are unchanged." }
end

function T.set_quickfix()
  local items = {}
  for _, item in ipairs(args.items) do
    table.insert(items, { filename = fn.fnamemodify(item.file, ":p"), lnum = item.line, text = item.text })
  end
  fn.setqflist({}, " ", { title = args.title or "Claude", items = items })
  if not is_typing() then
    remember_origin()
    local before = api.nvim_get_current_win()
    local had_window = fn.getqflist({ winid = 0 }).winid ~= 0
    vim.cmd("botright copen")
    if not had_window then
      table.insert(S.opened, api.nvim_get_current_win())
    end
    api.nvim_set_current_win(before)
  end
  return { result = #items .. " entries in the quickfix list." }
end

function T.show_help()
  if is_typing() then
    error("The user is typing in Neovim. Ask them to leave insert mode first.", 0)
  end
  remember_origin()
  leave_visual()
  local known = {}
  for _, win in ipairs(api.nvim_list_wins()) do
    known[win] = true
  end
  api.nvim_cmd({ cmd = "help", args = { args.topic } }, {})
  local win = api.nvim_get_current_win()
  if not known[win] then
    table.insert(S.opened, win)
  end
  return { result = "Help opened." }
end

if not T[tool] then
  error("Unknown tool: " .. tostring(tool), 0)
end
return T[tool]()
