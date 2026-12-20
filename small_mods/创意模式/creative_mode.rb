# 移植版：原 dazashu Creative Mode v1.0（PC ModLoader）→ 手机端纯 rb
module ModLoader
  def self.log(msg); end
end unless defined?(ModLoader)

# =============================================================================
# Creative Mode v1.0 — F2 creative-mode menu for Black Souls II
# (Module name AdminMenu retained internally for compatibility with existing
#  hooks; only the user-facing labels say "Creative Mode".)
# =============================================================================

module AdminMenu
  VERSION = "1.0.0".freeze
  TITLE   = "Creative Mode".freeze

  # ----- 插件注册表 -----
  # 子目录 plugins/*.rb 里的插件把自己的 Misc 项 push 到这里，
  # 打开 Misc 菜单时自动追加到列表末尾。
  @plugin_actions = []
  @plugin_toggles = []
  @plugin_registry = []
  class << self
    attr_reader :plugin_actions, :plugin_toggles
    def register_action(label, proc_obj)
      @plugin_actions << [label, proc_obj]
    end
    def register_toggle(label, proc_obj)
      @plugin_toggles << [label, proc_obj]
    end
    # Plugins 栏目：可开关插件登记（显示名 + 状态属性）
    def register_plugin(display_name, key)
      @plugin_registry << { :name => display_name.to_s, :key => key.to_sym } unless
        @plugin_registry.any? { |p| p[:key] == key.to_sym }
    end
    def plugin_registry
      @plugin_registry
    end
    def plugin_on?(key)
      respond_to?(key) ? !!send(key) : false
    rescue Exception
      false
    end
    def set_plugin(key, val)
      w = "#{key}="
      send(w, val) if respond_to?(w)
      # 需要立即应用到游戏的插件在这里补副作用
      case key.to_sym
      when :ring_slots
        (AdminExt.sync_equips rescue nil)
      end
      true
    rescue Exception
      false
    end
    # 插件里刷新菜单用（proc 的 self 是顶层，拿不到 Scene 的私有方法）
    def refresh_scene
      (SceneManager.scene.refresh_after_action rescue nil)
    end
  end

  begin
    GetAsyncKeyState = Win32API.new("user32", "GetAsyncKeyState", "i", "i")
  rescue Exception
    GetAsyncKeyState = nil
  end

  VK = { f2: 0x71, f3: 0x72, f4: 0x73, f5: 0x74, f6: 0x75, f7: 0x76, f9: 0x78,
           shift: 0x10, ctrl: 0x11, alt: 0x12 }.freeze

  # 打开菜单用的功能键。F2 被 MTool 的帧数显示占用，改用 F3；
  # 后面几个是兜底，任何一个没被占用都能开菜单。
  HOTKEY_SYMS = [:F5, :F3, :F4, :F6, :F7, :F9].freeze

  PARAM_NAMES = ["MaxHP", "MaxMP", "ATK", "DEF", "MAT", "MDF", "AGI", "LUK"].freeze

  # ----- toggles / persistent state -----
  @god_mode        = false
  @disable_battles = false
  @noclip          = false
  @speed_boost     = false
  @speed_amount    = 1
  @speed_hold      = false
  @hide_h          = false
  @chaos_maze      = true
  @easy_escape     = false
  @one_shot_mode   = false
  @always_crit     = false
  @always_run      = false
  @infinite_souls  = false
  @ring_slots      = false
  @no_cost_cd      = false
  @prev_keys       = {}
  @notes           = []
  @npc_index       = nil
  @covenant_index  = nil

  class << self
    attr_accessor :god_mode, :disable_battles, :noclip, :speed_boost,
                  :speed_amount, :one_shot_mode, :always_crit,
                  :always_run, :infinite_souls,
                  :ring_slots, :no_cost_cd, :speed_hold, :hide_h, :chaos_maze,
                  :easy_escape

    def clamp(v, lo, hi)
      v < lo ? lo : (v > hi ? hi : v)
    end

    # --- 進行度 (progress: how many torches on the dream door are lit) ---
    def progress_var_id
      @progress_var_id ||= begin
        id = 11
        vars = (defined?($data_system) && $data_system ? $data_system.variables : nil)
        if vars
          if vars[11].to_s !~ /進行|进度/
            hit = vars.index { |n| n.to_s =~ /進行|进度/ }
            id = hit if hit
          end
        end
        id
      end
    end

    def progress_value
      $game_variables ? ($game_variables[progress_var_id] || 0) : 0
    end

    def set_progress(val)
      id  = progress_var_id
      val = clamp(val.to_i, 0, 99)
      $game_variables[id] = val if $game_variables
      begin
        ($game_map.events.values rescue []).each { |ev| (ev.refresh rescue nil) }
      rescue Exception
      end
      note("進行度(var #{id}) -> #{val}")
      val
    end

    def key_down?(vk)
      return false unless GetAsyncKeyState
      (GetAsyncKeyState.call(vk) & 0x8000) != 0
    end

    def key_pressed?(vk)
      now = key_down?(vk)
      was = @prev_keys[vk]
      @prev_keys[vk] = now
      now && !was
    end

    # 运行时探测哪些按键符号在当前引擎里真的可用
    def hotkey_syms
      @hotkey_syms ||= HOTKEY_SYMS.select do |sym|
        begin
          Input.press?(sym)
          true
        rescue Exception
          false
        end
      end
    end

    def hotkey_down?
      syms = hotkey_syms
      unless @hotkey_logged
        @hotkey_logged = true
        (ModLoader.log("[creative] usable hotkeys: #{syms.inspect}") rescue nil)
      end
      syms.any? { |sym| (Input.press?(sym) rescue false) }
    end

    def hotkey_pressed?
      now = hotkey_down?
      was = @hotkey_was
      @hotkey_was = now
      now && !was
    end

    def update_global_keys
      @speed_boost = key_down?(VK[:shift])
    end

    def per_frame_tick
      if @infinite_souls && $game_party && $game_party.gold < 999_999_999_999
        $game_party.gain_gold(999_999_999_999 - $game_party.gold)
      end
      drain_switch_queue
    end

    # Queued switch flips — drained one per frame on Scene_Map so autorun
    # events with newly-met conditions fire individually instead of as a
    # 30+-event simultaneous cascade (which crashes BS2 hard).
    @pending_switches = []

    def queue_switches_on(ids)
      @pending_switches ||= []
      @pending_switches.concat(ids.uniq)
      note("Queued #{ids.size} switches -- flipping over ~#{ids.size} frames once you exit the menu.")
    end

    def drain_switch_queue
      @pending_switches ||= []
      return if @pending_switches.empty?
      return unless $game_switches
      sid = @pending_switches.shift
      begin
        $game_switches[sid] = true
      rescue Exception => e
        note("Switch #{sid} flip failed: #{e.class}: #{e.message}")
      end
    end

    def pending_switch_count
      @pending_switches ||= []
      @pending_switches.size
    end

    def note(msg)
      @notes.unshift(msg.to_s)
      @notes = @notes.first(10)
      ModLoader.log("[admin] #{msg}") rescue nil
    end

    def notes; @notes; end

    def categories
      [
        [:player,    "Player & Party"  ],
        [:items,     "Items"           ],
        [:skills,    "Teach Skills"    ],
        [:teleport,  "Teleport"        ],
        [:toggles,   "Toggles"         ],
        [:world,     "Misc"            ],
        [:plugins,   "Plugins"         ],
        [:debug,     "Debug"           ],
        [:close,     "Close Menu"      ],
      ]
    end

    # ---------- Lazy NPC index (scans every map for named events) ----------
    EVENT_SKIP_PATTERNS = [
      /\AEV\d+\z/,          # default unnamed events
      /\Asym(bol)?[_\d]/i,  # symbol enemies
      /\A敵|\Aシンボル|\Aenemy/i,
      /\A宝箱|\Achest|\Aitem|\Atreasure/i,
      /\A扉|\Adoor/i,
      /\A出入|\Atransfer|\A切替/i,
      /\A看板|\Asign|\Anote/i,
      /\Aテスト|\Atest|\Adebug/i,
      /\A\s*\z/,
    ].freeze

    # Treat an event as a "real, interactable NPC" only if it has at least one
    # page with trigger=0 (Action Button) AND that page contains a Show Text
    # (cmd 101) or Show Choices (cmd 102) command. That filters out symbols,
    # decorations, autorun setup events, region triggers, etc.
    def event_is_interactable?(ev)
      return false unless ev && ev.pages
      ev.pages.each do |page|
        next unless page
        next unless page.trigger == 0
        next unless page.list
        return true if page.list.any? { |cmd| cmd && (cmd.code == 101 || cmd.code == 102) }
      end
      false
    end

    def clean_event_name(raw)
      # Strip BS2 state-condition tags like <uninhibited>, <crouching>, <lewd>
      cleaned = raw.to_s.gsub(/<[^>]*>/, "").strip
      cleaned.empty? ? raw.to_s.strip : cleaned
    end

    # ---- Translation table for BS2 character / state names. ----
    # Extend at will: leftmost is the Japanese form, right is the English
    # display form. clean_event_name() looks up here BEFORE giving up.
    TRANSLATIONS = {
      # ----- Carroll cast -----
      "アリス"          => "Alice",
      "リトルアリス"    => "Little Alice",
      "白の女王"        => "White Queen",
      "ハートの女王"    => "Queen of Hearts",
      "赤の女王"        => "Red Queen",
      "白の王"          => "White King",
      "黒の王"          => "Black King",
      "ハートの王"      => "King of Hearts",
      "帽子屋"          => "Hatter",
      "三月ウサギ"      => "March Hare",
      "ヤマネ"          => "Dormouse",
      "チェシャ猫"      => "Cheshire Cat",
      "チェシャ"        => "Cheshire",
      "公爵夫人"        => "Duchess",
      "イモムシ"        => "Caterpillar",
      "グリフォン"      => "Gryphon",
      "ニセウミガメ"    => "Mock Turtle",
      "白ウサギ"        => "White Rabbit",
      "ハンプティ"      => "Humpty",
      "ダンプティ"      => "Dumpty",
      "ハンプティダンプティ" => "Humpty Dumpty",
      "リドル"          => "Liddell",
      "ドジソン"        => "Dodgson",
      "ジャバウォック"  => "Jabberwock",
      "ジャブジャブ"    => "Jubjub",
      "バンダースナッチ" => "Bandersnatch",
      # ----- Peter Pan / Neverland -----
      "ピーター"        => "Peter",
      "ピーターパン"    => "Peter Pan",
      "ティンカーベル"  => "Tinker Bell",
      "ウェンディ"      => "Wendy",
      "フック船長"      => "Captain Hook",
      "スミー"          => "Smee",
      # ----- Common BS2 NPC roles -----
      "兵卒"            => "Soldier",
      "兵士"            => "Soldier",
      "村人"            => "Villager",
      "商人"            => "Merchant",
      "店員"            => "Shopkeeper",
      "鍛冶屋"          => "Blacksmith",
      "司祭"            => "Priest",
      "修道女"          => "Nun",
      "騎士"            => "Knight",
      "医者"            => "Doctor",
      "看護"            => "Nurse",
      "看護師"          => "Nurse",
      "宿屋"            => "Innkeeper",
      "警備"            => "Guard",
      "警備兵"          => "Guard",
      "盗賊"            => "Thief",
      "魔女"            => "Witch",
      "妖精"            => "Fairy",
      "幽霊"            => "Ghost",
      "少女"            => "Girl",
      "少年"            => "Boy",
      "女"              => "Woman",
      "男"              => "Man",
      "女性"            => "Woman",
      "男性"            => "Man",
      "母親"            => "Mother",
      "父親"            => "Father",
      "子供"            => "Child",
      "老人"            => "Old man",
      "老婆"            => "Old woman",
      "茶"              => "Tea",
      "茶会"            => "Tea Party",
      # ----- State / condition tags (the <...> markers) -----
      "通常"            => "normal",
      "服従"            => "submissive",
      "寵愛"            => "favored",
      "堕落"            => "fallen",
      "狂気"            => "mad",
      "純愛"            => "pure",
      "疲弊"            => "exhausted",
      "発情"            => "aroused",
      "妊娠"            => "pregnant",
      "病気"            => "sick",
      "回想"            => "memory",
      "思い出"          => "memory",
    }.freeze

    # Try to translate a Japanese-flavored name into something readable.
    # Returns the original string if no token matches.
    def translate_name(s)
      return s if s.nil? || s.empty?
      out = s.dup
      # Longest-first key replacement so multi-char tokens win over short ones
      keys = TRANSLATIONS.keys.sort_by { |k| -k.length }
      keys.each do |k|
        out = out.gsub(k, TRANSLATIONS[k])
      end
      out.strip
    end

    def npc_index
      return @npc_index if @npc_index
      @npc_index = []
      return @npc_index unless $data_mapinfos
      seen = {}                                  # dedup (map_id, name) keys
      $data_mapinfos.each do |map_id, info|
        next unless info && info.name && !info.name.empty?
        path = sprintf("Data/Map%03d.rvdata2", map_id)
        map = (load_data(path) rescue nil)
        next unless map && map.events
        map.events.each do |_eid, ev|
          next unless ev && ev.name && !ev.name.strip.empty?
          raw = ev.name.strip
          next if EVENT_SKIP_PATTERNS.any? { |re| re =~ raw }
          next unless event_is_interactable?(ev)
          name = clean_event_name(raw)
          translated = translate_name(name)
          map_translated = translate_name(info.name)
          key = [map_id, translated]
          next if seen[key]
          seen[key] = true
          @npc_index << {
            :map_id        => map_id,
            :map_name      => map_translated,
            :event_name    => translated,     # what we show
            :event_name_jp => name,            # original
            :x             => ev.x,
            :y             => ev.y,
          }
        end
      end
      @npc_index.sort_by! { |e| [e[:map_name].to_s, e[:event_name].to_s] }
      note("NPC index: #{@npc_index.size} NPC(s)")
      @npc_index
    rescue Exception => e
      note("NPC scan failed: #{e.class}: #{e.message}")
      @npc_index = []
    end

    def covenant_index
      return @covenant_index if @covenant_index
      spirit_actor_ids = []
      if defined?(Spirits) && Spirits.respond_to?(:actor_id)
        (1..100).each do |sid|
          aid = (Spirits.actor_id(sid) rescue 0)
          spirit_actor_ids << aid if aid && aid > 0
        end
      end
      spirit_actor_ids.uniq!
      spirit_names = spirit_actor_ids.map { |aid|
        a = ($data_actors[aid] rescue nil)
        a && a.name.to_s.strip.empty? ? nil : (a && a.name)
      }.compact
      list = npc_index.select { |entry|
        nm = entry[:event_name].to_s
        spirit_names.any? { |sn| !sn.to_s.empty? && (nm == sn || nm.include?(sn)) }
      }
      @covenant_index = list
      note("Covenant locations found: #{list.size}")
      @covenant_index
    end

    # ---------- H-scene gallery: find recall/scene unlock switches by name ---
    # Narrow patterns only — generic words like "scene"/"memory"/"解放" match
    # hundreds of unrelated story switches and freeze the game when bulk-flipped.
    HSCENE_PATTERNS = ["回想", "思い出", "ぺろぺろ", "ｈシーン", "hシーン"].freeze
    HSCENE_HARD_CAP = 100  # if more matches than this, abort and report

    def find_hscene_switch_ids
      return [] unless $data_system && $data_system.switches
      ids = []
      $data_system.switches.each_with_index do |nm, idx|
        next if nm.nil? || nm.empty?
        if HSCENE_PATTERNS.any? { |p| nm.include?(p) }
          ids << idx
        end
      end
      ids.reject!(&:zero?)
      ids
    end

    def unlock_hscene_gallery
      ids = find_hscene_switch_ids
      if ids.size > HSCENE_HARD_CAP
        note("H-scene unlock ABORTED: #{ids.size} matches > cap #{HSCENE_HARD_CAP} (likely false positives). Use 'Force-set switches in range' instead.")
        return 0
      end
      if ids.empty?
        note("H-scene unlock: 0 matches in switch names. BS2 likely uses event-driven gallery -- try 'Force-set switches in range'.")
        return 0
      end
      queue_switches_on(ids)
      note("H-scene unlock: queued #{ids.size} switches.")
      ids.size
    end

    # ---- Cached, pre-filtered database arrays (computed once per game session)
    # These never change at runtime so it's safe to cache forever.
    def cached_items
      @cached_items ||= ($data_items || []).reject { |i|
        i.nil? || i.id == 0 || i.name.to_s.empty?
      }.select { |i| i.itype_id != 2 }
    end

    def cached_key_items
      @cached_key_items ||= ($data_items || []).reject { |i|
        i.nil? || i.id == 0 || i.name.to_s.empty?
      }.select { |i| i.itype_id == 2 }
    end

    def cached_weapons
      @cached_weapons ||= ($data_weapons || []).reject { |i|
        i.nil? || i.id == 0 || i.name.to_s.empty?
      }
    end

    def cached_armors
      @cached_armors ||= ($data_armors || []).reject { |i|
        i.nil? || i.id == 0 || i.name.to_s.empty?
      }
    end

    def cached_skills
      @cached_skills ||= ($data_skills || []).reject { |s|
        s.nil? || s.id == 0 || s.name.to_s.empty?
      }
    end

    def cached_addable_actors
      @cached_addable_actors ||= ($data_actors || []).reject { |da|
        da.nil? || da.id == 0 || da.name.to_s.strip.empty? ||
          (da.class_id rescue 0) == 0
      }
    end
  end
