# encoding: utf-8
# ============================================================================
#  模组菜单（Conapro ModLoader 配套模组）
#  - 标题界面 Shut Down 上方新增「Mods」栏目
#  - 模组开/关（small_mods 移目录 / big & flat 加 .disabled 后缀）
#  - 应用 → 热重启（重新加载模组 + 回到标题，不杀进程）
#  - 从文件导入 .rb / .zip（游戏内文件浏览器）
# ============================================================================
module ConaproModMenu
  SMALL_ON  = "Mods/small_mods"
  SMALL_OFF = "Mods/small_mods_disabled"
  BIG_ON    = "Mods/big_mods"
  SKIP_DIRS = %w[big_mods small_mods small_mods_disabled big_mods_disabled]

  def self.log(msg)
    begin
      File.open("conapro_modmenu.log", "a") { |f| f.puts "[#{Time.now}] #{msg}" }
    rescue Exception
    end
  end

  def self.entries
    list = []
    begin
      Dir.glob("#{SMALL_ON}/*/").sort.each do |d|
        n = File.basename(d.chomp("/"))
        list << { :type => :small, :name => n, :path => d.chomp("/"), :on => true }
      end
      Dir.glob("#{SMALL_OFF}/*/").sort.each do |d|
        n = File.basename(d.chomp("/"))
        list << { :type => :small, :name => n, :path => d.chomp("/"), :on => false }
      end
      Dir.glob("#{BIG_ON}/*/").sort.each do |d|
        n = File.basename(d.chomp("/"))
        list << { :type => :big, :name => n, :path => d.chomp("/"), :on => !n.end_with?(".disabled") }
      end
      Dir.glob("Mods/*/").sort.each do |d|
        n = File.basename(d.chomp("/"))
        next if SKIP_DIRS.include?(n)
        next if n.start_with?(".") || n.start_with?("_")
        next unless File.exist?(File.join(d, "main.rb")) || n.end_with?(".disabled")
        list << { :type => :flat, :name => n, :path => d.chomp("/"), :on => !n.end_with?(".disabled") }
      end
    rescue Exception => e
      log("entries #{e.class}: #{e.message}")
    end
    list
  end

  def self.toggle(e)
    return false unless e
    begin
      if e[:type] == :small
        if e[:on]
          Dir.mkdir(SMALL_OFF) unless Dir.exist?(SMALL_OFF)
          File.rename(e[:path], File.join(SMALL_OFF, e[:name]))
        else
          Dir.mkdir(SMALL_ON) unless Dir.exist?(SMALL_ON)
          File.rename(e[:path], File.join(SMALL_ON, e[:name]))
        end
      else
        if e[:on]
          File.rename(e[:path], e[:path] + ".disabled")
        else
          File.rename(e[:path], e[:path].sub(/\.disabled\z/, ""))
        end
      end
      log("toggle #{e[:name]} -> #{!e[:on]}")
      true
    rescue Exception => ex
      log("toggle #{ex.class}: #{ex.message}")
      false
    end
  end

  def self.hot_restart
    begin
      if defined?(LATE_MOD_CODE)
        eval(LATE_MOD_CODE, TOPLEVEL_BINDING)
      end
    rescue Exception => e
      log("hot_restart #{e.class}: #{e.message}")
    end
    begin
      SceneManager.call(Scene_Title)
    rescue Exception
    end
  end

  def self.import_file(path)
    begin
      if path =~ /\.rb\z/i
        name = File.basename(path, ".*")
        dir = File.join(SMALL_ON, name)
        Dir.mkdir(SMALL_ON) unless Dir.exist?(SMALL_ON)
        Dir.mkdir(dir) unless Dir.exist?(dir)
        File.binwrite(File.join(dir, File.basename(path)), File.binread(path))
        log("import rb #{path} -> #{dir}")
        true
      elsif path =~ /\.zip\z/i
        ConaproZip.extract(path, ".")
        log("import zip #{path}")
        true
      else
        false
      end
    rescue Exception => e
      log("import #{e.class}: #{e.message}")
      false
    end
  end
end

module ConaproZip
  def self.extract(zip_path, dest)
    data = File.binread(zip_path)
    i = 0
    n = data.bytesize
    while i + 30 <= n
      sig = data[i, 4].unpack("V")[0]
      break unless sig == 0x04034b50
      flags, method = data[i + 6, 4].unpack("vv")
      csize = data[i + 18, 4].unpack("V")[0]
      namelen, extralen = data[i + 26, 4].unpack("vv")
      name = data[i + 30, namelen].to_s.force_encoding("UTF-8")
      start = i + 30 + namelen + extralen
      if (flags & 8) != 0 && csize == 0
        j = data.index("\x50\x4b\x03\x04".b, start) || data.index("\x50\x4b\x01\x02".b, start) || n
        comp = data[start, j - start]
        nxt = j
      else
        comp = data[start, csize]
        nxt = start + csize
      end
      if name.end_with?("/")
        Dir.mkdir(File.join(dest, name)) rescue nil
      else
        content = if method == 0
          comp
        elsif method == 8
          z = Zlib::Inflate.new(-Zlib::MAX_WBITS)
          out = z.inflate(comp)
          z.close
          out
        else
          nil
        end
        if content && !name.include?("..")
          out_path = File.join(dest, name)
          Dir.mkdir(File.dirname(out_path)) rescue nil
          File.binwrite(out_path, content)
        end
      end
      i = nxt
    end
  end
