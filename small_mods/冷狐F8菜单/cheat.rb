# -*- encoding: utf-8 -*-
# F8 作弊菜单（数量输入改为游戏原生数字窗口：左右选位、上下改数字）

class Window_GetItem < Window_Selectable
  def initialize(x, y, height, type)
    super(x, y, window_width, height)
    @shop_goods = []
    @shop_goods += $data_items  if type == 0
    @shop_goods += $data_weapons if type == 1
    @shop_goods += $data_armors  if type == 2
    @money = 0
    refresh
    select(0)
  end

  def window_width; 304; end
  def item_max; @data ? @data.size : 1; end
  def item; @data[index]; end
  def money=(money); @money = money; refresh; end
  def current_item_enabled?; enable?(@data[index]); end
  def price(item); 0; end
  def enable?(item); item && !$game_party.item_max?(item); end

  def refresh
    make_item_list
    create_contents
    draw_all_items
  end

  def make_item_list
    @data = []
    @shop_goods.compact.each do |good|
      next if good.name.to_s.strip == ""
      @data.push(good)
    end
    @data.sort_by! { |g| g.id }
  end

  def draw_item(index)
    item = @data[index]
    rect = item_rect(index)
    draw_item_name(item, rect.x, rect.y, enable?(item))
    rect.width -= 4
    draw_text(rect, item.id.to_s, 2)
  end
end

# 原生数字输入窗口（与「数値入力の処理」同款）：左右选位、上下变数字
class Window_CheatNumberInput < Window_NumberInput
  def initialize
    @message_window = nil
    super(nil)
  end

  def update_placement
    self.width = @digits_max * 20 + padding * 2
    self.height = fitting_height(1)
    self.x = (Graphics.width - width) / 2
    self.y = Graphics.height - height - 24
  end

  def start_for(number, digits)
    @digits_max = digits
    @number = number.to_i
    @index = 0
    update_placement
    create_contents
    refresh
    open
    activate
  end

  def number; @number; end

  # 这作的 Window_NumberInput 被改写过，refresh 会读 @@min/@@max
  # 自己重画，绕开那两个类变量
  def refresh
    contents.clear
    change_color(normal_color)
    str = sprintf("%0*d", @digits_max, @number)
    @digits_max.times do |i|
      rect = item_rect(i)
      rect.x += 1
      draw_text(rect, str[i, 1], 1)
    end
  end

  # 原生数字窗口不是 Window_Selectable，自己实现回调
  def set_handler(sym, m)
    @handlers ||= {}
    @handlers[sym] = m
  end

  def call_handler(sym)
    m = @handlers && @handlers[sym]
    m.call if m
  end

  def process_ok
    Sound.play_ok
    deactivate
    close
    call_handler(:ok)
  end

  def process_cancel
    Sound.play_cancel
    deactivate
    close
    call_handler(:cancel)
  end
end

class Game_Player
  alias :cheat_update :update
  def update
    cheat_update
    if Input.trigger?(:F8)
      Sound.play_ok
      SceneManager.call(Scene_Cheat)
      Window_CheatCommand::init_command_position
    end
  end
end

class Window_CheatCommand < Window_Command
  def make_command_list
    add_command("Level Up", :level)
    add_command("Gain Gold", :gold)
    add_command("Get Items", :getItems)
    add_command("Get Weapons", :getWeapons)
    add_command("Get Armors", :getArmors)
    add_command("Creative Mode", :creative)
    add_command("Cancel", :cancel)
  end

  def self.init_command_position
    @@last_command_symbol = nil
  end

  def initialize
    super(0,0)
    @@last_command_symbol = self
  end
end

class Window_Cheat_Level < Window_CheatCommand
  def make_command_list
    add_command("1 Level", :levelUp1)
    add_command("5 Level", :levelUp5)
    add_command("10 Level", :levelUp10)
    add_command("100 Level", :levelUp100)
    add_command("Cancel", :cancel)
  end
end

class Window_Cheat_Gold < Window_CheatCommand
  def make_command_list
    add_command("100 G", :addGold100)
    add_command("1K G", :addGold1000)
    add_command("10K G", :addGold10000)
    add_command("100K G", :addGold100000)
    add_command("1M G", :addGold1000000)
    add_command("Cancel", :cancel)
  end
end