end

# =============================================================================
# VirtualScroll — mixin that turns a Window_Selectable into a virtual list.
# Only the visible viewport is drawn into the bitmap; scrolling redraws.
# Avoids RGSS3's bitmap size limit (~8192 px tall) on lists with 1000+ items
# (NPC teleport, item picker, skill list, etc.) which otherwise either fail
# silently to allocate or render only the first ~290 items.
# =============================================================================
module VirtualScroll
  def page_row_max
    h = (height - standard_padding * 2)
    [h / item_height, 1].max
  end

  def contents_height
    item_height * (page_row_max + 1)
  end

  def top_row
    @vs_top_row ||= 0
    @vs_top_row
  end

  def top_row=(row)
    row = 0 if row < 0
    last = [(item_max + col_max - 1) / col_max - page_row_max, 0].max
    row = last if row > last
    if @vs_top_row != row
      @vs_top_row = row
      refresh_visible
    end
  end

  def bottom_row;          top_row + page_row_max - 1                          end
  def bottom_row=(row);    self.top_row = row - (page_row_max - 1)             end

  def item_rect(index)
    rect = Rect.new
    rect.width  = item_width
    rect.height = item_height
    rect.x = index % col_max * (rect.width + spacing)
    rect.y = (index / col_max - top_row) * item_height       # relative to viewport
    rect
  end

  def update_cursor
    if @cursor_all
      cursor_rect.set(0, 0, contents.width, page_row_max * item_height)
    elsif @index < 0 || item_max == 0
      cursor_rect.empty
    else
      ensure_cursor_visible
      cursor_rect.set(item_rect(@index))
    end
  end

  def ensure_cursor_visible
    row = @index / col_max
    self.top_row    = row if row < top_row
    self.bottom_row = row if row > bottom_row
  end

  def refresh
    # If we're mixed into a Window_Command subclass, the command list still
    # needs to be rebuilt before we can draw it. respond_to? guards keep this
    # mixin working unchanged for plain Window_Selectable subclasses too.
    clear_command_list if respond_to?(:clear_command_list, true)
    make_command_list  if respond_to?(:make_command_list,  true)
    create_contents
    refresh_visible
  end

  def refresh_visible
    return unless contents
    contents.clear
    return if item_max == 0
    start = top_row * col_max
    last  = [start + (page_row_max + 1) * col_max - 1, item_max - 1].min
    (start..last).each { |i| draw_item(i) }
  end

  def draw_all_items
    refresh_visible
  end
