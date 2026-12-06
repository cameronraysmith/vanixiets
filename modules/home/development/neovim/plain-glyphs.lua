-- Loaded only where vanixiets.terminal.drawsPrivateUseGlyphs is false.
-- Every plugin change goes through a plugin spec's `opts`, lazy.nvim's place
-- for changing a plugin's configuration; no live option table is rewritten
-- after a plugin's setup. Vim's own `fillchars` is set in a spec's `init`.

-- One UTF-8 character's code point.
local function codepoint(ch)
  local b1, b2, b3, b4 = ch:byte(1, 4)
  if #ch == 1 then
    return b1
  elseif #ch == 2 then
    return (b1 - 0xC0) * 0x40 + (b2 - 0x80)
  elseif #ch == 3 then
    return ((b1 - 0xE0) * 0x40 + (b2 - 0x80)) * 0x40 + (b3 - 0x80)
  end
  return (((b1 - 0xF0) * 0x40 + (b2 - 0x80)) * 0x40 + (b3 - 0x80)) * 0x40 + (b4 - 0x80)
end

-- The Private Use Area and the supplementary private use planes 15 and 16.
local function private(cp)
  return (cp >= 0xE000 and cp <= 0xF8FF) or (cp >= 0xF0000 and cp <= 0x10FFFF)
end

-- `s` without its private-use characters, and whether it had any.
local function strip(s)
  local kept, found = {}, false
  for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if private(codepoint(ch)) then
      found = true
    else
      kept[#kept + 1] = ch
    end
  end
  return found, table.concat(kept)
end

-- A copy of `value` in which each string holding a private-use character
-- loses those characters; a string left with nothing printable becomes the
-- upper first letter of the nearest string key, followed by what whitespace
-- remained. Nothing else changes, and the repository holds no glyph map.
local function plain(value, key)
  if type(value) == "string" then
    local found, rest = strip(value)
    if not found then
      return value
    end
    if rest:find("%S") then
      return (rest:gsub("^%s+", ""))
    end
    return (type(key) == "string" and key:sub(1, 1):upper() or "") .. rest
  elseif type(value) == "table" then
    local copy = {}
    for k, v in pairs(value) do
      copy[k] = plain(v, type(k) == "string" and k or key)
    end
    return copy
  end
  return value
end

local function has_private(s)
  return type(s) == "string" and (strip(s))
end

-- The table at `require(module)` followed by `keys`, or nil when the module
-- or a key is missing or the result is not a table. A caller then leaves the
-- plugin's icons as shipped: a moved upstream table costs boxes, not a
-- broken editor.
local function defaults(module, ...)
  local ok, value = pcall(function(...)
    return vim.tbl_get(require(module), ...)
  end, ...)
  if ok and type(value) == "table" then
    return value
  end
end

return {
  {
    "nvim-mini/mini.icons",
    opts = { style = "ascii" },
  },
  {
    "LazyVim/LazyVim",
    opts = function(_, opts)
      -- Before LazyVim's setup its config module returns a copy of its
      -- defaults; the walked icons reach the status line, bufferline, the
      -- diagnostic signs and the copilot status.
      local icons = defaults("lazyvim.config", "icons")
      if icons then
        opts.icons = plain(icons)
      end
    end,
    -- Vim's own fold column marks. LazyVim sets its options while lazy.nvim
    -- reads the spec, before any plugin's `init` runs, so these win.
    init = function()
      vim.opt.fillchars:append({ foldopen = "-", foldclose = "+" })
    end,
  },
  {
    "folke/snacks.nvim",
    opts = function(_, opts)
      opts.picker = opts.picker or {}
      opts.picker.prompt = "> "
      local icons = defaults("snacks.picker.config.defaults", "defaults", "icons")
      if icons then
        opts.picker.icons = plain(vim.tbl_deep_extend("force", vim.deepcopy(icons), opts.picker.icons or {}))
      end
      opts.notifier = opts.notifier or {}
      opts.notifier.icons = { error = "E ", warn = "W ", info = "I ", debug = "D ", trace = "T " }
      local keys = vim.tbl_get(opts, "dashboard", "preset", "keys")
      for _, item in ipairs(type(keys) == "table" and keys or {}) do
        if has_private(item.icon) then
          item.icon = ""
        end
      end
    end,
  },
  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      opts.options = opts.options or {}
      opts.options.component_separators = { left = "|", right = "|" }
      opts.options.section_separators = { left = "", right = "" }
      local sections = opts.sections or {}
      -- The component's own switch; an empty icon would leave a leading space.
      for i, component in ipairs(sections.lualine_b or {}) do
        if component == "branch" then
          sections.lualine_b[i] = { "branch", icons_enabled = false }
        elseif type(component) == "table" and component[1] == "branch" then
          component.icons_enabled = false
        end
      end
      for _, component in ipairs(sections.lualine_x or {}) do
        if type(component) == "table" and component[1] == "diff" then
          component.symbols = { added = "+", modified = "~", removed = "-" }
        end
      end
      -- Only the clock entry, found by what it draws, is replaced.
      for i, component in ipairs(sections.lualine_z or {}) do
        if type(component) == "function" then
          local ok, text = pcall(component)
          if ok and has_private(text) then
            sections.lualine_z[i] = function()
              return os.date("%R")
            end
          end
        end
      end
    end,
  },
  {
    "saghen/blink.cmp",
    opts = function(_, opts)
      opts.completion = opts.completion or {}
      opts.completion.menu = opts.completion.menu or {}
      opts.completion.menu.draw = opts.completion.menu.draw or {}
      opts.completion.menu.draw.columns = { { "kind" }, { "label", "label_description", gap = 1 } }
    end,
  },
  {
    "lewis6991/gitsigns.nvim",
    opts = function(_, opts)
      for _, set in ipairs({ "signs", "signs_staged" }) do
        opts[set] = opts[set] or {}
        opts[set].delete = { text = "▁" }
        opts[set].topdelete = { text = "▔" }
      end
    end,
  },
  {
    "folke/noice.nvim",
    opts = function(_, opts)
      opts.cmdline = opts.cmdline or {}
      opts.cmdline.format = vim.tbl_deep_extend("force", opts.cmdline.format or {}, {
        cmdline = { icon = ":" },
        search_down = { icon = "/" },
        search_up = { icon = "?" },
        lua = { icon = "lua" },
        help = { icon = "help" },
        calculator = { icon = "=" },
        input = { icon = ">" },
      })
    end,
  },
  {
    "folke/which-key.nvim",
    opts = function(_, opts)
      opts.icons = opts.icons or {}
      opts.icons.mappings = false
    end,
  },
  {
    "akinsho/bufferline.nvim",
    opts = function(_, opts)
      opts.options = opts.options or {}
      opts.options.show_buffer_close_icons = false
      opts.options.show_close_icon = false
      opts.options.left_trunc_marker = "<"
      opts.options.right_trunc_marker = ">"
    end,
  },
  {
    "MagicDuck/grug-far.nvim",
    opts = function(_, opts)
      opts.icons = opts.icons or {}
      opts.icons.enabled = false
    end,
  },
  {
    "folke/todo-comments.nvim",
    opts = function(_, opts)
      opts.signs = false
    end,
  },
}
