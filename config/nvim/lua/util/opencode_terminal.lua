-- Custom OpenCode terminal manager for Neovim.
--
-- Opens OpenCode in a plain `botright vsplit` (Neovim decides the width, no
-- winfixwidth) so it resizes/equalizes like any normal split, while preserving
-- toggle/hide/show UX where the OpenCode TUI keeps running in the background.

local M = {}

local bufnr = nil
local winid = nil
local jobid = nil
local connecting = false

local function cleanup()
  bufnr, winid, jobid = nil, nil, nil
end

local function buf_valid()
  return bufnr ~= nil and vim.api.nvim_buf_is_valid(bufnr)
end

local function win_valid()
  return winid ~= nil and vim.api.nvim_win_is_valid(winid)
end

-- Re-discover the window showing our buffer (it may have been hidden/moved).
local function refresh_win()
  if win_valid() and vim.api.nvim_win_get_buf(winid) == bufnr then
    return
  end
  winid = nil
  if not buf_valid() then
    return
  end
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_buf(w) == bufnr then
      winid = w
      return
    end
  end
end

-- Plain vertical split; Neovim decides the width.
local function open_split(split_side)
  local modifier = (split_side == "left") and "topleft" or "botright"
  vim.cmd(modifier .. " vsplit")
  return vim.api.nvim_get_current_win()
end

-- Ensure opencode.nvim is subscribed to the OpenCode V2 SSE stream so live
-- buffer reloads and interactive `:vert diffpatch` edit tabs work even when
-- interacting purely inside the TUI terminal.
-- Connects directly via `discovery.registrations()` (never `discovery.get()`)
-- so it cannot recurse back into `server.start`, and guards against concurrent
-- retry loops.
local function ensure_sse_connected(retries_left)
  local ok_srv, Server = pcall(require, "opencode.server")
  if not ok_srv or Server.connected then
    connecting = false
    return
  end

  if retries_left == nil then
    if connecting then
      return
    end
    connecting = true
    retries_left = 5
  end

  vim.defer_fn(function()
    if Server.connected then
      connecting = false
      return
    end

    local ok_disc, discovery = pcall(require, "opencode.server.discovery")
    if not ok_disc then
      connecting = false
      return
    end

    local regs = discovery.registrations()
    local function retry()
      if retries_left > 1 and not Server.connected then
        ensure_sse_connected(retries_left - 1)
      else
        connecting = false
      end
    end

    if #regs == 0 then
      retry()
      return
    end

    local function try(i)
      local reg = regs[i]
      Server.new(reg.url, { password = reg.password })
        :next(function(server)
          return server:connect()
        end)
        :next(function()
          connecting = false
        end)
        :catch(function()
          if regs[i + 1] then
            try(i + 1)
          else
            retry()
          end
        end)
    end
    try(1)
  end, retries_left == 5 and 500 or 1000)
end

-- Show an existing (possibly hidden) buffer in a fresh split.
local function show_existing(split_side, focus)
  refresh_win()
  if win_valid() then
    if focus then
      vim.api.nvim_set_current_win(winid)
      vim.cmd("startinsert")
    end
    return true
  end

  local origin = vim.api.nvim_get_current_win()
  local w = open_split(split_side)
  vim.api.nvim_win_set_buf(w, bufnr)
  winid = w

  if focus then
    vim.api.nvim_set_current_win(winid)
    vim.cmd("startinsert")
  elseif vim.api.nvim_win_is_valid(origin) then
    vim.api.nvim_set_current_win(origin)
  end
  return true
end

-- Hide the window but keep the buffer + job alive.
local function hide()
  refresh_win()
  if win_valid() then
    vim.api.nvim_win_close(winid, false)
    winid = nil
  end
end

-- Stop the running OpenCode terminal job and close its buffer/window.
function M.stop()
  local j, b, w = jobid, bufnr, winid
  cleanup()
  if j and j > 0 then
    pcall(vim.fn.jobstop, j)
  end
  if w and vim.api.nvim_win_is_valid(w) then
    pcall(vim.api.nvim_win_close, w, true)
  end
  if b and vim.api.nvim_buf_is_valid(b) then
    pcall(vim.api.nvim_buf_delete, b, { force = true })
  end