end

# =============================================================================
# Window_AdminNumberInput — modal numeric input
# =============================================================================
class Window_AdminNumberInput < Window_Base
  def initialize
    super(0, 0, 520, fitting_height(4))
    self.x = (Graphics.width - width) / 2
    self.y = (Graphics.height - height) / 2
    self.z = 200
    self.openness = 0
    self.back_opacity = 255       # fully opaque background
    self.opacity      = 255       # fully opaque frame
    @value = 0; @min_val = 0; @max_val = 9_999_999
    @digits = 7; @cursor = 0; @prompt = ""
    @ok_block = nil; @cn_block = nil
  end

  def setup(prompt, opts = {})
    @prompt   = prompt.to_s
    @min_val  = opts[:min]    || 0
    @max_val  = opts[:max]    || 9_999_999
    @digits   = opts[:digits] || 7
    @value    = AdminMenu.clamp(opts[:initial].to_i, @min_val, @max_val)
    @cursor   = 0
    @ok_block = opts[:on_ok]
    @cn_block = opts[:on_cancel]
    refresh; open; self.active = true
  end

  def refresh
    contents.clear
    contents.font.size = 22
    contents.draw_text(0, 0, contents.width, line_height, @prompt, 1)
    digits_str = @value.to_s.rjust(@digits, "0")
    digit_w = 32
    base_x = (contents.width - @digits * digit_w) / 2
    y = line_height + 8
    @digits.times do |i|
      x = base_x + i * digit_w
      if i == @cursor
        contents.fill_rect(x - 2, y, digit_w, line_height, Color.new(255, 255, 100, 80))
      end
      contents.draw_text(x, y, digit_w, line_height, digits_str[i, 1], 1)
    end
    contents.font.size = 16
    contents.draw_text(0, line_height * 3, contents.width, line_height,
      "Up/Down: +-1   Left/Right: digit   PgUp/PgDn: x10/÷10   Enter: OK   Esc: cancel", 1)
    contents.font.size = 22
  end

  def update
    super
    return unless self.active && self.open?
    if Input.repeat?(:UP)
      adjust(+1)
    elsif Input.repeat?(:DOWN)
      adjust(-1)
    elsif Input.trigger?(:LEFT)
      Sound.play_cursor; @cursor = (@cursor - 1) % @digits; refresh
    elsif Input.trigger?(:RIGHT)
      Sound.play_cursor; @cursor = (@cursor + 1) % @digits; refresh
    elsif Input.trigger?(:L)
      Sound.play_cursor; @value = AdminMenu.clamp(@value * 10, @min_val, @max_val); refresh
    elsif Input.trigger?(:R)
      Sound.play_cursor; @value = AdminMenu.clamp(@value / 10, @min_val, @max_val); refresh
    elsif Input.trigger?(:C)
      Sound.play_ok
      val = @value; block = @ok_block
      finish; block.call(val) if block
    elsif Input.trigger?(:B)
      Sound.play_cancel
      block = @cn_block
      finish; block.call if block
    end
  end

  def adjust(direction)
    place = 10 ** (@digits - @cursor - 1)
    new_val = AdminMenu.clamp(@value + direction * place, @min_val, @max_val)
    if new_val != @value
      Sound.play_cursor; @value = new_val; refresh
    end
  end

  def finish; self.active = false; close; end
end

# =============================================================================
# Window_AdminHelp — top banner
# =============================================================================
class Window_AdminHelp < Window_Base
  def initialize
    super(0, 0, Graphics.width, fitting_height(2))
    refresh
  end

  def refresh
    contents.clear
    contents.font.size = 18
    line1 = "#{AdminMenu::TITLE} v#{AdminMenu::VERSION}    Arrows / Enter / Esc / F5 to close"
    flags = []
    flags << "GOD"      if AdminMenu.god_mode
    flags << "NoBattle" if AdminMenu.disable_battles
    flags << "Noclip"   if AdminMenu.noclip
    flags << "1Shot"    if AdminMenu.one_shot_mode
    flags << "Crit"     if AdminMenu.always_crit
    flags << "Run"      if AdminMenu.always_run
    flags << "InfSouls" if AdminMenu.infinite_souls
    flags << "Speed#{AdminMenu.speed_amount}" if AdminMenu.speed_hold && AdminMenu.speed_boost
    line2 = "Active: " + (flags.empty? ? "(none)" : flags.join(" / "))
    contents.draw_text(0, line_height * 0, contents.width, line_height, line1)
    contents.draw_text(0, line_height * 1, contents.width, line_height, line2)
  end
end

# =============================================================================
# Window_AdminCmd — left category list
# =============================================================================
class Window_AdminCmd < Window_Command
  def initialize(x, y, height)
    @win_h = height
    super(x, y)
  end
  def window_width; 240 end
  def window_height; @win_h end
  def make_command_list
    AdminMenu.categories.each { |sym, name| add_command(name, sym) }
  end
end

# =============================================================================
# Window_AdminSub — right action list
# =============================================================================
class Window_AdminSub < Window_Command
  # NOTE: deliberately NOT mixing in VirtualScroll. The mixin's refresh
  # interferes with how Window_Command tracks @list state and was causing
  # the toggle-click freeze. Sub_window only ever holds short lists (8-50
  # entries), well within the standard renderer's bitmap limit, so we
  # don't need virtualization here.
  attr_reader :actions
  def initialize(x, y, width, height)
    @win_w = width; @win_h = height
    @actions = []
    super(x, y)
    deactivate
    unselect
  end
  def window_width; @win_w end
  def window_height; @win_h end
  def make_command_list
    @actions.each do |entry|
      label, payload = entry[0], entry[1]
      # nil payload = informational/header row -> disabled (buzzer on Enter)
      add_command(label, :admin_action, !payload.nil?)
    end
  end
  def set_actions(new_actions)
    new_actions ||= []
    begin
      @actions = new_actions
      unselect                       # clear cursor before refresh
      self.oy = 0                    # reset scroll for the new list
      refresh                        # standard Window_Command refresh path
      if @actions.any?
        i = @actions.index { |e| e && !e[1].nil? } || 0
        select(i)
      end
    rescue Exception => e
      AdminMenu.note("set_actions FAIL: #{e.class}: #{e.message}") rescue nil
      @actions = []
      begin
        unselect
        self.oy = 0
        refresh
      rescue
      end
    end
  end
  def current_action; @actions[index] end
end

# =============================================================================
# Window_AdminItemCategory — top of items pane
# =============================================================================
class Window_AdminItemCategory < Window_HorzCommand
  attr_accessor :on_change
  def initialize(x, y, width)
    @win_w = width
    super(x, y)
    @last_index = -1
  end
  def window_width; @win_w end
  def col_max; 4 end
  def make_command_list
    add_command("Items",     :items)
    add_command("Key Items", :key_items)
    add_command("Weapons",   :weapons)
    add_command("Armors",    :armors)
  end
  def update
    super
    if @last_index != index
      @last_index = index
      @on_change.call if @on_change
    end
  end
end

# =============================================================================
# Window_AdminItemList — selectable list with icons + count
# =============================================================================
# =============================================================================
# Window_AdminDebugList — 虚拟滚动调试列表（开关/变量上千条）
# =============================================================================
class Window_AdminDebugList < Window_Selectable
  include VirtualScroll
  attr_reader :actions
  def initialize(x, y, w, h)
    @actions = []
    super(x, y, w, h)
    deactivate
    unselect
  end
  def col_max; 1 end
  def item_max; @actions.size end
  def line_height; 28 end
  def current_action; @actions[index] end

  def set_actions(list)
    @actions = list || []
    @vs_top_row = 0
    refresh
    select(0) if @actions.any?
  end

  def draw_item(i)
    a = @actions[i]
    return unless a
    r = item_rect_for_text(i)
    contents.draw_text(r.x, r.y, r.width, line_height, a[0].to_s)
  end
end

class Window_AdminItemList < Window_Selectable
  include VirtualScroll
  def initialize(x, y, w, h)
    @data = []
    super(x, y, w, h)
    refresh
  end
  def col_max; 1 end
  def item_max; @data.size end
  def line_height; 28 end
  def current_item; @data[index] end

  def set_data(items)
    items ||= []
    @data = items
    @vs_top_row = 0
    refresh
    select(0) if @data.any?
  end

  def draw_item(idx)
    item = @data[idx]
    return unless item
    rect = item_rect_for_text(idx)
    draw_icon(item.icon_index, rect.x, rect.y - 2)
    contents.draw_text(rect.x + 28, rect.y, rect.width - 28 - 90, line_height, item.name.to_s)
    count = $game_party.item_number(item) rescue 0
    contents.draw_text(rect.x + rect.width - 90, rect.y, 88, line_height, "owned: #{count}", 2)
  end