end

# ---- 标题界面「Mods」 ----
class Window_TitleCommand
  unless method_defined?(:conapro_mods_make_command_list)
    alias conapro_mods_make_command_list make_command_list
  end
  def make_command_list
    conapro_mods_make_command_list
    idx = @list.index { |c| c[:symbol] == :shutdown }
    if idx
      @list.insert(idx, { :name => "Mods", :symbol => :mods, :enabled => true, :ext => nil })
    else
      add_command("Mods", :mods)
    end
  end
end

class Scene_Title
  unless method_defined?(:conapro_mods_create_command_window)
    alias conapro_mods_create_command_window create_command_window
  end
  def create_command_window
    conapro_mods_create_command_window
    @command_window.set_handler(:mods, method(:command_mods))
  end
  def command_mods
    SceneManager.call(Scene_Mods)
  end
end

# ---- 模组菜单窗口 ----
class Window_ModsCommand < Window_Command
  def initialize
    super(0, 0)
    self.windowskin = MenuUI.windowskin if defined?(MenuUI)
    self.width = 420
    self.height = fitting_height(12)
    self.x = (Graphics.width - width) / 2
    self.y = 60
    self.opacity = 255
    self.back_opacity = 255
    refresh
    select(0)
    activate
  end

  def window_width; 420; end

  def make_command_list
    @entries = ConaproModMenu.entries
    @entries.each_with_index do |e, i|
      add_command("#{e[:on] ? '●' : '○'} #{e[:name]}", :toggle, true, i)
    end
    add_command("从文件导入…", :import)
    add_command("应用并热重启", :apply)
    add_command("返回", :back)
  end
end

class Scene_Mods < Scene_MenuBase
  def start
    super
    @list = Window_ModsCommand.new
    @list.set_handler(:toggle, method(:on_toggle))
    @list.set_handler(:import, method(:on_import))
    @list.set_handler(:apply, method(:on_apply))
    @list.set_handler(:back, method(:on_back))
  end

  def on_toggle
    i = @list.current_ext
    e = ConaproModMenu.entries[i]
    if ConaproModMenu.toggle(e)
      Sound.play_ok
    else
      Sound.play_buzzer
    end
    @list.refresh
    @list.activate
  end

  def on_import
    SceneManager.call(Scene_ModImport)
  end

  def on_apply
    ConaproModMenu.hot_restart
  end

  def on_back
    SceneManager.call(Scene_Title)
  end
end

# ---- 文件浏览器 ----
class Window_ModImportList < Window_Command
  def initialize(path)
    @path = path
    super(0, 0)
    self.windowskin = MenuUI.windowskin if defined?(MenuUI)
    self.width = 480
    self.height = fitting_height(14)
    self.x = (Graphics.width - width) / 2
    self.y = 40
    self.opacity = 255
    self.back_opacity = 255
    refresh
    select(0)
    activate
  end

  def window_width; 480; end

  def make_command_list
    add_command(".. (上级)", :dir, true, :parent)
    begin
      Dir.glob(File.join(@path, "*")).sort.each do |p|
        base = File.basename(p)
        if File.directory?(p)
          add_command("[目录] #{base}", :dir, true, p)
        elsif p =~ /\.(rb|zip)\z/i
          add_command("[文件] #{base}", :file, true, p)
        end
      end
    rescue Exception
    end
    add_command("返回", :back)
  end
end

class Scene_ModImport < Scene_MenuBase
  def start
    super
    @path = "/sdcard"
    @path = "/sdcard/Download" if Dir.exist?("/sdcard/Download")
    create_list
  end

  def create_list
    @list = Window_ModImportList.new(@path)
    @list.set_handler(:dir, method(:on_dir))
    @list.set_handler(:file, method(:on_file))
    @list.set_handler(:back, method(:on_back))
  end

  def on_dir
    p = @list.current_ext
    @path = (p == :parent) ? File.dirname(@path) : p
    @list.dispose
    create_list
  end

  def on_file
    p = @list.current_ext
    if ConaproModMenu.import_file(p)
      Sound.play_ok
    else
      Sound.play_buzzer
    end
    @list.refresh
    @list.activate
  end

  def on_back
    SceneManager.call(Scene_Mods)
  end
end
