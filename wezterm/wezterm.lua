-- Cấu hình WezTerm (chuyển từ wt-settings.json của gói pwsh-setup)
local wezterm = require 'wezterm'
local config = wezterm.config_builder()
local home = wezterm.home_dir
local is_windows = wezterm.target_triple:find('windows') ~= nil

-- Shell mặc định, mở tại thư mục user. Windows: PowerShell 7; Linux: shell đăng nhập của user (bash)
config.default_cwd = home
if is_windows then
  config.default_prog = { 'pwsh.exe', '-NoLogo' }
  config.launch_menu = {
    { label = 'PowerShell 7',       args = { 'pwsh.exe', '-NoLogo' } },
    { label = 'Windows PowerShell', args = { 'powershell.exe', '-NoLogo' } },
    { label = 'Command Prompt',     args = { 'cmd.exe' } },
  }
end

-- Font: JetBrainsMono Nerd Font Propo, dự phòng Cascadia Code và icon Nerd Font
config.font = wezterm.font_with_fallback {
  'JetBrainsMono Nerd Font Propo',
  'Cascadia Code',
  'Symbols Nerd Font Mono',
}
config.font_size = 10

-- Bảng màu Ubuntu
config.colors = {
  foreground = '#FFFFFF',
  background = '#300A24',
  cursor_bg = '#FFFFFF',
  cursor_border = '#FFFFFF',
  selection_bg = '#FFFFFF',
  selection_fg = '#300A24',
  ansi    = { '#171421', '#C21A23', '#26A269', '#A2734C', '#0037DA', '#881798', '#3A96DD', '#CCCCCC' },
  brights = { '#767676', '#C01C28', '#26A269', '#A2734C', '#08458F', '#A347BA', '#2C9FB3', '#F2F2F2' },
}

-- Ảnh nền bầu trời sao (độ sáng 7%: thấp hơn thì sao mờ thành vệt bụi xám)
config.background = {
  { source = { Color = '#000000' }, width = '100%', height = '100%' },
  {
    source = { File = home .. '/backgroud image/pexels-kaip-1341279.jpg' },
    hsb = { brightness = 0.07 },
    horizontal_align = 'Center',
    vertical_align = 'Middle',
    width = 'Cover',
    height = 'Cover',
  },
}

config.window_padding = { left = 6, right = 6, top = 4, bottom = 4 }
config.hide_tab_bar_if_only_one_tab = true
config.use_fancy_tab_bar = false
config.audible_bell = 'Disabled'

-- Hiệu năng: render bằng GPU (WebGpu) thay vì OpenGL, tắt animation/nháy con trỏ
config.front_end = 'WebGpu'
config.webgpu_power_preference = 'HighPerformance'
config.max_fps = 120
config.animation_fps = 1
config.cursor_blink_rate = 0
config.scrollback_lines = 5000

-- Mở cửa sổ ở chế độ phóng to
wezterm.on('gui-startup', function(cmd)
  local _, _, window = wezterm.mux.spawn_window(cmd or {})
  window:gui_window():maximize()
end)

-- Phím tắt giống Windows Terminal
local act = wezterm.action
config.keys = {
  -- Ctrl+C: có bôi đen thì copy, không thì gửi Ctrl+C (dừng lệnh)
  { key = 'c', mods = 'CTRL', action = wezterm.action_callback(function(window, pane)
      local sel = window:get_selection_text_for_pane(pane)
      if sel and sel ~= '' then
        window:perform_action(act.CopyTo 'Clipboard', pane)
        window:perform_action(act.ClearSelection, pane)
      else
        window:perform_action(act.SendKey { key = 'c', mods = 'CTRL' }, pane)
      end
    end) },
  { key = 'v', mods = 'CTRL',       action = act.PasteFrom 'Clipboard' },
  { key = 'f', mods = 'CTRL|SHIFT', action = act.Search 'CurrentSelectionOrEmptyString' },
  { key = 'd', mods = 'ALT|SHIFT',  action = act.SplitHorizontal { domain = 'CurrentPaneDomain' } },
  { key = '-', mods = 'ALT|SHIFT',  action = act.SplitVertical { domain = 'CurrentPaneDomain' } },
  { key = 't', mods = 'CTRL|SHIFT', action = act.SpawnTab 'CurrentPaneDomain' },
  { key = 'l', mods = 'ALT',        action = act.ShowLauncher },
}

return config