end

# =============================================================================
# Window_AdminSkillList — selectable skills with icons + already-known marker
# =============================================================================
class Window_AdminSkillList < Window_Selectable
  include VirtualScroll
  attr_accessor :target_actor
  def initialize(x, y, w, h)
    @data = []
    @target_actor = nil
    super(x, y, w, h)
    refresh
  end
  def col_max; 1 end
  def item_max; @data.size end
  def line_height; 28 end
  def current_skill; @data[index] end

  def set_data(skills)
    skills ||= []
    @data = skills
    @vs_top_row = 0
    refresh
    select(0) if @data.any?
  end

  def draw_item(idx)
    sk = @data[idx]
    return unless sk
    rect = item_rect_for_text(idx)
    draw_icon(sk.icon_index, rect.x, rect.y - 2)
    contents.draw_text(rect.x + 28, rect.y, rect.width - 28 - 110, line_height, sk.name.to_s)
    if @target_actor && @target_actor.skills.include?(sk)
      change_color(text_color(3))   # yellow-green
      contents.draw_text(rect.x + rect.width - 110, rect.y, 108, line_height, "[learned]", 2)
      change_color(normal_color)
    end
  end
end

# =============================================================================
# Scene_AdminMenu
# =============================================================================
class Scene_AdminMenu < Scene_MenuBase
  def start
    super
    create_help_window
    create_command_window
    create_sub_window
    create_item_windows
    create_skill_windows
    create_number_window
    # Don't pre-populate any category — keep the right pane empty until the
    # user actually picks one. Eliminates the scene-open lag spike.
    show_sub_pane
    @command_window.activate
  end

  # ---------- Window setup ----------
  def create_help_window
    @help_window = Window_AdminHelp.new
  end

  def create_command_window
    y      = @help_window.height
    height = Graphics.height - y
    @command_window = Window_AdminCmd.new(0, y, height)
    AdminMenu.categories.each do |sym, _|
      @command_window.set_handler(sym, method(:"command_#{sym}"))
    end
    @command_window.set_handler(:cancel, method(:return_scene))
  end

  def create_sub_window
    x      = @command_window.width
    y      = @help_window.height
    width  = Graphics.width - x
    height = Graphics.height - y
    @sub_window = Window_AdminSub.new(x, y, width, height)
    @sub_window.set_handler(:admin_action, method(:on_sub_ok))
    @sub_window.set_handler(:cancel,       method(:on_sub_cancel))
    @debug_window = Window_AdminDebugList.new(x, y, width, height)
    @debug_window.set_handler(:ok,     method(:on_debug_ok))
    @debug_window.set_handler(:cancel, method(:on_debug_cancel))
    @debug_window.visible = false
  end

  def create_item_windows
    x = @command_window.width
    y = @help_window.height
    w = Graphics.width - x
    @item_cat_window = Window_AdminItemCategory.new(x, y, w)
    [:items, :key_items, :weapons, :armors].each do |s|
      @item_cat_window.set_handler(s, method(:on_item_cat))
    end
    @item_cat_window.set_handler(:cancel, method(:on_item_cat_cancel))
    @item_cat_window.on_change = method(:refresh_item_list_for_current_cat)

    list_y = y + @item_cat_window.height
    list_h = Graphics.height - list_y
    @item_list_window = Window_AdminItemList.new(x, list_y, w, list_h)
    @item_list_window.deactivate
    @item_cat_window.visible = false
    @item_list_window.visible = false
  end

  def create_skill_windows
    x = @command_window.width
    y = @help_window.height
    w = Graphics.width - x
    h = Graphics.height - y
    @skill_actor_window = Window_AdminSub.new(x, y, w, h)
    @skill_actor_window.set_handler(:admin_action, method(:on_skill_actor_pick))
    @skill_actor_window.set_handler(:cancel,       method(:on_skill_actor_cancel))
    @skill_actor_window.visible = false

    @skill_list_window = Window_AdminSkillList.new(x, y, w, h)
    @skill_list_window.set_handler(:ok,     method(:on_skill_pick))
    @skill_list_window.set_handler(:cancel, method(:on_skill_list_cancel))
    @skill_list_window.visible = false
  end

  def create_number_window
    @backdrop = Sprite.new
    @backdrop.bitmap = Bitmap.new(Graphics.width, Graphics.height)
    @backdrop.bitmap.fill_rect(0, 0, Graphics.width, Graphics.height, Color.new(0, 0, 0, 180))
    @backdrop.z = 199
    @backdrop.visible = false
    @number_window = Window_AdminNumberInput.new
  end

  def show_backdrop
    @backdrop.visible = true if @backdrop
  end

  def hide_backdrop
    @backdrop.visible = false if @backdrop
  end

  def return_scene
    (ModLoader.log("[creative] return_scene") rescue nil)
    super
  end

  def terminate
    (ModLoader.log("[creative] scene terminate") rescue nil)
    super
    if @backdrop
      @backdrop.bitmap.dispose if @backdrop.bitmap
      @backdrop.dispose
      @backdrop = nil
    end
  end

  # Explicit flag — DON'T rely on @number_window.openness or .active. The
  # window's openness comes back > 0 even before any prompt is opened (BS2's
  # Window machinery, probably), causing false positives that left sub_window
  # deactivated forever and made the menu look frozen.
  def modal_open?
    @modal_active == true
  end

  # ---------- Pane visibility ----------
  def hide_all_right_panes
    [@sub_window, @item_cat_window, @item_list_window,
     @skill_actor_window, @skill_list_window, @debug_window].each do |w|
      next unless w
      w.visible = false
      w.deactivate
    end
  end

  def show_sub_pane
    hide_all_right_panes
    @sub_window.visible = true
  end

  def show_item_pane
    hide_all_right_panes
    @item_cat_window.visible  = true
    @item_list_window.visible = true
    @item_cat_window.activate
    @item_cat_window.select(0)
    refresh_item_list_for_current_cat
  end

  def show_skill_actor_pane
    hide_all_right_panes
    @skill_actor_window.visible = true
    @skill_actor_window.set_actions(build_skill_actor_list)
    @skill_actor_window.activate
    @skill_actor_window.select(0)
  end

  def show_skill_list_pane(actor)
    hide_all_right_panes
    @skill_list_window.target_actor = actor
    @skill_list_window.set_data(AdminMenu.cached_skills)
    @skill_list_window.visible = true
    @skill_list_window.activate
    @skill_list_window.select(0)
  end

  # ---------- Category dispatch ----------
  def command_close;    return_scene end
  def command_player;   enter_sub(:player)   end
  def command_teleport; enter_sub(:teleport) end
  def command_toggles;  enter_sub(:toggles)  end
  def command_world;    enter_sub(:world)    end
  def command_plugins;  enter_sub(:plugins)  end
  def command_debug;    show_debug_pane     end
  def command_items;    show_item_pane       end
  def command_skills;   show_skill_actor_pane end

  def show_debug_pane
    @current_category = :debug
    populate_for(:debug)
    hide_all_right_panes
    @debug_window.set_actions(@action_cache[:debug] || [])
    @debug_window.visible = true
    @debug_window.activate
    @debug_window.select(0)
  end

  def current_pane
    (@current_category == :debug && @debug_window) ? @debug_window : @sub_window
  end

  def on_debug_ok
    a = @debug_window.current_action
    return unless a
    pr = a[1]
    return unless pr
    begin
      pr.call
    rescue Exception => e
      (ModLoader.log("[creative] debug action fail: #{e.class}: #{e.message}") rescue nil)
      (AdminMenu.note("debug action fail: #{e.class}: #{e.message}") rescue nil)
    end
  end

  def on_debug_cancel
    @debug_window.deactivate
    @debug_window.visible = false
    @command_window.activate
  end

  def enter_sub(cat)
    populate_for(cat)
    show_sub_pane
    @sub_window.activate
    @sub_window.select(0)
    @current_category = cat
  end

  def populate_for(cat)
    @current_category = cat
    if cat == :debug
      idx = (@debug_window.index rescue 0) || 0
      actions = (@action_cache ||= {})[:debug] ||= build_debug_actions
      if @debug_window
        @debug_window.set_actions(actions)
        @debug_window.select([idx, actions.size - 1].min) if actions.any?
      end
      return
    end
    @action_cache ||= {}
    actions = @action_cache[cat]
    unless actions
      actions =
        case cat
        when :player    then build_player_actions
        when :teleport  then build_teleport_actions
        when :toggles   then build_toggle_actions
        when :world     then build_world_actions
        when :plugins   then build_plugins_actions
        when :debug     then build_debug_actions
        else []
        end
      @action_cache[cat] = actions
    end
    @sub_window.set_actions(actions)
  end

  def invalidate_action_cache(cat = nil)
    @action_cache ||= {}
    cat ? @action_cache.delete(cat) : @action_cache.clear
  end

  # Restored: the synchronous version that worked for the ON click.
  # Runs inside process_ok's call chain while sub_window is already
  # deactivated by process_ok itself, which is the state BS2's window
  # machinery tolerates.
  def refresh_after_action
    keep = (@sub_window.index rescue 0) || 0
    invalidate_action_cache(@current_category)
    populate_for(@current_category) if @current_category
    if @sub_window && keep >= 0 && keep < (@sub_window.actions.size rescue 0)
      @sub_window.select(keep)
    end
    (AdminMenu.persist! rescue nil)
    @help_window.refresh if @help_window
  rescue Exception => e
    AdminMenu.note("refresh_after_action: #{e.class}: #{e.message}") rescue nil
  end

  def on_sub_ok
    entry = @sub_window.current_action
    begin
      if entry
        label, action = entry
        action.call if action.respond_to?(:call)
      end
    rescue Exception => e
      lbl = entry ? entry[0] : "?"
      AdminMenu.note("ERR(#{lbl}): #{e.class}: #{e.message}")
      (e.backtrace || []).first(4).each { |bt| AdminMenu.note("  #{bt}") }
    end
    @sub_window.activate unless modal_open?
  end

  def on_sub_cancel
    @sub_window.deactivate
    @sub_window.unselect
    @sub_window.set_actions([])         # leave the right pane empty
    @command_window.activate
  end

  # ---------- Item-pane callbacks ----------
  def on_item_cat
    refresh_item_list_for_current_cat
    @item_cat_window.deactivate
    @item_list_window.activate
    @item_list_window.select(0)
    @item_list_window.set_handler(:ok,     method(:on_item_pick))
    @item_list_window.set_handler(:cancel, method(:on_item_list_cancel))
  end

  def on_item_cat_cancel
    @item_cat_window.deactivate
    show_sub_pane
    @sub_window.set_actions([])
    @command_window.activate
  end

  def refresh_item_list_for_current_cat
    sym = @item_cat_window.current_symbol
    list =
      case sym
      when :items     then AdminMenu.cached_items
      when :key_items then AdminMenu.cached_key_items
      when :weapons   then AdminMenu.cached_weapons
      when :armors    then AdminMenu.cached_armors
      else []
      end
    @item_list_window.set_data(list)
  end

  def on_item_pick
    item = @item_list_window.current_item
    return unless item
    current = $game_party.item_number(item) rescue 0
    @item_list_window.deactivate
    show_backdrop
    @modal_active = true
    @number_window.setup(
      "Set quantity of: #{item.name}",
      :initial => current, :min => 0, :max => 99, :digits => 2,
      :on_ok     => proc { |val|
        @modal_active = false
        hide_backdrop
        diff = val - ($game_party.item_number(item) rescue 0)
        if diff > 0
          $game_party.gain_item(item, diff)
        elsif diff < 0
          $game_party.lose_item(item, -diff)
        end
        AdminMenu.note("#{item.name} -> x#{val}")
        refresh_item_list_for_current_cat
        @item_list_window.activate
      },
      :on_cancel => proc {
        @modal_active = false
        hide_backdrop
        @item_list_window.activate
      }
    )
  end

  def on_item_list_cancel
    @item_list_window.deactivate
    @item_list_window.unselect
    @item_cat_window.activate
  end

  # ---------- Skills-pane callbacks ----------
  def on_skill_actor_pick
    entry = @skill_actor_window.current_action
    return unless entry
    actor = entry[1]
    return unless actor.is_a?(Game_Actor)
    show_skill_list_pane(actor)
  end

  def on_skill_actor_cancel
    @skill_actor_window.deactivate
    show_sub_pane
    @sub_window.set_actions([])
    @command_window.activate
  end

  def on_skill_pick
    sk = @skill_list_window.current_skill
    actor = @skill_list_window.target_actor
    return unless sk && actor
    if actor.skills.include?(sk)
      actor.forget_skill(sk.id) rescue nil
      AdminMenu.note("#{actor.name} forgot #{sk.name}")
    else
      actor.learn_skill(sk.id) rescue nil
      AdminMenu.note("#{actor.name} learned #{sk.name}")
    end
    @skill_list_window.refresh
    @skill_list_window.activate
  end

  def on_skill_list_cancel
    @skill_list_window.deactivate
    @skill_list_window.unselect
    show_skill_actor_pane
  end

  def build_skill_actor_list
    list = []
    list << ["(pick an actor; Enter on a skill toggles learn/forget)", nil]
    $game_party.members.each do |actor|
      list << ["#{actor.name} (Lv #{actor.level}, #{actor.skills.size} skills)", actor]
    end
    list
  end

  # ---------- Number prompt helper ----------
  def prompt_number(prompt, return_to, opts = {}, &on_value)
    return_to.deactivate
    show_backdrop
    @modal_active = true
    @number_window.setup(prompt, opts.merge(
      :on_ok     => proc { |val|
        @modal_active = false
        hide_backdrop
        on_value.call(val) if on_value
        populate_for(@current_category) if return_to == current_pane
        @help_window.refresh
        return_to.activate
      },
      :on_cancel => proc {
        @modal_active = false
        hide_backdrop
        return_to.activate
      },
    ))
  end

  # =====================================================================
  # Action builders
  # =====================================================================

  def build_player_actions
    list = []
    list << ["[party] Set Souls (now #{$game_party ? $game_party.gold : 0})", proc {
      prompt_number("Set Souls", @sub_window,
        :initial => ($game_party ? $game_party.gold : 0),
        :min => 0, :max => 999_999_999_999, :digits => 12) { |v|
        diff = v - $game_party.gold
        if diff > 0
          $game_party.gain_gold(diff)
        elsif diff < 0
          $game_party.lose_gold(-diff)
        end
        AdminMenu.note("Souls -> #{$game_party.gold}")
      }
    }]
    list << ["[party] +1,000,000 Souls", proc {
      $game_party.gain_gold(1_000_000)
      AdminMenu.note("Souls -> #{$game_party.gold}")
      refresh_after_action
    }]
    list << ["[party] Heal everyone", proc {
      $game_party.members.each(&:recover_all)
      AdminMenu.note("Party fully healed")
    }]
    list << ["[party] Cure status effects (everyone)", proc {
      $game_party.members.each { |m| m.clear_states rescue nil }
      AdminMenu.note("All status cured")
    }]
    $game_party.members.each do |actor|
      a = actor
      list << ["#{a.name}: set Level (now Lv #{a.level})", proc {
        prompt_number("Set level for #{a.name}", @sub_window,
          :initial => a.level, :min => 1, :max => 999, :digits => 3) { |v|
          target = AdminMenu.clamp(v, 1, [a.max_level, 999].max)
          begin
            a.change_level(target, false)
            AdminMenu.note("#{a.name} -> Lv #{a.level}")
          rescue Exception => e
            AdminMenu.note("level fail: #{e.message}")
          end
        }
      }]

      AdminMenu::PARAM_NAMES.each_with_index do |pname, pid|
        cur = (a.param(pid) rescue 0)
        list << ["#{a.name}: set #{pname} (now #{cur})", proc {
          prompt_number("Set #{pname} for #{a.name}", @sub_window,
            :initial => cur, :min => 0, :max => 9999, :digits => 4) { |v|
            begin
              now = a.param(pid)
              diff = v - now
              a.add_param(pid, diff)
              a.recover_all if pid <= 1
              AdminMenu.note("#{a.name}.#{pname} -> #{a.param(pid)}")
            rescue Exception => e
              AdminMenu.note("stat fail: #{e.message}")
            end
          }
        }]
      end

      list << ["#{a.name}: heal", proc { a.recover_all rescue nil; AdminMenu.note("Healed #{a.name}") }]
      list << ["#{a.name}: cure status effects", proc { a.clear_states rescue nil; AdminMenu.note("Cured #{a.name}") }]

      if $game_party.members.size > 1
        list << ["#{a.name}: REMOVE from party", proc {
          $game_party.remove_actor(a.id) rescue nil
          AdminMenu.note("Removed #{a.name}")
          refresh_after_action
        }]
      end
    end

    # Note: "Add actor to party" was removed — BS2's status display windows
    # (Window_KisekiStatus etc.) crash with FloatDomainError on actors that
    # aren't fully initialized for the current game state. The crash happens
    # AFTER add_actor returns (when BS2's UI tries to redraw), so begin/rescue
    # in the action proc can't save it.
    list
  end

  # ONE flat list — Maps section, then NPCs section, with disabled section
  # headers. No submode/back-button machinery (which was crashing in BS2's
  # customized Window_Command). Esc on the sub_window exits to the main menu.
  # Flat list of BS2's bonfire map locations only. NPC/character teleport
  # was removed (Japanese names couldn't be reliably translated).
  def build_teleport_actions
    list = []
    list << ["======  MAP LOCATIONS  (Esc to exit)  ======", nil]
    if defined?(KURE::ShortMove::MOVE_LIST)
      KURE::ShortMove::MOVE_LIST.each_with_index do |entry, i|
        next unless entry.is_a?(Array) && entry.size >= 2
        nm = entry[0].is_a?(Array) ? entry[0][0].to_s : entry[0].to_s
        target = entry[1]
        next unless target.is_a?(Array) && target.size >= 4
        map_id, x, y, dir = target
        list << ["[#{i}] #{nm}", proc {
          begin
            $game_player.reserve_transfer(map_id, x, y, dir)
            SceneManager.return
            AdminMenu.note("-> #{nm}")
          rescue Exception => e
            AdminMenu.note("Teleport fail: #{e.class}: #{e.message}")
          end
        }]
      end
    end
    list
  end

  def build_toggle_actions
    # Toggle procs flip the flag + log + trigger refresh_after_action so the
    # [ON]/[off] marker updates live. Now safe because the modal_open? check
    # is fixed (was previously a false positive that left sub_window dead).
    [
      ["God Mode               [#{AdminMenu.god_mode        ? 'ON ' : 'off'}]", proc { AdminMenu.god_mode        = !AdminMenu.god_mode;        AdminMenu.note("God: #{AdminMenu.god_mode}");                refresh_after_action }],
      ["Disable Battles        [#{AdminMenu.disable_battles ? 'ON ' : 'off'}]", proc { AdminMenu.disable_battles = !AdminMenu.disable_battles; AdminMenu.note("DisableBattles: #{AdminMenu.disable_battles}"); refresh_after_action }],
      ["Noclip (walk thru)     [#{AdminMenu.noclip          ? 'ON ' : 'off'}]", proc {
        AdminMenu.noclip = !AdminMenu.noclip
        $game_player.instance_variable_set(:@through, AdminMenu.noclip) if $game_player
        AdminMenu.note("Noclip: #{AdminMenu.noclip}")
        refresh_after_action
      }],
      ["One-Shot Mode          [#{AdminMenu.one_shot_mode   ? 'ON ' : 'off'}]", proc { AdminMenu.one_shot_mode   = !AdminMenu.one_shot_mode;   AdminMenu.note("OneShot: #{AdminMenu.one_shot_mode}");      refresh_after_action }],
      ["Always Crit            [#{AdminMenu.always_crit     ? 'ON ' : 'off'}]", proc { AdminMenu.always_crit     = !AdminMenu.always_crit;     AdminMenu.note("AlwaysCrit: #{AdminMenu.always_crit}");     refresh_after_action }],
      ["Always Run             [#{AdminMenu.always_run      ? 'ON ' : 'off'}]", proc { AdminMenu.always_run      = !AdminMenu.always_run;      AdminMenu.note("AlwaysRun: #{AdminMenu.always_run}");       refresh_after_action }],
      # --- 插件注册的 toggle ---
    ] + AdminMenu.plugin_toggles.collect { |lp, pr| [lp.respond_to?(:call) ? lp.call : lp.to_s, pr] }
  end

  # 用方法包一层，避免循环里闭包共用同一个变量（会全部指向最后一次的值）
  def make_switch_action(id, name, currently_on)
    proc do
      prompt_number("Switch #{id}: #{name}", current_pane,
        :initial => (currently_on ? 1 : 0), :min => 0, :max => 1, :digits => 1) { |v|
        $game_switches[id] = (v != 0)
        ($game_map.need_refresh = true rescue nil)
        invalidate_action_cache(:debug)
        AdminMenu.note("SW#{id} #{name} -> #{v != 0 ? 'ON' : 'OFF'}")
      }
    end
  end

  def make_variable_action(id, name, cur)
    proc do
      prompt_number("Variable #{id}: #{name}", current_pane,
        :initial => cur, :min => -999_999_999_999, :max => 999_999_999_999,
        :digits => 12) { |v|
        $game_variables[id] = v
        ($game_map.need_refresh = true rescue nil)
        invalidate_action_cache(:debug)
        AdminMenu.note("VAR#{id} #{name} -> #{v}")
      }
    end
  end

  def build_debug_actions
    list = []
    sw = ($data_system.switches   rescue []) || []
    vr = ($data_system.variables  rescue []) || []

    list << ["[dump] ON switches -> note", proc {
      ids = (1...sw.size).select { |i| sw[i] && !sw[i].to_s.empty? && ($game_switches[i] rescue false) }
      txt = ids.first(40).map { |i| "##{i}:#{sw[i]}" }.join(", ")
      AdminMenu.note("ON switches #{ids.size}: #{txt}#{ids.size > 40 ? " ..." : ""}")
    }]
    list << ["[dump] non-zero variables -> note", proc {
      ids = (1...vr.size).select { |i| vr[i] && !vr[i].to_s.empty? && ($game_variables[i] rescue 0).to_i != 0 }
      txt = ids.first(40).map { |i| "##{i}:#{vr[i]}=#{$game_variables[i]}" }.join(", ")
      AdminMenu.note("non-zero vars #{ids.size}: #{txt}#{ids.size > 40 ? " ..." : ""}")
    }]
    list << ["[run] Call common event...", proc {
      max_ce = ($data_common_events.size rescue 1) - 1
      prompt_number("Common event ID (1..#{max_ce})", current_pane,
        :initial => 1, :min => 1, :max => [max_ce, 1].max, :digits => 4) { |v|
        begin
          $game_temp.reserve_common_event(v)
          AdminMenu.note("Common event ##{v} reserved")
        rescue => e
          AdminMenu.note("CE##{v} failed: #{e.class}")
        end
      }
    }]
    list << ["[debug] clear all named switches", proc {
      (1...sw.size).each { |i| $game_switches[i] = false }
      ($game_map.need_refresh = true rescue nil)
      invalidate_action_cache(:debug)
      AdminMenu.note("All switches OFF")
      refresh_after_action
    }]

    max_items = 1500
    (1...sw.size).each do |i|
      break if list.size > max_items
      name = sw[i].to_s
      next if name.empty?
      val = ($game_switches[i] rescue false)
      label = "[SW #{i}] #{name} = #{val ? 'ON' : 'OFF'}"
      list << [label, make_switch_action(i, name, val)]
    end

    (1...vr.size).each do |i|
      break if list.size > max_items
      name = vr[i].to_s
      next if name.empty?
      cur = ($game_variables[i] rescue 0) || 0
      label = "[VAR #{i}] #{name} = #{cur}"
      list << [label, make_variable_action(i, name, cur)]
    end
    list
  end

  def build_plugins_actions
    list = []
    if AdminMenu.plugin_registry.empty?
      list << ["(no plugins registered)", nil]
    else
      AdminMenu.plugin_registry.each do |p|
        st = AdminMenu.plugin_on?(p[:key])
        list << ["#{p[:name]}  [#{st ? 'ON ' : 'off'}]", proc {
          begin
            AdminMenu.set_plugin(p[:key], !AdminMenu.plugin_on?(p[:key]))
            AdminMenu.note("#{p[:name]}: #{AdminMenu.plugin_on?(p[:key]) ? 'ON' : 'OFF'}")
          rescue Exception => e
            AdminMenu.note("plugin toggle ERR: #{e.class}: #{e.message}")
          end
          AdminMenu.refresh_scene
        }]
      end
    end
    list
  end

  def build_world_actions
    list = []
    # 篝火传送：创意模式原有内容（BS2 才有 Scene_ShortMove）
    list << ["Open BS2 bonfire travel", proc {
      if defined?(Scene_ShortMove)
        SceneManager.call(Scene_ShortMove)
      else
        AdminMenu.note("Scene_ShortMove not defined")
      end
    }]
    # --- 插件注册的额外项（label 支持 proc 动态求值）---
    AdminMenu.plugin_actions.each do |lp, pr|
      list << [(lp.respond_to?(:call) ? lp.call : lp.to_s), pr]
    end
    list
  end

  # Scene_Base#update_basic already calls .update on every Window-typed ivar
  # (including @number_window via update_all_windows), so we don't override it.
