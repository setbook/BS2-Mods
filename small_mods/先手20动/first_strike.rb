# encoding: utf-8
# =============================================================================
# 先手20动 — 格林（主角）战斗第一回合连续行动 20 次
#
#   1. 战斗开始时格林 AP 直接满（先手，优先级高于洛德）
#   2. 第一回合 make_action_times 返回 20（20 个行动槽）
#   3. 每次行动结束把 AP 重新灌满，直到 20 个行动全部用掉
#   4. 第二回合起恢复正常
#   5. 战斗中按 F9 可以提前结束剩余行动（不用打完 20 次）
# =============================================================================
module FirstStrike
  ACTOR_ID = 2      # 格林
  TIMES    = 20     # 第一回合行动次数

  def self.log(m)
    (ModLoader.log("[fs] #{m}") rescue nil)
  end

  def self.install
    return if @installed
    @installed = true
    unless defined?(Game_Battler) && defined?(ATB)
      log("Game_Battler/ATB 未定义，跳过")
      return
    end
    Game_Battler.class_eval do
      unless method_defined?(:fs_on_battle_start)
        alias_method :fs_on_battle_start, :on_battle_start
      end
      def on_battle_start
        fs_on_battle_start
        if self.is_a?(Game_Actor) && self.id == FirstStrike::ACTOR_ID
          @fs_left = FirstStrike::TIMES
          @ap = ATB::MAX_AP
          FirstStrike.log("battle start: AP filled, #{FirstStrike::TIMES} actions armed")
        end
      rescue Exception => e
        FirstStrike.log("on_battle_start error: #{e.class}: #{e.message}")
      end

      unless method_defined?(:fs_make_action_times)
        alias_method :fs_make_action_times, :make_action_times
      end
      def make_action_times
        if @fs_left && @fs_left > 0
          FirstStrike.log("make_action_times -> #{@fs_left}")
          @fs_left
        else
          fs_make_action_times
        end
      rescue Exception => e
        FirstStrike.log("make_action_times error: #{e.class}: #{e.message}")
        fs_make_action_times
      end

      unless method_defined?(:fs_on_action_end)
        alias_method :fs_on_action_end, :on_action_end
      end
      def on_action_end
        fs_on_action_end
        if @fs_left && @fs_left > 0
          @fs_left -= 1
          @ap = ATB::MAX_AP
          FirstStrike.log("action done, #{@fs_left} left, AP refilled")
        end
      rescue Exception => e
        FirstStrike.log("on_action_end error: #{e.class}: #{e.message}")
      end
    end

    log("installed (actor #{ACTOR_ID}, #{TIMES} actions)")
  end
end

FirstStrike.install
