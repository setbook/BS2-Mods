# 等级战力缩放（全等级连续）：伤害/减伤/经验需求 共用同一条曲线
module ConaproPower
  HERO_ID     = 2
  SCALE_LEVEL = 500.0
  MAX_MULT    = 200.0

  # 所有等级都生效：1级×1，500级×200，二次曲线
  def self.mult(level)
    lv = level.to_f
    return 1.0 if lv <= 1
    t = (lv - 1.0) / (SCALE_LEVEL - 1.0)
    1.0 + (MAX_MULT - 1.0) * (t * t)
  end

  # 敌人对玩家的减伤（比增伤温和）
  def self.reduce(level)
    1.0 + (mult(level) - 1.0) * 0.6
  end

  # 经验需求同步放大（升级难度跟随战力）
  def self.exp_factor(level)
    mult(level)
  end
end

if defined?(Game_Battler)
  class Game_Battler
    unless method_defined?(:conapro_power_mdv)
      alias conapro_power_mdv make_damage_value
    end
    def make_damage_value(user, item)
      conapro_power_mdv(user, item)
      return unless @result && user.respond_to?(:level)
      if user.is_a?(Game_Actor) && user.id == ConaproPower::HERO_ID
        f = ConaproPower.mult(user.level)
        @result.hp_damage = (@result.hp_damage * f).to_i if @result.hp_damage > 0
      elsif is_a?(Game_Actor) && id == ConaproPower::HERO_ID
        f = ConaproPower.reduce(level)
        @result.hp_damage = (@result.hp_damage / f).to_i if @result.hp_damage > 0
      end
    rescue
    end
  end
end
