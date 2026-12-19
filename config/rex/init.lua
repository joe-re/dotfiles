-- Rex config, migrated from tmux and iTerm2.

-- tmux (prefix ctrl+t)
rex.bind("ctrl+t>ctrl+t", "pane.send_key", { key = "ctrl+t" })
rex.bind("ctrl+t>r", "client.config.reload")
rex.bind("ctrl+t>shift+\\", "pane.split", { direction = "right" })
rex.bind("ctrl+t>-", "pane.split", { direction = "down" })
rex.bind("ctrl+t>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+t>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+t>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+t>l", "pane.focus", { direction = "right" })
rex.bind("ctrl+t>shift+k", "pane.resize", { amount = 10, direction = "up" })
rex.bind("ctrl+t>shift+j", "pane.resize", { amount = 10, direction = "down" })
rex.bind("ctrl+t>shift+h", "pane.resize", { amount = 10, direction = "left" })
rex.bind("ctrl+t>shift+l", "pane.resize", { amount = 10, direction = "right" })

-- tmux `bind -r`: ctrl+t then ctrl+r enters repeat mode; enter or escape leaves it
rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+t>ctrl+r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")
rex.bind("repeat/shift+k", "pane.resize", { amount = 10, direction = "up" })
rex.bind("repeat/shift+j", "pane.resize", { amount = 10, direction = "down" })
rex.bind("repeat/shift+h", "pane.resize", { amount = 10, direction = "left" })
rex.bind("repeat/shift+l", "pane.resize", { amount = 10, direction = "right" })

-- iTerm2 GlobalKeyMap: shift+enter sends a newline (0x0a, ctrl+j)
rex.bind("shift+enter", "pane.send_key", { key = "ctrl+j" })

-- Copy mode, entered as in tmux (shift+cmd+c still works)
rex.bind("ctrl+t>[", "pane.copy_mode.enter")

-- Sessions and sidebar
rex.bind("ctrl+t>b", "client.sidebar.toggle")
rex.bind("ctrl+t>s", "session.switch")
rex.bind("ctrl+t>shift+c", "session.new")
rex.bind("ctrl+t>shift+n", "session.next")
rex.bind("ctrl+t>shift+p", "session.previous")

-- Tabs
rex.bind("ctrl+t>c", "client.tab.new")
rex.bind("ctrl+t>n", "client.tab.next")
rex.bind("ctrl+t>p", "client.tab.previous")

-- Appearance: match config/ghostty/config. init.lua cannot hold the Mac app's
-- appearance settings, so these actions apply them from the command palette
-- (or `rex do`). On a new Mac run "Import Ghostty Theme" once, then
-- "Apply Ghostty Look"; rerun the latter after changing it.

-- theme = "Solarized Dark Higher Contrast" is not built into Rex. Each import
-- adds another custom theme, so this is kept apart from apply_ghostty_look.
rex.action{
  name  = "import_ghostty_theme",
  title = "Import Ghostty Theme",
  run   = function(ctx, args)
    rex.client.queue("client.theme.import", { path = "/Applications/Ghostty.app/Contents/Resources/ghostty/themes/Solarized Dark Higher Contrast" })
  end,
}

rex.action{
  name  = "apply_ghostty_look",
  title = "Apply Ghostty Look",
  run   = function(ctx, args)
    local q = rex.client.queue
    -- theme: Ghostty uses it whatever the system appearance is
    q("client.setting.themes.dark.palette", { value = "Solarized Dark Higher Contrast" })
    q("client.setting.interface.appearance.scheme", { value = "dark" })
    -- window-theme = "ghostty"
    q("client.setting.interface.appearance.tint", { value = true })
    q("client.setting.interface.appearance.style", { value = "classic" })
    -- font-family / font-size / font-feature = -calt, -dlig, -liga
    q("client.setting.terminal.typography.font", { value = "HackGen Console NF" })
    q("client.setting.terminal.typography.size", { value = 14 })
    q("client.setting.terminal.advanced_fonts.ligatures", { value = false })
    q("client.setting.terminal.advanced_fonts.fallback_fonts", { value = "JetBrainsMono Nerd Font" })
    -- Ghostty defaults: minimum-contrast = 1, window-colorspace = srgb
    q("client.setting.terminal.colors.contrast", { value = false })
    q("client.setting.terminal.colors.display_p3", { value = false })
    -- window-padding-x/y = 0; Ghostty splits have no headers
    q("client.setting.interface.pane_padding.horizontal", { value = 0 })
    q("client.setting.interface.pane_padding.vertical", { value = 0 })
    q("client.setting.interface.panes.headers", { value = "hidden" })
    q("client.setting.interface.panes.density", { value = "compact" })
    -- macos-option-as-alt = true
    q("client.setting.terminal.keyboard.option", { value = "sends_alt" })
  end,
}
