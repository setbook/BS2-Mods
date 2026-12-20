# 大数字显示格式化：状态窗口的经验值用「万/亿」显示
module ConaproFmt
  def self.num(n)
    n = n.to_i
    if n >= 100_000_000
      sprintf("%.2f亿", n / 100_000_000.0)
    elsif n >= 10_000
      sprintf("%.1f万", n / 10_000.0)
    else
      n.to_s
    end
  rescue
    n.to_s
  end
end

if defined?(Window_Status)
  class Window_Status
    unless method_defined?(:conapro_draw_exp_info)
      alias conapro_draw_exp_info draw_exp_info
    end
    def draw_exp_info(x, y)
      s1 = @actor.max_level? ? "-------" : ConaproFmt.num(@actor.exp)
      s2 = @actor.max_level? ? "-------" : ConaproFmt.num(@actor.next_level_exp - @actor.exp)
      s_next = sprintf(Vocab::ExpNext, Vocab::level)
      change_color(system_color)
      draw_text(x, y, 180, line_height, Vocab::ExpTotal)
      draw_text(x, y + line_height * 2, 180, line_height, s_next)
      change_color(normal_color)
      draw_text(x, y + line_height * 1, 180, line_height, s1, 2)
      draw_text(x, y + line_height * 3, 180, line_height, s2, 2)
    end
  end
end
