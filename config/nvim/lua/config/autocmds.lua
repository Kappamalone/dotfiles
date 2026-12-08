-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

-- Adding q behaviour to certain windows
vim.api.nvim_create_autocmd({ "FileType", "BufEnter" }, {
  callback = function(event)
    local buf = event.buf

    if vim.bo[buf].filetype == "fugitive" then
      vim.keymap.set("n", "q", "<cmd>close<cr>", {
        buffer = buf,
        silent = true,
      })
      vim.bo[buf].buflisted = false
      return
    end

    local name = vim.api.nvim_buf_get_name(buf)
    if name == "[compile]" or name:match("%[compile%]") then
      vim.keymap.set("n", "q", "<cmd>close<cr>", {
        buffer = buf,
        silent = true,
      })
      return
    end
  end,
})

-- Move to the window on the left from inside the ClaudeCode terminal with `jk`
vim.api.nvim_create_autocmd("TermOpen", {
  callback = function(event)
    local buf = event.buf
    local name = vim.api.nvim_buf_get_name(buf)
    if vim.bo[buf].buftype == "terminal" and name:match("claude") then
      vim.keymap.set("t", "jk", "<C-\\><C-n><C-w>h", {
        buffer = buf,
        silent = true,
      })
    end
  end,
})

-- claudecode.nvim force-resizes its terminal to split_width_percentage after
-- closing a diff tab (diff.lua _cleanup_diff_state), which unbalances splits.
-- Re-equalize once that synchronous cleanup has finished.
vim.api.nvim_create_autocmd("TabClosed", {
  callback = function()
    vim.schedule(function()
      vim.cmd("wincmd =")
    end)
  end,
})
