# encoding: utf-8
# =============================================================================
# 周回水晶常显 — 图书馆（Map101 図書室の夢）事件11 永远显示
#
# 原版条件：页0 需要开关 514（ゲームクリア），页1 需要 524（Ｇクリア済み）。
# 没通关的存档看不到水晶，进不了下一周目。
# 这里强制返回页0，任何存档、任何进度都能交互开启下一周目（CE201）。
# =============================================================================
module JourneyCrystal
  MAP_ID   = 101
  EVENT_ID = 11

  def self.log(m)
    (ModLoader.log("[crystal] #{m}") rescue nil)
  end

  def self.install
    return if @installed
    @installed = true
    unless defined?(Game_Event)
      log("Game_Event 未定义，跳过")
      return
    end
    Game_Event.class_eval do
      unless method_defined?(:crystal_find_proper_page)
        alias_method :crystal_find_proper_page, :find_proper_page
      end
      def find_proper_page
        if (@map_id rescue 0) == JourneyCrystal::MAP_ID &&
           (@event.id rescue 0) == JourneyCrystal::EVENT_ID
          ev = (@event rescue nil)
          return (ev.pages[0] rescue nil) if ev
        end
        crystal_find_proper_page
      end
    end
    log("installed (map #{MAP_ID} event #{EVENT_ID} always visible)")
  end
end

JourneyCrystal.install
