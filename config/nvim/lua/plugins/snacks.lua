-- Only show manually set marks (a–z, A–Z)
local function manual_marks_picker()
  Snacks.picker.marks({
    transform = function(item)
      if type(item.text) == "string" and item.text:match("^[a-zA-Z]%s") then
        return item
      end
      return false -- drop implicit marks
    end,
  })
end

-- Bare tokens after "--" become -g (glob) flags for rg.
-- Tokens without wildcards get */** appended so partial directory
-- names match progressively while typing (e.g. "lib" → "lib*/**").
local function add_glob_flags(s)
  local out, skip = {}, false
  for tok in s:gmatch("%S+") do
    if skip then
      skip = false
    elseif tok == "-g" or tok == "--glob" or tok == "-t" or tok == "--type" then
      skip = true
    elseif not tok:match("^%-") then
      out[#out + 1] = "-g"
      if not tok:find("%*") then
        tok = tok .. "*/**"
      end
    end
    out[#out + 1] = tok
  end
  return table.concat(out, " ")
end

local SEP = "^(.-)%s+%-%-%s*(.*)$"

local function grep_transform(_, filter)
  local q, rest = filter.search:match(SEP)
  if not q or rest == "" then return end
  filter.search = q .. " -- " .. add_glob_flags(rest)
end

local function files_transform(_, filter)
  local q, rest = filter.pattern:match(SEP)
  if not q or vim.trim(rest) == "" then return end
  filter.pattern = q
  filter.search = " -- " .. add_glob_flags(rest)
end

return {
  {
    "folke/snacks.nvim",
    opts = {
      picker = {
        sources = {
          grep = {
            filter = { transform = grep_transform },
          },
          files = {
            cmd = "rg",
            filter = { transform = files_transform },
          },
        },
      },
    },
    keys = {
      { "<leader>fe", false },
      { "<leader>fE", false },
      { "<leader>e",  false },
      { "<leader>E",  false },

      { "<leader>sm", manual_marks_picker, desc = "Marks (manual only)" },
    },
  },
}
