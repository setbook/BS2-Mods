# encoding: utf-8
# 联机模组同步（动态版，替代之前对 Scripts.rvdata2 的静态修改）
#
# 房主连上后把自己 Mods/small_mods/*/*.rb 与 Mods/*/main.rb 的源码
# 通过 LanParty 的 LP 帧（新增 "MODS" verb，base64 分块）发给客户端，
# 客户端收到后 eval，模组就在客户端生效。
#
# 需要：房主与客户端都装这个模组（或都装同一份加载器 + 本模组）。
module ConaproModSync
  VERB = "MODS"
  CHUNK = 7000

  def self.log(msg)
    (ModLoader.log("[mod-sync] #{msg}") rescue nil)
  end

  def self.files
    files = []
    begin
      Dir.glob("Mods/small_mods/*/*.rb").sort.each { |f| files << f }
      Dir.glob("Mods/*/main.rb").sort.each { |f| files << f }
    rescue Exception
    end
    files
  end

  def self.send_mods
    return false unless LanParty.session.host? && LanParty.connected?
    files.each do |f|
      src = begin
        File.open(f, "rb") { |io| io.read }
      rescue Exception
        nil
      end
      next unless src && !src.empty?
      enc = [src].pack("m0")
      total = (enc.bytesize + CHUNK - 1) / CHUNK
      total = 1 if total < 1
      (0...total).each do |i|
        part = enc.byteslice(i * CHUNK, CHUNK) || ""
        break unless LanParty.send(VERB, {"name" => f.to_s, "index" => i, "total" => total, "data" => part})
      end
    end
    true
  rescue => e
    log("send_mods #{e.class}: #{e.message}")
    false
  end

  def self.receive_mods(data)
    name = data["name"].to_s
    idx = data["index"].to_i
    total = data["total"].to_i
    return unless total > 0 && total <= 4096 && idx >= 0 && idx < total && !name.empty?
    @recv ||= {}
    buf = (@recv[name] ||= Array.new(total))
    buf[idx] = data["data"].to_s
    return unless buf.compact.size == total
    src = buf.join.unpack("m0")[0].to_s
    src = src.force_encoding("UTF-8") if src.respond_to?(:force_encoding)
    @recv.delete(name)
    @applied ||= {}
    key = "#{name}:#{src.hash}"
    return if @applied[key]
    @applied[key] = true
    begin
      eval(src, TOPLEVEL_BINDING, "conapro_mod:#{name}", 1)
    rescue Exception => e
      log("receive_mods #{name}: #{e.class}: #{e.message}")
    end
  end
end

if defined?(LanParty) && defined?(LanNet::Session)
  begin
    verbs = LanParty.const_get(:VERBS)
    unless verbs.include?("MODS")
      LanParty.send(:remove_const, :VERBS)
      LanParty.const_set(:VERBS, (verbs + ["MODS"]).freeze)
    end
  rescue Exception => e
    ConaproModSync.log("verbs #{e.class}: #{e.message}")
  end

  LanParty.singleton_class.class_eval do
    unless method_defined?(:conapro_modsync_orig_receive_data)
      alias_method :conapro_modsync_orig_receive_data, :receive_data
    end
    def receive_data(verb, data)
      if verb == "MODS"
        ConaproModSync.receive_mods(data) if defined?(ConaproModSync)
        return
      end
      conapro_modsync_orig_receive_data(verb, data)
    end

    unless method_defined?(:conapro_modsync_orig_send_profile)
      alias_method :conapro_modsync_orig_send_profile, :send_profile
    end
    def send_profile
      conapro_modsync_orig_send_profile
      ConaproModSync.send_mods if defined?(ConaproModSync) && session.host? && connected?
    end
  end

  ConaproModSync.log("installed")
end