end

---@param opts? { args?: string[], focus?: boolean, split_side?: "left"|"right", restart?: boolean, connect?: boolean }
---@return boolean opened, boolean newly_started
function M.open(opts)
  opts = opts or {}
  local focus = opts.focus ~= false
  local split_side = opts.split_side or "right"
  local should_connect = opts.connect ~= false

  if opts.restart and buf_valid() then
    M.stop()
  end

  if buf_valid() then
    if should_connect then
      ensure_sse_connected()
    end
    return show_existing(split_side, focus), false
  end

  local origin = vim.api.nvim_get_current_win()
  local w = open_split(split_side)
  vim.cmd("enew")

  local cmd = { "opencode" }
  if opts.args then
    vim.list_extend(cmd, opts.args)
  end

  jobid = vim.fn.jobstart(cmd, {
    term = true,
    cwd = vim.fn.getcwd(),
    on_exit = function(job, _, _)
      vim.schedule(function()
        if job ~= jobid then
          return
        end
        local jw, jb = winid, bufnr
        cleanup()
        if jw and vim.api.nvim_win_is_valid(jw) and jb and vim.api.nvim_win_get_buf(jw) == jb then
          vim.api.nvim_win_close(jw, true)
        end
      end)
    end,
  })

  if not jobid or jobid <= 0 then
    vim.notify("Failed to open OpenCode terminal.", vim.log.levels.ERROR, { title = "opencode" })
    if vim.api.nvim_win_is_valid(w) then
      vim.api.nvim_win_close(w, true)
    end
    cleanup()
    return false, false
  end

  winid = w
  bufnr = vim.api.nvim_win_get_buf(w)
  vim.bo[bufnr].bufhidden = "hide"
  vim.bo[bufnr].buflisted = false

  if focus then
    vim.api.nvim_set_current_win(winid)
    vim.cmd("startinsert")
  elseif vim.api.nvim_win_is_valid(origin) then
    vim.api.nvim_set_current_win(origin)
  end

  if should_connect then
    ensure_sse_connected()
  end
  return true, true
end

function M.close()
  hide()
end

--- Show/hide regardless of focus.
function M.toggle()
  refresh_win()
  if buf_valid() and win_valid() then
    hide()
  elseif buf_valid() then
    show_existing("right", true)
    ensure_sse_connected()
  else
    M.open({ focus = true })
  end
end

--- Focus if not focused; hide if currently focused.
function M.focus_toggle()
  refresh_win()
  if buf_valid() and win_valid() then
    if winid == vim.api.nvim_get_current_win() then
      hide()
    else
      vim.api.nvim_set_current_win(winid)
      vim.cmd("startinsert")
    end
  elseif buf_valid() then
    show_existing("right", true)
    ensure_sse_connected()
  else
    M.open({ focus = true })
  end
end

--- Continue the last OpenCode session.
function M.continue()
  M.open({ args = { "--continue" }, focus = true, restart = true })
end

--- Pick an existing OpenCode session for the current project and resume it.
function M.resume()
  vim.system(
    { "opencode", "session", "list", "--format", "json", "-n", "30" },
    { cwd = vim.fn.getcwd(), text = true },
    function(res)
      vim.schedule(function()
        if res.code ~= 0 then
          vim.notify(
            "Failed to list OpenCode sessions: " .. (res.stderr or ""),
            vim.log.levels.ERROR,
            { title = "opencode" }
          )
          return
        end

        local ok, sessions = pcall(vim.json.decode, res.stdout or "")
        if not ok or type(sessions) ~= "table" or #sessions == 0 then
          vim.notify("No OpenCode sessions found for this project.", vim.log.levels.INFO, { title = "opencode" })
          return
        end

        vim.ui.select(sessions, {
          prompt = "Resume OpenCode session:",
          format_item = function(s)
            local title = (s.title and s.title ~= "") and s.title or s.id
            local ts = s.updated and os.date("%Y-%m-%d %H:%M", math.floor(s.updated / 1000)) or ""
            return ts ~= "" and (title .. "  (" .. ts .. ")") or title
          end,
        }, function(choice)
          if choice and choice.id then
            M.open({ args = { "--session", choice.id }, focus = true, restart = true })
          end
        end)
      end)
    end
  )