end

# =============================================================================
# 插件加载 — plugins/*.rb
# =============================================================================
begin
  Dir.glob("Mods/small_mods/创意模式/plugins/*.rb").sort.each do |f|
    begin
      _p = f.to_s.dup
      _p.force_encoding("UTF-8") if _p.respond_to?(:force_encoding)
      load _p
    rescue Exception => e
      (ModLoader.log("[creative] plugin fail #{f}: #{e.class}: #{e.message}\n#{e.backtrace.first(6).join("\n")}") rescue nil)
    end
  end
rescue Exception
end

# =============================================================================
# Hooks
# =============================================================================

# F5 hotkey on Scene_Map opens admin menu (F2/F3/F4 are taken by MTool / not in the engine key table)
begin
  class Scene_Map
    alias_method :_admin_orig_update, :update
    def update
      # 重入保护：退出菜单时若本方法被再次进入，会无限递归 -> SystemStackError
      return if @admin_in_update
      @admin_in_update = true
      begin
        _admin_orig_update
        AdminMenu.update_global_keys
        AdminMenu.per_frame_tick
        if AdminMenu.hotkey_pressed?
          (ModLoader.log("[creative] menu opened") rescue nil)
          SceneManager.call(Scene_AdminMenu)
        end
      ensure
        @admin_in_update = false
      end
    end
  end
