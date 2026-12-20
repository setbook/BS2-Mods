# 冷狐作弊道具：进入地图时自动发放（已有就不再发）
module ConaproCheatItems
  IDS = [995, 996, 997, 998, 999]
  def self.grant
    return unless $game_party && $data_items
    got = 0
    IDS.each do |id|
      it = $data_items[id]
      next unless it
      next if $game_party.item_number(it) > 0
      $game_party.gain_item(it, 1)
      got += 1
    end
    return if got == 0
    begin
      File.open("cheat_items.log", "a") { |f| f.puts "[#{Time.now}] 发放 #{got} 个作弊道具" }
    rescue
    end
  rescue => e
    begin
      File.open("cheat_items.log", "a") { |f| f.puts "[#{Time.now}] 出错: #{e.message}" }
    rescue
    end
  end
end

if defined?(Scene_Map)
  class Scene_Map
    unless method_defined?(:conapro_cheat_start)
      alias conapro_cheat_start start
    end
    def start
      conapro_cheat_start
      ConaproCheatItems.grant
    end
  end
end
