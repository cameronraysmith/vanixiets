{ inputs, ... }:
{
  flake.modules = {
    homeManager.neovim.programs.neovim = {
      enable = true;
      withPython3 = false;
      withRuby = false;
    };

    homeManager.development =
      {
        pkgs,
        config,
        lib,
        ...
      }:
      {
        imports = [ inputs.lazyvim-nix.homeManagerModules.default ];

        programs.lazyvim = {
          enable = true;

          # Suppress per-machine `trace: <plugin>: Using source (...)` lines
          # emitted by lazyvim-nix's plugin-resolution debug helper. With clan's
          # multi-machine evaluation each NixOS configuration re-instantiates
          # the lazyvim module against its own pkgs, firing these traces once
          # per machine and dominating `nix flake check` output. The upstream
          # option short-circuits the trace helper to identity, recovering
          # readable check output without affecting plugin resolution.
          ignoreBuildNotifications = true;

          pluginSource = "nixpkgs";

          installCoreDependencies = true;

          # git_config and fish are added to LazyVim's runtime ensure_installed
          # by the util.dot extra (enabled below) via imperative table.insert;
          # lazyvim-nix's offline parser extractor scans only lang.* extras'
          # declarative ensure_installed, so it never provides them. Pin them
          # explicitly (option type is listOf package).
          treesitterParsers = with pkgs.vimPlugins.nvim-treesitter.grammarPlugins; [
            git_config
            fish
          ];

          extras = {
            ai.copilot.enable = true;
            coding = {
              blink.enable = true;
              mini-surround.enable = true;
              yanky.enable = true;
            };
            dap.core.enable = true;
            editor.snacks-picker.enable = true;
            lang = {
              # Held back: LazyVim looks for astro-language-server only among
              # Mason's packages, even with Mason off, and fails to find it.
              # Open: whether LazyVim.get_pkg_path() still does.
              # Next: switch it on, build checks.x86_64-linux.lazyvim-startup
              # and open an .astro file.
              astro.enable = false;
              go.enable = true;
              json.enable = true;
              # lean.nvim runs `lake serve` from whichever `lake` comes first on
              # PATH: a project's dev shell, or the elan proxy (installed by the
              # languages aggregate, languages/proof-assistants.nix) for the
              # project's `lean-toolchain`.
              lean.enable = true;
              markdown = {
                enable = true;
                installDependencies = true;
              };
              nix.enable = true;
              python.enable = true;
              tailwind.enable = true;
              tex.enable = true;
              typescript.enable = true;
              typst = {
                enable = true;
                installDependencies = true;
              };
            };
            test.core.enable = true;
            util.dot.enable = true;
          };

          extraPackages = with pkgs; [
            vimPlugins.blink-copilot
            markdown-toc
            texliveWithPackages
            typstWithPackages
            # Language server for the likec4 filetype (plugins.likec4 below).
            likec4
          ];

          config.keymaps = ''
            vim.keymap.set("n", "<leader>gj", function()
              Snacks.terminal("jjui", { cwd = LazyVim.root.git() })
            end, { desc = "jjui (Root Dir)" })
          '';

          config.options = ''
            vim.opt.number = false
            vim.opt.relativenumber = false
            vim.diagnostic.enable(false)
            -- options.lua loads before any buffer opens, so files named on
            -- the command line get these filetypes too.
            vim.filetype.add({ extension = { c4 = "likec4", likec4 = "likec4" } })
          '';

          config.autocmds = ''
            vim.api.nvim_create_autocmd("FileType", {
              group = vim.api.nvim_create_augroup("spell_off", { clear = true }),
              pattern = { "text", "plaintex", "typst", "gitcommit", "markdown" },
              callback = function()
                vim.opt_local.spell = false
              end,
            })
            -- When Neovim starts on the dashboard, open the explorer
            -- <leader>e opens beside it. A start with no file argument can
            -- still show content (piped text, -c, a session), so the test is
            -- the dashboard's own buffer; a headless start has no UI.
            if vim.fn.argc(-1) == 0 and #vim.api.nvim_list_uis() > 0 then
              vim.schedule(function()
                if vim.bo.filetype == "snacks_dashboard" then
                  Snacks.explorer({ cwd = LazyVim.root() })
                end
              end)
            end
          '';

          plugins = {
            # deno fmt keeps GFM task lists, and with --prose-wrap preserve
            # (its default, always, joins lines) one sentence per line. The
            # markdown extra's marksman is not cached for aarch64-darwin, so
            # markdown-oxide, from homeManager.language-servers, serves instead,
            # only under a .moxide.toml as in omp's lsp.yml (omp/default.nix).
            markdown = ''
              return {
                {
                  "stevearc/conform.nvim",
                  opts = function(_, opts)
                    opts.formatters_by_ft = opts.formatters_by_ft or {}
                    opts.formatters_by_ft.markdown = { "deno_fmt" }
                    opts.formatters = opts.formatters or {}
                    opts.formatters.deno_fmt = { append_args = { "--prose-wrap", "preserve" } }
                  end,
                },
                {
                  "neovim/nvim-lspconfig",
                  opts = {
                    servers = {
                      marksman = { enabled = false },
                      markdown_oxide = {
                        mason = false,
                        root_markers = { ".moxide.toml" },
                        workspace_required = true,
                      },
                    },
                  },
                },
              }
            '';

            # LazyVim names catppuccin/nvim "catppuccin", but lazy.nvim
            # identifies a dev plugin by the folder its Lua modules sit in,
            # and lazyvim-nix names that folder after the repository, "nvim".
            # Under any other name require("catppuccin...") returns the module
            # without loading the plugin, so its setup() and opts never run.
            # lazy.nvim also guesses the module whose setup() it calls from
            # that name, and "nvim" matches none, so main says which.
            catppuccin = ''
              return {
                "catppuccin/nvim",
                name = "nvim",
                main = "catppuccin",
              }
            '';

            # lean.nvim calls on_imports_out_of_date on every diagnostics report
            # saying "Imports are out of date and must be rebuilt", and its
            # default opens a vim.ui.select prompt each time. The no-op keeps
            # the stale state in the infoview only; rebuild with `lake build`
            # and `:LeanRestartFile`.
            lean = ''
              return {
                "Julian/lean.nvim",
                opts = {
                  on_imports_out_of_date = function() end,
                },
              }
            '';

            # nil's autoArchive = false: no prompt and no network fetch for
            # missing flake inputs; nil loads only inputs already in the store.
            nil = ''
              return {
                {
                  "neovim/nvim-lspconfig",
                  opts = {
                    servers = {
                      nil_ls = {
                        settings = {
                          ["nil"] = {
                            nix = {
                              flake = { autoArchive = false },
                            },
                          },
                        },
                      },
                    },
                  },
                },
              }
            '';

            snacks = ''
              return {
                "folke/snacks.nvim",
                opts = {
                  picker = {
                    sources = {
                      files = { hidden = true },
                      grep = { hidden = true },
                    },
                  },
                },
              }
            '';

            lazyvim = ''
              return {
                {
                  "LazyVim/LazyVim",
                  opts = {
                    colorscheme = "catppuccin",
                  },
                },
              }
            '';

            # Plain marks for a terminal that draws no private-use glyphs,
            # each set through a plugin spec's opts.
            plain-glyphs = lib.mkIf (!(config.vanixiets.terminal.drawsPrivateUseGlyphs or true)) (
              builtins.readFile ./plain-glyphs.lua
            );

            treesitter = ''
              return {
                "nvim-treesitter/nvim-treesitter",
                opts = {
                  auto_install = false,
                },
              }
            '';

            blink = ''
              return {
                {
                  "saghen/blink.cmp",
                  opts = {
                    fuzzy = {
                      implementation = "lua",
                    },
                  },
                },
              }
            '';

            # nvim-lspconfig ships no likec4 configuration, so the server spec
            # carries the whole vim.lsp.config definition.
            likec4 = ''
              return {
                {
                  "neovim/nvim-lspconfig",
                  opts = {
                    servers = {
                      likec4 = {
                        mason = false,
                        cmd = { "likec4", "lsp", "--stdio" },
                        filetypes = { "likec4" },
                        root_markers = { "likec4.config.json", ".git" },
                      },
                    },
                  },
                },
              }
            '';
          };
        };
      };
  };
}
