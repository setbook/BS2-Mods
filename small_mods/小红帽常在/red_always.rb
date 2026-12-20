# 小红帽常在
# 她的 NPC 页面大多挂着「开关14 = SEN<=0」这类条件（疯狂世界才出现），
# 高 SEN 时整页条件不成立，引擎找不到可用页面，人就消失。
# 这里在「找不到合适页面」时，兜底选中立绘为 $紅 的页面，
# 于是无论 SEN 高低她都站在原地说得了话；条件本来成立的页面不受影响。
module RedAlways
  CHARSETS = ["$紅"]

  # 首次「你是谁」剧情（地图151事件38）是否已经过。
  #   false = 默认：第一次触发走「你是谁」，播完自动写入存档标记，之后不再重复
  #   true  = 强制当作已过：事件38直接走「分头行动」（想直接跳过首次剧情时用）
  STORY_151_38_DONE = false

  def self.story_done?
    return true if STORY_151_38_DONE
    # 独立开关 D 被打开过，说明已经走过「分头行动」页
    ss = ($game_self_switches rescue nil)
    return true if ss && ss[[151, 38, "D"]]
    gs = ($game_system rescue nil)
    return false unless gs
    gs.instance_variable_get(:@red_story_done) ? true : false
  end

  def self.mark_story_done!
    gs = ($game_system rescue nil)
    return unless gs
    gs.instance_variable_set(:@red_story_done, true)
  rescue Exception
  end

  def self.log(msg)
    (ModLoader.log("[red] #{msg}") rescue nil)
  end

  def self.red_page?(page)
    g = (page.graphic rescue nil)
    return false unless g
    name = g.character_name.to_s
    CHARSETS.include?(name)
  end

  def self.install
    return if @installed
    @installed = true
    unless defined?(Game_Event) && Game_Event.method_defined?(:find_proper_page)
      log("Game_Event#find_proper_page not found")
      return
    end
    Game_Event.class_eval do
      unless method_defined?(:find_proper_page_red_orig)
        alias_method :find_proper_page_red_orig, :find_proper_page
      end
      def find_proper_page
        ev = (@event rescue nil)
        # 事件38特判：首次「你是谁」剧情已过，不论 SEN 高低都走后续页。
        # 开关90（ジャック殺害）开启时事件本该消失，这里也照样返回 nil。
        if ev && (@map_id rescue 0) == 151 && (@event.id rescue 0) == 38
          return nil if ($game_switches[90] rescue false)
          if RedAlways.story_done?
            ($game_self_switches[[151, 38, "D"]] = true) if ($game_self_switches rescue false)
            return (ev.pages.reverse.find { |pg| RedAlways.red_page?(pg) } rescue nil)
          end
          # 没过首次剧情：交给原版逻辑走页0
        end
        page = find_proper_page_red_orig
        return page if page
        return nil unless ev
        # 多页 $紅 事件（地图151事件38）：页0=首次相遇「你是谁」，页1=后续「分头行动」。
        # 首次剧情已经过完，不论 SEN 高低都直接走后续页，并打上进度标记。
        mid = (@map_id rescue 0)
        eid = (@event.id rescue 0)
        sw = ($game_self_switches rescue nil)
        fallback = (ev.pages.find { |pg| RedAlways.red_page?(pg) } rescue nil)
        RedAlways.log("fallback page for event #{(@event.id rescue '?')} on map #{@map_id}") if fallback
        fallback
      end
    end
    if defined?(Game_Interpreter)
      Game_Interpreter.class_eval do
        unless method_defined?(:red_orig_update)
          alias_method :red_orig_update, :update
        end
        def update
          red_orig_update
          begin
            if @map_id == 151 && @event_id == 38 && @list && !@list.empty? &&
               @index >= @list.size - 1
              unless RedAlways.story_done?
                RedAlways.mark_story_done!
                ($game_map.need_refresh = true) rescue nil
                RedAlways.log("story done, marked red_story_done for save")
              end
            end
          rescue Exception => e
            RedAlways.log("story hook error: #{e.class}: #{e.message}")
          end
        end
      end
    end
    log("installed")
  end
end

RedAlways.install
