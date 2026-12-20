# encoding: utf-8
# =============================================================================
# 创意模式插件：里线解放
# 一键满足进入里线的条件（开关 517 裏ルート解放 / 518 裏アリス），
# 之后开新周目即可进入里线。
# =============================================================================
AdminMenu.register_action("[route] Unlock True Route (里线解放)", proc {
  begin
    $game_switches[517] = true   # 裏ルート解放
    $game_switches[518] = true   # 裏アリス
    $game_map.need_refresh = true
    AdminMenu.note("True route unlocked (sw 517/518 ON). Start a new loop.")
  rescue Exception => e
    AdminMenu.note("Unlock fail: #{e.class}: #{e.message}")
  end
})

AdminMenu.register_action("[route] Re-lock True Route (关闭里线)", proc {
  begin
    $game_switches[517] = false
    $game_switches[518] = false
    $game_map.need_refresh = true
    AdminMenu.note("True route locked again (sw 517/518 OFF).")
  rescue Exception => e
    AdminMenu.note("Lock fail: #{e.class}: #{e.message}")
  end
})
