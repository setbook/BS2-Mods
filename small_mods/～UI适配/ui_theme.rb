# encoding: utf-8
# 改版 UI 适配：模组菜单窗口使用改版 MenuUI 的窗口皮肤（Windowskin）
# 文件夹名「～」排序最后，保证在所有模组窗口类定义之后再加载。
# 数字输入窗口按改版规则保留原版素材（MenuUI 里也是排除的），不处理。
module ConaproThemeUI
  CLASSES = %w[
    Window_AdminHelp Window_AdminCmd Window_AdminSub
    Window_AdminItemCategory Window_AdminDebugList Window_AdminItemList Window_AdminSkillList
    Window_CheatCommand Window_Cheat_Level Window_Cheat_Gold Window_GetItem
  ]

  module Mixin
    def initialize(*args, &blk)
      super
      begin
        self.windowskin = MenuUI.windowskin if defined?(MenuUI)
      rescue Exception
      end
    end
  end

  def self.apply
    return unless defined?(MenuUI)
    CLASSES.each do |n|
      begin
        k = Object.const_get(n)
        next unless k.is_a?(Class)
        next if k.ancestors.include?(Mixin)
        k.prepend(Mixin) if k.respond_to?(:prepend)
      rescue Exception
      end
    end
  end
end

ConaproThemeUI.apply
