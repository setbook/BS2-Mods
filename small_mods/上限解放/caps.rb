# 上限解放 v6：仅主角享受全部强化，其他队员给次一档上限
#
# v6 新增（配合诺登升级 12 位输入）：
#   - GROWTH_MULT = 10：主角每级属性成长 ×10（1~99 级与 99 级以上都生效）
#   - 主角/队员属性上限再提高 10 倍
#     HERO_HP 1e15 / HERO_MP 1e14 / HERO_OTH 1e13；N_HP 1e11 / N_MP 1e10 / N_OTH 1e9
#   - 等级上限 MAX_LEVEL 999_990_000 保持不变
#
# v5 修的两个问题：
#   1. 游戏脚本「***ステータス限界突破」给 Game_Actor 单独定义了 param_max，
#      子类方法会盖住 Game_BattlerBase 的同名方法，只改基类等于没改 ——
#      所以必须直接改 Game_Actor#param_max。
#   2. RPG::Class 的能力表只到 99 级，等级再高 param_base 就越界返回 0，
#      于是"刷到几万级反而没有成长"。这里在 99 级之后按线性外推补成长。
module ConaproCaps
  HERO_ID   = 2

  MAX_GOLD  = 10_000_000_000_000_000
  MAX_ITEMS = 99_999
  MAX_LEVEL = 999_990_000

  # 主角
  HERO_HP  = 999_999_999_999_999
  HERO_MP  = 99_999_999_999_999
  HERO_OTH = 9_999_999_999_999

  # 其他队员
  N_HP  = 99_999_999_999
  N_MP  = 9_999_999_999
  N_OTH = 999_999_999

  # 每级属性成长倍率（在原有成长基础上再乘，主角生效）
  GROWTH_MULT = 10

  def self.hero?(battler)
    battler.is_a?(Game_Actor) && battler.id == HERO_ID
  rescue
    false
  end

  def self.log_error(tag, e)
    begin
      File.open("cheat_items.log", "a") { |f| f.puts "[#{Time.now}] caps/#{tag}: #{e.class}: #{e.message}" }
    rescue
    end
  end

  # 各段独立容错：某一段失败不会连累其它补丁
  def self.section(tag)
    yield
  rescue Exception => e
    log_error(tag, e)
  end

  def self.apply
    # ---- 1. 等级上限 ----
    section("max_level") do
      Game_Actor.class_eval do
        if method_defined?(:max_level)
          unless method_defined?(:conapro_orig_max_level)
            alias_method :conapro_orig_max_level, :max_level
          end
          def max_level
            id == ConaproCaps::HERO_ID ? ConaproCaps::MAX_LEVEL : conapro_orig_max_level
          end
        end
      end
    end

    # ---- 2. 99 级之后的能力成长（原版表越界 -> 0） ----
    section("param_base") do
      Game_Actor.class_eval do
        if method_defined?(:param_base)
          unless method_defined?(:conapro_orig_param_base)
            alias_method :conapro_orig_param_base, :param_base
          end
          def param_base(param_id)
            v = conapro_orig_param_base(param_id).to_i
            return v unless id == ConaproCaps::HERO_ID
            lv = @level.to_i
            lv1 = begin
              self.class.params[param_id, 1].to_i
            rescue Exception
              0
            end
            growth = v - lv1
            if lv > 99
              top = begin
                self.class.params[param_id, 99].to_i
              rescue Exception
                0
              end
              growth += top * (lv - 99) / 99 if top > 0
            end
            lv1 + growth * ConaproCaps::GROWTH_MULT
          end
        end
      end
    end

    # ---- 3. 能力值上限（真正生效的一处） ----
    section("param_max") do
      Game_Actor.class_eval do
        if method_defined?(:param_max)
          unless method_defined?(:conapro_orig_param_max)
            alias_method :conapro_orig_param_max, :param_max
          end
          def param_max(param_id)
            if id == ConaproCaps::HERO_ID
              case param_id
              when 0 then ConaproCaps::HERO_HP
              when 1 then ConaproCaps::HERO_MP
              else        ConaproCaps::HERO_OTH
              end
            else
              case param_id
              when 0 then ConaproCaps::N_HP
              when 1 then ConaproCaps::N_MP
              else        ConaproCaps::N_OTH
              end
            end
          end
        end
      end
    end

    # ---- 4. 经验曲线（配合 power.rb） ----
    section("exp_for_level") do
      Game_Actor.class_eval do
        if method_defined?(:exp_for_level)
          unless method_defined?(:conapro_orig_exp_for_level)
            alias_method :conapro_orig_exp_for_level, :exp_for_level
          end
          def exp_for_level(level)
            base = conapro_orig_exp_for_level(level)
            return base if level <= 1
            return base unless id == ConaproCaps::HERO_ID
            if defined?(ConaproPower) && ConaproPower.respond_to?(:exp_factor)
              (base * ConaproPower.exp_factor(level)).to_i
            else
              base
            end
          end
        end
      end
    end

    # ---- 5. 金钱 / 物品上限 ----
    section("party") do
      Game_Party.class_eval do
        def max_gold; ConaproCaps::MAX_GOLD; end
        def max_item_number(_item); ConaproCaps::MAX_ITEMS; end
      end
    end

    # ---- 6. 兜底：非 Game_Actor 的战斗者仍走基类上限 ----
    section("battler_base") do
      Game_BattlerBase.class_eval do
        unless method_defined?(:conapro_orig_param_max_base)
          alias_method :conapro_orig_param_max_base, :param_max
        end
        def param_max(param_id)
          if ConaproCaps.hero?(self)
            case param_id
            when 0 then ConaproCaps::HERO_HP
            when 1 then ConaproCaps::HERO_MP
            else        ConaproCaps::HERO_OTH
            end
          else
            conapro_orig_param_max_base(param_id)
          end
        end
      end
    end

    true
  end
end

ConaproCaps.apply

# 每次进地图再补一次，防止后续脚本又把方法盖回去
if defined?(Scene_Map)
  class Scene_Map
    unless method_defined?(:conapro_caps_start)
      alias conapro_caps_start start
    end
    def start
      ConaproCaps.apply
      conapro_caps_start
    end
  end
end

# ---- 诺登升级（CE35 数値入力）：6 位 → 12 位（动态，不改事件数据） ----
# Game_Message#num_input_digits_max= 里把 6 改成 12
module ConaproDigits12
  def num_input_digits_max=(value)
    super(value == 6 ? 12 : value)
  end
end

begin
  if defined?(Game_Message)
    if Game_Message.respond_to?(:prepend)
      unless Game_Message.ancestors.include?(ConaproDigits12)
        Game_Message.prepend(ConaproDigits12)
      end
    else
      Game_Message.class_eval do
        unless method_defined?(:"conapro_orig_num_input_digits_max=")
          alias_method :"conapro_orig_num_input_digits_max=", :"num_input_digits_max="
        end
        def num_input_digits_max=(value)
          send(:"conapro_orig_num_input_digits_max=", value == 6 ? 12 : value)
        end
      end
    end
  end
rescue Exception => e
  begin
    File.open("cheat_items.log", "a") { |f| f.puts "[#{Time.now}] digits12: #{e.class}: #{e.message}" }
  rescue Exception
  end
end
