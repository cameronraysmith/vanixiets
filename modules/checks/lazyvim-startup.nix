# Starts crs58's LazyVim headless from the Neovim files his home generates,
# offline, and fails when lazy.nvim cannot map a Nix-linked plugin back to its
# spec or anything reports an error through lazy.nvim while the start-up
# plugins load.
#
# lazy.nvim loads a lazy plugin on require() only when Plugin.find, which
# names a plugin by the directory before /lua/, finds its spec. lazyvim-nix
# v16.0.2 linked every plugin as <owner>--<repo> (pfassina/lazyvim-nix#115), so
# require("trouble") from LazyVim's lualine opts returned the module without
# loading trouble.nvim, and lualine's config failed at every start; nixbot
# passed that bump (#4120) because nothing ran the editor.
#
# The probe asserts that mapping for every dev plugin with Lua modules. It
# fires VeryLazy as a UI start does (lualine loads on it), and fails on any
# error-level report of lazy.nvim, whose reporter LazyVim uses too. An error
# that another plugin passes straight to vim.notify is not seen. LazyVim holds
# those back and noice.nvim takes them over, at moments that vary.
#
# The probe also reads every query of every installed treesitter parser. A
# query can name a node that its parser lacks when the two come from different
# versions of nvim-treesitter. Then noice.nvim, for one, fails at each ":".
#
# lazy.nvim clones the plugins that lazyvim-nix does not provide at run time.
# Offline those clones fail, and the errors that follow are not judged.
#
# Before lazyvim-nix v16.0.2 the generated init.lua bootstraps lazy.nvim from
# lazy/lazy.nvim in the data directory. The check links the lazy.nvim of the
# home there, as a used machine has.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        lazyvim-startup.class = "small";
      };
      checks.lazyvim-startup =
        let
          home = self.homeConfigurations."crs58@${system}".config;
          # Only the home's Neovim files, so the check does not wait on the
          # rest of home-manager-files.
          files = pkgs.linkFarm "lazyvim-startup-files" (
            map
              (file: {
                name = file.target;
                path = file.source;
              })
              (
                lib.filter (
                  file:
                  file.enable
                  && (lib.hasPrefix ".config/nvim/" file.target || lib.hasPrefix ".local/share/nvim/" file.target)
                ) (lib.attrValues home.home.file)
              )
          );
          probe = pkgs.writeText "lazyvim-startup.lua" ''
            local failures = {}
            -- What lazy.nvim says of plugins it could not clone. A dev plugin is
            -- never cloned, so one that is not installed is a failure.
            local function clone_failed(msg)
              local name = msg:match("^Plugin (.+) is not installed$")
              local plugin = name and require("lazy.core.config").plugins[name]
              return msg == "Too many rounds of missing plugins" or (plugin and not plugin.dev)
            end
            -- LazyPlugins fires first when lazy.nvim has read the specs, before it
            -- loads a plugin. LazyVim and noice.nvim replace vim.notify, so record
            -- the report in lazy.nvim itself.
            vim.api.nvim_create_autocmd("User", {
              pattern = "LazyPlugins",
              once = true,
              callback = function()
                local Util = require("lazy.core.util")
                local lazy_notify = Util.notify
                Util.notify = function(msg, opts)
                  -- In a fast event lazy.nvim schedules a second call.
                  if opts and opts.level == vim.log.levels.ERROR and not vim.in_fast_event() then
                    local text = type(msg) == "table" and table.concat(msg, "\n") or tostring(msg)
                    if not clone_failed(text) then
                      table.insert(failures, text)
                    end
                  end
                  return lazy_notify(msg, opts)
                end
              end,
            })
            vim.api.nvim_create_autocmd("VimEnter", {
              once = true,
              callback = function()
                local Config = require("lazy.core.config")
                local Plugin = require("lazy.core.plugin")
                local unmapped, mapped = {}, 0
                for name, plugin in pairs(Config.plugins) do
                  if plugin.dev and vim.fn.isdirectory(plugin.dir .. "/lua") == 1 then
                    if Plugin.find(plugin.dir .. "/lua/probe.lua") == plugin then
                      mapped = mapped + 1
                    else
                      table.insert(unmapped, name .. " at " .. plugin.dir)
                    end
                  end
                end
                vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy", modeline = false })
                -- lazy.nvim schedules its report of a failed init or config; this
                -- is queued after those of the plugins VeryLazy loaded.
                vim.schedule(function()
                  local lualine = Config.plugins["lualine.nvim"]
                  local out = io.stdout
                  local languages, queries, unread = {}, {}, {}
                  for _, path in ipairs(vim.api.nvim_get_runtime_file("parser/*", true)) do
                    languages[vim.fn.fnamemodify(path, ":t:r")] = true
                  end
                  for lang in pairs(languages) do
                    for _, path in ipairs(vim.api.nvim_get_runtime_file("queries/" .. lang .. "/*.scm", true)) do
                      queries[lang .. " " .. vim.fn.fnamemodify(path, ":t:r")] = true
                    end
                  end
                  for query in pairs(queries) do
                    local lang, name = query:match("^(%S+) (%S+)$")
                    local read, err = pcall(vim.treesitter.query.get, lang, name)
                    if not read then
                      table.insert(unread, query .. ": " .. tostring(err))
                    end
                  end
                  table.sort(unread)
                  out:write(("\ntreesitter parsers: %d, queries: %d\n"):format(vim.tbl_count(languages), vim.tbl_count(queries)))
                  for _, line in ipairs(unread) do
                    out:write("unread query: " .. line .. "\n")
                  end
                  table.sort(unmapped)
                  out:write(("\ndev plugins mapped back to their spec: %d\n"):format(mapped))
                  for _, line in ipairs(unmapped) do
                    out:write("unmapped: " .. line .. "\n")
                  end
                  for _, msg in ipairs(failures) do
                    out:write("lazy.nvim: " .. msg .. "\n")
                  end
                  if not (lualine and lualine._.loaded) then
                    out:write("lualine.nvim did not load on VeryLazy\n")
                  end
                  local ok = mapped > 0
                    and #unmapped == 0
                    and #failures == 0
                    and next(queries) ~= nil
                    and #unread == 0
                    and lualine
                    and lualine._.loaded ~= nil
                  out:write(ok and "lazyvim-startup: ok\n" or "lazyvim-startup: failed\n")
                  vim.cmd(ok and "qa!" or "cq!")
                end)
              end,
            })
          '';
        in
        pkgs.runCommand "lazyvim-startup" { } ''
          export HOME=$TMPDIR/home
          data=$HOME/.local/share/nvim
          mkdir -p "$HOME/.config" "$data/site" "$data/lazy"
          cp -RL ${files}/.config/nvim "$HOME/.config/nvim"
          chmod -R u+w "$HOME/.config/nvim"
          for entry in ${files}/.local/share/nvim/site/*; do
            ln -s "$entry" "$data/site/"
          done
          ln -s ${files}/.local/share/nvim/site/pack/hm/start/lazy.nvim "$data/lazy/lazy.nvim"
          cd "$TMPDIR"
          status=0
          timeout 50 ${lib.getExe home.programs.neovim.finalPackage} --headless \
            --cmd "luafile ${probe}" > log 2>&1 || status=$?
          if [ "$status" -ne 0 ] || ! grep -qx 'lazyvim-startup: ok' log; then
            cat log
            echo "lazyvim-startup: nvim exited $status" >&2
            exit 1
          fi
          grep -E '^(dev plugins|treesitter parsers|lazyvim-startup)' log
          touch $out
        '';
    };
}
