# encoding: utf-8
# =============================================================================
# 插件：一给路达哟 — 逃跑选项永远可用（不变灰），逃跑必定成功
# 额外：逃跑成功后 3 秒（180 帧）内不会再触发遇敌
# 开启位置：创意模式 → Misc / Plugins
# =============================================================================
module EasyEscape
  ESCAPE_GUARD_FRAMES = 180   # 3 秒

  def self.on?
    (AdminMenu.easy_escape rescue false)
  end

  def self.install
    return if @installed
    @installed = true
    return unless defined?(BattleManager)

    class << BattleManager
      unless method_defined?(:ee_can_escape?)
        alias_method :ee_can_escape?, :can_escape?
      end
      def can_escape?
        return true if EasyEscape.on?
        ee_can_escape?
      end

      unless method_defined?(:ee_make_escape_ratio)
        alias_method :ee_make_escape_ratio, :make_escape_ratio
      end
      def make_escape_ratio
        ee_make_escape_ratio
        @escape_ratio = 1.0 if EasyEscape.on?
      end

      unless method_defined?(:ee_process_escape)
        alias_method :ee_process_escape, :process_escape
      end
      def process_escape
        if EasyEscape.on?
          begin
            @escape_ratio = 1.0
          rescue Exception
          end
        end
        result = ee_process_escape
        # 只有逃跑成功才给保护时间；同时必须原样返回成功/失败，
        # 否则逃跑成功后 SceneManager.return 已回到地图，command_escape
        # 会误以为失败并继续调用 Scene 的 refresh_status 而崩溃。
        if result && EasyEscape.on? && defined?($game_temp) && $game_temp
          $game_temp.instance_variable_set(:@ee_escape_guard, EasyEscape::ESCAPE_GUARD_FRAMES)
        end
        result
      end
    end

    if defined?(Game_Player)
      Game_Player.class_eval do
        unless method_defined?(:ee_update_encounter) || private_method_defined?(:ee_update_encounter)
          alias_method :ee_update_encounter, :update_encounter
        end
        def update_encounter
          g = ($game_temp ? ($game_temp.instance_variable_get(:@ee_escape_guard) || 0) : 0)
          if g > 0
            $game_temp.instance_variable_set(:@ee_escape_guard, g - 1)
            return
          end
          ee_update_encounter
        end
      end
    end
  end
end

EasyEscape.install

AdminMenu.register_action(proc {
  "[逃跑] 一给路达哟 (always escape) [#{AdminMenu.easy_escape ? 'ON' : 'off'}]"
}, proc {
  begin
    AdminMenu.easy_escape = !AdminMenu.easy_escape
    AdminMenu.note("Easy escape: #{AdminMenu.easy_escape ? 'ON' : 'OFF'}")
  rescue Exception => e
    AdminMenu.note("Easy escape ERR: #{e.class}: #{e.message}")
  end
  AdminMenu.refresh_scene
})

AdminMenu.register_plugin("一给路达哟", :easy_escape)
