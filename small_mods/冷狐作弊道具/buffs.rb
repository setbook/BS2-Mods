# 作弊道具强化：附身属性暴涨、神药全恢复+不死、技能书多学禁术
module ConaproBuff
  GROWTH = 999_999
  def self.apply
    return if @done
    @done = true
    it = ($data_items && $data_items[998])
    if it
      (it.effects || []).each do |e|
        e.instance_variable_set(:@value1, GROWTH.to_f) if e.code == 42
      end
    end
    p = ($data_items && $data_items[999])
    if p
      p.effects ||= []
      p.effects << RPG::UsableItem::Effect.new(22, 998, 1.0, 0.0)
      p.effects << RPG::UsableItem::Effect.new(22, 999, 1.0, 0.0)
    end
    b = ($data_items && $data_items[995])
    if b
      b.effects ||= []
      [997, 998].each { |sk| b.effects << RPG::UsableItem::Effect.new(43, sk, 0.0, 0.0) }
    end
  rescue => e
    begin
      File.open("cheat_items.log", "a") { |f| f.puts "[#{Time.now}] buffs: #{e.message}" }
    rescue
    end
  end
end
ConaproBuff.apply
