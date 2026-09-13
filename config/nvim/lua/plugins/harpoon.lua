-- Pin the project's compile.sh to Harpoon slot 1.
--
-- <leader>1 always opens compile.sh and re-asserts it as list index 1, so it
-- shows as #1 in the Harpoon menu while your manual marks live in slots 2+.
-- Reuses util.compile's project-root logic (manual root override -> LazyVim.root).

local function compile_path()
  local root = vim.t.MANUAL_PROJECT_ROOT
  if not root or root == "" then
    root = LazyVim.root()
  end
  return (root:gsub("/+$", "")) .. "/compile.sh"
end

-- Ensure compile.sh occupies index 1, shifting existing marks down and
-- de-duplicating any other occurrence. No-op if already pinned at the top.
local function ensure_top(list)
  local item = list.config.create_list_item(list.config, compile_path())

  local first = list:get(1)
  if first and list.config.equals(first, item) then
    return
  end

  local new_items = { item }
  for i = 1, list:length() do
    local v = list.items[i]
    if v and not list.config.equals(v, item) then
      table.insert(new_items, v)
    end
  end

  list.items = new_items
  list._length = #new_items
end

return {
  "ThePrimeagen/harpoon",
  branch = "harpoon2",
  keys = {
    {
      "<leader>1",
      function()
        local harpoon = require("harpoon")
        local list = harpoon:list()
        ensure_top(list)
        list:select(1)
      end,
      desc = "Harpoon: compile.sh (pinned slot 1)",
    },
  },
}