end

--- Format a filesystem path relative to cwd when inside cwd, else absolute.
---@param path string
---@return string
function M.format_path(path)
  local abs = vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))
  local cwd = vim.fs.normalize(vim.fn.getcwd())
  if abs == cwd then
    return "."
  end
  local prefix = cwd:sub(-1) == "/" and cwd or (cwd .. "/")
  if vim.startswith(abs, prefix) then
    return abs:sub(#prefix + 1)
  end
  return abs
end

--- Stage text (such as `@file` or `@file#10-20 `) directly into the OpenCode
--- TUI composer using bracketed paste so `@` doesn't open the autocomplete popup.
---@param text string
---@param opts? { focus?: boolean }
function M.send(text, opts)
  opts = opts or {}
  local opened, newly_started = M.open({ focus = opts.focus == true })
  if not opened or not jobid then
    return
  end

  local payload = "\27[200~" .. text .. "\27[201~"
  local function write_to_term()
    if jobid and jobid > 0 then
      pcall(vim.api.nvim_chan_send, jobid, payload)
    end
  end

  if newly_started then
    -- Give the OpenCode TUI a moment to mount its composer before pasting.
    vim.defer_fn(write_to_term, 600)
  else
    write_to_term()
  end
end

--- Add the current buffer as an `@path` reference in the OpenCode TUI composer.
function M.add_current_buffer()
  local file = vim.api.nvim_buf_get_name(0)
  if not file or file == "" then
    vim.notify("Current buffer has no file path.", vim.log.levels.WARN, { title = "opencode" })
    return
  end
  M.send("@" .. M.format_path(file) .. " ", { focus = false })
end

--- Send the current visual selection as an `@path#start-end` reference to the
--- OpenCode TUI composer (or the raw selected text if the buffer is unnamed).
function M.send_visual_selection()
  local start_line = vim.fn.line("v")
  local end_line = vim.fn.line(".")
  if start_line > end_line then
    start_line, end_line = end_line, start_line
  end

  -- Exit visual mode cleanly.
  local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
  vim.api.nvim_feedkeys(esc, "nx", false)

  local file = vim.api.nvim_buf_get_name(0)
  if file and file ~= "" then
    local ref = "@" .. M.format_path(file)
    if start_line == end_line then
      ref = ref .. "#" .. start_line
    else
      ref = ref .. "#" .. start_line .. "-" .. end_line
    end
    M.send(ref .. " ", { focus = false })
    return
  end

  local lines = vim.api.nvim_buf_get_lines(0, start_line - 1, end_line, false)
  M.send(table.concat(lines, "\n") .. "\n", { focus = false })
end

--- Add the file/directory under cursor in NvimTree, neo-tree, or oil.
function M.add_tree_file()
  local ft = vim.bo.filetype
  local path = nil

  if ft == "NvimTree" then
    local ok, api = pcall(require, "nvim-tree.api")
    if ok then
      local node = api.tree.get_node_under_cursor()
      path = node and node.absolute_path or nil
    end
  elseif ft == "neo-tree" then
    local ok, manager = pcall(require, "neo-tree.sources.manager")
    if ok then
      local state = manager.get_state("filesystem")
      local node = state and state.tree and state.tree:get_node()
      path = node and node:get_id() or nil
    end
  elseif ft == "oil" then
    local ok, oil = pcall(require, "oil")
    if ok then
      local dir = oil.get_current_dir()
      local entry = oil.get_cursor_entry()
      if dir and entry and entry.name then
        path = dir .. entry.name
      end
    end
  end

  if not path or path == "" then
    vim.notify("No file under cursor.", vim.log.levels.WARN, { title = "opencode" })
    return
  end

  M.send("@" .. M.format_path(path) .. " ", { focus = false })
end

return M
