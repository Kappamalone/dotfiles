-- OpenCode V2 integration via nickjvandyke/opencode.nvim (`main` branch) +
-- custom plain `:vsplit` terminal manager (lua/util/opencode_terminal.lua).

--- Older curl (< 7.76, e.g. Debian 11's curl 7.74) does not support
--- `--fail-with-body`, which breaks every opencode.nvim HTTP/SSE request.
--- Swap it to `--fail` inside `Server:curl` when unsupported.
local function patch_curl_compat()
  local res = vim.system({ "curl", "--help", "http" }, { text = true }):wait()
  if res.code == 0 and (res.stdout or ""):find("--fail-with-body", 1, true) then
    return
  end

  local Server = require("opencode.server")
  local orig_curl = Server.curl
  function Server:curl(...)
    local orig_jobstart = vim.fn.jobstart
    vim.fn.jobstart = function(cmd, job_opts)
      if type(cmd) == "table" and cmd[1] == "curl" then
        for i, arg in ipairs(cmd) do
          if arg == "--fail-with-body" then
            cmd[i] = "--fail"
          end
        end
      end
      return orig_jobstart(cmd, job_opts)
    end
    local ok, ret = pcall(orig_curl, self, ...)
    vim.fn.jobstart = orig_jobstart
    if not ok then
      error(ret)
    end
    return ret
  end
end

--- Quietly attach to an already-running OpenCode background service (if any)
--- without spawning a terminal, so interactive `:vert diffpatch` tabs and live
--- buffer reloads work immediately when OpenCode runs in any pane or split.
local function connect_existing_service()
  local Server = require("opencode.server")
  if Server.connected then
    return
  end
  local regs = require("opencode.server.discovery").registrations()
  if #regs == 0 then
    return
  end

  local function try(i)
    local reg = regs[i]
    Server.new(reg.url, { password = reg.password })
      :next(function(server)
        return server:connect()
      end)
      :catch(function()
        if regs[i + 1] then
          try(i + 1)
        end
      end)
  end
  try(1)
end

--- Trigger opencode.nvim's buffer-local diff accept (`da`) or reject (`dr`)
--- keymap from any window in the active diff review tab.
---@param lhs "da" | "dr"
---@param desc string
local function trigger_opencode_diff_action(lhs, desc)
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(win)
    for _, map in ipairs(vim.api.nvim_buf_get_keymap(buf, "n")) do
      if map.lhs == lhs and map.desc == desc and type(map.callback) == "function" then
        map.callback()
        return
      end
    end
  end
  vim.notify("No active OpenCode diff in this tab.", vim.log.levels.INFO, { title = "opencode" })
end

return {
  {
    "nickjvandyke/opencode.nvim",
    -- Track `main` for OpenCode v2 support (do not pin `version = "*"`, which is v1).
    branch = "main",
    event = "VeryLazy",
    dependencies = { "folke/snacks.nvim" },
    init = function()
      ---@type opencode.Opts
      vim.g.opencode_opts = {
        server = {
          start = function()
            require("util.opencode_terminal").open({ focus = false, connect = false })
          end,
        },
        events = {
          enabled = true,
          reload = { enabled = true },
          permissions = {
            enabled = true,
            edits = { enabled = true },
          },
        },
      }
    end,
    config = function()
      patch_curl_compat()
      connect_existing_service()
    end,
    keys = {
      { "<leader>a", "", desc = "+ai", mode = { "n", "v" } },
      {
        "<leader>ac",
        function()
          require("util.opencode_terminal").toggle()
        end,
        desc = "Toggle OpenCode",
      },
      {
        "<leader>af",
        function()
          require("util.opencode_terminal").focus_toggle()
        end,
        desc = "Focus OpenCode",
      },
      {
        "<leader>ar",
        function()
          require("util.opencode_terminal").resume()
        end,
        desc = "Resume OpenCode",
      },
      {
        "<leader>aC",
        function()
          require("util.opencode_terminal").continue()
        end,
        desc = "Continue OpenCode",
      },
      {
        "<leader>ab",
        function()
          require("util.opencode_terminal").add_current_buffer()
        end,
        desc = "Add current buffer",
      },
      {
        "<leader>as",
        function()
          require("util.opencode_terminal").send_visual_selection()
        end,
        mode = "v",
        desc = "Send to OpenCode",
      },
      {
        "<leader>as",
        function()
          require("util.opencode_terminal").add_tree_file()
        end,
        desc = "Add file",
        ft = { "NvimTree", "neo-tree", "oil" },
      },
      -- Diff management (mirrors claudecode.nvim; `da`/`dr`/`dp`/`do`/`q` also work in diff tabs)
      {
        "<leader>aa",
        function()
          trigger_opencode_diff_action("da", "Accept OpenCode edit")
        end,
        desc = "Accept diff",
      },
      {
        "<leader>ad",
        function()
          trigger_opencode_diff_action("dr", "Reject OpenCode edit")
        end,
        desc = "Deny diff",
      },
      -- Extra opencode.nvim V2 helpers (snacks.input ask + snacks.picker prompts/commands)
      {
        "<leader>ai",
        function()
          require("opencode").ask("@this: ")
        end,
        mode = { "n", "x" },
        desc = "Ask OpenCode",
      },
      {
        "<leader>ap",
        function()
          require("opencode").select()
        end,
        mode = { "n", "x" },
        desc = "Select OpenCode prompt/command",
      },
    },
  },
}
