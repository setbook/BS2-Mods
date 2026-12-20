# encoding: utf-8
# 恢复原版「使用後追加行動」不封顶：恐怖的手术 960→961→962→963→964→965→966→973 完整连锁
# 改版脚本 V51AAA::MAX_TOTAL = 3 会在 963 之后截断连锁。
if defined?(V51AAA)
  begin
    if V51AAA.const_defined?(:MAX_TOTAL)
      V51AAA.send(:remove_const, :MAX_TOTAL)
    end
    V51AAA.const_set(:MAX_TOTAL, 99)
  rescue Exception
  end
end
