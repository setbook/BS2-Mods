# encoding: utf-8
# 让格林（actor 1）能用所有敌人的技能（敌人行动列表里的全部技能）
module ConaproGreenEnemySkills
  ACTOR_ID = 1

  def self.skill_ids
    @skill_ids ||= begin
      ids = []
      ($data_enemies || []).each do |e|
        next unless e
        (e.actions || []).each do |a|
          sid = a.skill_id.to_i
          ids << sid if sid > 0 && $data_skills && $data_skills[sid]
        end
      end
      ids.uniq.sort
    end
  rescue Exception
    []
  end

  module Mixin
    def added_skills
      base = super
      begin
        if id == ConaproGreenEnemySkills::ACTOR_ID
          return base | ConaproGreenEnemySkills.skill_ids
        end
      rescue Exception
      end
      base
    end
  end
end

begin
  if defined?(Game_Actor) && Game_Actor.respond_to?(:prepend)
    unless Game_Actor.ancestors.include?(ConaproGreenEnemySkills::Mixin)
      Game_Actor.prepend(ConaproGreenEnemySkills::Mixin)
    end
  end
rescue Exception
end
