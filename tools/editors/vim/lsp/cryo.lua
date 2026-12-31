-- The Cryo language server in Neovim 0.11 or later: `vim.lsp.enable('cryo')` starts it.
return {
  cmd = { 'cryolsp' },
  filetypes = { 'cryo' },
  root_markers = { 'cryoconfig' },
}
