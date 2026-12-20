# 狂鸟不唱歌（纯动态版）
#
# 进度（進行度，变量 11）≥ 10 时，CE34「ヒロインイベント進行」原本会打开
#   222 パンプキン殺害
#   484 ジャブの世界
# 484 打开后，各地图事件页会切换到 484 条件页（多为空页），NPC 消失、地图被替换。
#
# 动态做法（不改任何数据文件）：
#   1. 加载时在内存里把 $data_common_events[34] 的这两条 [121] 指令删掉；
#   2. 运行时再阻止开关 484 被置 ON（保险）。
#
# 「听她歌唱」是契约菜单里的普通歌曲演出（CE208），与此无关。
module NoJabWorld
  SWITCH_ID = 484

  def self.log(msg)
    (ModLoader.log("[no-jab-world] #{msg}") rescue nil)
  end

  # 内存里改 CE34：删掉 [222,222,0] 与 [484,484,0]
  def self.patch_ce34
    ces = $data_common_events
    return unless ces && ces[34] && ces[34].list
    list = ces[34].list
    before = list.size
    list.reject! do |cmd|
      cmd.code == 121 && (cmd.parameters == [222, 222, 0] || cmd.parameters == [484, 484, 0])
    end
    log("CE34 patched #{before} -> #{list.size}")
  rescue Exception => e
    log("CE34 patch error #{e.class}: #{e.message}")
  end

  def self.install
    return if @installed
    @installed = true
    patch_ce34
    unless defined?(Game_Switches) && Game_Switches.method_defined?(:[]=)
      log("Game_Switches not ready")
      return
    end
    Game_Switches.class_eval do
      unless method_defined?(:no_jab_world_set)
        alias_method :no_jab_world_set, :[]=
      end
      def []=(switch_id, value)
        if switch_id == NoJabWorld::SWITCH_ID && value
          NoJabWorld.log("blocked switch #{switch_id} ON")
          return
        end
        no_jab_world_set(switch_id, value)
      end
    end
    log("installed")
  end
end

NoJabWorld.install