rescue => e
  ModLoader.log("[admin] Scene_Map.update hook failed: #{e.message}") rescue nil
end

# H 场景开关：只拦截名叫「シーン：…」的公共事件调用。
# 不写任何游戏开关，所以蛇神祟り之类的其它内容完全不受影响。
begin
  class Game_Interpreter
    unless method_defined?(:adm_orig_command_117)
      alias_method :adm_orig_command_117, :command_117
    end
    def command_117
      if defined?(AdminMenu) && AdminMenu.respond_to?(:hide_h) && AdminMenu.hide_h
        id = (@params.is_a?(Array) ? @params[0] : nil).to_i
        ev = begin
          $data_common_events ? $data_common_events[id] : nil
        rescue Exception
          nil
        end
        return if ev && ev.name.to_s.start_with?("シーン：")
      end
      adm_orig_command_117
    end
  end
  (ModLoader.log("[admin] command_117 H-scene filter hooked") rescue nil)
rescue => e
  (ModLoader.log("[admin] command_117 hook failed: #{e.message}") rescue nil)
end

# Disable battles — two-layer hook.
#
# Layer 1: Game_Interpreter#command_301 (Battle Processing in events). Vanilla
# does BattleManager.setup -> SceneManager.call(Scene_Battle) -> Fiber.yield.
# Just blocking SceneManager.call leaves the Fiber yielding forever, freezing
# the game. So we short-circuit command_301 entirely and mark the branch
# result as "victory" (0) so subsequent event conditional branches still work.
begin
  class Game_Interpreter
    if method_defined?(:command_301) || private_method_defined?(:command_301)
      alias_method :_admin_orig_command_301, :command_301
      def command_301
        if AdminMenu.disable_battles
          @branch ||= {}
          @branch[@indent] = 0          # win-branch result, no Fiber.yield
          return
        end
        _admin_orig_command_301
      end
    end
  end
