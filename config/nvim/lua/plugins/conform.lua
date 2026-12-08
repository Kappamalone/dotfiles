return {
  "stevearc/conform.nvim",
  opts = {
    formatters_by_ft = {
      lua = { "stylua" },
      fish = { "fish_indent" },
      sh = { "shfmt" },
      python = { "black" },
      c = { "clang-format" },
      cpp = { "clang-format" },
      java = { "idea_format" },
    },
    formatters = {
      -- Headless IntelliJ using ~/.local/share/idea-formatter/style.xml (slow: ~5s)
      idea_format = {
        command = vim.fn.expand("~/.local/bin/idea-format-stdin"),
        stdin = true,
      },
    },
  }
}
