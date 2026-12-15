-- Config thật nằm ở ~/dotfiles/wezterm/wezterm.lua (file này chỉ chuyển hướng)
local wezterm = require 'wezterm'
local f = wezterm.home_dir .. '/dotfiles/wezterm/wezterm.lua'
wezterm.add_to_config_reload_watch_list(f)
return dofile(f)