rescue => e
  ModLoader.log("[admin] command_301 hook failed: #{e.message}") rescue nil
end

# Layer 2: SceneManager.call -- catches code that triggers a battle directly
# (script calls, custom symbol-enemy logic) bypassing the event interpreter.
begin
  class << SceneManager
    alias_method :_admin_orig_call, :call
    def call(scene_class)
      if AdminMenu.disable_battles && scene_class == Scene_Battle
        ModLoader.log("[admin] Scene_Battle blocked") rescue nil
        return
      end
      _admin_orig_call(scene_class)
    end
  end
rescue => e
  ModLoader.log("[admin] SceneManager.call hook failed: #{e.message}") rescue nil
end

# God / one-shot
begin
  class Game_Battler
    alias_method :_admin_orig_execute_damage, :execute_damage
    def execute_damage(user)
      _admin_orig_execute_damage(user)
      if AdminMenu.god_mode && (respond_to?(:actor?) ? actor? : false)
        @hp = mhp; @mp = mmp
      end
      if AdminMenu.one_shot_mode && user && user.respond_to?(:actor?) && user.actor? &&
         self.respond_to?(:enemy?) && self.enemy?
        @hp = 0
      end
    end
  end
rescue => e
  ModLoader.log("[admin] execute_damage hook failed: #{e.message}") rescue nil
end

# Always crit
begin
  class Game_Action
    if method_defined?(:item_cri)
      alias_method :_admin_orig_item_cri, :item_cri
      def item_cri(target)
        return 1.0 if AdminMenu.always_crit && subject && (subject.actor? rescue false)
        _admin_orig_item_cri(target)
      end
    end
  end
rescue => e
  ModLoader.log("[admin] item_cri hook failed: #{e.message}") rescue nil
end

# Noclip is now driven directly via $game_player.through in the toggle proc
# itself -- no alias_method on passable? (which conflicted with BS2's own
# region-passing / symbol-enemy passable? overrides and was triggering the
# toggle freeze). Nothing to install here.

# Always run
begin
  class Game_Player
    if method_defined?(:dash?)
      alias_method :_admin_orig_dash, :dash?
      def dash?
        return true if AdminMenu.always_run
        _admin_orig_dash
      end
    end
  end
rescue => e
  ModLoader.log("[admin] dash? hook failed: #{e.message}") rescue nil
end

# Speed boost
begin
  class Game_CharacterBase
    alias_method :_admin_orig_real_move_speed, :real_move_speed
    def real_move_speed
      base = _admin_orig_real_move_speed
      if AdminMenu.speed_hold && AdminMenu.speed_boost && self.is_a?(Game_Player)
        base + [AdminMenu.speed_amount.to_i, 4].min.to_i
      else
        base
      end
    end
  end
rescue => e
  ModLoader.log("[admin] real_move_speed hook failed: #{e.message}") rescue nil
end

# =============================================================================
# 状态持久化：开关状态写进 $game_system，跟着存档走；读档瞬间就恢复
# =============================================================================
module AdminMenu
  STATE_KEY = :@conapro_creative

  class << self
    def state_store(create = false)
      return nil unless defined?($game_system) && $game_system
      h = $game_system.instance_variable_get(STATE_KEY)
      if !h.is_a?(Hash) && create
        h = {}
        $game_system.instance_variable_set(STATE_KEY, h)
      end
      h.is_a?(Hash) ? h : nil
    rescue Exception
      nil
    end

    def persist!
      h = state_store(true)
      return unless h
      h[:god_mode]        = god_mode
      h[:disable_battles] = disable_battles
      h[:noclip]          = noclip
      h[:one_shot_mode]   = one_shot_mode
      h[:always_crit]     = always_crit
      h[:always_run]      = always_run
      h[:infinite_souls]  = infinite_souls
      h[:ring_slots]      = ring_slots
      h[:no_cost_cd]      = no_cost_cd
      h[:speed_hold]      = speed_hold
      h[:speed_amount]    = speed_amount
      h[:hide_h]          = (respond_to?(:hide_h) ? hide_h : false)
      h[:chaos_maze]      = (respond_to?(:chaos_maze) ? chaos_maze : true)
      h[:easy_escape]     = (respond_to?(:easy_escape) ? easy_escape : false)
      h[:ring_stash]      = AdminExt.ring_stash
      h
    rescue Exception => e
      (ModLoader.log("[creative] persist ERR: #{e.class}: #{e.message}") rescue nil)
      nil
    end

    def restore!
      h = state_store(false)
      return false unless h
      # 清理已删除的「假装自己是鬼墓」旧存档残留（透明/潜行计数）
      if h.key?(:pretend_log)
        was_pretend = h.delete(:pretend_log)
        begin
          if was_pretend && $game_player
            $game_player.transparent = false
            $game_player.instance_variable_set(:@stealth_count, 0)
          end
        rescue Exception
        end
      end
      self.god_mode        = !!h[:god_mode]
      self.disable_battles = !!h[:disable_battles]
      self.noclip          = !!h[:noclip]
      self.one_shot_mode   = !!h[:one_shot_mode]
      self.always_crit     = !!h[:always_crit]
      self.always_run      = !!h[:always_run]
      self.infinite_souls  = !!h[:infinite_souls]
      self.no_cost_cd      = !!h[:no_cost_cd]
      self.speed_hold      = !!h[:speed_hold]
      self.speed_amount    = (h[:speed_amount] || 1).to_i
      (self.hide_h = !!h[:hide_h]) if respond_to?(:hide_h=)
      (self.chaos_maze = (h[:chaos_maze].nil? ? true : !!h[:chaos_maze])) if respond_to?(:chaos_maze=)
      (self.easy_escape = !!h[:easy_escape]) if respond_to?(:easy_escape=)
      AdminExt.ring_stash  = (h[:ring_stash].is_a?(Hash) ? h[:ring_stash] : {})
      self.ring_slots      = !!h[:ring_slots]
      begin
        if ring_slots
          AdminExt.sync_equips
        end
        $game_player.instance_variable_set(:@through, noclip) if noclip && $game_player
      rescue Exception => e
        (ModLoader.log("[creative] restore apply ERR: #{e.class}: #{e.message}") rescue nil)
      end
      (ModLoader.log("[creative] restored: ring=#{ring_slots} god=#{god_mode} stash=#{AdminExt.ring_stash.inspect}") rescue nil)
      true
    rescue Exception => e
      (ModLoader.log("[creative] restore ERR: #{e.class}: #{e.message}") rescue nil)
      false
    end

    def reset_defaults!
      self.god_mode        = false
      self.disable_battles = false
      self.noclip          = false
      self.one_shot_mode   = false
      self.always_crit     = false
      self.always_run      = false
      self.infinite_souls  = false
      self.ring_slots      = false
      self.no_cost_cd      = false
      self.speed_hold      = false
      self.speed_amount    = 1
      (self.hide_h = false) if respond_to?(:hide_h=)
      (self.chaos_maze = true) if respond_to?(:chaos_maze=)
      AdminExt.ring_stash  = {}
      true
    rescue Exception
      false
    end
  end
end

# 读档/存档/新游戏三个时机
begin
  module DataManager
    class << self
      unless method_defined?(:adm_orig_load_game)
        alias_method :adm_orig_load_game, :load_game
      end
      def load_game(index)
        r = adm_orig_load_game(index)
        begin
          AdminMenu.restore! if defined?(AdminMenu) && AdminMenu.respond_to?(:restore!)
        rescue Exception => e
          (ModLoader.log("[creative] restore failed: #{e.class}: #{e.message}") rescue nil)
        end
        r
      end

      unless method_defined?(:adm_orig_save_game)
        alias_method :adm_orig_save_game, :save_game
      end
      def save_game(index = 0)
        begin
          AdminMenu.persist! if defined?(AdminMenu) && AdminMenu.respond_to?(:persist!)
        rescue Exception
        end
        adm_orig_save_game(index)
      end

      unless method_defined?(:adm_orig_setup_new_game)
        alias_method :adm_orig_setup_new_game, :setup_new_game
      end
      def setup_new_game
        adm_orig_setup_new_game
        begin
          AdminMenu.reset_defaults! if defined?(AdminMenu) && AdminMenu.respond_to?(:reset_defaults!)
        rescue Exception
        end
      end
    end
  end
  (ModLoader.log("[creative] DataManager persistence hooked") rescue nil)
rescue => e
  (ModLoader.log("[creative] DataManager hook failed: #{e.class}: #{e.message}") rescue nil)
end

ModLoader.log("[creative_mode] v#{AdminMenu::VERSION} ready - press F5 on the map") rescue nil


# =============================================================================
# 安卓端适配：没有 Win32API 时改用 RGSS 的 Input
# =============================================================================
module AdminMenu
  class << self
    def key_down?(vk)
      if GetAsyncKeyState
        return (GetAsyncKeyState.call(vk) & 0x8000) != 0
      end
      case vk
      when VK[:shift]
        (Input.press?(:A) rescue false)
      when VK[:f2]
        (Input.press?(:F2) rescue false)
      when VK[:f3]
        (Input.press?(:F3) rescue false)
      when VK[:f4]
        (Input.press?(:F4) rescue false)
      when VK[:ctrl]
        (Input.press?(:C) rescue false)
      else
        false
      end
    end
  end