class Scene_Cheat < Scene_MenuBase
  def start
    super
    create_command_window
  end

  def create_command_window
    @cheat_window = Window_CheatCommand.new
    @cheat_window.set_handler(:level, method(:cheat_level))
    @cheat_window.set_handler(:gold, method(:cheat_gold))
    @cheat_window.set_handler(:getItems, method(:cheat_items))
    @cheat_window.set_handler(:getWeapons, method(:cheat_weapons))
    @cheat_window.set_handler(:getArmors, method(:cheat_armors))
    @cheat_window.set_handler(:creative, method(:cheat_creative))
    @cheat_window.set_handler(:cancel, method(:cheat_cancel))
  end

  # 创意模式的可靠入口：F8 菜单是引擎原生支持的键，一定能开
  def cheat_creative
    if defined?(Scene_AdminMenu)
      SceneManager.call(Scene_AdminMenu)
    else
      Sound.play_buzzer rescue nil
    end
  end

  def cheat_level
    @cheat_window.close
    @level_window = Window_Cheat_Level.new
    @level_window.set_handler(:levelUp1, method(:cheat_level_up1))
    @level_window.set_handler(:levelUp5, method(:cheat_level_up5))
    @level_window.set_handler(:levelUp10, method(:cheat_level_up10))
    @level_window.set_handler(:levelUp100, method(:cheat_level_up100))
    @level_window.set_handler(:cancel, method(:cheat_level_cancel))
  end

  def cheat_gold
    @cheat_window.close
    @gold_window = Window_Cheat_Gold.new
    @gold_window.set_handler(:addGold100, method(:cheat_add_gold100))
    @gold_window.set_handler(:addGold1000, method(:cheat_add_gold1000))
    @gold_window.set_handler(:addGold10000, method(:cheat_add_gold10000))
    @gold_window.set_handler(:addGold100000, method(:cheat_add_gold100000))
    @gold_window.set_handler(:addGold1000000, method(:cheat_add_gold1000000))
    @gold_window.set_handler(:cancel, method(:cheat_gold_cancel))
  end

  def cheat_getItem(type)
    @cheat_window.close
    @item_window = Window_GetItem.new(0, 0, 320, type)
    @item_window.set_handler(:ok,     method(:on_buy_ok))
    @item_window.set_handler(:cancel, method(:on_buy_cancel))
    @item_window.show.activate
  end

  def cheat_items;   cheat_getItem(0); end
  def cheat_weapons; cheat_getItem(1); end
  def cheat_armors;  cheat_getItem(2); end

  # 打开原生数字窗口
  def on_buy_ok
    @item = @item_window.item
    @item_window.hide
    start_number_input
  end

  def start_number_input
    max = max_buy
    if max.nil? || max <= 0
      @item_window.show.activate
      return
    end
    digits = [max.to_s.length, 1].max
    start = 0
    unless @num_window
      @num_window = Window_CheatNumberInput.new
      @num_window.set_handler(:ok,     method(:on_number_ok))
      @num_window.set_handler(:cancel, method(:on_number_cancel))
    end
    @num_window.start_for(start, digits)
  end

  # 注意：不能在窗口自己的 update 里 dispose，否则后面 update_cursor 会崩
  def close_number_input
    @num_window.close if @num_window
  end

  def on_number_ok
    n = @num_window ? @num_window.number : 0
    close_number_input
    n = [n, max_buy].min
    $game_party.gain_item(@item, n) if n > 0
    @item_window.show.activate
    @item_window.refresh
  end

  def on_number_cancel
    close_number_input
    @item_window.show.activate
  end

  def on_buy_cancel
    @item_window.close
    return_scene
  end

  def terminate
    super
    [@num_window, @item_window].each do |w|
      (w.dispose rescue nil) if w
    end
  end

  def max_buy
    max = $game_party.max_item_number(@item) - $game_party.item_number(@item)
    [max, 0].max
  end

  def cheat_cancel
    @cheat_window.close
    return_scene
  end

  def cheat_level_cancel
    @level_window.close
    return_scene
  end

  def cheat_gold_cancel
    @gold_window.close
    return_scene
  end

  def cheat_level_up
    $game_player.actor.level_up unless $game_player.actor.max_level?
  end

  def cheat_level_up1
    cheat_level_up
    @level_window.close
    return_scene
  end

  def cheat_level_up5
    5.times { cheat_level_up }
    @level_window.close
    return_scene
  end

  def cheat_level_up10
    10.times { cheat_level_up }
    @level_window.close
    return_scene
  end

  def cheat_level_up100
    100.times { cheat_level_up }
    @level_window.close
    return_scene
  end

  def check_max_gold(gold)
    $game_party.gold + gold >= $game_party.max_gold
  end

  def add_gold(amount)
    if check_max_gold(amount)
      $game_party.gain_gold($game_party.max_gold - $game_party.gold)
    else
      $game_party.gain_gold(amount)
    end
  end

  def cheat_add_gold100;     add_gold(100);     @gold_window.close; return_scene; end
  def cheat_add_gold1000;    add_gold(1000);    @gold_window.close; return_scene; end
  def cheat_add_gold10000;   add_gold(10000);   @gold_window.close; return_scene; end
  def cheat_add_gold100000;  add_gold(100000);  @gold_window.close; return_scene; end
  def cheat_add_gold1000000; add_gold(1000000); @gold_window.close; return_scene; end
end
