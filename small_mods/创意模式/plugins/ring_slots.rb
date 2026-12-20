# encoding: utf-8
# 插件：无限戒指装备槽
AdminMenu.register_toggle(proc {
  "Unlimited Ring Slots   [#{AdminMenu.ring_slots ? 'ON ' : 'off'}]"
}, proc {
  begin
    AdminMenu.ring_slots = !AdminMenu.ring_slots
    (ModLoader.log("[creative] ring_slots=#{AdminMenu.ring_slots.inspect}") rescue nil)
    AdminExt.sync_equips
    AdminMenu.note("RingSlots: #{AdminMenu.ring_slots}")
  rescue Exception => e
    (ModLoader.log("[creative] ring toggle ERR: #{e.class}: #{e.message}") rescue nil)
    AdminMenu.note("RingSlots ERR: #{e.class}: #{e.message}")
  end
  AdminMenu.refresh_scene
})

AdminMenu.register_plugin("无限戒指槽", :ring_slots)