end


# =============================================================================
# 扩展：无限戒指槽 / 无冷却无消耗（由 Toggles 里的开关控制）
# =============================================================================
module AdminExt
  ETYPE_RING = 4
  SPARE      = 16
  FALLBACK   = 8

  def self.ring_target
    return FALLBACK unless defined?($data_armors) && $data_armors
    key = [$data_armors.object_id, $data_armors.size]
    unless key == @key
      n = 0
      $data_armors.each { |a| n += 1 if a && a.etype_id.to_i == ETYPE_RING }
      @count = n
      @key   = key
    end
    total = @count.to_i + SPARE
    total < FALLBACK ? FALLBACK : total
  end

  def self.ring_on?
    defined?(AdminMenu) && AdminMenu.respond_to?(:ring_slots) && AdminMenu.ring_slots
  end

  # 关闭时把超出原版槽位的戒指清空，避免隐藏槽位还在加属性
  MAX_RING_SLOTS = 400

  # 关掉「无限戒指槽」时，超出的戒指不会丢，而是按角色存进这个储物袋，
  # 再打开时自动放回对应槽位。储物袋本身会跟着存档一起保存。
  def self.ring_stash
    @ring_stash ||= {}
  end

  def self.ring_stash=(h)
    @ring_stash = (h.is_a?(Hash) ? h : {})
  end

  def self.armor_id_of(item)
    return nil unless item
    obj = (item.object rescue nil)
    return nil unless obj && obj.is_a?(RPG::Armor)
    return nil unless obj.etype_id.to_i == ETYPE_RING
    obj.id
  rescue Exception
    nil
  end

  # 只动 @equips 数组本身，绝不调用 equip_slots/equips，
  # 避免任何别名链把这里卷进无限递归。
  def self.sync_equips
    return if @syncing
    @syncing = true
    begin
      return unless defined?($game_actors) && $game_actors
      return unless defined?($data_actors) && $data_actors
      on    = ring_on?
      want  = [ring_target, MAX_RING_SLOTS].min
      base  = base_slot_count_for_all
      max_i = $data_actors.size.to_i - 1
      (1..max_i).each do |i|
        actor = ($game_actors[i] rescue nil)
        next unless actor
        eq = actor.instance_variable_get(:@equips)
        next unless eq.is_a?(Array)
        if on
          # 1) 先补长到目标槽数
          eq << Game_BaseItem.new while eq.size < want
          # 2) 再把储物袋里的戒指放回空槽
          bag = (ring_stash[actor.id] ||= [])
          if bag.is_a?(Array) && !bag.empty?
            idx = base
            while idx < eq.size && !bag.empty?
              slot = eq[idx]
              if slot.nil? || (slot.object rescue nil).nil?
                aid = bag.shift
                begin
                  eq[idx] = Game_BaseItem.new
                  eq[idx].set_equip(false, aid.to_i)
                rescue Exception
                  bag.unshift(aid)
                  break
                end
              end
              idx += 1
            end
          end
        else
          # 关机前先把多余槽位里的戒指收进储物袋，再截断
          if eq.size > base
            bag = (ring_stash[actor.id] ||= [])
            (base...eq.size).each do |k|
              aid = armor_id_of(eq[k])
              bag << aid if aid
            end
            eq.slice!(base..-1)
            eq << Game_BaseItem.new while eq.size < base
          end
        end
      end
    rescue Exception => e
      (ModLoader.log("[creative] sync_equips ERR: #{e.class}: #{e.message}") rescue nil)
      ((e.backtrace || []).first(12).each { |bt| (ModLoader.log("[creative]   #{bt}") rescue nil) }) rescue nil
    ensure
      @syncing = false
    end
  end

  # 原版槽位数：优先用别名方法，取不到就按 7 算
  def self.base_slot_count_for_all
    n = 7
    begin
      if $game_actors && defined?(Game_Actor) && Game_Actor.method_defined?(:adm_orig_equip_slots)
        a = ($game_actors[1] rescue nil)
        n = a.adm_orig_equip_slots.size if a
      end
    rescue Exception
      n = 7
    end
    n.to_i > 0 ? n.to_i : 7
  end

  def self.cost_on?
    defined?(AdminMenu) && AdminMenu.respond_to?(:no_cost_cd) && AdminMenu.no_cost_cd
  end
end

class Game_Actor
  unless method_defined?(:adm_orig_equip_slots)
    alias_method :adm_orig_equip_slots, :equip_slots
  end
  def conapro_base_slot_count
    adm_orig_equip_slots.size
  end

  def equip_slots
    # 递归保护：别名链一旦成环，直接回原版 5 槽
    return [0, 1, 2, 3, 4] if @adm_in_slots
    @adm_in_slots = true
    begin
      return adm_orig_equip_slots unless AdminExt.ring_on?
      slots = adm_orig_equip_slots.dup
      want  = [AdminExt.ring_target, AdminExt::MAX_RING_SLOTS].min
      # 补到「总槽位数 == want」，与 equips 数组长度保持一致，
      # 否则装备界面槽数和物品数不一致会读到 nil。
      slots.concat(Array.new(want - slots.size, AdminExt::ETYPE_RING)) if slots.size < want
      slots
    ensure
      @adm_in_slots = false
    end
  end

  unless method_defined?(:adm_orig_equips)
    alias_method :adm_orig_equips, :equips
  end
  def equips
    # 重入分支也必须返回「物品对象数组」，绝不能把 Game_BaseItem 直接漏出去，
    # 否则「星 - 条件特征赋予」会对它调用 add_fo_by_condition 而报 NameError。
    if @adm_in_equips
      return (@equips || []).collect { |it| (it.object rescue nil) }
    end
    @adm_in_equips = true
    begin
      if AdminExt.ring_on? && @equips.is_a?(Array)
        # 直接用 ring_target，不经 equip_slots：
        # equip_slots -> dual_wield? -> features -> all_features -> feature_objects -> equips
        # 是一条环，绕进去就会栈溢出。
        need = [AdminExt.ring_target, AdminExt::MAX_RING_SLOTS].min
        @equips << Game_BaseItem.new while @equips.size < need
      end
      adm_orig_equips
    ensure
      @adm_in_equips = false
    end
  end
end

class Window_EquipSlot
  if method_defined?(:get_contents_height)
    unless method_defined?(:adm_orig_contents_height)
      alias_method :adm_orig_contents_height, :get_contents_height
    end
    def get_contents_height
      return @actor.equip_slots.size if AdminExt.ring_on? && @actor
      adm_orig_contents_height
    end
  end
end

class RPG::Skill
  unless method_defined?(:adm_orig_mp_cost)
    alias_method :adm_orig_mp_cost, :mp_cost
    alias_method :adm_orig_tp_cost, :tp_cost
  end
  def mp_cost; AdminExt.cost_on? ? 0 : adm_orig_mp_cost; end
  def tp_cost; AdminExt.cost_on? ? 0 : adm_orig_tp_cost; end
end

class Game_BattlerBase
  unless method_defined?(:adm_orig_skill_cost_payable?)
    alias_method :adm_orig_skill_cost_payable?, :skill_cost_payable?
  end
  def skill_cost_payable?(skill)
    return true if AdminExt.cost_on? && is_a?(Game_Actor)
    adm_orig_skill_cost_payable?(skill)
  end
end

class Game_Battler
  unless method_defined?(:adm_orig_pay_skill_cost)
    alias_method :adm_orig_pay_skill_cost, :pay_skill_cost
  end
  def pay_skill_cost(skill)
    return if AdminExt.cost_on? && is_a?(Game_Actor)
    adm_orig_pay_skill_cost(skill)
  end

  if method_defined?(:skill_cooling?)
    unless method_defined?(:adm_orig_skill_cooling?)
      alias_method :adm_orig_skill_cooling?, :skill_cooling?
    end
    def skill_cooling?(skill)
      return false if AdminExt.cost_on? && is_a?(Game_Actor)
      adm_orig_skill_cooling?(skill)
    end
  end

  if method_defined?(:count_cool_time)
    unless method_defined?(:adm_orig_count_cool_time)
      alias_method :adm_orig_count_cool_time, :count_cool_time
    end
    def count_cool_time(skill)
      return if AdminExt.cost_on? && is_a?(Game_Actor)
      adm_orig_count_cool_time(skill)
    end
  end
end


# ===== 大数字显示：超过 10 亿用科学计数法 =====
module SCINUM
  THRESHOLD = 1_000_000_000

  def self.fmt(v)
    return v unless v.is_a?(Numeric)
    return v if v.abs < THRESHOLD
    sign = v < 0 ? "-" : ""
    a = v.abs.to_i
    exp = a.to_s.length - 1
    mant = a.to_f / (10.0 ** exp)
    mant = (mant * 10_000).floor / 10_000.0
    m = format("%.4f", mant).sub(/0+\z/, "").sub(/\.\z/, "")
    "#{sign}#{m}E#{exp >= 0 ? '+' : ''}#{exp}"
  end
end

class Bitmap
  unless method_defined?(:draw_text_sci_orig)
    alias_method :draw_text_sci_orig, :draw_text
  end

  def draw_text(*args)
    if args.size >= 5 && args[4].is_a?(Numeric)
      args[4] = SCINUM.fmt(args[4])
    elsif args.size == 3 && args[1].is_a?(Numeric)
      args[1] = SCINUM.fmt(args[1])
    end
    draw_text_sci_orig(*args)
  end
end
