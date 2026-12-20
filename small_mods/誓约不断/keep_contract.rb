# 誓约永不断
# 游戏里解除契约只有一条路：CE34「ヒロインイベント進行」在篝火/归还/全灭时
# 调用 $game_party.remove_spirit(id) 把伙伴从誓约列表里删掉（H 场景会改写
# 剧情开关，随后这次刷新就顺手把契约对象清空）。
# 这里把 remove_spirit 变成空操作：剧情开关照常推进、事件照常播，
# 只是不再把人从誓约里删掉。
module KeepContract
  LIST_DIR = "Mods/keep_contract.log"

  def self.log(msg)
    (ModLoader.log("[keep-contract] #{msg}") rescue nil)
  end

  def self.install
    return if @installed
    @installed = true
    unless defined?(Game_Party) && Game_Party.method_defined?(:remove_spirit)
      log("Game_Party#remove_spirit not found")
      return
    end
    Game_Party.class_eval do
      unless method_defined?(:remove_spirit_keep_contract)
        alias_method :remove_spirit_keep_contract, :remove_spirit
      end
      def remove_spirit(actor_id)
        KeepContract.log("blocked remove_spirit(#{actor_id}) - contract kept")
        nil
      end
    end
    log("installed")
  end
end

KeepContract.install
