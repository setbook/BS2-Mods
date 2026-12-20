# 解除职业学习的等级限制：任何等级都能学会全部职业技能
module ConaproUnlock
  def self.learn_all(actor)
    cid = actor.instance_variable_get(:@class_id)
    data = $data_classes && $data_classes[cid]
    return unless data
    (data.learnings || []).each { |l| actor.learn_skill(l.skill_id) }
  rescue
  end

  def self.apply_all
    $game_party.members.each { |a| learn_all(a) } if $game_party
  rescue
  end
end

if defined?(Game_Actor)
  class Game_Actor
    unless method_defined?(:conapro_unlock_init_skills)
      alias conapro_unlock_init_skills init_skills
    end
    def init_skills
      conapro_unlock_init_skills   # 先按原逻辑初始化
      ConaproUnlock.learn_all(self) # 再把等级不够的也补上
    end
  end
end

if defined?(Scene_Map)
  class Scene_Map
    unless method_defined?(:conapro_unlock_start)
      alias conapro_unlock_start start
    end
    def start
      ConaproUnlock.apply_all
      conapro_unlock_start
    end
  end
end
