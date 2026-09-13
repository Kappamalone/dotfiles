-- Custom claudecode.nvim terminal provider.
--
-- The built-in "native" provider opens the terminal with a forced width
-- (`botright <columns*split_width_percentage>vsplit`), so it never feels like
-- a real `:vsplit`. This provider instead does a plain `botright vsplit` and
-- lets Neovim size the window dynamically. It also never pins the width
-- (no winfixwidth), so it resizes/equalizes like any normal split.
--
-- It implements the provider contract claudecode expects (see
-- lua/claudecode/terminal.lua: validate_and_enhance_provider) and preserves the
-- toggle/hide/show UX where Claude keeps running in the background while hidden.

local M = {}

local bufnr = nil
local winid = nil
local jobid = nil
local config = {}

local function cleanup()
  bufnr, winid, jobid = nil, nil, nil
end

local function buf_valid()
  return bufnr ~= nil and vim.api.nvim_buf_is_valid(bufnr)
end

local function win_valid()
  return winid ~= nil and vim.api.nvim_win_is_valid(winid)
end

local function normalize_focus(focus)
  if focus == nil then
    return true
  end
  return focus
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

-- Plain vertical split on the configured side; Neovim decides the width.
local function open_split(split_side)
  local modifier = (split_side == "left") and "topleft" or "botright"
  vim.cmd(modifier .. " vsplit")
  return vim.api.nvim_get_current_win()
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

function M.setup(term_config)
  config = term_config or {}
end

--- @param cmd_string string
--- @param env_table table
--- @param effective_config table
--- @param focus boolean|nil
function M.open(cmd_string, env_table, effective_config, focus)
  focus = normalize_focus(focus)

  if buf_valid() then
    return show_existing(effective_config.split_side, focus)
  end

  local origin = vim.api.nvim_get_current_win()
  local w = open_split(effective_config.split_side)
  vim.cmd("enew")

  local cmd
  if cmd_string:find(" ", 1, true) then
    cmd = vim.split(cmd_string, " ", { plain = true, trimempty = false })
  else
    cmd = { cmd_string }
  end

  local auto_close = effective_config.auto_close
  jobid = vim.fn.jobstart(cmd, {
    term = true,
    env = env_table,
    cwd = effective_config.cwd,
    on_exit = function(job, _, _)
      vim.schedule(function()
        if job ~= jobid then
          return
        end
        local jw, jb = winid, bufnr
        cleanup()
        if not auto_close then
          return
        end
        if jw and vim.api.nvim_win_is_valid(jw) and jb and vim.api.nvim_win_get_buf(jw) == jb then
          vim.api.nvim_win_close(jw, true)
        end
      end)
    end,
  })

  if not jobid or jobid <= 0 then
    vim.notify("Failed to open Claude terminal.", vim.log.levels.ERROR)
    if vim.api.nvim_win_is_valid(w) then
      vim.api.nvim_win_close(w, true)
    end
    cleanup()
    return false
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
  return true
end

function M.close()
  hide()
end

--- Show/hide regardless of focus.
function M.simple_toggle(cmd_string, env_table, effective_config)
  refresh_win()
  if buf_valid() and win_valid() then
    hide()
  elseif buf_valid() then
    show_existing(effective_config.split_side, true)
  else
    M.open(cmd_string, env_table, effective_config, true)
  end
end

--- Focus if not focused; hide if currently focused.
function M.focus_toggle(cmd_string, env_table, effective_config)
  refresh_win()
  if buf_valid() and win_valid() then
    if winid == vim.api.nvim_get_current_win() then
      hide()
    else
      vim.api.nvim_set_current_win(winid)
      vim.cmd("startinsert")
    end
  elseif buf_valid() then
    show_existing(effective_config.split_side, true)
  else
    M.open(cmd_string, env_table, effective_config, true)
  end
end

function M.toggle(cmd_string, env_table, effective_config)
  M.simple_toggle(cmd_string, env_table, effective_config)
end

--- @return number|nil
function M.get_active_bufnr()
  if buf_valid() then
    return bufnr
  end
  return nil
end

--- @return boolean
function M.is_available()
  return true
end

return M
